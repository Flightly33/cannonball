--!strict
-- TutorialGuide
-- Client-only world visuals that point the player at their board, plus the
-- geometry checks ("is the player on the board?", "past the tip?").
-- Everything here is created locally, so other players never see it.

local Config = require(script.Parent:WaitForChild("TutorialConfig"))
local C = Config.Colors

local TutorialGuide = {}
TutorialGuide.__index = TutorialGuide

export type Zone = { cframe: CFrame, size: Vector3 }

export type TutorialGuide = typeof(setmetatable(
	{} :: {
		board: Model,
		zone: Zone,
		entrance: Vector3?,
		folder: Folder,
		target: Part,
		targetAttachment: Attachment,
		arrow: BillboardGui,
		arrowLabel: TextLabel,
		highlight: Highlight,
		beam: Beam,
		rootAttachment: Attachment?,
		visible: boolean,
		clock: number,
	},
	TutorialGuide
))

-- Works out the "on the board" volume for a board model.
function TutorialGuide.GetZone(board: Model): Zone
	local zonePart = board:FindFirstChild(Config.ZonePartName, true)
	local cframe: CFrame, size: Vector3
	if zonePart and zonePart:IsA("BasePart") then
		cframe, size = zonePart.CFrame, zonePart.Size
	else
		cframe, size = board:GetBoundingBox()
	end
	-- Extend the volume upward so small hops still count as "on the board".
	local extra = Config.ZoneExtraHeight
	return {
		cframe = cframe * CFrame.new(0, extra / 2, 0),
		size = size + Vector3.new(0, extra, 0),
	}
end

function TutorialGuide.IsInZone(zone: Zone, position: Vector3): boolean
	local rel = zone.cframe:PointToObjectSpace(position)
	local half = zone.size / 2
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

-- Top-centre of a zone (the board's walking surface), excluding the extra hop height.
local function zoneTop(zone: Zone): Vector3
	local extra = Config.ZoneExtraHeight
	return (zone.cframe * CFrame.new(0, zone.size.Y / 2 - extra, 0)).Position
end
TutorialGuide.ZoneTop = zoneTop

local function findEntrance(board: Model): Vector3?
	local entrance = board:FindFirstChild(Config.EntranceName, true)
	if entrance then
		if entrance:IsA("BasePart") then
			return entrance.Position
		elseif entrance:IsA("Attachment") then
			return entrance.WorldPosition
		end
	end
	return nil
end

function TutorialGuide.new(board: Model): TutorialGuide
	local zone = TutorialGuide.GetZone(board)

	local folder = Instance.new("Folder")
	folder.Name = "TutorialGuide"
	folder.Parent = workspace

	-- Invisible anchor the beam and arrow attach to.
	local target = Instance.new("Part")
	target.Name = "TutorialTarget"
	target.Anchored = true
	target.CanCollide = false
	target.CanQuery = false
	target.CanTouch = false
	target.Transparency = 1
	target.Size = Vector3.new(1, 1, 1)
	target.CFrame = CFrame.new(zoneTop(zone) + Vector3.new(0, 2, 0))
	target.Parent = folder

	local targetAttachment = Instance.new("Attachment")
	targetAttachment.Parent = target

	-- Bobbing arrow over the board.
	local arrow = Instance.new("BillboardGui")
	arrow.Name = "Arrow"
	arrow.Size = UDim2.fromOffset(110, 140)
	arrow.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
	arrow.AlwaysOnTop = true
	arrow.LightInfluence = 0
	arrow.MaxDistance = 2000
	arrow.Adornee = target
	arrow.Parent = folder

	local arrowLabel = Instance.new("TextLabel")
	arrowLabel.BackgroundTransparency = 1
	arrowLabel.Size = UDim2.fromScale(1, 1)
	arrowLabel.Font = Config.Font
	arrowLabel.Text = "▼"
	arrowLabel.TextScaled = true
	arrowLabel.TextColor3 = C.Accent
	local arrowStroke = Instance.new("UIStroke")
	arrowStroke.Thickness = 4
	arrowStroke.Color = C.Dark
	arrowStroke.Parent = arrowLabel
	arrowLabel.Parent = arrow

	-- Glowing outline on the board itself (local instance, parented to the board).
	local highlight = Instance.new("Highlight")
	highlight.Name = "TutorialHighlight"
	highlight.Adornee = board
	highlight.FillColor = C.Accent
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = C.Accent
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = folder

	-- Beam from the player to the target.
	local beam = Instance.new("Beam")
	beam.Name = "GuideBeam"
	beam.Attachment1 = targetAttachment
	beam.Color = ColorSequence.new(C.Primary, C.Accent)
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.FaceCamera = true
	beam.Segments = 24
	beam.Width0 = 0.6
	beam.Width1 = 1.4
	beam.CurveSize0 = 0
	beam.CurveSize1 = 0
	beam.Parent = folder

	local self = setmetatable({
		board = board,
		zone = zone,
		entrance = findEntrance(board),
		folder = folder,
		target = target,
		targetAttachment = targetAttachment,
		arrow = arrow,
		arrowLabel = arrowLabel,
		highlight = highlight,
		beam = beam,
		rootAttachment = nil,
		visible = true,
		clock = 0,
	}, TutorialGuide)
	return self
end

function TutorialGuide.AttachTo(self: TutorialGuide, root: BasePart)
	if self.rootAttachment then
		self.rootAttachment:Destroy()
	end
	local att = Instance.new("Attachment")
	att.Name = "TutorialBeamStart"
	att.Position = Vector3.new(0, -1.5, 0)
	att.Parent = root
	self.rootAttachment = att
	self.beam.Attachment0 = att
end

function TutorialGuide.SetVisible(self: TutorialGuide, visible: boolean)
	self.visible = visible
	self.arrow.Enabled = visible
	self.highlight.Enabled = visible
	self.beam.Enabled = visible
end

-- Call every frame while visible: bobs the arrow, pulses the beam, and
-- retargets to the ladder entrance while the player is below the board.
function TutorialGuide.Update(self: TutorialGuide, dt: number, rootPosition: Vector3?)
	if not self.visible then
		return
	end
	self.clock += dt
	local bob = math.sin(self.clock * 4) * 1.2
	self.arrow.StudsOffsetWorldSpace = Vector3.new(0, 7 + bob, 0)

	local pulse = 0.25 + 0.2 * (0.5 + 0.5 * math.sin(self.clock * 5))
	self.beam.Transparency = NumberSequence.new(pulse + 0.3, pulse)

	local top = zoneTop(self.zone) + Vector3.new(0, 2, 0)
	local goal = top
	if self.entrance and rootPosition and rootPosition.Y < top.Y - 6 then
		goal = self.entrance + Vector3.new(0, 2, 0)
	end
	self.targetAttachment.WorldPosition = goal
end

function TutorialGuide.Destroy(self: TutorialGuide)
	if self.rootAttachment then
		self.rootAttachment:Destroy()
	end
	self.folder:Destroy()
end

return TutorialGuide
