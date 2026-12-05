-- [[ CHAMBERED DUELS - DELTA X ANDROID ADVANCED FULL SCRIPT (V2) ]]
-- อัปเกรดจากเวอร์ชันแรก: เพิ่มระบบขั้นสูงครบทุกหมวด, ป้องกัน Error ตอน Respawn, จัดการ Drawing Memory 100%
-- ออกแบบมาให้ทำงานลื่นไหลบนมือถือ Android กับ Delta X โดยไม่ตัดทอนโค้ดสำคัญ

-- ============================================================================
-- [ส่วนที่ 1: ระบบตั้งค่ากลางและพื้นฐาน (CORE & CONFIG)]
-- ============================================================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

if not getgenv().Config then
    getgenv().Config = {}
end

local Config = getgenv().Config

local DefaultConfig = {
    -- Aimbot & Target Assist Settings
    AimbotEnabled = false,
    MobileAimLockEnabled = false,
    AimLockActive = false,
    TargetPartName = "Head", -- "Head" หรือ "HumanoidRootPart"
    TargetPriorityMode = "FOV", -- "FOV" หรือ "Distance"
    FOVRadius = 140, -- 50 - 300
    Smoothness = 0.25, -- 0.1 - 1.0
    PredictionEnabled = false,
    PredictionFactor = 0.12, -- 0.00 - 0.50
    StickyTargetEnabled = true,
    WallCheck = true,
    TeamCheckAimbot = true,
    ShowTargetIndicator = true,

    -- ESP Settings (Drawing API)
    ESPEnabled = false,
    ESPBox = true,
    ESPTracers = false,
    ESPDistance = true,
    ESPName = true,
    ESPHealthBar = true,
    ESPHeadDot = false,
    ESPSkeleton = false,
    TeamCheckESP = true,
    ESPMaxDistanceMeters = 250, -- 20 - 500 เมตร (1 เมตร = 3.5 studs)

    -- Movement Settings
    WalkSpeedEnabled = false,
    WalkSpeedValue = 28, -- 16 - 150
    CFrameSpeedEnabled = false,
    CFrameSpeedPower = 2, -- 1 - 10
    JumpEnabled = false,
    JumpValue = 75, -- 50 - 250
    InfiniteJump = false,
    NoclipEnabled = false,
    AntiFallDamageAssist = false,
    AutoBunnyHop = false,
    SavedCheckpointCFrame = nil,
    ShowCheckpointMarker = true
}

for k, v in pairs(DefaultConfig) do
    if Config[k] == nil then
        Config[k] = v
    end
end

local OriginalMovement = {
    WalkSpeed = 16,
    JumpPower = 50,
    JumpHeight = 7.2,
    UseJumpPower = true,
    Gravity = Workspace.Gravity
}

-- ฟังก์ชันช่วยตรวจสอบความปลอดภัยของ Character / Humanoid / RootPart
local function getCharacterRig(plr)
    local targetPlayer = plr or LocalPlayer
    if not targetPlayer then
        return nil, nil, nil
    end
    local char = targetPlayer.Character
    if not char or not char.Parent then
        return nil, nil, nil
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root then
        return nil, nil, nil
    end
    return char, hum, root
end

local function isAliveRig(plr)
    local char, hum, root = getCharacterRig(plr)
    return (char ~= nil and hum ~= nil and root ~= nil and hum.Health > 0), char, hum, root
end

local function captureOriginalMovement(char)
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        OriginalMovement.UseJumpPower = hum.UseJumpPower
        OriginalMovement.WalkSpeed = hum.WalkSpeed > 0 and hum.WalkSpeed or 16
        if hum.UseJumpPower then
            OriginalMovement.JumpPower = hum.JumpPower > 0 and hum.JumpPower or 50
        else
            OriginalMovement.JumpHeight = hum.JumpHeight > 0 and hum.JumpHeight or 7.2
        end
    end
end

if LocalPlayer.Character then
    pcall(captureOriginalMovement, LocalPlayer.Character)
end

-- ฟังก์ชันสร้าง UI ด้วย Instance.new เพียวๆ รองรับ CoreGui และ Fallback ไป PlayerGui
local function createParentGui()
    local guiName = "ChamberedDuels_DeltaX_UI_V2"
    local okCore, coreChild = pcall(function()
        return CoreGui:FindFirstChild(guiName)
    end)
    if okCore and coreChild then
        pcall(function() coreChild:Destroy() end)
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if playerGui then
        local oldPlrGui = playerGui:FindFirstChild(guiName)
        if oldPlrGui then
            pcall(function() oldPlrGui:Destroy() end)
        end
    end

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = guiName
    screenGui.ResetOnSpawn = false
    screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screenGui.DisplayOrder = 999

    local mountedToCore = false
    local okMount = pcall(function()
        screenGui.Parent = CoreGui
        local _ = CoreGui:FindFirstChild(guiName)
        mountedToCore = true
    end)

    if not okMount or not mountedToCore then
        local fallbackGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5)
        if fallbackGui then
            screenGui.Parent = fallbackGui
        end
    end

    return screenGui
end

local MainGui = createParentGui()

-- ระบบแจ้งเตือนขนาดเล็กมุมจอ (Toast Notification) สำหรับยืนยันการกดปุ่มบนมือถือ
local ToastLabel = Instance.new("TextLabel")
ToastLabel.Name = "ToastBanner"
ToastLabel.Size = UDim2.new(0, 230, 0, 26)
ToastLabel.Position = UDim2.new(0.5, -115, 0.04, 0)
ToastLabel.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
ToastLabel.BackgroundTransparency = 0.12
ToastLabel.Text = ""
ToastLabel.TextColor3 = Color3.fromRGB(145, 225, 255)
ToastLabel.TextSize = 11
ToastLabel.Font = Enum.Font.GothamBold
ToastLabel.Visible = false
ToastLabel.Parent = MainGui

local ToastCorner = Instance.new("UICorner")
ToastCorner.CornerRadius = UDim.new(0, 7)
ToastCorner.Parent = ToastLabel

local ToastStroke = Instance.new("UIStroke")
ToastStroke.Color = Color3.fromRGB(80, 130, 210)
ToastStroke.Thickness = 1
ToastStroke.Parent = ToastLabel

local toastToken = 0
local function notifyToast(messageText)
    toastToken += 1
    local currentToken = toastToken
    ToastLabel.Text = messageText
    ToastLabel.Visible = true
    task.delay(1.8, function()
        if toastToken == currentToken and ToastLabel then
            ToastLabel.Visible = false
        end
    end)
end

-- ฟังก์ชันทำให้ Frame ลากย้ายตำแหน่งได้ลื่นไหลทั้งทัชสกรีนมือถือและเมาส์
local function makeDraggable(dragHandle, targetFrame)
    local dragging = false
    local dragInput = nil
    local dragStart = nil
    local startPos = nil

    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = targetFrame.Position
            dragInput = input

            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement then
            dragInput = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end)
end

-- หน้าต่างหลักขนาดเหมาะกับมือถือ Android + Delta X
local WindowFrame = Instance.new("Frame")
WindowFrame.Name = "MainWindow"
WindowFrame.Size = UDim2.new(0, 356, 0, 282)
WindowFrame.Position = UDim2.new(0.5, -178, 0.13, 0)
WindowFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
WindowFrame.BorderSizePixel = 0
WindowFrame.Active = true
WindowFrame.Parent = MainGui

local WindowCorner = Instance.new("UICorner")
WindowCorner.CornerRadius = UDim.new(0, 10)
WindowCorner.Parent = WindowFrame

local WindowStroke = Instance.new("UIStroke")
WindowStroke.Color = Color3.fromRGB(65, 72, 92)
WindowStroke.Thickness = 1.5
WindowStroke.Parent = WindowFrame

local TopBar = Instance.new("Frame")
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 36)
TopBar.Position = UDim2.new(0, 0, 0, 0)
TopBar.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
TopBar.BorderSizePixel = 0
TopBar.Parent = WindowFrame

local TopBarCorner = Instance.new("UICorner")
TopBarCorner.CornerRadius = UDim.new(0, 10)
TopBarCorner.Parent = TopBar

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Name = "TitleLabel"
TitleLabel.Size = UDim2.new(1, -96, 1, 0)
TitleLabel.Position = UDim2.new(0, 12, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Text = "CHAMBERED DUELS | DELTA X PRO"
TitleLabel.TextColor3 = Color3.fromRGB(240, 244, 255)
TitleLabel.TextSize = 12
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TopBar

local CollapseButton = Instance.new("TextButton")
CollapseButton.Name = "CollapseButton"
CollapseButton.Size = UDim2.new(0, 32, 0, 24)
CollapseButton.Position = UDim2.new(1, -72, 0.5, -12)
CollapseButton.BackgroundColor3 = Color3.fromRGB(52, 58, 76)
CollapseButton.Text = "-"
CollapseButton.TextColor3 = Color3.fromRGB(255, 255, 255)
CollapseButton.TextSize = 16
CollapseButton.Font = Enum.Font.GothamBold
CollapseButton.Parent = TopBar

local CollapseCorner = Instance.new("UICorner")
CollapseCorner.CornerRadius = UDim.new(0, 6)
CollapseCorner.Parent = CollapseButton

local HideButton = Instance.new("TextButton")
HideButton.Name = "HideButton"
HideButton.Size = UDim2.new(0, 32, 0, 24)
HideButton.Position = UDim2.new(1, -36, 0.5, -12)
HideButton.BackgroundColor3 = Color3.fromRGB(150, 48, 56)
HideButton.Text = "X"
HideButton.TextColor3 = Color3.fromRGB(255, 255, 255)
HideButton.TextSize = 13
HideButton.Font = Enum.Font.GothamBold
HideButton.Parent = TopBar

local HideCorner = Instance.new("UICorner")
HideCorner.CornerRadius = UDim.new(0, 6)
HideCorner.Parent = HideButton

local ReopenButton = Instance.new("TextButton")
ReopenButton.Name = "ReopenButton"
ReopenButton.Size = UDim2.new(0, 102, 0, 32)
ReopenButton.Position = UDim2.new(0, 14, 0.5, -16)
ReopenButton.BackgroundColor3 = Color3.fromRGB(32, 36, 48)
ReopenButton.Text = "OPEN MENU"
ReopenButton.TextColor3 = Color3.fromRGB(120, 200, 255)
ReopenButton.TextSize = 11
ReopenButton.Font = Enum.Font.GothamBold
ReopenButton.Visible = false
ReopenButton.Parent = MainGui

local ReopenCorner = Instance.new("UICorner")
ReopenCorner.CornerRadius = UDim.new(0, 8)
ReopenCorner.Parent = ReopenButton

local ReopenStroke = Instance.new("UIStroke")
ReopenStroke.Color = Color3.fromRGB(90, 140, 220)
ReopenStroke.Thickness = 1.2
ReopenStroke.Parent = ReopenButton

makeDraggable(TopBar, WindowFrame)
makeDraggable(ReopenButton, ReopenButton)

-- แถบแท็บเมนูหลัก 3 แท็บ: [Aimbot], [ESP], [Speed & Jump]
local TabBar = Instance.new("Frame")
TabBar.Name = "TabBar"
TabBar.Size = UDim2.new(1, -16, 0, 30)
TabBar.Position = UDim2.new(0, 8, 0, 42)
TabBar.BackgroundColor3 = Color3.fromRGB(26, 29, 38)
TabBar.BorderSizePixel = 0
TabBar.Parent = WindowFrame

local TabBarCorner = Instance.new("UICorner")
TabBarCorner.CornerRadius = UDim.new(0, 8)
TabBarCorner.Parent = TabBar

local TabLayout = Instance.new("UIListLayout")
TabLayout.FillDirection = Enum.FillDirection.Horizontal
TabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
TabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
TabLayout.Padding = UDim.new(0, 6)
TabLayout.Parent = TabBar

local ContentContainer = Instance.new("Frame")
ContentContainer.Name = "ContentContainer"
ContentContainer.Size = UDim2.new(1, -16, 1, -80)
ContentContainer.Position = UDim2.new(0, 8, 0, 76)
ContentContainer.BackgroundTransparency = 1
ContentContainer.Parent = WindowFrame

local Tabs = {}
local Pages = {}

local function createTabPage(tabName, tabOrder)
    local tabBtn = Instance.new("TextButton")
    tabBtn.Name = tabName .. "Tab"
    tabBtn.Size = UDim2.new(0.32, -2, 0, 24)
    tabBtn.LayoutOrder = tabOrder
    tabBtn.BackgroundColor3 = Color3.fromRGB(38, 42, 55)
    tabBtn.Text = tabName
    tabBtn.TextColor3 = Color3.fromRGB(185, 192, 210)
    tabBtn.TextSize = 11
    tabBtn.Font = Enum.Font.GothamBold
    tabBtn.Parent = TabBar

    local btnCorner = Instance.new("UICorner")
    btnCorner.CornerRadius = UDim.new(0, 6)
    btnCorner.Parent = tabBtn

    local page = Instance.new("ScrollingFrame")
    page.Name = tabName .. "Page"
    page.Size = UDim2.new(1, 0, 1, 0)
    page.Position = UDim2.new(0, 0, 0, 0)
    page.BackgroundTransparency = 1
    page.ScrollBarThickness = 4
    page.ScrollBarImageColor3 = Color3.fromRGB(100, 115, 145)
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.Parent = ContentContainer

    local listLayout = Instance.new("UIListLayout")
    listLayout.FillDirection = Enum.FillDirection.Vertical
    listLayout.Padding = UDim.new(0, 6)
    listLayout.SortOrder = Enum.SortOrder.LayoutOrder
    listLayout.Parent = page

    local pad = Instance.new("UIPadding")
    pad.PaddingTop = UDim.new(0, 2)
    pad.PaddingBottom = UDim.new(0, 10)
    pad.PaddingLeft = UDim.new(0, 2)
    pad.PaddingRight = UDim.new(0, 6)
    pad.Parent = page

    Tabs[tabName] = tabBtn
    Pages[tabName] = page
    return page
end

local function switchTab(activeName)
    for name, btn in pairs(Tabs) do
        local isSelected = (name == activeName)
        btn.BackgroundColor3 = isSelected and Color3.fromRGB(68, 118, 215) or Color3.fromRGB(38, 42, 55)
        btn.TextColor3 = isSelected and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(185, 192, 210)
        if Pages[name] then
            Pages[name].Visible = isSelected
        end
    end
end

local AimbotPage = createTabPage("Aimbot", 1)
local ESPPage = createTabPage("ESP", 2)
local MovePage = createTabPage("Speed & Jump", 3)

for name, btn in pairs(Tabs) do
    btn.MouseButton1Click:Connect(function()
        switchTab(name)
    end)
end
switchTab("Aimbot")

local isCollapsed = false
CollapseButton.MouseButton1Click:Connect(function()
    isCollapsed = not isCollapsed
    if isCollapsed then
        TabBar.Visible = false
        ContentContainer.Visible = false
        WindowFrame.Size = UDim2.new(0, 356, 0, 36)
        CollapseButton.Text = "+"
    else
        WindowFrame.Size = UDim2.new(0, 356, 0, 282)
        TabBar.Visible = true
        ContentContainer.Visible = true
        CollapseButton.Text = "-"
    end
end)

HideButton.MouseButton1Click:Connect(function()
    WindowFrame.Visible = false
    ReopenButton.Visible = true
end)

ReopenButton.MouseButton1Click:Connect(function()
    WindowFrame.Visible = true
    ReopenButton.Visible = false
end)

-- ตัวช่วยสร้างหัวข้อย่อย, Toggle, ปุ่มสั่งการ และ Stepper (+/-)
local controlOrderCounter = 0
local function nextOrder()
    controlOrderCounter += 1
    return controlOrderCounter
end

local function createSectionHeader(parent, titleText)
    local hdr = Instance.new("TextLabel")
    hdr.Name = "Section_" .. titleText
    hdr.Size = UDim2.new(1, 0, 0, 20)
    hdr.LayoutOrder = nextOrder()
    hdr.BackgroundTransparency = 1
    hdr.Text = titleText
    hdr.TextColor3 = Color3.fromRGB(130, 185, 255)
    hdr.TextSize = 11
    hdr.Font = Enum.Font.GothamBold
    hdr.TextXAlignment = Enum.TextXAlignment.Left
    hdr.Parent = parent
    return hdr
end

local function createToggleRow(parent, labelText, initialState, onChanged)
    local row = Instance.new("Frame")
    row.Name = "Toggle_" .. labelText
    row.Size = UDim2.new(1, 0, 0, 32)
    row.LayoutOrder = nextOrder()
    row.BackgroundColor3 = Color3.fromRGB(29, 33, 43)
    row.BorderSizePixel = 0
    row.Parent = parent

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = row

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -68, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(230, 235, 248)
    lbl.TextSize = 11
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.Parent = row

    local state = initialState and true or false
    local toggleBtn = Instance.new("TextButton")
    toggleBtn.Size = UDim2.new(0, 52, 0, 22)
    toggleBtn.Position = UDim2.new(1, -60, 0.5, -11)
    toggleBtn.BackgroundColor3 = state and Color3.fromRGB(46, 165, 105) or Color3.fromRGB(72, 78, 96)
    toggleBtn.Text = state and "ON" or "OFF"
    toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    toggleBtn.TextSize = 10
    toggleBtn.Font = Enum.Font.GothamBold
    toggleBtn.Parent = row

    local tCorner = Instance.new("UICorner")
    tCorner.CornerRadius = UDim.new(0, 6)
    tCorner.Parent = toggleBtn

    local function setVisual(newState)
        state = newState and true or false
        toggleBtn.BackgroundColor3 = state and Color3.fromRGB(46, 165, 105) or Color3.fromRGB(72, 78, 96)
        toggleBtn.Text = state and "ON" or "OFF"
    end

    toggleBtn.MouseButton1Click:Connect(function()
        setVisual(not state)
        if onChanged then
            pcall(onChanged, state)
        end
    end)

    return row, setVisual
end

local function createActionRow(parent, labelText, buttonText, accentColor, onClick)
    local row = Instance.new("Frame")
    row.Name = "Action_" .. labelText
    row.Size = UDim2.new(1, 0, 0, 32)
    row.LayoutOrder = nextOrder()
    row.BackgroundColor3 = Color3.fromRGB(29, 33, 43)
    row.BorderSizePixel = 0
    row.Parent = parent

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = row

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.52, -8, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(230, 235, 248)
    lbl.TextSize = 11
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.Parent = row

    local actBtn = Instance.new("TextButton")
    actBtn.Size = UDim2.new(0.46, -4, 0, 22)
    actBtn.Position = UDim2.new(0.53, 0, 0.5, -11)
    actBtn.BackgroundColor3 = accentColor or Color3.fromRGB(64, 105, 195)
    actBtn.Text = buttonText
    actBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    actBtn.TextSize = 10
    actBtn.Font = Enum.Font.GothamBold
    actBtn.TextTruncate = Enum.TextTruncate.AtEnd
    actBtn.Parent = row

    local aCorner = Instance.new("UICorner")
    aCorner.CornerRadius = UDim.new(0, 6)
    aCorner.Parent = actBtn

    actBtn.MouseButton1Click:Connect(function()
        if onClick then
            pcall(onClick, actBtn)
        end
    end)

    return row, actBtn
end

local function createStepperRow(parent, labelText, minVal, maxVal, stepVal, decimals, initialVal, onChanged)
    local row = Instance.new("Frame")
    row.Name = "Stepper_" .. labelText
    row.Size = UDim2.new(1, 0, 0, 32)
    row.LayoutOrder = nextOrder()
    row.BackgroundColor3 = Color3.fromRGB(29, 33, 43)
    row.BorderSizePixel = 0
    row.Parent = parent

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = row

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.45, -6, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(230, 235, 248)
    lbl.TextSize = 11
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.Parent = row

    local currentVal = tonumber(initialVal) or minVal
    local factor = 10 ^ (decimals or 0)

    local function roundValue(num)
        local clamped = math.clamp(num, minVal, maxVal)
        return math.round(clamped * factor) / factor
    end

    local function formatValue(num)
        if decimals and decimals > 0 then
            return string.format("%." .. tostring(decimals) .. "f", num)
        end
        return tostring(math.round(num))
    end

    currentVal = roundValue(currentVal)

    local minusBtn = Instance.new("TextButton")
    minusBtn.Size = UDim2.new(0, 26, 0, 22)
    minusBtn.Position = UDim2.new(1, -106, 0.5, -11)
    minusBtn.BackgroundColor3 = Color3.fromRGB(58, 64, 84)
    minusBtn.Text = "-"
    minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    minusBtn.TextSize = 14
    minusBtn.Font = Enum.Font.GothamBold
    minusBtn.Parent = row

    local mCorner = Instance.new("UICorner")
    mCorner.CornerRadius = UDim.new(0, 6)
    mCorner.Parent = minusBtn

    local valLabel = Instance.new("TextLabel")
    valLabel.Size = UDim2.new(0, 46, 0, 22)
    valLabel.Position = UDim2.new(1, -77, 0.5, -11)
    valLabel.BackgroundColor3 = Color3.fromRGB(20, 23, 31)
    valLabel.Text = formatValue(currentVal)
    valLabel.TextColor3 = Color3.fromRGB(130, 210, 255)
    valLabel.TextSize = 10
    valLabel.Font = Enum.Font.GothamBold
    valLabel.Parent = row

    local vCorner = Instance.new("UICorner")
    vCorner.CornerRadius = UDim.new(0, 6)
    vCorner.Parent = valLabel

    local plusBtn = Instance.new("TextButton")
    plusBtn.Size = UDim2.new(0, 26, 0, 22)
    plusBtn.Position = UDim2.new(1, -28, 0.5, -11)
    plusBtn.BackgroundColor3 = Color3.fromRGB(58, 64, 84)
    plusBtn.Text = "+"
    plusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    plusBtn.TextSize = 14
    plusBtn.Font = Enum.Font.GothamBold
    plusBtn.Parent = row

    local pCorner = Instance.new("UICorner")
    pCorner.CornerRadius = UDim.new(0, 6)
    pCorner.Parent = plusBtn

    local function setValue(newVal, triggerCallback)
        currentVal = roundValue(newVal)
        valLabel.Text = formatValue(currentVal)
        if triggerCallback and onChanged then
            pcall(onChanged, currentVal)
        end
    end

    minusBtn.MouseButton1Click:Connect(function()
        setValue(currentVal - stepVal, true)
    end)

    plusBtn.MouseButton1Click:Connect(function()
        setValue(currentVal + stepVal, true)
    end)

    return row, setValue
end

-- ============================================================================
-- [ส่วนที่ 2: หมวดหมู่เมนู [AIMBOT] และฟังก์ชันย่อยขั้นสูง]
-- ============================================================================

-- ปุ่มล็อกเป้าลอยบนหน้าจอสำหรับผู้เล่นมือถือ Delta X (ลากย้ายได้ + กดสลับล็อกเป้า)
local MobileLockBtn = Instance.new("TextButton")
MobileLockBtn.Name = "MobileAimLockButton"
MobileLockBtn.Size = UDim2.new(0, 66, 0, 66)
MobileLockBtn.Position = UDim2.new(0.78, 0, 0.58, 0)
MobileLockBtn.BackgroundColor3 = Color3.fromRGB(36, 40, 54)
MobileLockBtn.BackgroundTransparency = 0.15
MobileLockBtn.Text = "LOCK\nOFF"
MobileLockBtn.TextColor3 = Color3.fromRGB(220, 225, 240)
MobileLockBtn.TextSize = 11
MobileLockBtn.Font = Enum.Font.GothamBold
MobileLockBtn.Visible = false
MobileLockBtn.Parent = MainGui

local MobileLockCorner = Instance.new("UICorner")
MobileLockCorner.CornerRadius = UDim.new(1, 0)
MobileLockCorner.Parent = MobileLockBtn

local MobileLockStroke = Instance.new("UIStroke")
MobileLockStroke.Color = Color3.fromRGB(115, 165, 255)
MobileLockStroke.Thickness = 2
MobileLockStroke.Parent = MobileLockBtn

makeDraggable(MobileLockBtn, MobileLockBtn)

local function refreshMobileLockVisual()
    if Config.AimLockActive then
        MobileLockBtn.BackgroundColor3 = Color3.fromRGB(210, 65, 75)
        MobileLockBtn.Text = "LOCK\nON"
        MobileLockBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    else
        MobileLockBtn.BackgroundColor3 = Color3.fromRGB(36, 40, 54)
        MobileLockBtn.Text = "LOCK\nOFF"
        MobileLockBtn.TextColor3 = Color3.fromRGB(220, 225, 240)
    end
end

MobileLockBtn.MouseButton1Click:Connect(function()
    Config.AimLockActive = not Config.AimLockActive
    refreshMobileLockVisual()
    notifyToast(Config.AimLockActive and "Aim Lock: ON" or "Aim Lock: OFF")
end)

-- วงกลม FOV และจุดชี้เป้าหมายที่ถูกล็อกด้วย Drawing API
local FOVCircle = nil
local TargetMarkerCircle = nil
local TargetSnapLine = nil

local okAimDraw, createdAimDraw = pcall(function()
    local circle = Drawing.new("Circle")
    circle.Visible = false
    circle.Thickness = 1.6
    circle.NumSides = 64
    circle.Filled = false
    circle.Transparency = 0.85
    circle.Color = Color3.fromRGB(110, 195, 255)

    local marker = Drawing.new("Circle")
    marker.Visible = false
    marker.Thickness = 2
    marker.NumSides = 24
    marker.Filled = false
    marker.Radius = 7
    marker.Transparency = 0.95
    marker.Color = Color3.fromRGB(255, 85, 85)

    local snapLine = Drawing.new("Line")
    snapLine.Visible = false
    snapLine.Thickness = 1.4
    snapLine.Transparency = 0.75
    snapLine.Color = Color3.fromRGB(255, 110, 110)

    return {
        Circle = circle,
        Marker = marker,
        SnapLine = snapLine
    }
end)

if okAimDraw and createdAimDraw then
    FOVCircle = createdAimDraw.Circle
    TargetMarkerCircle = createdAimDraw.Marker
    TargetSnapLine = createdAimDraw.SnapLine
end

local function hideAimVisuals()
    if FOVCircle then pcall(function() FOVCircle.Visible = false end) end
    if TargetMarkerCircle then pcall(function() TargetMarkerCircle.Visible = false end) end
    if TargetSnapLine then pcall(function() TargetSnapLine.Visible = false end) end
end

local function isSameTeam(plr)
    if not plr or plr == LocalPlayer then
        return true
    end
    if LocalPlayer.Team ~= nil and plr.Team ~= nil then
        return LocalPlayer.Team == plr.Team
    end
    if LocalPlayer.TeamColor ~= nil and plr.TeamColor ~= nil then
        return LocalPlayer.TeamColor == plr.TeamColor
    end
    return false
end

local function isVisible(originPos, targetPart, targetChar)
    if not Config.WallCheck then
        return true
    end
    local currentCam = Workspace.CurrentCamera
    if not currentCam or not targetPart then
        return false
    end

    local direction = targetPart.Position - originPos
    if direction.Magnitude <= 0.01 then
        return true
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local ignoreList = {}
    if LocalPlayer.Character then
        table.insert(ignoreList, LocalPlayer.Character)
    end
    if currentCam then
        table.insert(ignoreList, currentCam)
    end
    params.FilterDescendantsInstances = ignoreList
    params.IgnoreWater = true

    local result = Workspace:Raycast(originPos, direction, params)
    if not result then
        return true
    end

    if targetChar and result.Instance and result.Instance:IsDescendantOf(targetChar) then
        return true
    end
    return false
end

-- คำนวณจุดเล็งล่วงหน้า (Velocity Prediction) แบบปลอดภัย
local function computeAimPosition(aimPart, targetRoot)
    if not aimPart then
        return nil
    end
    local pos = aimPart.Position
    if Config.PredictionEnabled then
        local vel = Vector3.zero
        if targetRoot and targetRoot:IsA("BasePart") then
            vel = targetRoot.AssemblyLinearVelocity
        elseif aimPart:IsA("BasePart") then
            vel = aimPart.AssemblyLinearVelocity
        end
        local factor = tonumber(Config.PredictionFactor) or 0.12
        pos = pos + (vel * factor)
    end
    return pos
end

local LockedPlayerRef = nil

local function getTargetAimPointForPlayer(plr, currentCam, centerScreen, maxFov)
    if not plr or plr == LocalPlayer or not plr.Parent then
        return nil, nil, nil
    end
    if Config.TeamCheckAimbot and isSameTeam(plr) then
        return nil, nil, nil
    end

    local aliveTarget, targetChar, _, targetRoot = isAliveRig(plr)
    if not aliveTarget or not targetChar or not targetRoot then
        return nil, nil, nil
    end

    local aimPart = targetChar:FindFirstChild(Config.TargetPartName)
        or targetChar:FindFirstChild("Head")
        or targetChar:FindFirstChild("HumanoidRootPart")

    if not aimPart or not aimPart:IsA("BasePart") then
        return nil, nil, nil
    end

    local predictedWorldPos = computeAimPosition(aimPart, targetRoot)
    local screenPos, onScreen = currentCam:WorldToViewportPoint(predictedWorldPos)
    if not onScreen or screenPos.Z <= 0 then
        return nil, nil, nil
    end

    local screenPoint = Vector2.new(screenPos.X, screenPos.Y)
    local distFromCenter = (screenPoint - centerScreen).Magnitude
    if distFromCenter > maxFov then
        return nil, nil, nil
    end

    if not isVisible(currentCam.CFrame.Position, aimPart, targetChar) then
        return nil, nil, nil
    end

    local aliveLocal, _, _, localRoot = isAliveRig(LocalPlayer)
    local worldDist = localRoot and (targetRoot.Position - localRoot.Position).Magnitude or 9999

    return predictedWorldPos, screenPoint, distFromCenter, worldDist
end

local function getBestTargetInFOV()
    local currentCam = Workspace.CurrentCamera
    if not currentCam then
        return nil, nil, nil
    end

    local aliveLocal, _, _, localRoot = isAliveRig(LocalPlayer)
    if not aliveLocal or not localRoot then
        LockedPlayerRef = nil
        return nil, nil, nil
    end

    local viewportSize = currentCam.ViewportSize
    local centerScreen = Vector2.new(viewportSize.X * 0.5, viewportSize.Y * 0.5)
    local maxFov = tonumber(Config.FOVRadius) or 140

    -- ลองรักษาเป้าหมายเดิมก่อนหากเปิด Sticky Target และเป้าหมายยังอยู่ในเงื่อนไข
    if Config.StickyTargetEnabled and LockedPlayerRef then
        local stickyWorld, stickyScreen = getTargetAimPointForPlayer(LockedPlayerRef, currentCam, centerScreen, maxFov * 1.15)
        if stickyWorld and stickyScreen then
            return stickyWorld, stickyScreen, LockedPlayerRef
        else
            LockedPlayerRef = nil
        end
    end

    local bestScore = math.huge
    local bestWorldPos = nil
    local bestScreenPos = nil
    local bestPlayer = nil

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local worldPos, screenPos, fovDist, worldDist = getTargetAimPointForPlayer(plr, currentCam, centerScreen, maxFov)
            if worldPos and screenPos then
                local metric = (Config.TargetPriorityMode == "Distance") and worldDist or fovDist
                if metric < bestScore then
                    bestScore = metric
                    bestWorldPos = worldPos
                    bestScreenPos = screenPos
                    bestPlayer = plr
                end
            end
        end
    end

    LockedPlayerRef = bestPlayer
    return bestWorldPos, bestScreenPos, bestPlayer
end

Players.PlayerRemoving:Connect(function(plr)
    if LockedPlayerRef == plr then
        LockedPlayerRef = nil
    end
end)

-- เพิ่ม UI controls ในแท็บ [Aimbot]
createSectionHeader(AimbotPage, "AIMBOT CORE")
createToggleRow(AimbotPage, "Enable Aimbot", Config.AimbotEnabled, function(val)
    Config.AimbotEnabled = val
    if not val then
        Config.AimLockActive = false
        LockedPlayerRef = nil
        refreshMobileLockVisual()
        hideAimVisuals()
    end
end)

createToggleRow(AimbotPage, "Mobile Aim Lock Button", Config.MobileAimLockEnabled, function(val)
    Config.MobileAimLockEnabled = val
    MobileLockBtn.Visible = val
    if not val then
        Config.AimLockActive = false
        refreshMobileLockVisual()
    end
end)

createActionRow(AimbotPage, "Target Part", Config.TargetPartName, Color3.fromRGB(64, 105, 195), function(btn)
    Config.TargetPartName = (Config.TargetPartName == "Head") and "HumanoidRootPart" or "Head"
    btn.Text = Config.TargetPartName
    notifyToast("Target Part: " .. Config.TargetPartName)
end)

createActionRow(AimbotPage, "Priority Mode", Config.TargetPriorityMode, Color3.fromRGB(78, 92, 165), function(btn)
    Config.TargetPriorityMode = (Config.TargetPriorityMode == "FOV") and "Distance" or "FOV"
    btn.Text = Config.TargetPriorityMode
    notifyToast("Priority: " .. Config.TargetPriorityMode)
end)

createStepperRow(AimbotPage, "FOV Size", 50, 300, 10, 0, Config.FOVRadius, function(val)
    Config.FOVRadius = val
end)

createStepperRow(AimbotPage, "Smoothness", 0.1, 1.0, 0.05, 2, Config.Smoothness, function(val)
    Config.Smoothness = val
end)

createSectionHeader(AimbotPage, "PREDICTION & CHECKS")
createToggleRow(AimbotPage, "Velocity Prediction", Config.PredictionEnabled, function(val)
    Config.PredictionEnabled = val
end)

createStepperRow(AimbotPage, "Prediction Factor", 0.0, 0.5, 0.02, 2, Config.PredictionFactor, function(val)
    Config.PredictionFactor = val
end)

createToggleRow(AimbotPage, "Sticky Target", Config.StickyTargetEnabled, function(val)
    Config.StickyTargetEnabled = val
    if not val then
        LockedPlayerRef = nil
    end
end)

createToggleRow(AimbotPage, "Wall Check (Raycast)", Config.WallCheck, function(val)
    Config.WallCheck = val
end)

createToggleRow(AimbotPage, "Team Check", Config.TeamCheckAimbot, function(val)
    Config.TeamCheckAimbot = val
end)

createToggleRow(AimbotPage, "Target Marker & Line", Config.ShowTargetIndicator, function(val)
    Config.ShowTargetIndicator = val
    if not val then
        if TargetMarkerCircle then pcall(function() TargetMarkerCircle.Visible = false end) end
        if TargetSnapLine then pcall(function() TargetSnapLine.Visible = false end) end
    end
end)

-- ============================================================================
-- [ส่วนที่ 3: หมวดหมู่เมนู [ESP] และฟังก์ชันย่อยขั้นสูง (DRAWING API)]
-- ============================================================================

local ESPObjects = {}

local function createPlayerESPSet()
    local ok, espSet = pcall(function()
        local box = Drawing.new("Square")
        box.Visible = false
        box.Thickness = 1.5
        box.Filled = false
        box.Transparency = 1
        box.Color = Color3.fromRGB(255, 95, 95)

        local tracer = Drawing.new("Line")
        tracer.Visible = false
        tracer.Thickness = 1.2
        tracer.Transparency = 0.9
        tracer.Color = Color3.fromRGB(255, 195, 80)

        local nameText = Drawing.new("Text")
        nameText.Visible = false
        nameText.Size = 13
        nameText.Center = true
        nameText.Outline = true
        nameText.Transparency = 1
        nameText.Color = Color3.fromRGB(255, 255, 255)

        local distText = Drawing.new("Text")
        distText.Visible = false
        distText.Size = 12
        distText.Center = true
        distText.Outline = true
        distText.Transparency = 1
        distText.Color = Color3.fromRGB(145, 225, 255)

        local hpBg = Drawing.new("Line")
        hpBg.Visible = false
        hpBg.Thickness = 4
        hpBg.Transparency = 0.85
        hpBg.Color = Color3.fromRGB(20, 20, 25)

        local hpBar = Drawing.new("Line")
        hpBar.Visible = false
        hpBar.Thickness = 2.5
        hpBar.Transparency = 1
        hpBar.Color = Color3.fromRGB(65, 220, 115)

        local headDot = Drawing.new("Circle")
        headDot.Visible = false
        headDot.Thickness = 1.5
        headDot.Filled = true
        headDot.Radius = 3.5
        headDot.Transparency = 0.95
        headDot.Color = Color3.fromRGB(255, 120, 120)

        -- โครงเส้น Skeleton แบบปลอดภัย (รองรับทั้ง R15 และ R6)
        local skelLines = {}
        for i = 1, 6 do
            local ln = Drawing.new("Line")
            ln.Visible = false
            ln.Thickness = 1.3
            ln.Transparency = 0.85
            ln.Color = Color3.fromRGB(160, 240, 200)
            skelLines[i] = ln
        end

        return {
            Box = box,
            Tracer = tracer,
            NameText = nameText,
            DistText = distText,
            HPBg = hpBg,
            HPBar = hpBar,
            HeadDot = headDot,
            Skeleton = skelLines
        }
    end)
    return ok and espSet or nil
end

local function hideSkeletonLines(skelLines)
    if not skelLines then return end
    for _, ln in ipairs(skelLines) do
        pcall(function()
            ln.Visible = false
        end)
    end
end

local function hideESPSet(espSet)
    if not espSet then return end
    for key, drawingObj in pairs(espSet) do
        if key == "Skeleton" then
            hideSkeletonLines(drawingObj)
        else
            pcall(function()
                drawingObj.Visible = false
            end)
        end
    end
end

local function hideAllESP()
    for _, espSet in pairs(ESPObjects) do
        hideESPSet(espSet)
    end
end

local function removePlayerESP(plr)
    local espSet = ESPObjects[plr]
    if espSet then
        for key, drawingObj in pairs(espSet) do
            if key == "Skeleton" and type(drawingObj) == "table" then
                for _, ln in ipairs(drawingObj) do
                    pcall(function()
                        ln.Visible = false
                        ln:Remove()
                    end)
                end
            else
                pcall(function()
                    drawingObj.Visible = false
                    drawingObj:Remove()
                end)
            end
        end
        ESPObjects[plr] = nil
    end
end

local function ensurePlayerESP(plr)
    if plr == LocalPlayer then return nil end
    if not ESPObjects[plr] then
        ESPObjects[plr] = createPlayerESPSet()
    end
    return ESPObjects[plr]
end

local function drawBoneSegment(lineObj, currentCam, partA, partB)
    if not lineObj or not partA or not partB or not partA:IsA("BasePart") or not partB:IsA("BasePart") then
        if lineObj then pcall(function() lineObj.Visible = false end) end
        return
    end
    local posA, visA = currentCam:WorldToViewportPoint(partA.Position)
    local posB, visB = currentCam:WorldToViewportPoint(partB.Position)
    if visA and visB and posA.Z > 0 and posB.Z > 0 then
        lineObj.From = Vector2.new(posA.X, posA.Y)
        lineObj.To = Vector2.new(posB.X, posB.Y)
        lineObj.Visible = true
    else
        lineObj.Visible = false
    end
end

local function updateCharacterSkeleton(skelLines, currentCam, targetChar, enabled)
    if not skelLines then return end
    if not enabled or not targetChar then
        hideSkeletonLines(skelLines)
        return
    end

    local head = targetChar:FindFirstChild("Head")
    local upperTorso = targetChar:FindFirstChild("UpperTorso") or targetChar:FindFirstChild("Torso")
    local lowerTorso = targetChar:FindFirstChild("LowerTorso") or targetChar:FindFirstChild("Torso")
    local leftArm = targetChar:FindFirstChild("LeftUpperArm") or targetChar:FindFirstChild("Left Arm")
    local rightArm = targetChar:FindFirstChild("RightUpperArm") or targetChar:FindFirstChild("Right Arm")
    local leftLeg = targetChar:FindFirstChild("LeftUpperLeg") or targetChar:FindFirstChild("Left Leg")
    local rightLeg = targetChar:FindFirstChild("RightUpperLeg") or targetChar:FindFirstChild("Right Leg")

    drawBoneSegment(skelLines[1], currentCam, head, upperTorso)
    drawBoneSegment(skelLines[2], currentCam, upperTorso, lowerTorso)
    drawBoneSegment(skelLines[3], currentCam, upperTorso, leftArm)
    drawBoneSegment(skelLines[4], currentCam, upperTorso, rightArm)
    drawBoneSegment(skelLines[5], currentCam, lowerTorso, leftLeg)
    drawBoneSegment(skelLines[6], currentCam, lowerTorso, rightLeg)
end

for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LocalPlayer then
        ensurePlayerESP(plr)
    end
end

Players.PlayerAdded:Connect(function(plr)
    if plr ~= LocalPlayer then
        ensurePlayerESP(plr)
    end
end)

Players.PlayerRemoving:Connect(function(plr)
    removePlayerESP(plr)
end)

-- เพิ่ม UI controls ในแท็บ [ESP]
createSectionHeader(ESPPage, "ESP MASTER & OVERLAYS")
createToggleRow(ESPPage, "Master ESP Switch", Config.ESPEnabled, function(val)
    Config.ESPEnabled = val
    if not val then
        hideAllESP()
    end
end)

createToggleRow(ESPPage, "2D Box", Config.ESPBox, function(val)
    Config.ESPBox = val
end)

createToggleRow(ESPPage, "Tracers", Config.ESPTracers, function(val)
    Config.ESPTracers = val
end)

createToggleRow(ESPPage, "Distance [m]", Config.ESPDistance, function(val)
    Config.ESPDistance = val
end)

createToggleRow(ESPPage, "Player Name", Config.ESPName, function(val)
    Config.ESPName = val
end)

createToggleRow(ESPPage, "Health Bar", Config.ESPHealthBar, function(val)
    Config.ESPHealthBar = val
end)

createSectionHeader(ESPPage, "ADVANCED ESP & FILTERS")
createToggleRow(ESPPage, "Head Dot", Config.ESPHeadDot, function(val)
    Config.ESPHeadDot = val
end)

createToggleRow(ESPPage, "Skeleton (R15 / R6)", Config.ESPSkeleton, function(val)
    Config.ESPSkeleton = val
    if not val then
        for _, espSet in pairs(ESPObjects) do
            hideSkeletonLines(espSet.Skeleton)
        end
    end
end)

createToggleRow(ESPPage, "Team Check", Config.TeamCheckESP, function(val)
    Config.TeamCheckESP = val
end)

createStepperRow(ESPPage, "Max Distance [m]", 20, 500, 20, 0, Config.ESPMaxDistanceMeters, function(val)
    Config.ESPMaxDistanceMeters = val
end)

-- ============================================================================
-- [ส่วนที่ 4: หมวดหมู่เมนู [SPEED & JUMP] และฟังก์ชันย่อยขั้นสูง]
-- ============================================================================

local function applyWalkSpeedToHumanoid(hum)
    if not hum or not hum.Parent then return end
    if Config.WalkSpeedEnabled then
        hum.WalkSpeed = tonumber(Config.WalkSpeedValue) or 28
    else
        hum.WalkSpeed = OriginalMovement.WalkSpeed or 16
    end
end

local function applyJumpToHumanoid(hum)
    if not hum or not hum.Parent then return end
    if Config.JumpEnabled then
        local targetJump = tonumber(Config.JumpValue) or 75
        if hum.UseJumpPower then
            hum.JumpPower = targetJump
        else
            local gravity = Workspace.Gravity > 0 and Workspace.Gravity or 196.2
            local approxHeight = (targetJump * targetJump) / (2 * gravity)
            hum.JumpHeight = math.clamp(approxHeight, 1, 150)
        end
    else
        if hum.UseJumpPower then
            hum.JumpPower = OriginalMovement.JumpPower or 50
        else
            hum.JumpHeight = OriginalMovement.JumpHeight or 7.2
        end
    end
end

UserInputService.JumpRequest:Connect(function()
    if not Config.InfiniteJump then return end
    local alive, _, hum, _ = isAliveRig(LocalPlayer)
    if alive and hum then
        pcall(function()
            hum:ChangeState(Enum.HumanoidStateType.Jumping)
        end)
    end
end)

local NoclipTrackedParts = {}

local function setCharacterNoclipState(char, enableNoclip)
    if not char then return end
    for _, desc in ipairs(char:GetDescendants()) do
        if desc:IsA("BasePart") then
            if enableNoclip then
                if NoclipTrackedParts[desc] == nil then
                    NoclipTrackedParts[desc] = desc.CanCollide
                end
                desc.CanCollide = false
            else
                if NoclipTrackedParts[desc] ~= nil then
                    desc.CanCollide = NoclipTrackedParts[desc]
                    NoclipTrackedParts[desc] = nil
                end
            end
        end
    end
end

-- ระบบบันทึกจุดตำแหน่ง (Checkpoint) และวาร์ปกลับจุดที่บันทึกไว้
local CheckpointPart = nil

local function refreshCheckpointVisual()
    if CheckpointPart and CheckpointPart.Parent then
        CheckpointPart.Transparency = Config.ShowCheckpointMarker and 0.45 or 1
    end
end

local function saveCurrentPositionCheckpoint()
    local alive, _, _, root = isAliveRig(LocalPlayer)
    if not alive or not root then
        notifyToast("Character not ready")
        return
    end
    Config.SavedCheckpointCFrame = root.CFrame

    if not CheckpointPart or not CheckpointPart.Parent then
        local ok, part = pcall(function()
            local p = Instance.new("Part")
            p.Name = "DeltaX_CheckpointMarker"
            p.Size = Vector3.new(2.2, 0.25, 2.2)
            p.Shape = Enum.PartType.Cylinder
            p.Material = Enum.Material.Neon
            p.Color = Color3.fromRGB(90, 185, 255)
            p.Anchored = true
            p.CanCollide = false
            p.CastShadow = false
            p.Parent = Workspace
            return p
        end)
        if ok and part then
            CheckpointPart = part
        end
    end

    if CheckpointPart then
        CheckpointPart.CFrame = root.CFrame * CFrame.new(0, -2.8, 0) * CFrame.Angles(0, 0, math.rad(90))
        refreshCheckpointVisual()
    end
    notifyToast("Saved Checkpoint")
end

local function teleportToSavedCheckpoint()
    if not Config.SavedCheckpointCFrame then
        notifyToast("No checkpoint saved")
        return
    end
    local alive, _, hum, root = isAliveRig(LocalPlayer)
    if not alive or not root then
        notifyToast("Character not ready")
        return
    end
    pcall(function()
        if hum then
            hum.Sit = false
        end
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = Config.SavedCheckpointCFrame + Vector3.new(0, 1.5, 0)
    end)
    notifyToast("Teleported to Checkpoint")
end

local function clearSavedCheckpoint()
    Config.SavedCheckpointCFrame = nil
    if CheckpointPart then
        pcall(function() CheckpointPart:Destroy() end)
        CheckpointPart = nil
    end
    notifyToast("Cleared Checkpoint")
end

local setWalkSpeedToggleUI, setWalkSpeedValUI
local setCFrameSpeedToggleUI, setCFrameSpeedValUI
local setJumpToggleUI, setJumpValUI
local setInfiniteJumpToggleUI, setNoclipToggleUI
local setAntiFallToggleUI, setAutoBhopToggleUI

local function resetAllMovement()
    Config.WalkSpeedEnabled = false
    Config.CFrameSpeedEnabled = false
    Config.JumpEnabled = false
    Config.InfiniteJump = false
    Config.NoclipEnabled = false
    Config.AntiFallDamageAssist = false
    Config.AutoBunnyHop = false

    if setWalkSpeedToggleUI then setWalkSpeedToggleUI(false) end
    if setCFrameSpeedToggleUI then setCFrameSpeedToggleUI(false) end
    if setJumpToggleUI then setJumpToggleUI(false) end
    if setInfiniteJumpToggleUI then setInfiniteJumpToggleUI(false) end
    if setNoclipToggleUI then setNoclipToggleUI(false) end
    if setAntiFallToggleUI then setAntiFallToggleUI(false) end
    if setAutoBhopToggleUI then setAutoBhopToggleUI(false) end

    local _, char, hum, _ = getCharacterRig(LocalPlayer)
    if char then
        pcall(setCharacterNoclipState, char, false)
    end
    if hum then
        pcall(function()
            hum.WalkSpeed = OriginalMovement.WalkSpeed or 16
            if hum.UseJumpPower then
                hum.JumpPower = OriginalMovement.JumpPower or 50
            else
                hum.JumpHeight = OriginalMovement.JumpHeight or 7.2
            end
        end)
    end
    notifyToast("Reset All Movement")
end

LocalPlayer.CharacterAdded:Connect(function(newChar)
    table.clear(NoclipTrackedParts)
    pcall(captureOriginalMovement, newChar)
    task.spawn(function()
        local hum = newChar:WaitForChild("Humanoid", 5)
        local root = newChar:WaitForChild("HumanoidRootPart", 5)
        if hum and root then
            pcall(applyWalkSpeedToHumanoid, hum)
            pcall(applyJumpToHumanoid, hum)
            if Config.NoclipEnabled then
                pcall(setCharacterNoclipState, newChar, true)
            end
        end
    end)
end)

-- เพิ่ม UI controls ในแท็บ [Speed & Jump]
createSectionHeader(MovePage, "SPEED & JUMP CONTROLS")
_, setWalkSpeedToggleUI = createToggleRow(MovePage, "Enable WalkSpeed", Config.WalkSpeedEnabled, function(val)
    Config.WalkSpeedEnabled = val
    local _, _, hum, _ = getCharacterRig(LocalPlayer)
    if hum then
        applyWalkSpeedToHumanoid(hum)
    end
end)

_, setWalkSpeedValUI = createStepperRow(MovePage, "WalkSpeed Value", 16, 150, 4, 0, Config.WalkSpeedValue, function(val)
    Config.WalkSpeedValue = val
    local _, _, hum, _ = getCharacterRig(LocalPlayer)
    if hum and Config.WalkSpeedEnabled then
        applyWalkSpeedToHumanoid(hum)
    end
end)

_, setCFrameSpeedToggleUI = createToggleRow(MovePage, "CFrame Speed Boost", Config.CFrameSpeedEnabled, function(val)
    Config.CFrameSpeedEnabled = val
end)

_, setCFrameSpeedValUI = createStepperRow(MovePage, "CFrame Speed Power", 1, 10, 1, 0, Config.CFrameSpeedPower, function(val)
    Config.CFrameSpeedPower = val
end)

_, setJumpToggleUI = createToggleRow(MovePage, "Enable Jump", Config.JumpEnabled, function(val)
    Config.JumpEnabled = val
    local _, _, hum, _ = getCharacterRig(LocalPlayer)
    if hum then
        applyJumpToHumanoid(hum)
    end
end)

_, setJumpValUI = createStepperRow(MovePage, "Jump Power / Height", 50, 250, 10, 0, Config.JumpValue, function(val)
    Config.JumpValue = val
    local _, _, hum, _ = getCharacterRig(LocalPlayer)
    if hum and Config.JumpEnabled then
        applyJumpToHumanoid(hum)
    end
end)

createSectionHeader(MovePage, "MOBILITY & TACTICAL TOOLS")
_, setInfiniteJumpToggleUI = createToggleRow(MovePage, "Infinite Jump", Config.InfiniteJump, function(val)
    Config.InfiniteJump = val
end)

_, setNoclipToggleUI = createToggleRow(MovePage, "Noclip", Config.NoclipEnabled, function(val)
    Config.NoclipEnabled = val
    local _, char, _, _ = getCharacterRig(LocalPlayer)
    if char then
        setCharacterNoclipState(char, val)
    end
end)

_, setAutoBhopToggleUI = createToggleRow(MovePage, "Auto Bunny Hop", Config.AutoBunnyHop, function(val)
    Config.AutoBunnyHop = val
end)

_, setAntiFallToggleUI = createToggleRow(MovePage, "Fall Velocity Dampener", Config.AntiFallDamageAssist, function(val)
    Config.AntiFallDamageAssist = val
end)

createActionRow(MovePage, "Save Checkpoint", "SAVE POS", Color3.fromRGB(52, 125, 190), function()
    saveCurrentPositionCheckpoint()
end)

createActionRow(MovePage, "Teleport Checkpoint", "TP POS", Color3.fromRGB(64, 155, 115), function()
    teleportToSavedCheckpoint()
end)

createActionRow(MovePage, "Clear Checkpoint", "CLEAR", Color3.fromRGB(95, 102, 120), function()
    clearSavedCheckpoint()
end)

createActionRow(MovePage, "Reset All Movement", "RESET ALL", Color3.fromRGB(185, 58, 68), function()
    resetAllMovement()
end)

-- ============================================================================
-- [ลูปหลัก: RENDERSTEPPED (AIMBOT + FOV + ESP) & HEARTBEAT (MOVEMENT)]
-- ============================================================================

RunService.RenderStepped:Connect(function()
    pcall(function()
        local currentCam = Workspace.CurrentCamera
        if not currentCam then
            Camera = Workspace.CurrentCamera
            currentCam = Camera
        end
        if not currentCam then return end

        local viewportSize = currentCam.ViewportSize
        local centerScreen = Vector2.new(viewportSize.X * 0.5, viewportSize.Y * 0.5)
        local fovRadius = tonumber(Config.FOVRadius) or 140

        local shouldAim = Config.AimbotEnabled and (not Config.MobileAimLockEnabled or Config.AimLockActive)

        if FOVCircle then
            local showFOV = Config.AimbotEnabled and (not Config.MobileAimLockEnabled or Config.AimLockActive)
            FOVCircle.Visible = showFOV
            if showFOV then
                FOVCircle.Position = centerScreen
                FOVCircle.Radius = fovRadius
                FOVCircle.Color = Config.AimLockActive and Color3.fromRGB(255, 110, 110) or Color3.fromRGB(110, 195, 255)
            end
        end

        local targetWorldPos, targetScreenPos = nil, nil
        if Config.AimbotEnabled then
            targetWorldPos, targetScreenPos = getBestTargetInFOV()
        end

        if TargetMarkerCircle and TargetSnapLine then
            if Config.ShowTargetIndicator and targetScreenPos and (shouldAim or Config.AimbotEnabled) then
                TargetMarkerCircle.Position = targetScreenPos
                TargetMarkerCircle.Visible = true
                TargetSnapLine.From = centerScreen
                TargetSnapLine.To = targetScreenPos
                TargetSnapLine.Visible = shouldAim
            else
                TargetMarkerCircle.Visible = false
                TargetSnapLine.Visible = false
            end
        end

        if shouldAim and targetWorldPos then
            local currentCFrame = currentCam.CFrame
            local desiredCFrame = CFrame.lookAt(currentCFrame.Position, targetWorldPos)
            local alpha = math.clamp(tonumber(Config.Smoothness) or 0.25, 0.05, 1.0)
            currentCam.CFrame = currentCFrame:Lerp(desiredCFrame, alpha)
        end

        -- ระบบ ESP (Drawing API)
        if not Config.ESPEnabled then
            hideAllESP()
            return
        end

        local aliveLocal, _, _, localRoot = isAliveRig(LocalPlayer)
        local localOriginPos = localRoot and localRoot.Position or currentCam.CFrame.Position
        local bottomCenter = Vector2.new(viewportSize.X * 0.5, viewportSize.Y)
        local maxDistMeters = tonumber(Config.ESPMaxDistanceMeters) or 250

        for plr, espSet in pairs(ESPObjects) do
            if not plr or not plr.Parent or plr == LocalPlayer then
                hideESPSet(espSet)
                continue
            end

            if Config.TeamCheckESP and isSameTeam(plr) then
                hideESPSet(espSet)
                continue
            end

            local aliveTarget, targetChar, targetHum, targetRoot = isAliveRig(plr)
            if not aliveTarget or not targetChar or not targetHum or not targetRoot then
                hideESPSet(espSet)
                continue
            end

            local studDist = (targetRoot.Position - localOriginPos).Magnitude
            local meters = math.floor((studDist / 3.5) + 0.5)
            if meters > maxDistMeters then
                hideESPSet(espSet)
                continue
            end

            local rootScreen, onScreen = currentCam:WorldToViewportPoint(targetRoot.Position)
            if not onScreen or rootScreen.Z <= 0 then
                hideESPSet(espSet)
                continue
            end

            local headPart = targetChar:FindFirstChild("Head")
            local topWorldPos = headPart and (headPart.Position + Vector3.new(0, 0.75, 0)) or (targetRoot.Position + Vector3.new(0, 2.6, 0))
            local bottomWorldPos = targetRoot.Position - Vector3.new(0, 3.1, 0)

            local topScreen, topVis = currentCam:WorldToViewportPoint(topWorldPos)
            local bottomScreen, botVis = currentCam:WorldToViewportPoint(bottomWorldPos)

            if not topVis and not botVis then
                hideESPSet(espSet)
                continue
            end

            local boxHeight = math.clamp(math.abs(bottomScreen.Y - topScreen.Y), 14, 420)
            local boxWidth = math.clamp(boxHeight * 0.58, 10, 280)
            local boxCenterX = rootScreen.X
            local boxTopY = topScreen.Y
            local boxLeftX = boxCenterX - (boxWidth * 0.5)

            if espSet.Box then
                espSet.Box.Visible = Config.ESPBox
                if Config.ESPBox then
                    espSet.Box.Size = Vector2.new(boxWidth, boxHeight)
                    espSet.Box.Position = Vector2.new(boxLeftX, boxTopY)
                end
            end

            if espSet.Tracer then
                espSet.Tracer.Visible = Config.ESPTracers
                if Config.ESPTracers then
                    espSet.Tracer.From = bottomCenter
                    espSet.Tracer.To = Vector2.new(boxCenterX, boxTopY + boxHeight)
                end
            end

            if espSet.NameText then
                espSet.NameText.Visible = Config.ESPName
                if Config.ESPName then
                    espSet.NameText.Text = (plr.DisplayName ~= "" and plr.DisplayName or plr.Name)
                    espSet.NameText.Position = Vector2.new(boxCenterX, boxTopY - 16)
                end
            end

            if espSet.DistText then
                espSet.DistText.Visible = Config.ESPDistance
                if Config.ESPDistance then
                    espSet.DistText.Text = string.format("[%d m]", meters)
                    espSet.DistText.Position = Vector2.new(boxCenterX, boxTopY + boxHeight + 3)
                end
            end

            if espSet.HPBg and espSet.HPBar then
                local showHP = Config.ESPHealthBar
                espSet.HPBg.Visible = showHP
                espSet.HPBar.Visible = showHP
                if showHP then
                    local maxHp = math.max(targetHum.MaxHealth, 1)
                    local hpRatio = math.clamp(targetHum.Health / maxHp, 0, 1)
                    local barX = boxLeftX - 5
                    local barBottomY = boxTopY + boxHeight
                    local barTopY = boxTopY
                    local currentBarY = barBottomY - (boxHeight * hpRatio)

                    espSet.HPBg.From = Vector2.new(barX, barBottomY)
                    espSet.HPBg.To = Vector2.new(barX, barTopY)

                    espSet.HPBar.From = Vector2.new(barX, barBottomY)
                    espSet.HPBar.To = Vector2.new(barX, currentBarY)

                    if hpRatio > 0.5 then
                        espSet.HPBar.Color = Color3.fromRGB(65, 220, 115)
                    elseif hpRatio > 0.25 then
                        espSet.HPBar.Color = Color3.fromRGB(245, 190, 55)
                    else
                        espSet.HPBar.Color = Color3.fromRGB(235, 65, 75)
                    end
                end
            end

            if espSet.HeadDot then
                if Config.ESPHeadDot and headPart and headPart:IsA("BasePart") then
                    local headScreen, headVis = currentCam:WorldToViewportPoint(headPart.Position)
                    if headVis and headScreen.Z > 0 then
                        espSet.HeadDot.Position = Vector2.new(headScreen.X, headScreen.Y)
                        espSet.HeadDot.Radius = math.clamp(boxWidth * 0.11, 2.5, 6.5)
                        espSet.HeadDot.Visible = true
                    else
                        espSet.HeadDot.Visible = false
                    end
                else
                    espSet.HeadDot.Visible = false
                end
            end

            updateCharacterSkeleton(espSet.Skeleton, currentCam, targetChar, Config.ESPSkeleton)
        end
    end)
end)

RunService.Heartbeat:Connect(function(dt)
    pcall(function()
        local alive, char, hum, root = isAliveRig(LocalPlayer)
        if not alive or not char or not hum or not root then
            return
        end

        if Config.WalkSpeedEnabled then
            local desiredSpeed = tonumber(Config.WalkSpeedValue) or 28
            if hum.WalkSpeed ~= desiredSpeed then
                hum.WalkSpeed = desiredSpeed
            end
        end

        if Config.JumpEnabled then
            applyJumpToHumanoid(hum)
        end

        if Config.CFrameSpeedEnabled then
            local moveDir = hum.MoveDirection
            if moveDir.Magnitude > 0.01 then
                local power = tonumber(Config.CFrameSpeedPower) or 2
                local stepDelta = math.clamp(dt or 0.016, 0, 0.1)
                local boostOffset = moveDir.Unit * (power * 10 * stepDelta)
                root.CFrame = root.CFrame + boostOffset
            end
        end

        if Config.NoclipEnabled then
            setCharacterNoclipState(char, true)
        end

        -- Auto Bunny Hop เมื่อกำลังเคลื่อนที่และแตะพื้น
        if Config.AutoBunnyHop then
            if hum.MoveDirection.Magnitude > 0.05 and hum.FloorMaterial ~= Enum.Material.Air then
                if hum:GetState() ~= Enum.HumanoidStateType.Jumping then
                    hum:ChangeState(Enum.HumanoidStateType.Jumping)
                end
            end
        end

        -- Fall Velocity Dampener ช่วยลดความเร็วแนวดิ่งตอนตกสูง
        if Config.AntiFallDamageAssist then
            local vel = root.AssemblyLinearVelocity
            if vel.Y < -55 then
                root.AssemblyLinearVelocity = Vector3.new(vel.X, -55, vel.Z)
            end
        end
    end)
end)
