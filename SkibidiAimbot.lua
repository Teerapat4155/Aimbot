-- Delta X Mobile UI - Apex Architecture (5x Advanced Aimbot + Prediction + ESP + Movement Guard + Error Shield)
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	LocalPlayer = Players.LocalPlayer
end

local function getPlayerGuiSafe()
	if not LocalPlayer then return nil end
	local ok, pg = pcall(function()
		return LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5)
	end)
	return ok and pg or nil
end

local PlayerGui = getPlayerGuiSafe()

local DrawingLib = rawget(_G, "Drawing")
if not DrawingLib and typeof(Drawing) == "table" then
	DrawingLib = Drawing
end
local HAS_DRAWING = type(DrawingLib) == "table" and type(DrawingLib.new) == "function"

local HUB_NAME = "DeltaMobileHub_Apex"
local DEFAULT_WALK_SPEED = 16
local DEFAULT_JUMP_POWER = 50
local MAX_ESP_METERS = math.huge

-- ============================================================================
-- 1. CORE LIFECYCLE & ERROR SHIELD MODULE
-- ============================================================================
local Runtime = {
	Destroyed = false,
	Connections = {},
	MovementGuards = {},
	ErrorCount = 0
}

local function isFiniteNumber(n)
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isFiniteVector3(v)
	return typeof(v) == "Vector3" and isFiniteNumber(v.X) and isFiniteNumber(v.Y) and isFiniteNumber(v.Z)
end

local function isValidPart(part)
	if typeof(part) ~= "Instance" or not part:IsA("BasePart") then
		return false
	end
	if not part.Parent or not part:IsDescendantOf(Workspace) then
		return false
	end
	return isFiniteVector3(part.Position)
end

local function isValidHumanoid(hum)
	if typeof(hum) ~= "Instance" or not hum:IsA("Humanoid") then
		return false
	end
	if not hum.Parent then
		return false
	end
	local hp = hum.Health
	return isFiniteNumber(hp) and hp > 0
end

local function guardedCall(tag, fn, ...)
	if Runtime.Destroyed or type(fn) ~= "function" then
		return false, nil
	end
	local ok, res = pcall(fn, ...)
	if not ok then
		Runtime.ErrorCount += 1
		if Runtime.ErrorCount <= 15 then
			warn(string.format("[%s Guard #%d]: %s", tostring(tag or "Apex"), Runtime.ErrorCount, tostring(res)))
		end
		return false, nil
	end
	return true, res
end

local function trackConn(conn)
	if conn and typeof(conn) == "RBXScriptConnection" then
		table.insert(Runtime.Connections, conn)
	end
	return conn
end

local function safeConnect(signal, handler)
	if Runtime.Destroyed or typeof(signal) ~= "RBXScriptSignal" or type(handler) ~= "function" then
		return nil
	end
	local ok, conn = pcall(function()
		return signal:Connect(function(...)
			if Runtime.Destroyed then return end
			guardedCall("Signal", handler, ...)
		end)
	end)
	if ok and typeof(conn) == "RBXScriptConnection" then
		return trackConn(conn)
	end
	return nil
end

local function untrackConn(conn)
	if not conn then return end
	pcall(function() conn:Disconnect() end)
	for i = #Runtime.Connections, 1, -1 do
		if Runtime.Connections[i] == conn then
			table.remove(Runtime.Connections, i)
		end
	end
end

local function clearMovementGuards()
	for i = #Runtime.MovementGuards, 1, -1 do
		local c = Runtime.MovementGuards[i]
		pcall(function() c:Disconnect() end)
		table.remove(Runtime.MovementGuards, i)
	end
end

-- ============================================================================
-- 2. CONFIGURATION & STATE STORE
-- ============================================================================
local DEFAULT_AIMBOT = {
	Enabled = false,
	ShowFov = false,
	FovRadius = 120,
	TargetPart = "Head", -- "Head" | "HumanoidRootPart"
	LockThroughWall = true,
	TeamCheck = false,
	Priority = "SMART", -- "SMART" | "FOV" | "HP" | "DIST"
	Smoothness = 0, -- 0 = Instant Lock, 1..95 = Smooth Lerp
	PredictMove = true, -- คาดการณ์การเคลื่อนที่ของเป้าหมาย
	PredictFactor = 0.12 -- ค่าถ่วงน้ำหนักการคาดการณ์
}

local DEFAULT_ESP = {
	Enabled = false,
	ShowDistance = false,
	ShowName = false,
	ShowTracer = false,
	ShowHealth = false,
	TeamCheck = false,
	MaxDistanceMeters = MAX_ESP_METERS
}

local DEFAULT_SPEED = {
	Enabled = false,
	WalkSpeed = 32,
	JumpBoostEnabled = false,
	JumpPower = 50
}

local AimbotConfig = table.clone(DEFAULT_AIMBOT)
local EspConfig = table.clone(DEFAULT_ESP)
local SpeedConfig = table.clone(DEFAULT_SPEED)

-- ============================================================================
-- 3. CLEANUP OLD UI & MOUNT SCREEN GUI
-- ============================================================================
pcall(function()
	local oldCore = CoreGui:FindFirstChild(HUB_NAME)
	if oldCore then oldCore:Destroy() end
end)
if type(gethui) == "function" then
	pcall(function()
		local hui = gethui()
		local oldHui = hui and hui:FindFirstChild(HUB_NAME)
		if oldHui then oldHui:Destroy() end
	end)
end
if PlayerGui then
	pcall(function()
		local oldPlayer = PlayerGui:FindFirstChild(HUB_NAME)
		if oldPlayer then oldPlayer:Destroy() end
	end)
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = HUB_NAME
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function mountScreenGui(gui)
	if not gui then return end
	if type(syn) == "table" and type(syn.protect_gui) == "function" then
		pcall(function() syn.protect_gui(gui) end)
		pcall(function() gui.Parent = CoreGui end)
	elseif type(gethui) == "function" then
		local okH = pcall(function() gui.Parent = gethui() end)
		if not okH or not gui.Parent then
			pcall(function() gui.Parent = CoreGui end)
		end
	else
		pcall(function() gui.Parent = CoreGui end)
	end

	if not gui.Parent then
		local pg = PlayerGui or getPlayerGuiSafe()
		if pg then
			pcall(function() gui.Parent = pg end)
		end
	end
end

mountScreenGui(ScreenGui)

-- ============================================================================
-- 4. DRAG & VIEWPORT CLAMP CONTROLLER
-- ============================================================================
local function clampFrameToViewport(targetFrame)
	local cam = Workspace.CurrentCamera
	if not cam or not targetFrame then return end
	local vp = cam.ViewportSize
	local absPos = targetFrame.AbsolutePosition
	local absSize = targetFrame.AbsoluteSize
	if vp.X <= 0 or vp.Y <= 0 or absSize.X <= 0 or absSize.Y <= 0 then return end

	local minX = 4
	local maxX = math.max(minX, vp.X - absSize.X - 4)
	local minY = 4
	local maxY = math.max(minY, vp.Y - absSize.Y - 4)

	local clampedX = math.clamp(absPos.X, minX, maxX)
	local clampedY = math.clamp(absPos.Y, minY, maxY)

	if math.abs(clampedX - absPos.X) > 1 or math.abs(clampedY - absPos.Y) > 1 then
		targetFrame.Position = UDim2.new(0, math.floor(clampedX + 0.5), 0, math.floor(clampedY + 0.5))
	end
end

local function makeDraggable(dragHandle, targetFrame, onTapCallback)
	if not dragHandle or not targetFrame then return end

	local dragging = false
	local moved = false
	local dragStart = Vector2.zero
	local startPos = targetFrame.Position
	local moveConn = nil
	local endConn = nil

	local function cleanupDragConns()
		if moveConn then
			untrackConn(moveConn)
			moveConn = nil
		end
		if endConn then
			untrackConn(endConn)
			endConn = nil
		end
	end

	safeConnect(dragHandle.InputBegan, function(input)
		if Runtime.Destroyed then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			cleanupDragConns()
			dragging = true
			moved = false
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = targetFrame.Position

			moveConn = safeConnect(UserInputService.InputChanged, function(moveInput)
				if Runtime.Destroyed or not dragging then return end
				if moveInput.UserInputType == Enum.UserInputType.MouseMovement or moveInput.UserInputType == Enum.UserInputType.Touch then
					local delta = Vector2.new(moveInput.Position.X, moveInput.Position.Y) - dragStart
					if delta.Magnitude > 6 then
						moved = true
					end
					pcall(function()
						targetFrame.Position = UDim2.new(
							startPos.X.Scale,
							startPos.X.Offset + delta.X,
							startPos.Y.Scale,
							startPos.Y.Offset + delta.Y
						)
						clampFrameToViewport(targetFrame)
					end)
				end
			end)

			endConn = safeConnect(input.Changed, function()
				if input.UserInputState == Enum.UserInputState.End then
					local wasTap = dragging and (not moved)
					dragging = false
					cleanupDragConns()
					if wasTap and type(onTapCallback) == "function" and not Runtime.Destroyed then
						pcall(onTapCallback)
					end
				end
			end)
		end
	end)
end

-- ============================================================================
-- 5. VISUAL LAYERS (FOV + ESP + FLOATING ICON + MAIN WINDOW)
-- ============================================================================
local EspContainer = Instance.new("Folder")
EspContainer.Name = "EspContainer"
EspContainer.Parent = ScreenGui

local FovCircleGui = Instance.new("Frame")
FovCircleGui.Name = "FovCircleGui"
FovCircleGui.AnchorPoint = Vector2.new(0.5, 0.5)
FovCircleGui.Position = UDim2.new(0.5, 0, 0.5, 0)
FovCircleGui.Size = UDim2.new(0, 240, 0, 240)
FovCircleGui.BackgroundTransparency = 1
FovCircleGui.Visible = false
FovCircleGui.ZIndex = 2
FovCircleGui.Parent = ScreenGui

local FovCornerGui = Instance.new("UICorner")
FovCornerGui.CornerRadius = UDim.new(1, 0)
FovCornerGui.Parent = FovCircleGui

local FovStrokeGui = Instance.new("UIStroke")
FovStrokeGui.Color = Color3.fromRGB(80, 200, 255)
FovStrokeGui.Thickness = 1.5
FovStrokeGui.Transparency = 0.2
FovStrokeGui.Parent = FovCircleGui

local FovDrawing = nil
if HAS_DRAWING then
	pcall(function()
		local c = DrawingLib.new("Circle")
		c.Visible = false
		c.Color = Color3.fromRGB(80, 200, 255)
		c.Thickness = 1.5
		c.NumSides = 64
		c.Filled = false
		c.Transparency = 0.85
		FovDrawing = c
	end)
end

local FloatingIcon = Instance.new("TextButton")
FloatingIcon.Name = "FloatingIcon"
FloatingIcon.Size = UDim2.new(0, 48, 0, 48)
FloatingIcon.Position = UDim2.new(0, 18, 0.45, -24)
FloatingIcon.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
FloatingIcon.Text = "APEX"
FloatingIcon.TextColor3 = Color3.fromRGB(130, 220, 255)
FloatingIcon.TextSize = 11
FloatingIcon.Font = Enum.Font.GothamBold
FloatingIcon.AutoButtonColor = false
FloatingIcon.Active = true
FloatingIcon.Visible = false
FloatingIcon.ZIndex = 10
FloatingIcon.Parent = ScreenGui

local FloatCorner = Instance.new("UICorner")
FloatCorner.CornerRadius = UDim.new(1, 0)
FloatCorner.Parent = FloatingIcon

local FloatStroke = Instance.new("UIStroke")
FloatStroke.Color = Color3.fromRGB(80, 200, 255)
FloatStroke.Thickness = 1.5
FloatStroke.Parent = FloatingIcon

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 308, 0, 315)
MainFrame.Position = UDim2.new(0.5, -154, 0.5, -157)
MainFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.Visible = true
MainFrame.ZIndex = 5
MainFrame.Parent = ScreenGui

local MainCorner = Instance.new("UICorner")
MainCorner.CornerRadius = UDim.new(0, 10)
MainCorner.Parent = MainFrame

local MainStroke = Instance.new("UIStroke")
MainStroke.Color = Color3.fromRGB(65, 72, 92)
MainStroke.Thickness = 1
MainStroke.Parent = MainFrame

local TopBar = Instance.new("Frame")
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 34)
TopBar.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
TopBar.BorderSizePixel = 0
TopBar.Active = true
TopBar.Parent = MainFrame

local TopCorner = Instance.new("UICorner")
TopCorner.CornerRadius = UDim.new(0, 10)
TopCorner.Parent = TopBar

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Name = "TitleLabel"
TitleLabel.Size = UDim2.new(1, -76, 1, 0)
TitleLabel.Position = UDim2.new(0, 12, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Text = "MOBILE HUB APEX"
TitleLabel.TextColor3 = Color3.fromRGB(235, 240, 250)
TitleLabel.TextSize = 13
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TopBar

local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Name = "MinimizeBtn"
MinimizeBtn.Size = UDim2.new(0, 26, 0, 24)
MinimizeBtn.Position = UDim2.new(1, -62, 0.5, -12)
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(45, 50, 65)
MinimizeBtn.Text = "-"
MinimizeBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
MinimizeBtn.TextSize = 16
MinimizeBtn.Font = Enum.Font.GothamBold
MinimizeBtn.Parent = TopBar

local MinCorner = Instance.new("UICorner")
MinCorner.CornerRadius = UDim.new(0, 6)
MinCorner.Parent = MinimizeBtn

local CloseBtn = Instance.new("TextButton")
CloseBtn.Name = "CloseBtn"
CloseBtn.Size = UDim2.new(0, 26, 0, 24)
CloseBtn.Position = UDim2.new(1, -32, 0.5, -12)
CloseBtn.BackgroundColor3 = Color3.fromRGB(165, 45, 55)
CloseBtn.Text = "×"
CloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseBtn.TextSize = 15
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.Parent = TopBar

local CloseCorner = Instance.new("UICorner")
CloseCorner.CornerRadius = UDim.new(0, 6)
CloseCorner.Parent = CloseBtn

local ContentFrame = Instance.new("ScrollingFrame")
ContentFrame.Name = "ContentFrame"
ContentFrame.Size = UDim2.new(1, -16, 1, -46)
ContentFrame.Position = UDim2.new(0, 8, 0, 40)
ContentFrame.BackgroundTransparency = 1
ContentFrame.ScrollBarThickness = 3
ContentFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
ContentFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
ContentFrame.Parent = MainFrame

local ListLayout = Instance.new("UIListLayout")
ListLayout.Padding = UDim.new(0, 6)
ListLayout.SortOrder = Enum.SortOrder.LayoutOrder
ListLayout.Parent = ContentFrame

-- ============================================================================
-- 6. MOVEMENT & HUMANOID GUARD SYSTEM
-- ============================================================================
local isApplyingMovement = false

local function getCurrentHumanoid()
	if not LocalPlayer then return nil end
	local char = LocalPlayer.Character
	if not char or not char.Parent then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or not hum.Parent then return nil end
	return hum
end

local function applyWalkSpeedNow()
	if Runtime.Destroyed or isApplyingMovement then return end
	local humanoid = getCurrentHumanoid()
	if not humanoid then return end
	isApplyingMovement = true
	pcall(function()
		humanoid.WalkSpeed = SpeedConfig.Enabled and SpeedConfig.WalkSpeed or DEFAULT_WALK_SPEED
	end)
	isApplyingMovement = false
end

local function applyJumpPowerNow()
	if Runtime.Destroyed or isApplyingMovement then return end
	local humanoid = getCurrentHumanoid()
	if not humanoid then return end
	isApplyingMovement = true
	pcall(function()
		local targetJump = SpeedConfig.JumpBoostEnabled and SpeedConfig.JumpPower or DEFAULT_JUMP_POWER
		if humanoid.UseJumpPower then
			humanoid.JumpPower = targetJump
		else
			humanoid.JumpHeight = SpeedConfig.JumpBoostEnabled and math.max(7.2, SpeedConfig.JumpPower * 0.144) or 7.2
		end
	end)
	isApplyingMovement = false
end

local function resetMovementNow()
	local humanoid = getCurrentHumanoid()
	if not humanoid then return end
	isApplyingMovement = true
	pcall(function()
		humanoid.WalkSpeed = DEFAULT_WALK_SPEED
		if humanoid.UseJumpPower then
			humanoid.JumpPower = DEFAULT_JUMP_POWER
		else
			humanoid.JumpHeight = 7.2
		end
	end)
	isApplyingMovement = false
end

local function bindHumanoidGuards(character)
	clearMovementGuards()
	if Runtime.Destroyed or not character then return end

	local function hookHumanoid(hum)
		if not hum or not hum:IsA("Humanoid") then return end
		applyWalkSpeedNow()
		applyJumpPowerNow()

		table.insert(Runtime.MovementGuards, hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
			if not Runtime.Destroyed and not isApplyingMovement and SpeedConfig.Enabled then
				applyWalkSpeedNow()
			end
		end))
		table.insert(Runtime.MovementGuards, hum:GetPropertyChangedSignal("JumpPower"):Connect(function()
			if not Runtime.Destroyed and not isApplyingMovement and SpeedConfig.JumpBoostEnabled then
				applyJumpPowerNow()
			end
		end))
		table.insert(Runtime.MovementGuards, hum:GetPropertyChangedSignal("JumpHeight"):Connect(function()
			if not Runtime.Destroyed and not isApplyingMovement and SpeedConfig.JumpBoostEnabled then
				applyJumpPowerNow()
			end
		end))
	end

	local existingHum = character:FindFirstChildOfClass("Humanoid")
	if existingHum then
		hookHumanoid(existingHum)
	end

	table.insert(Runtime.MovementGuards, character.ChildAdded:Connect(function(child)
		if child:IsA("Humanoid") then
			hookHumanoid(child)
		end
	end))
end

if LocalPlayer then
	if LocalPlayer.Character then
		bindHumanoidGuards(LocalPlayer.Character)
	end
	safeConnect(LocalPlayer.CharacterAdded, function(newChar)
		bindHumanoidGuards(newChar)
	end)
end

-- ============================================================================
-- 7. TEAM, KINEMATICS & ESP RENDER ENGINE
-- ============================================================================
local espObjects = {}
local targetHistory = {} -- [Player] = { lastPos = Vector3, vel = Vector3 }

local function isTeammate(targetPlayer)
	if not targetPlayer or targetPlayer == LocalPlayer then return true end
	local ok, sameTeam = pcall(function()
		if LocalPlayer.Neutral or targetPlayer.Neutral then
			return false
		end
		if LocalPlayer.Team and targetPlayer.Team then
			return LocalPlayer.Team == targetPlayer.Team
		end
		if LocalPlayer.TeamColor and targetPlayer.TeamColor then
			return LocalPlayer.TeamColor == targetPlayer.TeamColor
		end
		return false
	end)
	return ok and sameTeam or false
end

local function getEstimateVelocity(plr, part, dt)
	if not isValidPart(part) then return Vector3.zero end
	local asmVel = Vector3.zero
	pcall(function()
		if isFiniteVector3(part.AssemblyLinearVelocity) then
			asmVel = part.AssemblyLinearVelocity
		end
	end)

	local hist = targetHistory[plr]
	local currentPos = part.Position
	local safeDt = math.max(dt or (1 / 60), 1 / 240)

	if hist and isFiniteVector3(hist.lastPos) and safeDt > 0 then
		local calcVel = (currentPos - hist.lastPos) / safeDt
		if calcVel.Magnitude < 250 then
			if asmVel.Magnitude > 0.25 then
				asmVel = asmVel:Lerp(calcVel, 0.35)
			else
				asmVel = calcVel
			end
		end
	end

	targetHistory[plr] = {
		lastPos = currentPos,
		vel = asmVel
	}
	return asmVel
end

local function safeRemoveDrawing(obj)
	if not obj then return end
	pcall(function() obj.Visible = false end)
	pcall(function()
		if type(obj.Remove) == "function" then
			obj:Remove()
		elseif type(obj.Destroy) == "function" then
			obj:Destroy()
		end
	end)
end

local function clearAllEspVisuals()
	for plr, entry in pairs(espObjects) do
		if entry then
			if entry.UseDrawing then
				safeRemoveDrawing(entry.Box)
				safeRemoveDrawing(entry.InfoText)
				safeRemoveDrawing(entry.Tracer)
			else
				if entry.Box then pcall(function() entry.Box:Destroy() end) end
				if entry.InfoLabel then pcall(function() entry.InfoLabel:Destroy() end) end
				if entry.TracerLine then pcall(function() entry.TracerLine:Destroy() end) end
			end
		end
		espObjects[plr] = nil
	end
	if EspContainer then
		for _, child in ipairs(EspContainer:GetChildren()) do
			pcall(function() child:Destroy() end)
		end
	end
	table.clear(espObjects)
	table.clear(targetHistory)
end

local function removePlayerEsp(plr)
	targetHistory[plr] = nil
	local entry = espObjects[plr]
	if entry then
		if entry.UseDrawing then
			safeRemoveDrawing(entry.Box)
			safeRemoveDrawing(entry.InfoText)
			safeRemoveDrawing(entry.Tracer)
		else
			if entry.Box then pcall(function() entry.Box:Destroy() end) end
			if entry.InfoLabel then pcall(function() entry.InfoLabel:Destroy() end) end
			if entry.Tracer then entry.Tracer.Visible = false end
		end)
	else
		pcall(function()
			if entry.Box then entry.Box.Visible = false end
			if entry.InfoLabel then entry.InfoLabel.Visible = false end
			if entry.TracerLine then entry.TracerLine:Visible = false end
		end)
	end
end

local function getOrCreatePlayerEsp(plr)
	if espObjects[plr] then
		return espObjects[plr]
	end

	if HAS_DRAWING then
		local boxDraw, textDraw, tracerDraw = nil, nil, nil
		local okDraw = pcall(function()
			local sq = DrawingLib.new("Square")
			sq.Visible = false
			sq.Color = Color3.fromRGB(45, 255, 95)
			sq.Thickness = 1.6
			sq.Filled = false
			sq.Transparency = 1
			boxDraw = sq

			local txt = DrawingLib.new("Text")
			txt.Visible = false
			txt.Color = Color3.fromRGB(160, 255, 180)
			txt.Size = 13
			txt.Center = true
			txt.Outline = true
			txt.OutlineColor = Color3.fromRGB(0, 0, 0)
			txt.Transparency = 1
			textDraw = txt

			local tr = DrawingLib.new("Line")
			tr.Visible = false
			tr.Color = Color3.fromRGB(45, 255, 95)
			tr.Thickness = 1.2
			tr.Transparency = 0.85
			tracerDraw = tr
		end)

		if okDraw and boxDraw and textDraw and tracerDraw then
			local entry = {
				UseDrawing = true,
				Box = boxDraw,
				InfoText = textDraw,
				Tracer = tracerDraw
			}
			espObjects[plr] = entry
			return entry
		end

		safeRemoveDrawing(boxDraw)
		safeRemoveDrawing(textDraw)
		safeRemoveDrawing(tracerDraw)
	end

	local box = Instance.new("Frame")
	box.Name = "EspBox_" .. tostring(plr.UserId)
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Visible = false
	box.ZIndex = 1
	box.Parent = EspContainer

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(45, 255, 95)
	stroke.Thickness = 1.5
	stroke.Transparency = 0.05
	stroke.Parent = box

	local infoLabel = Instance.new("TextLabel")
	infoLabel.Name = "EspInfo_" .. tostring(plr.UserId)
	infoLabel.BackgroundTransparency = 1
	infoLabel.Text = ""
	infoLabel.TextColor3 = Color3.fromRGB(160, 255, 180)
	infoLabel.TextStrokeTransparency = 0.25
	infoLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	infoLabel.TextSize = 11
	infoLabel.Font = Enum.Font.GothamBold
	infoLabel.TextYAlignment = Enum.TextYAlignment.Bottom
	infoLabel.Visible = false
	infoLabel.ZIndex = 2
	infoLabel.Parent = EspContainer

	local tracerLine = Instance.new("Frame")
	tracerLine.Name = "EspTracer_" .. tostring(plr.UserId)
	tracerLine.BackgroundColor3 = Color3.fromRGB(45, 255, 95)
	tracerLine.BorderSizePixel = 0
	tracerLine.AnchorPoint = Vector2.new(0.5, 0.5)
	tracerLine.Visible = false
	tracerLine.ZIndex = 1
	tracerLine.Parent = EspContainer

	local entry = {
		UseDrawing = false,
		Box = box,
		Stroke = stroke,
		InfoLabel = infoLabel,
		TracerLine = tracerLine
	}
	espObjects[plr] = entry
	return entry
end

local function getCharacterBounds(character)
	if not character or not character.Parent then return nil, nil end
	local ok, cf, size = pcall(function()
		return character:GetBoundingBox()
	end)
	if ok and typeof(cf) == "CFrame" and typeof(size) == "Vector3" and isFiniteVector3(cf.Position) then
		local clampedX = math.clamp(size.X, 1.5, 6)
		local clampedY = math.clamp(size.Y, 2.5, 8)
		local clampedZ = math.clamp(size.Z, 1.5, 6)
		return cf, Vector3.new(clampedX, clampedY, clampedZ)
	end

	local hrp = character:FindFirstChild("HumanoidRootPart")
	if isValidPart(hrp) then
		return hrp.CFrame, Vector3.new(4, 5.5, 2)
	end
	return nil, nil
end

local function isCharacterInsideAimbotFov(camera, character, fallbackCf)
	if not camera then return false end
	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then return false end
	local screenCenter = Vector2.new(vp.X * 0.5, vp.Y * 0.5)

	local checkPos = nil
	if character then
		local preferredName = (AimbotConfig.TargetPart == "HumanoidRootPart") and "HumanoidRootPart" or "Head"
		local fallbackName = (preferredName == "Head") and "HumanoidRootPart" or "Head"
		local p1 = character:FindFirstChild(preferredName)
		local p2 = character:FindFirstChild(fallbackName)
		if isValidPart(p1) then
			checkPos = p1.Position
		elseif isValidPart(p2) then
			checkPos = p2.Position
		end
	end
	if not checkPos and fallbackCf and isFiniteVector3(fallbackCf.Position) then
		checkPos = fallbackCf.Position
	end
	if not checkPos then return false end

	local screenPt, _ = camera:WorldToViewportPoint(checkPos)
	if not isFiniteNumber(screenPt.Z) or screenPt.Z <= 0 then
		return false
	end

	local distToCenter = (Vector2.new(screenPt.X, screenPt.Y) - screenCenter).Magnitude
	return distToCenter <= AimbotConfig.FovRadius
end

local function updateEsp(camera)
	if not EspConfig.Enabled or Runtime.Destroyed or not camera then
		for _, entry in pairs(espObjects) do
			hidePlayerEspEntry(entry)
		end
		return
	end

	local myChar = LocalPlayer and LocalPlayer.Character
	local myHrp = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local myPos = isValidPart(myHrp) and myHrp.Position or camera.CFrame.Position
	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then return end
	local bottomCenter = Vector2.new(vp.X * 0.5, vp.Y)

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			pcall(function()
				local entry = getOrCreatePlayerEsp(plr)
				local sameTeam = isTeammate(plr)
				if EspConfig.TeamCheck and sameTeam then
					hidePlayerEspEntry(entry)
					return
				end

				local char = plr.Character
				local humanoid = char and char:FindFirstChildOfClass("Humanoid")
				local cf, size = getCharacterBounds(char)

				local studsDist = cf and (cf.Position - myPos).Magnitude or math.huge
				local metersDist = math.floor((studsDist * 0.28) + 0.5)
				local withinRange = (EspConfig.MaxDistanceMeters == math.huge) or (metersDist <= EspConfig.MaxDistanceMeters)

				if char and isValidHumanoid(humanoid) and cf and size and withinRange then
					local hx, hy, hz = size.X * 0.5, size.Y * 0.5, size.Z * 0.5
					local corners = {
						cf * Vector3.new(-hx, -hy, -hz),
						cf * Vector3.new(-hx, -hy, hz),
						cf * Vector3.new(-hx, hy, -hz),
						cf * Vector3.new(-hx, hy, hz),
						cf * Vector3.new(hx, -hy, -hz),
						cf * Vector3.new(hx, -hy, hz),
						cf * Vector3.new(hx, hy, -hz),
						cf * Vector3.new(hx, hy, hz)
					}

					local minX, maxX = math.huge, -math.huge
					local minY, maxY = math.huge, -math.huge
					local anyBehind = false

					for _, cornerWorld in ipairs(corners) do
						local screenPt, _ = camera:WorldToViewportPoint(cornerWorld)
						if not isFiniteNumber(screenPt.Z) or screenPt.Z <= 0 then
							anyBehind = true
							break
						end
						if screenPt.X < minX then minX = screenPt.X end
						if screenPt.X > maxX then maxX = screenPt.X end
						if screenPt.Y < minY then minY = screenPt.Y end
						if screenPt.Y > maxY then maxY = screenPt.Y end
					end

					local onScreen = (not anyBehind) and (maxX >= 0) and (minX <= vp.X) and (maxY >= 0) and (minY <= vp.Y)
					local inAimbotFov = isCharacterInsideAimbotFov(camera, char, cf)

					if onScreen and (maxX - minX) > 2 and (maxY - minY) > 4 then
						local boxW = math.floor(maxX - minX + 0.5)
						local boxH = math.floor(maxY - minY + 0.5)
						local boxX = math.floor(minX + 0.5)
						local boxY = math.floor(minY + 0.5)
						local targetBottom2D = Vector2.new(boxX + (boxW * 0.5), boxY + boxH)

						local showBoxNow = inAimbotFov
						local showTracerNow = inAimbotFov and EspConfig.ShowTracer
						local accentColor = sameTeam and Color3.fromRGB(75, 195, 255) or Color3.fromRGB(45, 255, 95)

						local partsText = {}
						if EspConfig.ShowName then
							table.insert(partsText, tostring(plr.DisplayName or plr.Name))
						end
						if EspConfig.ShowHealth then
							local hp = math.max(0, math.floor((humanoid.Health or 0) + 0.5))
							table.insert(partsText, "HP " .. tostring(hp))
            end
            if EspConfig.ShowDistance then
							table.insert(partsText, tostring(metersDist) .. "m")
						end

						if entry.UseDrawing then
							pcall(function()
								if showBoxNow then
									entry.Box.Color = accentColor
									entry.Box.Size = Vector2.new(boxW, boxH)
									entry.Box.Position = Vector2.new(boxX, boxY)
									entry.Box.Visible = true
								else
									entry.Box.Visible = false
								end

								if #partsText > 0 then
									entry.InfoText.Text = table.concat(partsText, " | ")
									entry.InfoText.Position = Vector2.new(boxX + (boxW * 0.5), boxY - 16)
									entry.InfoText.Visible = true
								else
									entry.InfoText.Visible = false
								end

								if showTracerNow then
									entry.Tracer.Color = accentColor
									entry.Tracer.From = bottomCenter
									entry.Tracer.To = targetBottom2D
									entry.Tracer.Visible = true
								else
									entry.Tracer.Visible = false
								end
							end)
						else
							pcall(function()
								if showBoxNow then
									if entry.Stroke then entry.Stroke.Color = accentColor end
									entry.Box.Position = UDim2.new(0, boxX, 0, boxY)
									entry.Box.Size = UDim2.new(0, boxW, 0, boxH)
									entry.Box.Visible = true
								else
									entry.Box.Visible = false
								end

								if #partsText > 0 then
									entry.InfoLabel.Text = table.concat(partsText, " | ")
									local labelWidth = math.max(boxW + 50, 100)
									entry.InfoLabel.Size = UDim2.new(0, labelWidth, 0, 16)
									entry.InfoLabel.Position = UDim2.new(0, boxX + (boxW * 0.5) - (labelWidth * 0.5), 0, boxY - 18)
									entry.InfoLabel.Visible = true
								else
									entry.InfoLabel.Visible = false
								end

								if showTracerNow then
									local diff = targetBottom2D - bottomCenter
									local dist = diff.Magnitude
									if dist > 1 then
										local mid = (bottomCenter + targetBottom2D) * 0.5
										local angleDeg = math.deg(math.atan2(diff.Y, diff.X))
										entry.TracerLine.BackgroundColor3 = accentColor
										entry.TracerLine.Size = UDim2.new(0, dist, 0, 1.5)
										entry.TracerLine.Position = UDim2.new(0, mid.X, 0, mid.Y)
										entry.TracerLine.Rotation = angleDeg
										entry.TracerLine.Visible = true
									else
										entry.TracerLine.Visible = false
									end
								else
									entry.TracerLine.Visible = false
								end
							end)
						end
					else
						hidePlayerEspEntry(entry)
					end
				else
					hidePlayerEspEntry(entry)
				end
			end)
		end
	end

	for plr in pairs(espObjects) do
		if plr ~= LocalPlayer and (not plr.Parent or not Players:FindFirstChild(plr.Name)) then
			removePlayerEsp(plr)
		end
	end
end

local function updateFovVisual(camera)
	if Runtime.Destroyed then return end
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)

	if FovDrawing then
		pcall(function()
			FovDrawing.Position = center
			FovDrawing.Radius = AimbotConfig.FovRadius
			FovDrawing.Visible = AimbotConfig.ShowFov
		end)
		pcall(function() FovCircleGui.Visible = false end)
	else
		pcall(function()
			local diameter = AimbotConfig.FovRadius * 2
			FovCircleGui.Size = UDim2.new(0, diameter, 0, diameter)
			FovCircleGui.Position = UDim2.new(0, center.X, 0, center.Y)
			FovCircleGui.Visible = AimbotConfig.ShowFov
		end)
	end
end

-- ============================================================================
-- 8. UI COMPONENT BUILDER (HUB API)
-- ============================================================================
local HubAPI = {}
local uiControllers = {}

function HubAPI:AddSection(titleText)
	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -4, 0, 20)
	header.BackgroundTransparency = 1
	header.Text = tostring(titleText or "Section")
	header.TextColor3 = Color3.fromRGB(130, 220, 255)
	header.TextSize = 11
	header.Font = Enum.Font.GothamBold
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Parent = ContentFrame
	return header
end

function HubAPI:AddToggle(text, defaultState, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Parent = ContentFrame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -56, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(text or "Feature")
	label.TextColor3 = Color3.fromRGB(225, 230, 240)
	label.TextSize = 12
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = btn

	local state = defaultState == true
	local badge = Instance.new("TextLabel")
	badge.Size = UDim2.new(0, 40, 0, 20)
	badge.Position = UDim2.new(1, -46, 0.5, -10)
	badge.TextSize = 11
	badge.Font = Enum.Font.GothamBold
	badge.Parent = btn

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 5)
	bCorner.Parent = badge

	local function refreshVisual()
		pcall(function()
			if state then
				badge.Text = "ON"
				badge.BackgroundColor3 = Color3.fromRGB(46, 160, 95)
				badge.TextColor3 = Color3.fromRGB(255, 255, 255)
			else
				badge.Text = "OFF"
				badge.BackgroundColor3 = Color3.fromRGB(60, 65, 80)
				badge.TextColor3 = Color3.fromRGB(190, 195, 210)
			end
		end)
	end

	refreshVisual()

	local function setValue(newVal, fireCb)
		state = newVal == true
		refreshVisual()
		if fireCb and type(callback) == "function" then
			pcall(callback, state)
		end
	end

	safeConnect(btn.MouseButton1Click, function()
		if Runtime.Destroyed then return end
		setValue(not state, true)
	end)

	local ctrl = {
		Set = function(_, newVal) setValue(newVal, false) end,
		SetAndFire = function(_, newVal) setValue(newVal, true) end,
		Get = function() return state end
	}
	table.insert(uiControllers, ctrl)
	return ctrl
end

function HubAPI:AddCycleButton(text, options, defaultOption, labelMap, callback)
	local list = (type(options) == "table" and #options > 0) and options or { "Head", "HumanoidRootPart" }
	local map = type(labelMap) == "table" and labelMap or {}
	local currentIndex = 1
	for i, opt in ipairs(list) do
		if tostring(opt) == tostring(defaultOption) then
			currentIndex = i
			break
		end
	end

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Parent = ContentFrame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -96, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(text or "Option")
	label.TextColor3 = Color3.fromRGB(225, 230, 240)
	label.TextSize = 12
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = btn

	local pill = Instance.new("TextLabel")
	pill.Size = UDim2.new(0, 80, 0, 20)
	pill.Position = UDim2.new(1, -86, 0.5, -10)
	pill.BackgroundColor3 = Color3.fromRGB(48, 86, 130)
	pill.TextColor3 = Color3.fromRGB(220, 245, 255)
	pill.TextSize = 11
	pill.Font = Enum.Font.GothamBold
	pill.Parent = btn

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 5)
	pCorner.Parent = pill

	local function refreshCycle()
		pcall(function()
			local val = tostring(list[currentIndex])
			pill.Text = tostring(map[val] or val)
		end)
	end

	refreshCycle()

	local function setOption(optVal, fireCb)
		for i, opt in ipairs(list) do
			if tostring(opt) == tostring(optVal) then
				currentIndex = i
				refreshCycle()
				if fireCb and type(callback) == "function" then
					pcall(callback, tostring(list[currentIndex]))
				end
				return
			end
		end
	end

	safeConnect(btn.MouseButton1Click, function()
		if Runtime.Destroyed then return end
		currentIndex = (currentIndex % #list) + 1
		local selected = tostring(list[currentIndex])
		refreshCycle()
		if type(callback) == "function" then
			pcall(callback, selected)
		end
	end)

	local ctrl = {
		Set = function(_, optVal) setOption(optVal, false) end,
		SetAndFire = function(_, optVal) setOption(optVal, true) end,
		Get = function() return tostring(list[currentIndex]) end
	}
	table.insert(uiControllers, ctrl)
	return ctrl
end

function HubAPI:AddNumberInput(text, defaultValue, minVal, maxVal, callback)
	local minNum = tonumber(minVal) or 16
	local maxNum = tonumber(maxVal) or 300

	local function clampValue(v)
		local n = tonumber(v)
		if not isFiniteNumber(n) then return nil end
		n = math.floor(n + 0.5)
		if n < minNum then n = minNum end
		if n > maxNum then n = maxNum end
		return n
	end

	local currentVal = clampValue(defaultValue) or minNum

	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -4, 0, 32)
	row.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
	row.Parent = ContentFrame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = row

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -82, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(text or "Value")
	label.TextColor3 = Color3.fromRGB(225, 230, 240)
	label.TextSize = 12
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row

	local box = Instance.new("TextBox")
	box.Size = UDim2.new(0, 64, 0, 22)
	box.Position = UDim2.new(1, -70, 0.5, -11)
	box.BackgroundColor3 = Color3.fromRGB(22, 25, 33)
	box.Text = tostring(currentVal)
	box.TextColor3 = Color3.fromRGB(130, 220, 255)
	box.TextSize = 12
	box.Font = Enum.Font.GothamBold
	box.ClearTextOnFocus = false
	box.Parent = row

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 5)
	boxCorner.Parent = box

	local function applyInput()
		if Runtime.Destroyed then return end
		local parsed = clampValue(box.Text)
		if parsed ~= nil then
			currentVal = parsed
			pcall(function() box.Text = tostring(currentVal) end)
			if type(callback) == "function" then
				pcall(callback, currentVal)
			end
		else
			pcall(function() box.Text = tostring(currentVal) end)
		end
	end

	safeConnect(box.FocusLost, applyInput)
	safeConnect(box:GetPropertyChangedSignal("Text"), function()
		if Runtime.Destroyed then return end
		local parsed = clampValue(box.Text)
		if parsed ~= nil then
			currentVal = parsed
			if type(callback) == "function" then
				pcall(callback, currentVal)
			end
		end
	end)

	local ctrl = {
		Set = function(_, newVal)
			local parsed = clampValue(newVal)
			if parsed ~= nil then
				currentVal = parsed
				pcall(function() box.Text = tostring(currentVal) end)
			end
		end,
		SetAndFire = function(_, newVal)
			local parsed = clampValue(newVal)
			if parsed ~= nil then
				currentVal = parsed
				pcall(function() box.Text = tostring(currentVal) end)
				if type(callback) == "function" then
					pcall(callback, currentVal)
				end
			end
		end,
		Get = function() return currentVal end
	}
	table.insert(uiControllers, ctrl)
	return ctrl
end

function HubAPI:AddActionButton(text, accentColor, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.BackgroundColor3 = accentColor or Color3.fromRGB(52, 62, 85)
	btn.Text = tostring(text or "Action")
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.TextSize = 12
	btn.Font = Enum.Font.GothamBold
	btn.AutoButtonColor = true
	btn.Parent = ContentFrame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	safeConnect(btn.MouseButton1Click, function()
		if Runtime.Destroyed then return end
		if type(callback) == "function" then
			pcall(callback)
		end
	end)

	return btn
end

-- ============================================================================
-- 9. VISIBILITY, RAYCAST & MULTI-FACTOR TARGET SCORING ENGINE
-- ============================================================================
local function destroyAll()
	if Runtime.Destroyed then return end
	Runtime.Destroyed = true

	AimbotConfig.Enabled = false
	AimbotConfig.ShowFov = false
	EspConfig.Enabled = false
	EspConfig.ShowDistance = false
	EspConfig.ShowName = false
	EspConfig.ShowTracer = false
	EspConfig.ShowHealth = false
	SpeedConfig.Enabled = false
	SpeedConfig.JumpBoostEnabled = false

	clearMovementGuards()
	resetMovementNow()
	clearAllEspVisuals()
	if FovDrawing then
		safeRemoveDrawing(FovDrawing)
		FovDrawing = nil
	end

	local snapshot = {}
	for _, conn in ipairs(Runtime.Connections) do
		table.insert(snapshot, conn)
	end
	table.clear(Runtime.Connections)

	for _, conn in ipairs(snapshot) do
		pcall(function() conn:Disconnect() end)
	end

	pcall(function() if FovCircleGui then FovCircleGui:Destroy() end end)
	pcall(function() if EspContainer then EspContainer:Destroy() end end)
	pcall(function() if ScreenGui then ScreenGui:Destroy() end end)
end

local function setHubVisible(visible)
	if Runtime.Destroyed then return end
	pcall(function()
		MainFrame.Visible = visible
		FloatingIcon.Visible = not visible
		if visible then
			clampFrameToViewport(MainFrame)
		else
			clampFrameToViewport(FloatingIcon)
		end
	end)
end

safeConnect(MinimizeBtn.MouseButton1Click, function()
	setHubVisible(false)
end)

safeConnect(CloseBtn.MouseButton1Click, function()
	destroyAll()
end)

safeConnect(Players.PlayerRemoving, function(plr)
	removePlayerEsp(plr)
end)

makeDraggable(TopBar, MainFrame)
makeDraggable(FloatingIcon, FloatingIcon, function()
	setHubVisible(true)
end)

local function isPartVisibleFromCamera(camera, targetPart, targetCharacter)
	if AimbotConfig.LockThroughWall then
		return true
	end
	if not camera or not isValidPart(targetPart) then return false end

	local origin = camera.CFrame.Position
	local targetPos = targetPart.Position
	local direction = targetPos - origin
	local distance = direction.Magnitude
	if distance <= 0.05 then return true end

	local ok, result = pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local filterList = {}
		if LocalPlayer and LocalPlayer.Character then
			table.insert(filterList, LocalPlayer.Character)
		end
		if targetCharacter then
			table.insert(filterList, targetCharacter)
		end
		params.FilterDescendantsInstances = filterList
		params.IgnoreWater = true
		return Workspace:Raycast(origin, direction, params)
	end)

	if not ok then
		return true
	end
	if not result then
		return true
	end
	return result.Distance >= (distance - 0.15)
end

local function getTargetPartAndHumanoid(character)
	if not character or not character.Parent then return nil, nil end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not isValidHumanoid(humanoid) then return nil, nil end

	local preferredName = (AimbotConfig.TargetPart == "HumanoidRootPart") and "HumanoidRootPart" or "Head"
	local fallbackName = (preferredName == "Head") and "HumanoidRootPart" or "Head"

	local preferredPart = character:FindFirstChild(preferredName)
	if isValidPart(preferredPart) then
		return preferredPart, humanoid
	end

	local fallbackPart = character:FindFirstChild(fallbackName)
	if isValidPart(fallbackPart) then
		return fallbackPart, humanoid
	end

	return nil, nil
end

local function computeTargetScore(fovDist, worldDist, hp, maxHp)
	local fovNorm = math.clamp(fovDist / math.max(AimbotConfig.FovRadius, 1), 0, 1)
	local distNorm = math.clamp(worldDist / 400, 0, 1)
	local safeMaxHp = math.max(maxHp or 100, 1)
	local hpNorm = math.clamp(hp / safeMaxHp, 0, 1)

	-- คะแนนยิ่งน้อยยิ่งเหมาะสมที่จะล็อก
	return (fovNorm * 0.55) + (distNorm * 0.25) + (hpNorm * 0.20)
end

local function getBestTargetInFov(camera, dt)
	if not camera then return nil, nil end
	local viewportSize = camera.ViewportSize
	if viewportSize.X <= 0 or viewportSize.Y <= 0 then return nil, nil end
	local screenCenter = Vector2.new(viewportSize.X * 0.5, viewportSize.Y * 0.5)
	local camPos = camera.CFrame.Position

	local bestPart = nil
	local bestAimPoint = nil
	local bestScore = math.huge
	local bestFovDist = AimbotConfig.FovRadius
	local lowestHp = math.huge
	local closestWorldDist = math.huge

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and not (AimbotConfig.TeamCheck and isTeammate(plr)) then
			local char = plr.Character
			local targetPart, humanoid = getTargetPartAndHumanoid(char)
			if targetPart and humanoid then
				local basePos = targetPart.Position
				local aimPoint = basePos

				if AimbotConfig.PredictMove then
					local vel = getEstimateVelocity(plr, targetPart, dt)
					local travelTime = math.clamp((basePos - camPos).Magnitude / 220, 0, 0.35)
					local predicted = basePos + (vel * travelTime * AimbotConfig.PredictFactor)
					if isFiniteVector3(predicted) then
						aimPoint = predicted
					end
				end

				local screenPos, onScreen = camera:WorldToViewportPoint(aimPoint)
				if onScreen and isFiniteNumber(screenPos.Z) and screenPos.Z > 0 then
					if isPartVisibleFromCamera(camera, targetPart, char) then
						local pos2D = Vector2.new(screenPos.X, screenPos.Y)
						local distFromCenter = (pos2D - screenCenter).Magnitude
						if distFromCenter <= AimbotConfig.FovRadius then
							local worldDist = (aimPoint - camPos).Magnitude
							local hp = humanoid.Health
							local maxHp = humanoid.MaxHealth

							local isBetter = false
							if AimbotConfig.Priority == "HP" then
								if hp < lowestHp or (hp == lowestHp and distFromCenter < bestFovDist) then
									isBetter = true
								end
							elseif AimbotConfig.Priority == "DIST" then
								if worldDist < closestWorldDist then
									isBetter = true
								end
							elseif AimbotConfig.Priority == "FOV" then
								if distFromCenter < bestFovDist then
									isBetter = true
								end
							else -- "SMART"
								local score = computeTargetScore(distFromCenter, worldDist, hp, maxHp)
								if score < bestScore then
									bestScore = score
									isBetter = true
								end
							end

							if isBetter then
								bestFovDist = distFromCenter
								lowestHp = hp
								closestWorldDist = worldDist
								bestPart = targetPart
								bestAimPoint = aimPoint
							end
						end
					end
				end
			end
		end
	end

	return bestPart, bestAimPoint
end

-- ============================================================================
-- 10. MENU BUILDER & DEFAULT RESET HANDLER
-- ============================================================================
HubAPI:AddSection("[ AIMBOT APEX ]")

local tAimbot = HubAPI:AddToggle("1.1 Aimbot", DEFAULT_AIMBOT.Enabled, function(state)
	AimbotConfig.Enabled = state
end)

local tShowFov = HubAPI:AddToggle("1.2 Show FOV", DEFAULT_AIMBOT.ShowFov, function(state)
	AimbotConfig.ShowFov = state
	updateFovVisual(Workspace.CurrentCamera)
end)

local nFovSize = HubAPI:AddNumberInput("1.3 FOV Size (20-300)", DEFAULT_AIMBOT.FovRadius, 20, 300, function(val)
	AimbotConfig.FovRadius = val
	updateFovVisual(Workspace.CurrentCamera)
end)

local cTargetPart = HubAPI:AddCycleButton("1.4 Target Part", { "Head", "HumanoidRootPart" }, DEFAULT_AIMBOT.TargetPart, {
	HumanoidRootPart = "HRP"
}, function(selected)
	AimbotConfig.TargetPart = selected
end)

local cPriority = HubAPI:AddCycleButton("1.5 Target Priority", { "SMART", "FOV", "HP", "DIST" }, DEFAULT_AIMBOT.Priority, {
	SMART = "SMART",
	FOV = "NEAREST",
	HP = "LOW HP",
	DIST = "CLOSEST"
}, function(selected)
	AimbotConfig.Priority = selected
end)

local nSmooth = HubAPI:AddNumberInput("1.6 Smoothness (0-95)", DEFAULT_AIMBOT.Smoothness, 0, 95, function(val)
	AimbotConfig.Smoothness = val
end)

local tPredict = HubAPI:AddToggle("1.7 Velocity Prediction", DEFAULT_AIMBOT.PredictMove, function(state)
	AimbotConfig.PredictMove = state
end)

local nPredictFactor = HubAPI:AddNumberInput("1.8 Predict % (0-50)", math.floor((DEFAULT_AIMBOT.PredictFactor * 100) + 0.5), 0, 50, function(val)
	AimbotConfig.PredictFactor = val / 100
end)

local tWallLock = HubAPI:AddToggle("1.9 Wall / Cover Lock", DEFAULT_AIMBOT.LockThroughWall, function(state)
	AimbotConfig.LockThroughWall = state
end)

local tAimTeam = HubAPI:AddToggle("1.10 Aim Team Check", DEFAULT_AIMBOT.TeamCheck, function(state)
	AimbotConfig.TeamCheck = state
end)

HubAPI:AddSection("[ ESP APEX - INFINITE RANGE ]")

local tEspBox = HubAPI:AddToggle("3.1 ESP Box (FOV Only)", DEFAULT_ESP.Enabled, function(state)
	EspConfig.Enabled = state
	if not state then
		for _, entry in pairs(espObjects) do
			hidePlayerEspEntry(entry)
		end
	end
end)

local tEspDist = HubAPI:AddToggle("3.2 ESP Distance (m)", DEFAULT_ESP.ShowDistance, function(state)
	EspConfig.ShowDistance = state
end)

local tEspName = HubAPI:AddToggle("3.3 ESP Name", DEFAULT_ESP.ShowName, function(state)
	EspConfig.ShowName = state
end)

local tEspHp = HubAPI:AddToggle("3.4 ESP Health (HP)", DEFAULT_ESP.ShowHealth, function(state)
	EspConfig.ShowHealth = state
end)

local tEspTracer = HubAPI:AddToggle("3.5 ESP Tracer (FOV Only)", DEFAULT_ESP.ShowTracer, function(state)
	EspConfig.ShowTracer = state
end)

local tEspTeam = HubAPI:AddToggle("3.6 ESP Team Check", DEFAULT_ESP.TeamCheck, function(state)
	EspConfig.TeamCheck = state
end)

HubAPI:AddSection("[ SPEED & MOVEMENT GUARD ]")

local tSpeed = HubAPI:AddToggle("4.1 Speed Boost", DEFAULT_SPEED.Enabled, function(state)
	SpeedConfig.Enabled = state
	applyWalkSpeedNow()
end)

local nWalkSpeed = HubAPI:AddNumberInput("4.2 WalkSpeed (16-250)", DEFAULT_SPEED.WalkSpeed, 16, 250, function(val)
	SpeedConfig.WalkSpeed = val
	if SpeedConfig.Enabled then
		applyWalkSpeedNow()
	end
end)

local tJump = HubAPI:AddToggle("4.3 Jump Boost", DEFAULT_SPEED.JumpBoostEnabled, function(state)
	SpeedConfig.JumpBoostEnabled = state
	applyJumpPowerNow()
end)

local nJumpPower = HubAPI:AddNumberInput("4.4 JumpPower (50-250)", DEFAULT_SPEED.JumpPower, 50, 250, function(val)
	SpeedConfig.JumpPower = val
	if SpeedConfig.JumpBoostEnabled then
		applyJumpPowerNow()
	end
end)

HubAPI:AddSection("[ SYSTEM & PRESET ]")

HubAPI:AddActionButton("Reset All Settings to Default", Color3.fromRGB(50, 72, 108), function()
	AimbotConfig = table.clone(DEFAULT_AIMBOT)
	EspConfig = table.clone(DEFAULT_ESP)
	SpeedConfig = table.clone(DEFAULT_SPEED)

	tAimbot:Set(DEFAULT_AIMBOT.Enabled)
	tShowFov:Set(DEFAULT_AIMBOT.ShowFov)
	nFovSize:Set(DEFAULT_AIMBOT.FovRadius)
	cTargetPart:Set(DEFAULT_AIMBOT.TargetPart)
	cPriority:Set(DEFAULT_AIMBOT.Priority)
	nSmooth:Set(DEFAULT_AIMBOT.Smoothness)
	tPredict:Set(DEFAULT_AIMBOT.PredictMove)
	nPredictFactor:Set(math.floor((DEFAULT_AIMBOT.PredictFactor * 100) + 0.5))
	tWallLock:Set(DEFAULT_AIMBOT.LockThroughWall)
	tAimTeam:Set(DEFAULT_AIMBOT.TeamCheck)

	tEspBox:Set(DEFAULT_ESP.Enabled)
	tEspDist:Set(DEFAULT_ESP.ShowDistance)
	tEspName:Set(DEFAULT_ESP.ShowName)
	tEspHp:Set(DEFAULT_ESP.ShowHealth)
	tEspTracer:Set(DEFAULT_ESP.ShowTracer)
	tEspTeam:Set(DEFAULT_ESP.TeamCheck)

	tSpeed:Set(DEFAULT_SPEED.Enabled)
	nWalkSpeed:Set(DEFAULT_SPEED.WalkSpeed)
	tJump:Set(DEFAULT_SPEED.JumpBoostEnabled)
	nJumpPower:Set(DEFAULT_SPEED.JumpPower)

	clearAllEspVisuals()
	resetMovementNow()
	updateFovVisual(Workspace.CurrentCamera)
end)

-- ============================================================================
-- 11. MAIN RENDER LOOP
-- ============================================================================
safeConnect(RunService.RenderStepped, function(dt)
	if Runtime.Destroyed then return end
	local camera = Workspace.CurrentCamera
	if not camera or not camera.Parent then return end

	if AimbotConfig.ShowFov then
		updateFovVisual(camera)
	else
		if FovDrawing then
			pcall(function() FovDrawing.Visible = false end)
		end
		pcall(function() FovCircleGui.Visible = false end)
	end

	guardedCall("ESP", updateEsp, camera)

	if not AimbotConfig.Enabled then return end

	guardedCall("Aimbot", function()
		local targetPart, aimPoint = getBestTargetInFov(camera, dt)
		if isValidPart(targetPart) and isFiniteVector3(aimPoint) then
			local currentCf = camera.CFrame
			local eyePos = currentCf.Position
			if not isFiniteVector3(eyePos) then return end
			local deltaVec = aimPoint - eyePos
			if deltaVec.Magnitude > 0.1 then
				local desiredCf = CFrame.lookAt(eyePos, aimPoint)
				if AimbotConfig.Smoothness <= 0 then
					camera.CFrame = desiredCf
				else
					local factor = math.clamp((100 - AimbotConfig.Smoothness) / 100, 0.03, 1)
					local alpha = math.clamp(factor * math.max(dt or (1 / 60), 1 / 240) * 60, 0.01, 1)
					camera.CFrame = currentCf:Lerp(desiredCf, alpha)
				end
			end
		end
	end)
end)
