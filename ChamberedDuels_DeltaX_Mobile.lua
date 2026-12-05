-- Chambered Duels - Delta X Mobile UI + Aimbot + Drawing API ESP/FOV + Speed & Jump (Single File)
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui")

local DrawingLib = rawget(_G, "Drawing")
if not DrawingLib and typeof(Drawing) == "table" then
	DrawingLib = Drawing
end
local HAS_DRAWING = type(DrawingLib) == "table" and type(DrawingLib.new) == "function"

local HUB_NAME = "ChamberedDuelsHub"
local DEFAULT_WALK_SPEED = 16
local DEFAULT_JUMP_POWER = 50
local DEFAULT_JUMP_HEIGHT = 7.2
local isDestroyed = false
local activeConnections = {}

local function trackConnection(conn)
	if conn then
		table.insert(activeConnections, conn)
	end
	return conn
end

local function safeConnect(signal, handler)
	if typeof(signal) ~= "RBXScriptSignal" then return nil end
	local ok, conn = pcall(function()
		return signal:Connect(handler)
	end)
	if ok and typeof(conn) == "RBXScriptConnection" then
		return trackConnection(conn)
	end
	return nil
end

local function untrackAndDisconnect(conn)
	if not conn then return end
	pcall(function()
		conn:Disconnect()
	end)
	for i = #activeConnections, 1, -1 do
		if activeConnections[i] == conn then
			table.remove(activeConnections, i)
		end
	end
end

-- ============================================================================
-- ส่วนที่ 1: ระบบตั้งค่ากลางและพื้นฐาน (Core & Config)
-- ============================================================================
getgenv().Config = {
	-- Aimbot
	AimbotEnabled = false,
	MobileLockButtonEnabled = false,
	MobileLockActive = false,
	TargetPart = "Head", -- "Head" หรือ "HumanoidRootPart"
	FovSize = 120, -- 50 - 300
	Smoothness = 0.25, -- 0.1 - 1.0
	WallCheck = true, -- true = ตรวจจับสิ่งกีดขวางด้วย Raycast
	TeamCheck = false, -- true = ไม่ล็อกเพื่อนร่วมทีม

	-- ESP (Drawing API)
	EspEnabled = false,
	EspBox = true,
	EspTracer = false,
	EspDistance = true,
	EspName = true,
	EspHealthBar = true,
	EspTeamCheck = false,

	-- Speed & Jump
	WalkSpeedEnabled = false,
	WalkSpeedValue = 16, -- 16 - 150
	CFrameSpeedEnabled = false,
	CFrameSpeedValue = 1, -- 1 - 10
	JumpEnabled = false,
	JumpPowerValue = 50, -- 50 - 250
	InfiniteJumpEnabled = false,
	NoclipEnabled = false
}
local Config = getgenv().Config

-- ล้าง UI เก่าถ้ามีการรันซ้ำ
pcall(function()
	local oldCore = CoreGui:FindFirstChild(HUB_NAME)
	if oldCore then oldCore:Destroy() end
end)
if gethui then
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
	if syn and syn.protect_gui then
		pcall(function()
			syn.protect_gui(gui)
		end)
		pcall(function()
			gui.Parent = CoreGui
		end)
	elseif gethui then
		local okH = pcall(function()
			gui.Parent = gethui()
		end)
		if not okH or not gui.Parent then
			pcall(function()
				gui.Parent = CoreGui
			end)
		end
	else
		pcall(function()
			gui.Parent = CoreGui
		end)
	end

	if not gui.Parent then
		local pg = PlayerGui or (LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui"))
		if pg then
			pcall(function()
				gui.Parent = pg
			end)
		end
	end
end

mountScreenGui(ScreenGui)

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
			untrackAndDisconnect(moveConn)
			moveConn = nil
		end
		if endConn then
			untrackAndDisconnect(endConn)
			endConn = nil
		end
	end

	safeConnect(dragHandle.InputBegan, function(input)
		if isDestroyed then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			cleanupDragConns()
			dragging = true
			moved = false
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = targetFrame.Position

			moveConn = safeConnect(UserInputService.InputChanged, function(moveInput)
				if isDestroyed or not dragging then return end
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
					end)
				end
			end)

			endConn = safeConnect(input.Changed, function()
				if input.UserInputState == Enum.UserInputState.End then
					local wasTap = dragging and (not moved)
					dragging = false
					cleanupDragConns()
					if wasTap and typeof(onTapCallback) == "function" and not isDestroyed then
						pcall(onTapCallback)
					end
				end
			end)
		end
	end)
end

-- Fallback GUI FOV Circle (ใช้เมื่อ Executor ไม่มี Drawing API)
local FovCircleGui = Instance.new("Frame")
FovCircleGui.Name = "FovCircleGui"
FovCircleGui.AnchorPoint = Vector2.new(0.5, 0.5)
FovCircleGui.Position = UDim2.new(0.5, 0, 0.5, 0)
FovCircleGui.Size = UDim2.new(0, Config.FovSize * 2, 0, Config.FovSize * 2)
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

-- Drawing FOV Circle (หลัก)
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

-- ปุ่มไอคอนลอยสำหรับเปิด/ปิด UI (พับเก็บ/ขยายหน้าต่าง)
local FloatingIcon = Instance.new("TextButton")
FloatingIcon.Name = "FloatingIcon"
FloatingIcon.Size = UDim2.new(0, 48, 0, 48)
FloatingIcon.Position = UDim2.new(0, 18, 0.45, -24)
FloatingIcon.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
FloatingIcon.Text = "CD"
FloatingIcon.TextColor3 = Color3.fromRGB(130, 220, 255)
FloatingIcon.TextSize = 13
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

-- ปุ่มล็อกเป้าลอยบนหน้าจอสำหรับมือถือ (Mobile Aim Lock Button)
local MobileLockButton = Instance.new("TextButton")
MobileLockButton.Name = "MobileLockButton"
MobileLockButton.Size = UDim2.new(0, 64, 0, 64)
MobileLockButton.Position = UDim2.new(0.82, -32, 0.35, -32)
MobileLockButton.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
MobileLockButton.Text = "LOCK\nOFF"
MobileLockButton.TextColor3 = Color3.fromRGB(220, 225, 235)
MobileLockButton.TextSize = 11
MobileLockButton.Font = Enum.Font.GothamBold
MobileLockButton.AutoButtonColor = false
MobileLockButton.Active = true
MobileLockButton.Visible = false
MobileLockButton.ZIndex = 11
MobileLockButton.Parent = ScreenGui

local LockBtnCorner = Instance.new("UICorner")
LockBtnCorner.CornerRadius = UDim.new(1, 0)
LockBtnCorner.Parent = MobileLockButton

local LockBtnStroke = Instance.new("UIStroke")
LockBtnStroke.Color = Color3.fromRGB(95, 105, 130)
LockBtnStroke.Thickness = 1.8
LockBtnStroke.Parent = MobileLockButton

-- หน้าต่างหลัก (ขนาดกะทัดรัดสำหรับมือถือ + แบ่ง 3 แท็บเมนู)
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 310, 0, 315)
MainFrame.Position = UDim2.new(0.5, -155, 0.5, -157)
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

-- แถบหัวข้อสำหรับลากย้ายหน้าต่าง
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
TitleLabel.Text = "CHAMBERED DUELS"
TitleLabel.TextColor3 = Color3.fromRGB(235, 240, 250)
TitleLabel.TextSize = 12
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TopBar

-- ปุ่ม - (พับเก็บหน้าต่างหลักเป็นไอคอนลอย)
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

-- ปุ่ม × (ปิดและล้างระบบทั้งหมดอย่างปลอดภัย)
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

-- แถบ 3 แท็บเมนูหลัก: [Aimbot], [ESP], [Speed & Jump]
local TabBar = Instance.new("Frame")
TabBar.Name = "TabBar"
TabBar.Size = UDim2.new(1, -16, 0, 28)
TabBar.Position = UDim2.new(0, 8, 0, 40)
TabBar.BackgroundColor3 = Color3.fromRGB(26, 29, 38)
TabBar.BorderSizePixel = 0
TabBar.Parent = MainFrame

local TabCorner = Instance.new("UICorner")
TabCorner.CornerRadius = UDim.new(0, 7)
TabCorner.Parent = TabBar

local TabLayout = Instance.new("UIListLayout")
TabLayout.FillDirection = Enum.FillDirection.Horizontal
TabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
TabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
TabLayout.Padding = UDim.new(0, 4)
TabLayout.Parent = TabBar

local PagesContainer = Instance.new("Frame")
PagesContainer.Name = "PagesContainer"
PagesContainer.Size = UDim2.new(1, -16, 1, -78)
PagesContainer.Position = UDim2.new(0, 8, 0, 72)
PagesContainer.BackgroundTransparency = 1
PagesContainer.Parent = MainFrame

local tabButtons = {}
local tabPages = {}
local uiUpdaters = {}

local function selectTab(tabName)
	for name, page in pairs(tabPages) do
		if page then
			page.Visible = (name == tabName)
		end
	end
	for name, btn in pairs(tabButtons) do
		if btn then
			if name == tabName then
				btn.BackgroundColor3 = Color3.fromRGB(52, 96, 155)
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			else
				btn.BackgroundColor3 = Color3.fromRGB(36, 40, 52)
				btn.TextColor3 = Color3.fromRGB(185, 190, 205)
			end
		end
	end
end

local function createTab(tabName, displayLabel)
	local tabBtn = Instance.new("TextButton")
	tabBtn.Name = "Tab_" .. tabName
	tabBtn.Size = UDim2.new(0.32, -2, 1, -4)
	tabBtn.BackgroundColor3 = Color3.fromRGB(36, 40, 52)
	tabBtn.Text = displayLabel
	tabBtn.TextColor3 = Color3.fromRGB(185, 190, 205)
	tabBtn.TextSize = 11
	tabBtn.Font = Enum.Font.GothamBold
	tabBtn.AutoButtonColor = false
	tabBtn.Parent = TabBar

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 5)
	tCorner.Parent = tabBtn

	local page = Instance.new("ScrollingFrame")
	page.Name = "Page_" .. tabName
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 3
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.Visible = false
	page.Parent = PagesContainer

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	local pad = Instance.new("UIPadding")
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = page

	tabButtons[tabName] = tabBtn
	tabPages[tabName] = page

	safeConnect(tabBtn.MouseButton1Click, function()
		if isDestroyed then return end
		selectTab(tabName)
	end)

	return page
end

local AimbotPage = createTab("Aimbot", "Aimbot")
local EspPage = createTab("ESP", "ESP")
local SpeedPage = createTab("SpeedJump", "Speed & Jump")
selectTab("Aimbot")

-- ตัวช่วยสร้าง UI Components ที่รองรับการซิงก์ค่าเมื่อกด Reset
local function addSection(parent, titleText)
	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -4, 0, 18)
	header.BackgroundTransparency = 1
	header.Text = tostring(titleText or "Section")
	header.TextColor3 = Color3.fromRGB(130, 220, 255)
	header.TextSize = 11
	header.Font = Enum.Font.GothamBold
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Parent = parent
	return header
end

local function addToggle(parent, text, getter, setter, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -56, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(text or "Toggle")
	label.TextColor3 = Color3.fromRGB(225, 230, 240)
	label.TextSize = 11
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = btn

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
		local st = (typeof(getter) == "function") and (getter() == true) or false
		pcall(function()
			if st then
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

	table.insert(uiUpdaters, refreshVisual)
	refreshVisual()

	safeConnect(btn.MouseButton1Click, function()
		if isDestroyed then return end
		local nextState = not ((typeof(getter) == "function") and (getter() == true) or false)
		if typeof(setter) == "function" then
			setter(nextState)
		end
		refreshVisual()
		if typeof(callback) == "function" then
			pcall(callback, nextState)
		end
	end)

	return refreshVisual
end

local function addCycleButton(parent, text, options, getter, setter, callback)
	local list = (type(options) == "table" and #options > 0) and options or { "Head", "HumanoidRootPart" }

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -96, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(text or "Cycle")
	label.TextColor3 = Color3.fromRGB(225, 230, 240)
	label.TextSize = 11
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
		local cur = (typeof(getter) == "function") and tostring(getter()) or tostring(list[1])
		pcall(function()
			pill.Text = (cur == "HumanoidRootPart") and "HRP" or cur
		end)
	end

	table.insert(uiUpdaters, refreshCycle)
	refreshCycle()

	safeConnect(btn.MouseButton1Click, function()
		if isDestroyed then return end
		local cur = (typeof(getter) == "function") and tostring(getter()) or tostring(list[1])
		local idx = 1
		for i, opt in ipairs(list) do
			if tostring(opt) == cur then
				idx = i
				break
			end
		end
		local nextVal = tostring(list[(idx % #list) + 1])
		if typeof(setter) == "function" then
			setter(nextVal)
		end
		refreshCycle()
		if typeof(callback) == "function" then
			pcall(callback, nextVal)
		end
	end)

	return refreshCycle
end

local function addStepper(parent, text, minVal, maxVal, stepVal, decimals, getter, setter, callback)
	local minNum = tonumber(minVal) or 0
	local maxNum = tonumber(maxVal) or 100
	local stepNum = tonumber(stepVal) or 1
	local decCount = tonumber(decimals) or 0

	local function normalizeNumber(v)
		local n = tonumber(v)
		if not n or n ~= n or n == math.huge or n == -math.huge then
			return minNum
		end
		if n < minNum then n = minNum end
		if n > maxNum then n = maxNum end
		if decCount > 0 then
			local mult = 10 ^ decCount
			n = math.floor((n * mult) + 0.5) / mult
		else
			n = math.floor(n + 0.5)
		end
		return n
	end

	local function formatValue(v)
		local n = normalizeNumber(v)
		if decCount > 0 then
			return string.format("%." .. tostring(decCount) .. "f", n)
		end
		return tostring(math.floor(n + 0.5))
	end

	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -4, 0, 32)
	row.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
	row.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = row

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -114, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(text or "Value")
	label.TextColor3 = Color3.fromRGB(225, 230, 240)
	label.TextSize = 11
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 24, 0, 22)
	minusBtn.Position = UDim2.new(1, -102, 0.5, -11)
	minusBtn.BackgroundColor3 = Color3.fromRGB(52, 58, 74)
	minusBtn.Text = "-"
	minusBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
	minusBtn.TextSize = 14
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.Parent = row

	local mCorner = Instance.new("UICorner")
	mCorner.CornerRadius = UDim.new(0, 5)
	mCorner.Parent = minusBtn

	local valLabel = Instance.new("TextLabel")
	valLabel.Size = UDim2.new(0, 44, 0, 22)
	valLabel.Position = UDim2.new(1, -75, 0.5, -11)
	valLabel.BackgroundColor3 = Color3.fromRGB(22, 25, 33)
	valLabel.TextColor3 = Color3.fromRGB(130, 220, 255)
	valLabel.TextSize = 11
	valLabel.Font = Enum.Font.GothamBold
	valLabel.Parent = row

	local vCorner = Instance.new("UICorner")
	vCorner.CornerRadius = UDim.new(0, 5)
	vCorner.Parent = valLabel

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.new(0, 24, 0, 22)
	plusBtn.Position = UDim2.new(1, -28, 0.5, -11)
	plusBtn.BackgroundColor3 = Color3.fromRGB(52, 58, 74)
	plusBtn.Text = "+"
	plusBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
	plusBtn.TextSize = 14
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.Parent = row

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 5)
	pCorner.Parent = plusBtn

	local function refreshVal()
		local cur = (typeof(getter) == "function") and normalizeNumber(getter()) or minNum
		pcall(function()
			valLabel.Text = formatValue(cur)
		end)
	end

	table.insert(uiUpdaters, refreshVal)
	refreshVal()

	local function stepBy(deltaStep)
		if isDestroyed then return end
		local cur = (typeof(getter) == "function") and normalizeNumber(getter()) or minNum
		local nextVal = normalizeNumber(cur + deltaStep)
		if typeof(setter) == "function" then
			setter(nextVal)
		end
		refreshVal()
		if typeof(callback) == "function" then
			pcall(callback, nextVal)
		end
	end

	safeConnect(minusBtn.MouseButton1Click, function()
		stepBy(-stepNum)
	end)

	safeConnect(plusBtn.MouseButton1Click, function()
		stepBy(stepNum)
	end)

	return refreshVal
end

local function addActionButton(parent, text, bgColor, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.BackgroundColor3 = bgColor or Color3.fromRGB(155, 50, 60)
	btn.Text = tostring(text or "Action")
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.TextSize = 11
	btn.Font = Enum.Font.GothamBold
	btn.AutoButtonColor = true
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	safeConnect(btn.MouseButton1Click, function()
		if isDestroyed then return end
		if typeof(callback) == "function" then
			pcall(callback)
		end
	end)

	return btn
end

local function refreshAllUi()
	for _, fn in ipairs(uiUpdaters) do
		if typeof(fn) == "function" then
			pcall(fn)
		end
	end
end

-- ============================================================================
-- ฟังก์ชันผู้ช่วยสำหรับตัวละคร, ทีม, Raycast และ Drawing ESP
-- ============================================================================
local function getCurrentCharacter()
	if not LocalPlayer then return nil end
	local char = LocalPlayer.Character
	if not char or not char.Parent then return nil end
	return char
end

local function getCurrentHumanoid()
	local char = getCurrentCharacter()
	if not char then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end
	return hum
end

local function getCurrentRootPart()
	local char = getCurrentCharacter()
	if not char then return nil end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp
	end
	return nil
end

local function isSameTeam(targetPlayer)
	if not targetPlayer or not LocalPlayer then return false end
	if targetPlayer == LocalPlayer then return true end
	if LocalPlayer.Team ~= nil and targetPlayer.Team ~= nil then
		return LocalPlayer.Team == targetPlayer.Team
	end
	if LocalPlayer.TeamColor ~= nil and targetPlayer.TeamColor ~= nil then
		return LocalPlayer.TeamColor == targetPlayer.TeamColor
	end
	return false
end

local function applyWalkSpeedNow()
	if isDestroyed then return end
	local hum = getCurrentHumanoid()
	if not hum then return end
	pcall(function()
		hum.WalkSpeed = Config.WalkSpeedEnabled and Config.WalkSpeedValue or DEFAULT_WALK_SPEED
	end)
end

local function applyJumpPowerNow()
	if isDestroyed then return end
	local hum = getCurrentHumanoid()
	if not hum then return end
	pcall(function()
		if Config.JumpEnabled then
			if hum.UseJumpPower then
				hum.JumpPower = Config.JumpPowerValue
			else
				hum.JumpHeight = math.max(DEFAULT_JUMP_HEIGHT, Config.JumpPowerValue * 0.144)
			end
		else
			if hum.UseJumpPower then
				hum.JumpPower = DEFAULT_JUMP_POWER
			else
				hum.JumpHeight = DEFAULT_JUMP_HEIGHT
			end
		end
	end)
end

local function applyNoclipState(enabled)
	local char = getCurrentCharacter()
	if not char then return end
	pcall(function()
		for _, desc in ipairs(char:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.CanCollide = not enabled
			end
		end
	end)
end

local function resetAllMovement()
	Config.WalkSpeedEnabled = false
	Config.WalkSpeedValue = DEFAULT_WALK_SPEED
	Config.CFrameSpeedEnabled = false
	Config.CFrameSpeedValue = 1
	Config.JumpEnabled = false
	Config.JumpPowerValue = DEFAULT_JUMP_POWER
	Config.InfiniteJumpEnabled = false
	Config.NoclipEnabled = false

	applyNoclipState(false)
	local hum = getCurrentHumanoid()
	if hum then
		pcall(function()
			hum.WalkSpeed = DEFAULT_WALK_SPEED
			if hum.UseJumpPower then
				hum.JumpPower = DEFAULT_JUMP_POWER
			else
				hum.JumpHeight = DEFAULT_JUMP_HEIGHT
			end
		end)
	end
	refreshAllUi()
end

local function safeRemoveDrawing(obj)
	if not obj then return end
	pcall(function()
		obj.Visible = false
	end)
	pcall(function()
		if obj.Remove then
			obj:Remove()
		elseif obj.Destroy then
			obj:Destroy()
		end
	end)
end

-- ตารางเก็บ Drawing แยกตามผู้เล่นแต่ละคนเพื่อจัดการ Memory ให้สะอาด
local espObjects = {}

local function hidePlayerEspEntry(entry)
	if not entry then return end
	pcall(function()
		if entry.Box then entry.Box.Visible = false end
		if entry.InfoText then entry.InfoText.Visible = false end
		if entry.Tracer then entry.Tracer.Visible = false end
		if entry.HpBg then entry.HpBg.Visible = false end
		if entry.HpFill then entry.HpFill.Visible = false end
	end)
end

local function removePlayerEsp(plr)
	local entry = espObjects[plr]
	if entry then
		safeRemoveDrawing(entry.Box)
		safeRemoveDrawing(entry.InfoText)
		safeRemoveDrawing(entry.Tracer)
		safeRemoveDrawing(entry.HpBg)
		safeRemoveDrawing(entry.HpFill)
		espObjects[plr] = nil
	end
end

local function clearAllEspVisuals()
	for plr in pairs(espObjects) do
		removePlayerEsp(plr)
	end
	table.clear(espObjects)
end

local function getOrCreatePlayerEsp(plr)
	if espObjects[plr] then
		return espObjects[plr]
	end
	if not HAS_DRAWING then
		return nil
	end

	local ok, pack = pcall(function()
		local sq = DrawingLib.new("Square")
		sq.Visible = false
		sq.Color = Color3.fromRGB(45, 255, 95)
		sq.Thickness = 1.6
		sq.Filled = false
		sq.Transparency = 1

		local txt = DrawingLib.new("Text")
		txt.Visible = false
		txt.Color = Color3.fromRGB(170, 255, 190)
		txt.Size = 13
		txt.Center = true
		txt.Outline = true
		txt.OutlineColor = Color3.fromRGB(0, 0, 0)
		txt.Transparency = 1

		local tr = DrawingLib.new("Line")
		tr.Visible = false
		tr.Color = Color3.fromRGB(45, 255, 95)
		tr.Thickness = 1.2
		tr.Transparency = 0.85

		local hpBg = DrawingLib.new("Line")
		hpBg.Visible = false
		hpBg.Color = Color3.fromRGB(15, 15, 15)
		hpBg.Thickness = 4
		hpBg.Transparency = 0.85

		local hpFill = DrawingLib.new("Line")
		hpFill.Visible = false
		hpFill.Color = Color3.fromRGB(60, 255, 100)
		hpFill.Thickness = 2.5
		hpFill.Transparency = 1

		return {
			Box = sq,
			InfoText = txt,
			Tracer = tr,
			HpBg = hpBg,
			HpFill = hpFill
		}
	end)

	if ok and pack then
		espObjects[plr] = pack
		return pack
	end
	return nil
end

local function getCharacterBounds(character)
	if not character or not character.Parent then return nil, nil end
	local ok, cf, size = pcall(function()
		return character:GetBoundingBox()
	end)
	if ok and typeof(cf) == "CFrame" and typeof(size) == "Vector3" then
		return cf, Vector3.new(
			math.clamp(size.X, 1.5, 6),
			math.clamp(size.Y, 2.5, 8),
			math.clamp(size.Z, 1.5, 6)
		)
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.CFrame, Vector3.new(4, 5.5, 2)
	end
	return nil, nil
end

local function isPartVisibleFromCamera(camera, targetPart, targetCharacter)
	if not Config.WallCheck then
		return true
	end
	if not camera or not targetPart then return false end

	local origin = camera.CFrame.Position
	local targetPos = targetPart.Position
	local direction = targetPos - origin
	local distance = direction.Magnitude
	if distance <= 0.05 then return true end

	local ok, result = pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local filterList = {}
		local myChar = getCurrentCharacter()
		if myChar then
			table.insert(filterList, myChar)
		end
		if targetCharacter then
			table.insert(filterList, targetCharacter)
		end
		params.FilterDescendantsInstances = filterList
		params.IgnoreWater = true
		return Workspace:Raycast(origin, direction, params)
	end)

	if not ok or not result then
		return true
	end
	return result.Distance >= (distance - 0.15)
end

local function getTargetPartFromCharacter(character)
	if not character or not character.Parent then return nil end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end

	local preferred = (Config.TargetPart == "HumanoidRootPart") and "HumanoidRootPart" or "Head"
	local fallback = (preferred == "Head") and "HumanoidRootPart" or "Head"

	local p1 = character:FindFirstChild(preferred)
	if p1 and p1:IsA("BasePart") then
		return p1
	end
	local p2 = character:FindFirstChild(fallback)
	if p2 and p2:IsA("BasePart") then
		return p2
	end
	return nil
end

local function getClosestTargetInFov(camera)
	if not camera then return nil end
	local vp = camera.ViewportSize
	local screenCenter = Vector2.new(vp.X * 0.5, vp.Y * 0.5)

	local bestPart = nil
	local bestDist = Config.FovSize

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and not (Config.TeamCheck and isSameTeam(plr)) then
			local char = plr.Character
			local part = getTargetPartFromCharacter(char)
			if part and part:IsA("BasePart") then
				local screenPt, onScreen = camera:WorldToViewportPoint(part.Position)
				if onScreen and screenPt.Z > 0 then
					if isPartVisibleFromCamera(camera, part, char) then
						local dist2D = (Vector2.new(screenPt.X, screenPt.Y) - screenCenter).Magnitude
						if dist2D <= bestDist then
							bestDist = dist2D
							bestPart = part
						end
					end
				end
			end
		end
	end

	return bestPart
end

local function updateEsp(camera)
	if not HAS_DRAWING or not Config.EspEnabled or isDestroyed or not camera then
		for _, entry in pairs(espObjects) do
			hidePlayerEspEntry(entry)
		end
		return
	end

	local myRoot = getCurrentRootPart()
	local myPos = myRoot and myRoot.Position or camera.CFrame.Position
	local vp = camera.ViewportSize
	local bottomCenter = Vector2.new(vp.X * 0.5, vp.Y)

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			pcall(function()
				local entry = getOrCreatePlayerEsp(plr)
				if not entry then return end

				if Config.EspTeamCheck and isSameTeam(plr) then
					hidePlayerEspEntry(entry)
					return
				end

				local char = plr.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local cf, size = getCharacterBounds(char)

				if char and hum and hum.Health > 0 and cf and size then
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
						if screenPt.Z <= 0 then
							anyBehind = true
							break
						end
						if screenPt.X < minX then minX = screenPt.X end
						if screenPt.X > maxX then maxX = screenPt.X end
						if screenPt.Y < minY then minY = screenPt.Y end
						if screenPt.Y > maxY then maxY = screenPt.Y end
					end

					local onScreen = (not anyBehind) and (maxX >= 0) and (minX <= vp.X) and (maxY >= 0) and (minY <= vp.Y)
					if onScreen and (maxX - minX) > 2 and (maxY - minY) > 4 then
						local boxW = math.floor(maxX - minX + 0.5)
						local boxH = math.floor(maxY - minY + 0.5)
						local boxX = math.floor(minX + 0.5)
						local boxY = math.floor(minY + 0.5)
						local targetBottom2D = Vector2.new(boxX + (boxW * 0.5), boxY + boxH)

						-- 2D Box
						if Config.EspBox then
							entry.Box.Size = Vector2.new(boxW, boxH)
							entry.Box.Position = Vector2.new(boxX, boxY)
							entry.Box.Visible = true
						else
							entry.Box.Visible = false
						end

						-- Tracer
						if Config.EspTracer then
							entry.Tracer.From = bottomCenter
							entry.Tracer.To = targetBottom2D
							entry.Tracer.Visible = true
						else
							entry.Tracer.Visible = false
						end

						-- Name & Distance [m] (ระยะทางหารด้วย 3.5)
						local infoParts = {}
						if Config.EspName then
							table.insert(infoParts, tostring(plr.DisplayName or plr.Name))
						end
						if Config.EspDistance then
							local studsDist = (cf.Position - myPos).Magnitude
							local meters = math.floor((studsDist / 3.5) + 0.5)
							table.insert(infoParts, tostring(meters) .. "m")
						end

						if #infoParts > 0 then
							entry.InfoText.Text = table.concat(infoParts, " | ")
							entry.InfoText.Position = Vector2.new(boxX + (boxW * 0.5), boxY - 16)
							entry.InfoText.Visible = true
						else
							entry.InfoText.Visible = false
						end

						-- Health Bar ด้านข้างกรอบ
						if Config.EspHealthBar then
							local maxHp = math.max(hum.MaxHealth, 1)
							local ratio = math.clamp(hum.Health / maxHp, 0, 1)
							local barX = math.max(2, boxX - 6)
							local topPt = Vector2.new(barX, boxY)
							local botPt = Vector2.new(barX, boxY + boxH)
							local fillTopPt = Vector2.new(barX, boxY + boxH - (boxH * ratio))

							entry.HpBg.From = botPt
							entry.HpBg.To = topPt
							entry.HpBg.Visible = true

							entry.HpFill.From = botPt
							entry.HpFill.To = fillTopPt
							entry.HpFill.Color = Color3.fromRGB(
								math.floor(255 * (1 - ratio)),
								math.floor(255 * ratio),
								60
							)
							entry.HpFill.Visible = true
						else
							entry.HpBg.Visible = false
							entry.HpFill.Visible = false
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
end

local function updateFovVisual(camera)
	if isDestroyed then return end
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local showNow = Config.AimbotEnabled

	if FovDrawing then
		pcall(function()
			FovDrawing.Position = center
			FovDrawing.Radius = Config.FovSize
			FovDrawing.Visible = showNow
		end)
		pcall(function()
			FovCircleGui.Visible = false
		end)
	else
		pcall(function()
			local diameter = Config.FovSize * 2
			FovCircleGui.Size = UDim2.new(0, diameter, 0, diameter)
			FovCircleGui.Position = UDim2.new(0, center.X, 0, center.Y)
			FovCircleGui.Visible = showNow
		end)
	end
end

local function refreshMobileLockButtonVisual()
	pcall(function()
		MobileLockButton.Visible = Config.MobileLockButtonEnabled and (not isDestroyed)
		if Config.MobileLockActive then
			MobileLockButton.Text = "LOCK\nON"
			MobileLockButton.BackgroundColor3 = Color3.fromRGB(42, 145, 85)
			MobileLockButton.TextColor3 = Color3.fromRGB(255, 255, 255)
			LockBtnStroke.Color = Color3.fromRGB(115, 255, 165)
		else
			MobileLockButton.Text = "LOCK\nOFF"
			MobileLockButton.BackgroundColor3 = Color3.fromRGB(34, 38, 49)
			MobileLockButton.TextColor3 = Color3.fromRGB(220, 225, 235)
			LockBtnStroke.Color = Color3.fromRGB(95, 105, 130)
		end
	end)
end

-- ============================================================================
-- ส่วนที่ 2: หมวดหมู่เมนู [Aimbot] และฟังก์ชันย่อย
-- ============================================================================
addSection(AimbotPage, "[ AIMBOT ]")

addToggle(
	AimbotPage,
	"Enable Aimbot",
	function() return Config.AimbotEnabled end,
	function(v) Config.AimbotEnabled = v end,
	function(v)
		if not v then
			Config.MobileLockActive = false
			refreshMobileLockButtonVisual()
		end
		updateFovVisual(Workspace.CurrentCamera)
	end
)

addToggle(
	AimbotPage,
	"Mobile Aim Lock Button",
	function() return Config.MobileLockButtonEnabled end,
	function(v) Config.MobileLockButtonEnabled = v end,
	function(v)
		if not v then
			Config.MobileLockActive = false
		end
		refreshMobileLockButtonVisual()
	end
)

addCycleButton(
	AimbotPage,
	"Target Part",
	{ "Head", "HumanoidRootPart" },
	function() return Config.TargetPart end,
	function(v) Config.TargetPart = v end
)

addStepper(
	AimbotPage,
	"FOV Size (50-300)",
	50, 300, 10, 0,
	function() return Config.FovSize end,
	function(v) Config.FovSize = v end,
	function() updateFovVisual(Workspace.CurrentCamera) end
)

addStepper(
	AimbotPage,
	"Smoothness (0.1-1.0)",
	0.1, 1.0, 0.05, 2,
	function() return Config.Smoothness end,
	function(v) Config.Smoothness = v end
)

addToggle(
	AimbotPage,
	"Wall Check (Raycast)",
	function() return Config.WallCheck end,
	function(v) Config.WallCheck = v end
)

addToggle(
	AimbotPage,
	"Team Check",
	function() return Config.TeamCheck end,
	function(v) Config.TeamCheck = v end
)

-- ============================================================================
-- ส่วนที่ 3: หมวดหมู่เมนู [ESP] และฟังก์ชันย่อย (Drawing API)
-- ============================================================================
addSection(EspPage, "[ ESP - DRAWING API ]")

addToggle(
	EspPage,
	"Master ESP Switch",
	function() return Config.EspEnabled end,
	function(v) Config.EspEnabled = v end,
	function(v)
		if not v then
			for _, entry in pairs(espObjects) do
				hidePlayerEspEntry(entry)
			end
		end
	end
)

addToggle(
	EspPage,
	"2D Box",
	function() return Config.EspBox end,
	function(v) Config.EspBox = v end
)

addToggle(
	EspPage,
	"Tracers",
	function() return Config.EspTracer end,
	function(v) Config.EspTracer = v end
)

addToggle(
	EspPage,
	"Distance [m]",
	function() return Config.EspDistance end,
	function(v) Config.EspDistance = v end
)

addToggle(
	EspPage,
	"Player Name",
	function() return Config.EspName end,
	function(v) Config.EspName = v end
)

addToggle(
	EspPage,
	"Health Bar",
	function() return Config.EspHealthBar end,
	function(v) Config.EspHealthBar = v end
)

addToggle(
	EspPage,
	"Team Check",
	function() return Config.EspTeamCheck end,
	function(v) Config.EspTeamCheck = v end
)

-- ============================================================================
-- ส่วนที่ 4: หมวดหมู่เมนู [Speed & Jump] และฟังก์ชันย่อย
-- ============================================================================
addSection(SpeedPage, "[ SPEED & JUMP ]")

addToggle(
	SpeedPage,
	"Enable WalkSpeed",
	function() return Config.WalkSpeedEnabled end,
	function(v) Config.WalkSpeedEnabled = v end,
	function() applyWalkSpeedNow() end
)

addStepper(
	SpeedPage,
	"WalkSpeed (16-150)",
	16, 150, 4, 0,
	function() return Config.WalkSpeedValue end,
	function(v) Config.WalkSpeedValue = v end,
	function()
		if Config.WalkSpeedEnabled then
			applyWalkSpeedNow()
		end
	end
)

addToggle(
	SpeedPage,
	"CFrame Speed Boost",
	function() return Config.CFrameSpeedEnabled end,
	function(v) Config.CFrameSpeedEnabled = v end
)

addStepper(
	SpeedPage,
	"CFrame Speed (1-10)",
	1, 10, 1, 0,
	function() return Config.CFrameSpeedValue end,
	function(v) Config.CFrameSpeedValue = v end
)

addToggle(
	SpeedPage,
	"Enable Jump",
	function() return Config.JumpEnabled end,
	function(v) Config.JumpEnabled = v end,
	function() applyJumpPowerNow() end
)

addStepper(
	SpeedPage,
	"Jump Power (50-250)",
	50, 250, 10, 0,
	function() return Config.JumpPowerValue end,
	function(v) Config.JumpPowerValue = v end,
	function()
		if Config.JumpEnabled then
			applyJumpPowerNow()
		end
	end
)

addToggle(
	SpeedPage,
	"Infinite Jump",
	function() return Config.InfiniteJumpEnabled end,
	function(v) Config.InfiniteJumpEnabled = v end
)

addToggle(
	SpeedPage,
	"Noclip",
	function() return Config.NoclipEnabled end,
	function(v) Config.NoclipEnabled = v end,
	function(v) applyNoclipState(v) end
)

addActionButton(
	SpeedPage,
	"Reset All Movement",
	Color3.fromRGB(165, 45, 55),
	function() resetAllMovement() end
)

-- ============================================================================
-- การเชื่อมต่อ Event, Respawn และลูปหลัก (Heartbeat & RenderStepped)
-- ============================================================================
local function destroyAll()
	if isDestroyed then return end
	isDestroyed = true

	Config.AimbotEnabled = false
	Config.MobileLockButtonEnabled = false
	Config.MobileLockActive = false
	Config.EspEnabled = false
	resetAllMovement()

	clearAllEspVisuals()
	if FovDrawing then
		safeRemoveDrawing(FovDrawing)
		FovDrawing = nil
	end

	local snapshot = {}
	for _, conn in ipairs(activeConnections) do
		table.insert(snapshot, conn)
	end
	table.clear(activeConnections)

	for _, conn in ipairs(snapshot) do
		pcall(function()
			conn:Disconnect()
		end)
	end

	pcall(function()
		if FovCircleGui then FovCircleGui:Destroy() end
	end)
	pcall(function()
		if MobileLockButton then MobileLockButton:Destroy() end
	end)
	pcall(function()
		if FloatingIcon then FloatingIcon:Destroy() end
	end)
	pcall(function()
		if ScreenGui then ScreenGui:Destroy() end
	end)
end

local function setHubVisible(visible)
	if isDestroyed then return end
	pcall(function()
		MainFrame.Visible = visible
		FloatingIcon.Visible = not visible
	end)
end

safeConnect(MinimizeBtn.MouseButton1Click, function()
	setHubVisible(false)
end)

safeConnect(CloseBtn.MouseButton1Click, function()
	destroyAll()
end)

safeConnect(MobileLockButton.MouseButton1Click, function()
	if isDestroyed then return end
	Config.MobileLockActive = not Config.MobileLockActive
	refreshMobileLockButtonVisual()
end)

safeConnect(Players.PlayerRemoving, function(plr)
	removePlayerEsp(plr)
end)

safeConnect(UserInputService.JumpRequest, function()
	if isDestroyed or not Config.InfiniteJumpEnabled then return end
	local hum = getCurrentHumanoid()
	if hum then
		pcall(function()
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end)
	end
end)

if LocalPlayer then
	safeConnect(LocalPlayer.CharacterAdded, function(newChar)
		if isDestroyed then return end
		task.spawn(function()
			local hum = newChar:WaitForChild("Humanoid", 5)
			if not hum or isDestroyed then return end
			DEFAULT_WALK_SPEED = hum.WalkSpeed
			DEFAULT_JUMP_POWER = hum.JumpPower
			DEFAULT_JUMP_HEIGHT = hum.JumpHeight
			if Config.WalkSpeedEnabled then
				applyWalkSpeedNow()
			end
			if Config.JumpEnabled then
				applyJumpPowerNow()
			end
			if Config.NoclipEnabled then
				applyNoclipState(true)
			end
		end)
	end)
end

-- เริ่มต้นบันทึกค่าพื้นฐานของตัวละครปัจจุบัน
task.spawn(function()
	local hum = getCurrentHumanoid()
	if hum then
		DEFAULT_WALK_SPEED = hum.WalkSpeed
		DEFAULT_JUMP_POWER = hum.JumpPower
		DEFAULT_JUMP_HEIGHT = hum.JumpHeight
	end
end)

makeDraggable(TopBar, MainFrame)
makeDraggable(FloatingIcon, FloatingIcon, function()
	setHubVisible(true)
end)
makeDraggable(MobileLockButton, MobileLockButton)

-- ลูปฟิสิกส์และตัวละคร (Heartbeat)
safeConnect(RunService.Heartbeat, function(dt)
	if isDestroyed then return end
	pcall(function()
		local hum = getCurrentHumanoid()
		if not hum then return end

		if Config.WalkSpeedEnabled then
			if hum.WalkSpeed ~= Config.WalkSpeedValue then
				hum.WalkSpeed = Config.WalkSpeedValue
			end
		end

		if Config.JumpEnabled then
			applyJumpPowerNow()
		end

		if Config.CFrameSpeedEnabled then
			local hrp = getCurrentRootPart()
			if hrp then
				local moveDir = hum.MoveDirection
				if moveDir.Magnitude > 0.01 then
					local stepDelta = math.clamp(dt or (1 / 60), 0, 0.1)
					local boostDist = Config.CFrameSpeedValue * 12 * stepDelta
					hrp.CFrame = hrp.CFrame + (moveDir * boostDist)
				end
			end
		end

		if Config.NoclipEnabled then
			applyNoclipState(true)
		end
	end)
end)

-- ลูปภาพ, FOV, ESP และ Aimbot (RenderStepped)
safeConnect(RunService.RenderStepped, function()
	if isDestroyed then return end
	local camera = Workspace.CurrentCamera
	if not camera then return end

	pcall(function()
		updateFovVisual(camera)
	end)

	pcall(function()
		updateEsp(camera)
	end)

	if not Config.AimbotEnabled then return end
	if Config.MobileLockButtonEnabled and not Config.MobileLockActive then
		return
	end

	pcall(function()
		local targetPart = getClosestTargetInFov(camera)
		if targetPart and targetPart:IsA("BasePart") then
			local eyePos = camera.CFrame.Position
			local deltaVec = targetPart.Position - eyePos
			if deltaVec.Magnitude > 0.1 then
				local targetCf = CFrame.new(eyePos, targetPart.Position)
				local alpha = math.clamp(Config.Smoothness, 0.05, 1)
				camera.CFrame = camera.CFrame:Lerp(targetCf, alpha)
			end
		end
	end)
end)
