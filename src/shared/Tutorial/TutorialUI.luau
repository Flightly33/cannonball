--!strict
-- TutorialUI
-- Builds and animates the tutorial's screen elements:
--   * instruction card (top centre) with step dots, key hint and Skip button
--   * centre toasts (warnings) and celebration text (SPLASH!)
--   * pulsing ring around the mobile jump button (or a fallback JUMP button)
--   * pulsing ring around any GuiObject (used for the Upgrades button)

local TweenService = game:GetService("TweenService")

local Config = require(script.Parent:WaitForChild("TutorialConfig"))
local C = Config.Colors

local TutorialUI = {}
TutorialUI.__index = TutorialUI

export type TutorialUI = typeof(setmetatable(
	{} :: {
		gui: ScreenGui,
		card: Frame,
		cardScale: UIScale,
		title: TextLabel,
		body: TextLabel,
		keyHint: TextLabel,
		dots: Frame,
		skipButton: TextButton,
		toast: TextLabel,
		celebrate: TextLabel,
		celebrateSub: TextLabel,
		rings: { Instance },
		fallbackJump: TextButton?,
		toastToken: number,
	},
	TutorialUI
))

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, thickness: number, color: Color3)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function textStroke(parent: Instance, thickness: number)
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = C.Dark
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = parent
end

local function label(parent: Instance, name: string, maxTextSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Font = Config.Font
	l.TextColor3 = C.Text
	l.TextScaled = true
	l.TextWrapped = true
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxTextSize
	limit.MinTextSize = 12
	limit.Parent = l
	textStroke(l, 2)
	l.Parent = parent
	return l
end

local function tween(inst: Instance, info: TweenInfo, props: { [string]: any }): Tween
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end

local POP = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local FADE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PULSE = TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

function TutorialUI.new(playerGui: PlayerGui, onSkip: () -> ()): TutorialUI
	local gui = Instance.new("ScreenGui")
	gui.Name = "TutorialGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 50
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = playerGui

	-- Instruction card -----------------------------------------------------
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.new(0.5, 0, 0, 12)
	card.Size = UDim2.new(0.6, 0, 0, 132)
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.Visible = false
	card.Parent = gui
	corner(card, 18)
	stroke(card, 4, C.Dark)
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(C.CardTop, C.CardBottom)
	grad.Rotation = 90
	grad.Parent = card
	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MinSize = Vector2.new(290, 0)
	sizeLimit.MaxSize = Vector2.new(560, math.huge)
	sizeLimit.Parent = card
	local cardScale = Instance.new("UIScale")
	cardScale.Parent = card

	local title = label(card, "Title", 34)
	title.Position = UDim2.new(0, 16, 0, 10)
	title.Size = UDim2.new(1, -110, 0, 38)
	title.TextXAlignment = Enum.TextXAlignment.Left

	local body = label(card, "Body", 22)
	body.Position = UDim2.new(0, 16, 0, 50)
	body.Size = UDim2.new(1, -32, 0, 44)
	body.TextXAlignment = Enum.TextXAlignment.Left
	body.TextYAlignment = Enum.TextYAlignment.Top

	-- Big key hint pill ("SPACE"), sits under the card and pulses.
	local keyHint = label(card, "KeyHint", 30)
	keyHint.AnchorPoint = Vector2.new(0.5, 0)
	keyHint.Position = UDim2.new(0.5, 0, 1, 10)
	keyHint.Size = UDim2.new(0, 190, 0, 52)
	keyHint.BackgroundTransparency = 0
	keyHint.BackgroundColor3 = C.Accent
	keyHint.TextColor3 = C.Text
	keyHint.Visible = false
	corner(keyHint, 14)
	stroke(keyHint, 4, C.Dark)
	local keyScale = Instance.new("UIScale")
	keyScale.Parent = keyHint
	tween(keyScale, PULSE, { Scale = 1.12 })

	-- Step dots
	local dots = Instance.new("Frame")
	dots.Name = "Dots"
	dots.BackgroundTransparency = 1
	dots.AnchorPoint = Vector2.new(0, 1)
	dots.Position = UDim2.new(0, 16, 1, -10)
	dots.Size = UDim2.new(1, -32, 0, 14)
	dots.Parent = card
	local dotLayout = Instance.new("UIListLayout")
	dotLayout.FillDirection = Enum.FillDirection.Horizontal
	dotLayout.Padding = UDim.new(0, 8)
	dotLayout.Parent = dots

	-- Skip
	local skip = Instance.new("TextButton")
	skip.Name = "Skip"
	skip.AnchorPoint = Vector2.new(1, 0)
	skip.Position = UDim2.new(1, -12, 0, 12)
	skip.Size = UDim2.new(0, 80, 0, 34)
	skip.BackgroundColor3 = C.Dark
	skip.BackgroundTransparency = 0.25
	skip.Font = Config.Font
	skip.Text = Config.Text.Skip
	skip.TextColor3 = C.Text
	skip.TextSize = 20
	skip.AutoButtonColor = true
	corner(skip, 10)
	skip.Parent = card
	skip.Activated:Connect(onSkip)

	-- Centre toast (warnings) --------------------------------------------
	local toast = label(gui, "Toast", 30)
	toast.AnchorPoint = Vector2.new(0.5, 0.5)
	toast.Position = UDim2.new(0.5, 0, 0.62, 0)
	toast.Size = UDim2.new(0.7, 0, 0, 64)
	toast.BackgroundTransparency = 0
	toast.BackgroundColor3 = C.Warn
	toast.Visible = false
	corner(toast, 16)
	stroke(toast, 4, C.Dark)
	local toastLimit = Instance.new("UISizeConstraint")
	toastLimit.MaxSize = Vector2.new(620, 64)
	toastLimit.Parent = toast
	local toastScale = Instance.new("UIScale")
	toastScale.Parent = toast

	-- Celebration text ----------------------------------------------------
	local celebrate = label(gui, "Celebrate", 120)
	celebrate.AnchorPoint = Vector2.new(0.5, 0.5)
	celebrate.Position = UDim2.new(0.5, 0, 0.38, 0)
	celebrate.Size = UDim2.new(0.8, 0, 0.16, 0)
	celebrate.TextColor3 = C.Accent
	celebrate.Visible = false
	local celebrateScale = Instance.new("UIScale")
	celebrateScale.Parent = celebrate

	local celebrateSub = label(gui, "CelebrateSub", 44)
	celebrateSub.AnchorPoint = Vector2.new(0.5, 0)
	celebrateSub.Position = UDim2.new(0.5, 0, 0.47, 0)
	celebrateSub.Size = UDim2.new(0.6, 0, 0.07, 0)
	celebrateSub.Visible = false

	local self = setmetatable({
		gui = gui,
		card = card,
		cardScale = cardScale,
		title = title,
		body = body,
		keyHint = keyHint,
		dots = dots,
		skipButton = skip,
		toast = toast,
		celebrate = celebrate,
		celebrateSub = celebrateSub,
		rings = {},
		fallbackJump = nil,
		toastToken = 0,
	}, TutorialUI)
	return self
end

function TutorialUI.ShowStep(self: TutorialUI, titleText: string, bodyText: string, keyText: string?)
	local wasVisible = self.card.Visible
	self.title.Text = titleText
	self.body.Text = bodyText
	self.keyHint.Text = keyText or ""
	self.keyHint.Visible = keyText ~= nil
	self.card.Visible = true
	-- Pop the card in (or bump it when the step changes).
	self.cardScale.Scale = if wasVisible then 0.92 else 0.6
	tween(self.cardScale, POP, { Scale = 1 })
end

function TutorialUI.SetKeyText(self: TutorialUI, keyText: string)
	self.keyHint.Text = keyText
end

function TutorialUI.SetProgress(self: TutorialUI, current: number, total: number)
	for _, child in self.dots:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i = 1, total do
		local dot = Instance.new("Frame")
		dot.Size = UDim2.new(0, if i == current then 28 else 14, 0, 14)
		dot.BackgroundColor3 = if i <= current then C.Accent else C.Dark
		dot.BackgroundTransparency = if i <= current then 0 else 0.4
		dot.LayoutOrder = i
		corner(dot, 7)
		dot.Parent = self.dots
	end
end

function TutorialUI.HideCard(self: TutorialUI)
	if not self.card.Visible then
		return
	end
	local t = tween(self.cardScale, FADE, { Scale = 0.6 })
	t.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed then
			self.card.Visible = false
		end
	end)
end

function TutorialUI.Toast(self: TutorialUI, text: string, color: Color3?, duration: number?)
	self.toastToken += 1
	local token = self.toastToken
	self.toast.Text = text
	self.toast.BackgroundColor3 = color or C.Warn
	self.toast.Visible = true
	local scale = self.toast:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = 0.5
	tween(scale, POP, { Scale = 1 })
	task.delay(duration or 3, function()
		if self.toastToken == token then
			self.toast.Visible = false
		end
	end)
end

function TutorialUI.Celebrate(self: TutorialUI, text: string, subText: string?, duration: number?)
	self.celebrate.Text = text
	self.celebrate.Visible = true
	self.celebrate.Rotation = -6
	local scale = self.celebrate:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = 0.2
	tween(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
	tween(self.celebrate, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = 0 })
	if subText then
		self.celebrateSub.Text = subText
		self.celebrateSub.Visible = true
		self.celebrateSub.TextTransparency = 1
		tween(self.celebrateSub, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.25), {
			TextTransparency = 0,
		})
	end
	task.delay(duration or 2.5, function()
		self.celebrate.Visible = false
		self.celebrateSub.Visible = false
	end)
end

-- Adds a pulsing ring around a GuiObject (the ring is parented inside it, so it
-- follows the target automatically on every screen size).
function TutorialUI.RingAround(self: TutorialUI, target: GuiObject, color: Color3?)
	local ring = Instance.new("Frame")
	ring.Name = "TutorialRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(1.15, 1.15)
	ring.BackgroundTransparency = 1
	ring.ZIndex = target.ZIndex + 5
	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = UDim.new(1, 0)
	ringCorner.Parent = ring
	local s = stroke(ring, 5, color or C.Accent)
	ring.Parent = target
	tween(ring, PULSE, { Size = UDim2.fromScale(1.45, 1.45) })
	tween(s, PULSE, { Transparency = 0.6 })
	table.insert(self.rings, ring)
end

function TutorialUI.ClearRings(self: TutorialUI)
	for _, ring in self.rings do
		ring:Destroy()
	end
	table.clear(self.rings)
end

-- Mobile: ring the built-in jump button, or show our own big JUMP button.
function TutorialUI.ShowMobileJumpHint(self: TutorialUI, playerGui: PlayerGui, onFallbackPressed: () -> ())
	local touchGui = playerGui:FindFirstChild("TouchGui")
	local frame = touchGui and touchGui:FindFirstChild("TouchControlFrame")
	local jumpButton = frame and frame:FindFirstChild("JumpButton")
	if jumpButton and jumpButton:IsA("GuiObject") and jumpButton.Visible then
		self:RingAround(jumpButton, C.Accent)
		return
	end

	if not self.fallbackJump then
		local button = Instance.new("TextButton")
		button.Name = "TutorialJump"
		button.AnchorPoint = Vector2.new(1, 1)
		button.Position = UDim2.new(1, -24, 1, -24)
		button.Size = UDim2.fromOffset(130, 130)
		button.BackgroundColor3 = C.Accent
		button.Font = Config.Font
		button.Text = "JUMP!"
		button.TextColor3 = C.Text
		button.TextSize = 34
		corner(button, 65)
		stroke(button, 5, C.Dark)
		textStroke(button, 2)
		button.Parent = self.gui
		button.Activated:Connect(onFallbackPressed)
		self.fallbackJump = button
		local scale = Instance.new("UIScale")
		scale.Parent = button
		tween(scale, PULSE, { Scale = 1.1 })
	end
	(self.fallbackJump :: TextButton).Visible = true
end

function TutorialUI.HideMobileJumpHint(self: TutorialUI)
	self:ClearRings()
	if self.fallbackJump then
		self.fallbackJump.Visible = false
	end
end

function TutorialUI.Destroy(self: TutorialUI)
	self:ClearRings()
	self.gui:Destroy()
end

return TutorialUI
