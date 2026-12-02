--!strict
-- EggUI
-- Inventory + shop panel:
--   Eggs tab  : owned eggs with 3D icon, name, quantity; select -> OPEN / CARRY
--   Pets tab  : owned pets (rarity coloured), tap to equip / unequip
--   Shop tab  : buy eggs x1 / x3, with each pet's real "1 in N" drop chance
-- Plus toast notifications and rare-hatch announcement banners.
-- Works with mouse, touch and gamepad (cards and buttons are selectable).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local EggsFolder = ReplicatedStorage:WaitForChild("Eggs")
local Config = require(EggsFolder:WaitForChild("EggConfig"))
local EggUtil = require(EggsFolder:WaitForChild("EggUtil"))
local EggModels = require(EggsFolder:WaitForChild("EggModels"))

local player = Players.LocalPlayer

local EggUI = {}

export type Inventory = {
	Eggs: { [string]: number },
	Pets: { [string]: { Id: string, Egg: string, T: number } },
	Equipped: { string },
	CarriedEgg: string?,
	Coins: number,
}

export type Actions = {
	Open: (eggId: string) -> (),
	Carry: (eggId: string?) -> (),
	Equip: (uid: string, equip: boolean) -> (),
	Buy: (eggId: string, amount: number) -> (),
}

local COLORS = {
	PanelTop = Color3.fromRGB(70, 195, 255),
	PanelBottom = Color3.fromRGB(35, 110, 225),
	Dark = Color3.fromRGB(20, 35, 85),
	Card = Color3.fromRGB(240, 250, 255),
	Green = Color3.fromRGB(90, 220, 80),
	Blue = Color3.fromRGB(60, 160, 255),
	Yellow = Color3.fromRGB(255, 200, 40),
	Red = Color3.fromRGB(255, 90, 80),
	White = Color3.new(1, 1, 1),
}
local FONT = Enum.Font.FredokaOne

---------------------------------------------------------------------------
-- Builders
---------------------------------------------------------------------------
local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, thickness: number, color: Color3?)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color or COLORS.Dark
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function text(parent: Instance, value: string, size: UDim2, pos: UDim2, color: Color3?, maxSize: number?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Font = FONT
	l.Text = value
	l.TextColor3 = color or COLORS.White
	l.TextScaled = true
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxSize or 24
	limit.Parent = l
	local s = Instance.new("UIStroke")
	s.Thickness = 1.5
	s.Color = COLORS.Dark
	s.Parent = l
	l.Parent = parent
	return l
end

-- Bouncy hover/press feedback on any button.
local function juice(button: GuiButton)
	local scale = Instance.new("UIScale")
	scale.Parent = button
	local fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	button.MouseEnter:Connect(function()
		TweenService:Create(scale, fast, { Scale = 1.05 }):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(scale, fast, { Scale = 1 }):Play()
	end)
	button.MouseButton1Down:Connect(function()
		TweenService:Create(scale, fast, { Scale = 0.92 }):Play()
	end)
	button.MouseButton1Up:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end)
end

local function button(parent: Instance, label: string, color: Color3, size: UDim2, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = color
	b.AutoButtonColor = true
	b.Font = FONT
	b.Text = label
	b.TextColor3 = COLORS.White
	b.TextScaled = true
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 26
	limit.Parent = b
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = b
	corner(b, 12)
	stroke(b, 3)
	local ts = Instance.new("UIStroke")
	ts.Thickness = 1.5
	ts.Color = COLORS.Dark
	ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	ts.Parent = b
	b.Parent = parent
	juice(b)
	return b
end

-- A 3D preview of an egg or pet inside a ViewportFrame.
local function viewport(parent: Instance, model: Model, size: UDim2, pos: UDim2): ViewportFrame
	local vp = Instance.new("ViewportFrame")
	vp.BackgroundTransparency = 1
	vp.Size = size
	vp.Position = pos
	vp.Ambient = Color3.fromRGB(200, 200, 200)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-1, -1, 1)
	model:PivotTo(CFrame.new())
	model.Parent = vp
	local extents = model:GetExtentsSize()
	local dist = math.max(extents.X, extents.Y, extents.Z) * 1.55
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	-- Models face -Z, so look at them from the front, slightly above and to the side.
	cam.CFrame = CFrame.lookAt(Vector3.new(dist * 0.45, dist * 0.3, -dist), Vector3.zero)
	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Parent = parent
	return vp
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
function EggUI.new(actions: Actions)
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local self = {
		inventory = nil :: Inventory?,
		tab = "Eggs",
		selectedEgg = nil :: string?,
		open = false,
	}

	local gui = Instance.new("ScreenGui")
	gui.Name = "EggGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 20
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	-- Side button
	local openButton = button(gui, "🥚\nPETS", COLORS.Yellow, UDim2.fromOffset(84, 84), UDim2.new(0, 16, 0.5, -42))
	openButton.Name = "EggsButton"
	openButton.LineHeight = 0.9

	-- Panel
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.66, 0.76)
	panel.BackgroundColor3 = COLORS.White
	panel.Visible = false
	panel.Parent = gui
	corner(panel, 22)
	stroke(panel, 5)
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(COLORS.PanelTop, COLORS.PanelBottom)
	grad.Rotation = 90
	grad.Parent = panel
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(330, 300)
	limit.MaxSize = Vector2.new(920, 640)
	limit.Parent = panel
	local panelScale = Instance.new("UIScale")
	panelScale.Parent = panel

	local title = text(panel, "PETS & EGGS", UDim2.new(0.5, 0, 0, 40), UDim2.fromOffset(18, 10), COLORS.White, 34)
	title.TextXAlignment = Enum.TextXAlignment.Left
	local coins = text(panel, "", UDim2.new(0.3, 0, 0, 30), UDim2.new(0.5, 0, 0, 15), COLORS.Yellow, 26)
	coins.TextXAlignment = Enum.TextXAlignment.Right
	local close = button(panel, "X", COLORS.Red, UDim2.fromOffset(44, 44), UDim2.new(1, -58, 0, 10))

	-- Tabs
	local tabs = Instance.new("Frame")
	tabs.BackgroundTransparency = 1
	tabs.Position = UDim2.fromOffset(16, 60)
	tabs.Size = UDim2.new(1, -32, 0, 40)
	tabs.Parent = panel
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 8)
	tabLayout.Parent = tabs
	local tabButtons: { [string]: TextButton } = {}
	for i, name in { "Eggs", "Pets", "Shop" } do
		local b = button(tabs, name:upper(), COLORS.Dark, UDim2.new(0.25, 0, 1, 0), UDim2.new())
		b.LayoutOrder = i
		tabButtons[name] = b
	end

	-- Content
	local content = Instance.new("ScrollingFrame")
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromOffset(16, 110)
	content.Size = UDim2.new(1, -32, 1, -190)
	content.CanvasSize = UDim2.new()
	content.AutomaticCanvasSize = Enum.AutomaticSize.Y
	content.ScrollBarThickness = 8
	content.ScrollBarImageColor3 = COLORS.Dark
	content.BorderSizePixel = 0
	content.Parent = panel
	local grid = Instance.new("UIGridLayout")
	grid.CellPadding = UDim2.fromOffset(12, 12)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = content
	local contentPad = Instance.new("UIPadding")
	contentPad.PaddingTop = UDim.new(0, 6)
	contentPad.PaddingLeft = UDim.new(0, 6)
	contentPad.PaddingRight = UDim.new(0, 6)
	contentPad.PaddingBottom = UDim.new(0, 6)
	contentPad.Parent = content

	-- Footer
	local footer = Instance.new("Frame")
	footer.BackgroundColor3 = COLORS.Dark
	footer.BackgroundTransparency = 0.35
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.new(0, 16, 1, -14)
	footer.Size = UDim2.new(1, -32, 0, 60)
	footer.Parent = panel
	corner(footer, 14)
	local footerText = text(footer, "", UDim2.new(0.42, 0, 0, 30), UDim2.fromOffset(14, 15), COLORS.White, 24)
	footerText.TextXAlignment = Enum.TextXAlignment.Left
	local openEgg = button(footer, "OPEN", COLORS.Green, UDim2.new(0.25, 0, 0, 44), UDim2.new(0.73, 0, 0, 8))
	local carry = button(footer, "CARRY", COLORS.Blue, UDim2.new(0.25, 0, 0, 44), UDim2.new(0.46, 0, 0, 8))

	-- Toasts
	local toasts = Instance.new("Frame")
	toasts.BackgroundTransparency = 1
	toasts.AnchorPoint = Vector2.new(0.5, 0)
	toasts.Position = UDim2.new(0.5, 0, 0, 70)
	toasts.Size = UDim2.new(0.6, 0, 0.5, 0)
	toasts.Parent = gui
	local toastLayout = Instance.new("UIListLayout")
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	toastLayout.Padding = UDim.new(0, 8)
	toastLayout.Parent = toasts

	---------------------------------------------------------------------
	local function hatching(): boolean
		return player:GetAttribute("Hatching") == true
	end

	local function clearContent()
		for _, child in content:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end

	local render: () -> ()

	local function eggCard(eggId: string, count: number, order: number)
		local egg = Config.Eggs[eggId]
		local card = Instance.new("TextButton")
		card.Text = ""
		card.AutoButtonColor = true
		card.BackgroundColor3 = if self.selectedEgg == eggId then COLORS.Yellow else COLORS.Card
		card.LayoutOrder = order
		card.Parent = content
		corner(card, 16)
		stroke(card, if self.selectedEgg == eggId then 4 else 3)
		viewport(card, EggModels.BuildEgg(eggId, Random.new(1), 0).model, UDim2.new(1, -20, 0.62, 0), UDim2.fromOffset(10, 6))
		text(card, egg.Name, UDim2.new(1, -12, 0.18, 0), UDim2.new(0, 6, 0.64, 0), COLORS.White, 22)
		local qty = text(card, "x" .. count, UDim2.new(0.5, 0, 0.16, 0), UDim2.new(0.25, 0, 0.82, 0), COLORS.Yellow, 22)
		qty.Name = "Quantity"
		if self.inventory and self.inventory.CarriedEgg == eggId then
			local badge = text(card, "IN HAND", UDim2.new(0.6, 0, 0.13, 0), UDim2.new(0.2, 0, 0.02, 0), COLORS.Blue, 16)
			badge.ZIndex = 3
		end
		juice(card)
		card.Activated:Connect(function()
			self.selectedEgg = eggId
			render()
		end)
	end

	local function petCard(uid: string, petId: string, equipped: boolean, order: number)
		local pet = Config.Pets[petId]
		local rarity = Config.Rarities[pet.Rarity]
		local card = Instance.new("TextButton")
		card.Text = ""
		card.AutoButtonColor = true
		card.BackgroundColor3 = COLORS.Card
		card.LayoutOrder = order
		card.Parent = content
		corner(card, 16)
		stroke(card, if equipped then 5 else 3, if equipped then COLORS.Green else rarity.Color:Lerp(COLORS.Dark, 0.35))
		viewport(card, EggModels.BuildPet(petId), UDim2.new(1, -20, 0.55, 0), UDim2.fromOffset(10, 6))
		text(card, pet.Name, UDim2.new(1, -12, 0.15, 0), UDim2.new(0, 6, 0.57, 0), COLORS.White, 20)
		text(card, rarity.Name, UDim2.new(1, -12, 0.12, 0), UDim2.new(0, 6, 0.72, 0), rarity.Color, 18)
		text(card, ("+%d%% coins"):format(math.floor(pet.CoinBonus * 100 + 0.5)), UDim2.new(1, -12, 0.11, 0), UDim2.new(0, 6, 0.85, 0), COLORS.Yellow, 16)
		if equipped then
			local badge = text(card, "EQUIPPED", UDim2.new(0.7, 0, 0.12, 0), UDim2.new(0.15, 0, 0.02, 0), COLORS.Green, 16)
			badge.ZIndex = 3
		end
		juice(card)
		card.Activated:Connect(function()
			actions.Equip(uid, not equipped)
		end)
	end

	local function shopCard(eggId: string, order: number)
		local egg = Config.Eggs[eggId]
		local card = Instance.new("Frame")
		card.BackgroundColor3 = COLORS.Card
		card.LayoutOrder = order
		card.Parent = content
		corner(card, 16)
		stroke(card, 3)
		viewport(card, EggModels.BuildEgg(eggId, Random.new(1), 0).model, UDim2.new(0.38, 0, 0.5, 0), UDim2.fromScale(0.02, 0.04))
		text(card, egg.Name, UDim2.new(0.58, 0, 0.12, 0), UDim2.fromScale(0.4, 0.04), COLORS.Dark, 26).TextStrokeTransparency = 1
		text(card, "🪙 " .. EggUtil.Short(egg.Price), UDim2.new(0.58, 0, 0.1, 0), UDim2.fromScale(0.4, 0.17), COLORS.Yellow, 22)

		-- Drop chances straight from the config.
		local list = Instance.new("Frame")
		list.BackgroundTransparency = 1
		list.Position = UDim2.fromScale(0.4, 0.29)
		list.Size = UDim2.fromScale(0.58, 0.45)
		list.Parent = card
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 2)
		layout.Parent = list
		for i, drop in egg.Drops do
			local pet = Config.Pets[drop.Pet]
			local rarity = Config.Rarities[pet.Rarity]
			local line = text(list, ("%s  %s"):format(pet.Name, EggUtil.ChanceText(EggUtil.GetChance(eggId, drop.Pet))), UDim2.new(1, 0, 1 / #egg.Drops, -2), UDim2.new(), rarity.Color, 16)
			line.TextXAlignment = Enum.TextXAlignment.Left
			line.LayoutOrder = i
		end

		for i, amount in Config.BuyAmounts do
			local b = button(card, ("BUY x%d"):format(amount), COLORS.Green, UDim2.new(0.46, 0, 0.17, 0), UDim2.new(0.02 + (i - 1) * 0.5, 0, 0.79, 0))
			b.Activated:Connect(function()
				actions.Buy(eggId, amount)
			end)
		end
	end

	render = function()
		local inv = self.inventory
		clearContent()
		for name, b in tabButtons do
			b.BackgroundColor3 = if name == self.tab then COLORS.Yellow else COLORS.Dark
		end
		coins.Text = if inv then "🪙 " .. EggUtil.Short(inv.Coins) else ""
		footer.Visible = self.tab ~= "Shop"
		content.Size = if footer.Visible then UDim2.new(1, -32, 1, -190) else UDim2.new(1, -32, 1, -124)
		if not inv then
			footerText.Text = "Loading..."
			return
		end

		if self.tab == "Eggs" then
			grid.CellSize = UDim2.fromOffset(150, 190)
			local order = 0
			for _, entry in EggUtil.SortedEggs() do
				local count = inv.Eggs[entry.id] or 0
				if count > 0 then
					order += 1
					eggCard(entry.id, count, order)
				end
			end
			if self.selectedEgg and (inv.Eggs[self.selectedEgg] or 0) <= 0 then
				self.selectedEgg = nil
			end
			if order == 0 then
				local empty = button(content, "No eggs yet!\nTap to visit the SHOP", COLORS.Blue, UDim2.new(), UDim2.new())
				empty.Activated:Connect(function()
					self.tab = "Shop"
					render()
				end)
			end
			openEgg.Visible = true
			carry.Visible = true
			local selected = self.selectedEgg
			footerText.Text = if selected then Config.Eggs[selected].Name else "Select an egg"
			openEgg.Active = selected ~= nil and not hatching()
			openEgg.AutoButtonColor = openEgg.Active
			openEgg.BackgroundColor3 = if openEgg.Active then COLORS.Green else Color3.fromRGB(120, 130, 150)
			openEgg.Text = if hatching() then "HATCHING..." else "OPEN"
			local carrying = selected ~= nil and inv.CarriedEgg == selected
			carry.Text = if carrying then "PUT AWAY" else "CARRY"
			carry.Active = selected ~= nil
			carry.BackgroundColor3 = if selected then COLORS.Blue else Color3.fromRGB(120, 130, 150)
		elseif self.tab == "Pets" then
			grid.CellSize = UDim2.fromOffset(150, 200)
			local list = {}
			for uid, rec in inv.Pets do
				if Config.Pets[rec.Id] then
					table.insert(list, { uid = uid, rec = rec })
				end
			end
			table.sort(list, function(a, b)
				local ea, eb = table.find(inv.Equipped, a.uid) ~= nil, table.find(inv.Equipped, b.uid) ~= nil
				if ea ~= eb then
					return ea
				end
				local ra, rb = EggUtil.RarityOf(a.rec.Id).Order, EggUtil.RarityOf(b.rec.Id).Order
				if ra ~= rb then
					return ra > rb
				end
				return a.uid < b.uid
			end)
			for i, entry in list do
				petCard(entry.uid, entry.rec.Id, table.find(inv.Equipped, entry.uid) ~= nil, i)
			end
			openEgg.Visible = false
			carry.Visible = false
			footerText.Text = ("Equipped %d/%d  •  %d pets"):format(#inv.Equipped, Config.MaxEquippedPets, #list)
			footerText.Size = UDim2.new(1, -28, 0, 30)
		else
			grid.CellSize = UDim2.new(0.5, -12, 0, 250)
			for i, entry in EggUtil.SortedEggs() do
				shopCard(entry.id, i)
			end
		end
		if self.tab == "Eggs" then
			footerText.Size = UDim2.new(0.42, 0, 0, 30)
		end
	end

	local function setOpen(value: boolean)
		if self.open == value then
			return
		end
		self.open = value
		if value then
			panel.Visible = true
			panelScale.Scale = 0.7
			TweenService:Create(panelScale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			render()
			if GuiService:IsTenFootInterface() or GuiService.SelectedObject then
				GuiService.SelectedObject = tabButtons[self.tab]
			end
		else
			local t = TweenService:Create(panelScale, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.7 })
			t.Completed:Once(function()
				if not self.open then
					panel.Visible = false
				end
			end)
			t:Play()
			if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(panel) then
				GuiService.SelectedObject = nil
			end
		end
	end

	openButton.Activated:Connect(function()
		setOpen(not self.open)
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)
	for name, b in tabButtons do
		b.Activated:Connect(function()
			self.tab = name
			render()
		end)
	end
	openEgg.Activated:Connect(function()
		local selected = self.selectedEgg
		if selected and not hatching() then
			setOpen(false) -- get out of the way so they can watch the throw
			actions.Open(selected)
		end
	end)
	carry.Activated:Connect(function()
		local selected = self.selectedEgg
		local inv = self.inventory
		if selected and inv then
			actions.Carry(if inv.CarriedEgg == selected then nil else selected)
		end
	end)
	player:GetAttributeChangedSignal("Hatching"):Connect(function()
		if self.open then
			render()
		end
	end)

	---------------------------------------------------------------------
	local api = {}

	function api.SetInventory(inv: Inventory)
		self.inventory = inv
		if self.open then
			render()
		end
	end

	function api.Toggle()
		setOpen(not self.open)
	end

	-- Opens the panel on a tab ("Eggs", "Pets" or "Shop"), e.g. from an egg-shop NPC.
	function api.OpenTab(name: string)
		if tabButtons[name] then
			self.tab = name
		end
		if self.open then
			render()
		else
			setOpen(true)
		end
	end

	function api.SelectEgg(eggId: string?)
		self.selectedEgg = eggId
		if self.open then
			render()
		end
	end

	function api.IsOpen(): boolean
		return self.open
	end

	function api.Toast(message: string, color: Color3?, duration: number?)
		local label = text(toasts, message, UDim2.new(1, 0, 0, 46), UDim2.new(), COLORS.White, 26)
		label.BackgroundTransparency = 0.05
		label.BackgroundColor3 = color or COLORS.Dark
		corner(label, 14)
		stroke(label, 3)
		local scale = Instance.new("UIScale")
		scale.Scale = 0.5
		scale.Parent = label
		TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		task.delay(duration or 3, function()
			local t = TweenService:Create(label, TweenInfo.new(0.3), { BackgroundTransparency = 1, TextTransparency = 1 })
			t.Completed:Once(function()
				label:Destroy()
			end)
			t:Play()
		end)
	end

	return api
end

return EggUI
