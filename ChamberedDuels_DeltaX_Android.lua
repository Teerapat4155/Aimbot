-- ============================================================================
-- Chambered Duels - Full Luau Script for Delta X Android
-- โครงสร้าง: 4 ส่วนหลัก (Core & Config, Aimbot, ESP, Speed & Jump)
-- ปรับแต่งเฉพาะทางสำหรับ Delta X Android (UI Scale, Touch Drag, Mobile Aim Lock)
-- ============================================================================

-- ============================================================================
-- ส่วนที่ 1: ระบบตั้งค่ากลางและพื้นฐาน (Core & Config)
-- ============================================================================

if getgenv().ChamberedDuelsCleanup then
    pcall(getgenv().ChamberedDuelsCleanup)
end

getgenv().Config = {
    -- Aimbot Settings (ค่าเริ่มต้นเหมาะสมกับหน้าจอมือถือ Android)
    Aimbot_Enabled = false,
    Aimbot_MobileLockBtn = true, -- เปิดปุ่มลอยบนหน้าจอมือถือเป็นค่าเริ่มต้น
    Aimbot_MobileLocked = false,
    Aimbot_TargetPart = "Head",  -- "Head" หรือ "HumanoidRootPart"
    Aimbot_FOV = 110,            -- 50 - 300
    Aimbot_Smoothness = 0.25,    -- 0.1 - 1.0
    Aimbot_WallCheck = true,
    Aimbot_TeamCheck = true,

    -- ESP Settings
    ESP_Enabled = false,
    ESP_Box = true,
    ESP_Tracers = false,
    ESP_Distance = true,
    ESP_Name = true,
    ESP_HealthBar = true,
    ESP_TeamCheck = true,

    -- Speed & Jump Settings
    Move_WalkSpeedEnabled = false,
    Move_WalkSpeed = 16,         -- 16 - 150
    Move_CFrameSpeedEnabled = false,
    Move_CFrameSpeed = 1,        -- 1 - 10
    Move_JumpEnabled = false,
    Move_JumpPower = 50,         -- 50 - 250
    Move_InfiniteJump = false,
    Move_Noclip = false
}

local Config = getgenv().Config

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local Connections = {}
local ESP_Drawings = {}

-- ตรวจสอบความพร้อมของ Drawing API บน Delta X Android
local DrawingSupported = false
pcall(function()
    if typeof(Drawing) == "table" or typeof(Drawing) == "userdata" then
        local testCircle = Drawing.new("Circle")
        if testCircle then
            testCircle:Remove()
            DrawingSupported = true
        end
    end
end)

-- สร้าง ScreenGui ให้เข้ากับ Sandbox ของ Delta X Android (gethui -> CoreGui -> PlayerGui)
local function CreateAndroidSafeGui()
    local gui = Instance.new("ScreenGui")
    gui.Name = "ChamberedDuelsAndroidUI"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999999
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local candidates = {}
    pcall(function()
        if typeof(gethui) == "function" then
            local hui = gethui()
            if hui then table.insert(candidates, hui) end
        end
    end)
    table.insert(candidates, CoreGui)

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 10)
    if playerGui then
        table.insert(candidates, playerGui)
    end

    for _, target in ipairs(candidates) do
        pcall(function()
            local existing = target:FindFirstChild("ChamberedDuelsAndroidUI")
            if existing then existing:Destroy() end
        end)

        local ok = pcall(function()
            gui.Parent = target
        end)

        if ok and gui.Parent == target then
            return gui, target
        end
    end

    gui.Parent = playerGui
    return gui, playerGui
end

local ScreenGui, MountedParent = CreateAndroidSafeGui()

local function AddCorner(instance, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius or 6)
    corner.Parent = instance
    return corner
end

local function AddStroke(instance, color, thickness)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color or Color3.fromRGB(65, 70, 88)
    stroke.Thickness = thickness or 1
    stroke.Parent = instance
    return stroke
end

-- หน้าต่างหลักขนาดกะทัดรัด เหมาะกับหน้าจอแนวนอนของมือถือ Android (300 x 320)
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 300, 0, 320)
MainFrame.Position = UDim2.new(0.05, 0, 0.15, 0)
MainFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.Parent = ScreenGui
AddCorner(MainFrame, 8)
AddStroke(MainFrame, Color3.fromRGB(60, 66, 85), 1.5)

-- แถบหัวข้อด้านบนสำหรับสัมผัสลาก (Touch Drag Area สูง 38px กดง่ายบนมือถือ)
local TopBar = Instance.new("Frame")
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 38)
TopBar.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
TopBar.BorderSizePixel = 0
TopBar.Active = true
TopBar.Parent = MainFrame
AddCorner(TopBar, 8)

local TopBarCover = Instance.new("Frame")
TopBarCover.Size = UDim2.new(1, 0, 0, 10)
TopBarCover.Position = UDim2.new(0, 0, 1, -10)
TopBarCover.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
TopBarCover.BorderSizePixel = 0
TopBarCover.Parent = TopBar

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -50, 1, 0)
TitleLabel.Position = UDim2.new(0, 10, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Text = "Chambered Duels [Delta Android]"
TitleLabel.TextColor3 = Color3.fromRGB(235, 240, 250)
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextSize = 13
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TopBar

-- ปุ่มพับเก็บ/ขยายหน้าต่าง (กดง่ายด้วยนิ้ว 32x28)
local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Name = "MinimizeBtn"
MinimizeBtn.Size = UDim2.new(0, 32, 0, 28)
MinimizeBtn.Position = UDim2.new(1, -37, 0.5, -14)
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(50, 56, 74)
MinimizeBtn.Text = "-"
MinimizeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MinimizeBtn.Font = Enum.Font.GothamBold
MinimizeBtn.TextSize = 16
MinimizeBtn.Parent = TopBar
AddCorner(MinimizeBtn, 6)

-- ระบบลากย้ายหน้าต่างสำหรับ Android Touchscreen โดยเฉพาะ (รองรับ Multi-Touch ไม่ตีกับปุ่มเดิน)
local function MakeTouchDraggable(dragHandle, targetFrame)
    local dragging = false
    local activeTouch = nil
    local dragStart = nil
    local startPos = nil

    local c1 = dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            if not dragging then
                dragging = true
                activeTouch = input
                dragStart = input.Position
                startPos = targetFrame.Position
            end
        end
    end)

    local c2 = UserInputService.InputChanged:Connect(function(input)
        if dragging and input == activeTouch then
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement then
                local delta = input.Position - dragStart
                targetFrame.Position = UDim2.new(
                    startPos.X.Scale,
                    startPos.X.Offset + delta.X,
                    startPos.Y.Scale,
                    startPos.Y.Offset + delta.Y
                )
            end
        end
    end)

    local c3 = UserInputService.InputEnded:Connect(function(input)
        if dragging and input == activeTouch then
            dragging = false
            activeTouch = nil
        end
    end)

    table.insert(Connections, c1)
    table.insert(Connections, c2)
    table.insert(Connections, c3)
end

MakeTouchDraggable(TopBar, MainFrame)

local BodyContainer = Instance.new("Frame")
BodyContainer.Name = "BodyContainer"
BodyContainer.Size = UDim2.new(1, 0, 1, -38)
BodyContainer.Position = UDim2.new(0, 0, 0, 38)
BodyContainer.BackgroundTransparency = 1
BodyContainer.Parent = MainFrame

local IsMinimized = false
MinimizeBtn.MouseButton1Click:Connect(function()
    IsMinimized = not IsMinimized
    if IsMinimized then
        BodyContainer.Visible = false
        MainFrame.Size = UDim2.new(0, 230, 0, 38)
        TopBarCover.Visible = false
        MinimizeBtn.Text = "+"
    else
        MainFrame.Size = UDim2.new(0, 300, 0, 320)
        BodyContainer.Visible = true
        TopBarCover.Visible = true
        MinimizeBtn.Text = "-"
    end
end)

-- แถบแท็บเมนู 3 หมวดหมู่: [Aimbot], [ESP], [Speed & Jump]
local TabBar = Instance.new("Frame")
TabBar.Name = "TabBar"
TabBar.Size = UDim2.new(1, -16, 0, 32)
TabBar.Position = UDim2.new(0, 8, 0, 6)
TabBar.BackgroundColor3 = Color3.fromRGB(26, 29, 38)
TabBar.BorderSizePixel = 0
TabBar.Parent = BodyContainer
AddCorner(TabBar, 6)

local TabListLayout = Instance.new("UIListLayout")
TabListLayout.FillDirection = Enum.FillDirection.Horizontal
TabListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
TabListLayout.VerticalAlignment = Enum.VerticalAlignment.Center
TabListLayout.Padding = UDim.new(0, 4)
TabListLayout.Parent = TabBar

local PagesContainer = Instance.new("Frame")
PagesContainer.Name = "PagesContainer"
PagesContainer.Size = UDim2.new(1, -16, 1, -48)
PagesContainer.Position = UDim2.new(0, 8, 0, 42)
PagesContainer.BackgroundTransparency = 1
PagesContainer.Parent = BodyContainer

local TabButtons = {}
local TabPages = {}

local function CreateTab(tabName)
    local btn = Instance.new("TextButton")
    btn.Name = tabName .. "TabBtn"
    btn.Size = UDim2.new(0.32, 0, 0, 26)
    btn.BackgroundColor3 = Color3.fromRGB(36, 40, 52)
    btn.Text = tabName
    btn.TextColor3 = Color3.fromRGB(185, 190, 205)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 11
    btn.Parent = TabBar
    AddCorner(btn, 5)

    local page = Instance.new("ScrollingFrame")
    page.Name = tabName .. "Page"
    page.Size = UDim2.new(1, 0, 1, 0)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 4
    page.ScrollBarImageColor3 = Color3.fromRGB(80, 130, 255)
    page.ScrollingDirection = Enum.ScrollingDirection.Y
    page.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.Parent = PagesContainer

    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 6)
    layout.Parent = page

    local padding = Instance.new("UIPadding")
    padding.PaddingBottom = UDim.new(0, 10)
    padding.Parent = page

    TabButtons[tabName] = btn
    TabPages[tabName] = page

    btn.MouseButton1Click:Connect(function()
        for name, p in pairs(TabPages) do
            p.Visible = (name == tabName)
        end
        for name, b in pairs(TabButtons) do
            if name == tabName then
                b.BackgroundColor3 = Color3.fromRGB(65, 115, 235)
                b.TextColor3 = Color3.fromRGB(255, 255, 255)
            else
                b.BackgroundColor3 = Color3.fromRGB(36, 40, 52)
                b.TextColor3 = Color3.fromRGB(185, 190, 205)
            end
        end
    end)

    return page
end

local AimbotPage = CreateTab("Aimbot")
local ESPPage = CreateTab("ESP")
local MovementPage = CreateTab("Speed & Jump")

TabPages["Aimbot"].Visible = true
TabButtons["Aimbot"].BackgroundColor3 = Color3.fromRGB(65, 115, 235)
TabButtons["Aimbot"].TextColor3 = Color3.fromRGB(255, 255, 255)

-- ตัวช่วยสร้างปุ่มสัมผัสขนาดเหมาะกับนิ้วบนมือถือ Android
local function CreateToggle(parent, text, configKey, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 36)
    row.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
    row.BorderSizePixel = 0
    row.Parent = parent
    AddCorner(row, 6)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -68, 1, 0)
    label.Position = UDim2.new(0, 10, 0, 0)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = Color3.fromRGB(230, 235, 245)
    label.Font = Enum.Font.Gotham
    label.TextSize = 11
    label.TextWrapped = true
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = row

    local statusBtn = Instance.new("TextButton")
    statusBtn.Size = UDim2.new(0, 52, 0, 26)
    statusBtn.Position = UDim2.new(1, -58, 0.5, -13)
    statusBtn.Font = Enum.Font.GothamBold
    statusBtn.TextSize = 11
    statusBtn.Parent = row
    AddCorner(statusBtn, 5)

    local function RefreshUI()
        local state = Config[configKey]
        if state then
            statusBtn.BackgroundColor3 = Color3.fromRGB(50, 185, 100)
            statusBtn.Text = "ON"
            statusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        else
            statusBtn.BackgroundColor3 = Color3.fromRGB(60, 65, 80)
            statusBtn.Text = "OFF"
            statusBtn.TextColor3 = Color3.fromRGB(190, 195, 210)
        end
    end

    RefreshUI()

    statusBtn.MouseButton1Click:Connect(function()
        Config[configKey] = not Config[configKey]
        RefreshUI()
        if callback then
            pcall(callback, Config[configKey])
        end
    end)

    return RefreshUI
end

local function CreateStepper(parent, text, configKey, minVal, maxVal, step, decimals, callback)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 38)
    row.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
    row.BorderSizePixel = 0
    row.Parent = parent
    AddCorner(row, 6)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -124, 1, 0)
    label.Position = UDim2.new(0, 10, 0, 0)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = Color3.fromRGB(230, 235, 245)
    label.Font = Enum.Font.Gotham
    label.TextSize = 11
    label.TextWrapped = true
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = row

    local minusBtn = Instance.new("TextButton")
    minusBtn.Size = UDim2.new(0, 30, 0, 28)
    minusBtn.Position = UDim2.new(1, -116, 0.5, -14)
    minusBtn.BackgroundColor3 = Color3.fromRGB(50, 56, 74)
    minusBtn.Text = "-"
    minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    minusBtn.Font = Enum.Font.GothamBold
    minusBtn.TextSize = 15
    minusBtn.Parent = row
    AddCorner(minusBtn, 5)

    local valLabel = Instance.new("TextLabel")
    valLabel.Size = UDim2.new(0, 46, 0, 28)
    valLabel.Position = UDim2.new(1, -83, 0.5, -14)
    valLabel.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
    valLabel.TextColor3 = Color3.fromRGB(110, 175, 255)
    valLabel.Font = Enum.Font.GothamBold
    valLabel.TextSize = 11
    valLabel.Parent = row
    AddCorner(valLabel, 5)

    local plusBtn = Instance.new("TextButton")
    plusBtn.Size = UDim2.new(0, 30, 0, 28)
    plusBtn.Position = UDim2.new(1, -34, 0.5, -14)
    plusBtn.BackgroundColor3 = Color3.fromRGB(50, 56, 74)
    plusBtn.Text = "+"
    plusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    plusBtn.Font = Enum.Font.GothamBold
    plusBtn.TextSize = 15
    plusBtn.Parent = row
    AddCorner(plusBtn, 5)

    local function FormatNumber(num)
        if decimals and decimals > 0 then
            return string.format("%." .. decimals .. "f", num)
        end
        return tostring(math.floor(num + 0.5))
    end

    local function RefreshUI()
        valLabel.Text = FormatNumber(Config[configKey])
    end

    RefreshUI()

    minusBtn.MouseButton1Click:Connect(function()
        local nextVal = math.clamp(Config[configKey] - step, minVal, maxVal)
        if decimals and decimals > 0 then
            nextVal = tonumber(string.format("%." .. decimals .. "f", nextVal))
        end
        Config[configKey] = nextVal
        RefreshUI()
        if callback then
            pcall(callback, nextVal)
        end
    end)

    plusBtn.MouseButton1Click:Connect(function()
        local nextVal = math.clamp(Config[configKey] + step, minVal, maxVal)
        if decimals and decimals > 0 then
            nextVal = tonumber(string.format("%." .. decimals .. "f", nextVal))
        end
        Config[configKey] = nextVal
        RefreshUI()
        if callback then
            pcall(callback, nextVal)
        end
    end)

    return RefreshUI
end

local function CreateActionButton(parent, text, btnColor, callback)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -6, 0, 36)
    btn.BackgroundColor3 = btnColor or Color3.fromRGB(65, 115, 235)
    btn.Text = text
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.Parent = parent
    AddCorner(btn, 6)

    btn.MouseButton1Click:Connect(function()
        if callback then
            pcall(callback, btn)
        end
    end)

    return btn
end

-- ============================================================================
-- ส่วนที่ 2: หมวดหมู่เมนู [Aimbot] และฟังก์ชันย่อย (รองรับจอสัมผัส Android)
-- ============================================================================

local FOVCircle = nil
if DrawingSupported then
    pcall(function()
        FOVCircle = Drawing.new("Circle")
        FOVCircle.Visible = false
        FOVCircle.Radius = Config.Aimbot_FOV
        FOVCircle.Color = Color3.fromRGB(255, 255, 255)
        FOVCircle.Thickness = 1.5
        FOVCircle.Filled = false
        FOVCircle.Transparency = 0.85
    end)
end

-- ปุ่มล็อกเป้าลอยบนหน้าจอมือถือ (จัดตำแหน่งด้านขวาบนเหนือปุ่มยิงมาตรฐานของ Roblox)
local MobileLockBtn = Instance.new("TextButton")
MobileLockBtn.Name = "MobileAimLockBtn"
MobileLockBtn.Size = UDim2.new(0, 72, 0, 72)
MobileLockBtn.Position = UDim2.new(0.84, 0, 0.28, 0)
MobileLockBtn.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
MobileLockBtn.BackgroundTransparency = 0.15
MobileLockBtn.Text = "LOCK
OFF"
MobileLockBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MobileLockBtn.Font = Enum.Font.GothamBold
MobileLockBtn.TextSize = 13
MobileLockBtn.Visible = Config.Aimbot_MobileLockBtn
MobileLockBtn.Parent = ScreenGui
AddCorner(MobileLockBtn, 36)
local MobileLockStroke = AddStroke(MobileLockBtn, Color3.fromRGB(225, 70, 70), 2.5)

MakeTouchDraggable(MobileLockBtn, MobileLockBtn)

local function UpdateMobileLockVisual()
    if Config.Aimbot_MobileLocked then
        MobileLockBtn.Text = "LOCK
ON"
        MobileLockBtn.BackgroundColor3 = Color3.fromRGB(35, 155, 85)
        MobileLockStroke.Color = Color3.fromRGB(110, 255, 160)
    else
        MobileLockBtn.Text = "LOCK
OFF"
        MobileLockBtn.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
        MobileLockStroke.Color = Color3.fromRGB(225, 70, 70)
    end
end

MobileLockBtn.MouseButton1Click:Connect(function()
    Config.Aimbot_MobileLocked = not Config.Aimbot_MobileLocked
    UpdateMobileLockVisual()
end)

CreateToggle(AimbotPage, "Enable Aimbot", "Aimbot_Enabled", function(state)
    if FOVCircle then
        pcall(function() FOVCircle.Visible = state end)
    end
    if not state then
        Config.Aimbot_MobileLocked = false
        UpdateMobileLockVisual()
    end
end)

CreateToggle(AimbotPage, "Mobile Aim Lock Button", "Aimbot_MobileLockBtn", function(state)
    MobileLockBtn.Visible = state
    if not state then
        Config.Aimbot_MobileLocked = false
        UpdateMobileLockVisual()
    end
end)

CreateActionButton(AimbotPage, "Target Part: " .. Config.Aimbot_TargetPart, Color3.fromRGB(48, 55, 74), function(btn)
    if Config.Aimbot_TargetPart == "Head" then
        Config.Aimbot_TargetPart = "HumanoidRootPart"
    else
        Config.Aimbot_TargetPart = "Head"
    end
    btn.Text = "Target Part: " .. Config.Aimbot_TargetPart
end)

CreateStepper(AimbotPage, "FOV Radius (50 - 300)", "Aimbot_FOV", 50, 300, 10, 0, function(val)
    if FOVCircle then
        pcall(function() FOVCircle.Radius = val end)
    end
end)

CreateStepper(AimbotPage, "Smoothness (0.1 - 1.0)", "Aimbot_Smoothness", 0.1, 1.0, 0.05, 2)

CreateToggle(AimbotPage, "Wall Check (Raycast)", "Aimbot_WallCheck")

CreateToggle(AimbotPage, "Team Check", "Aimbot_TeamCheck")

local function IsSameTeam(player)
    if not player or not LocalPlayer then return false end
    if player.Team ~= nil and LocalPlayer.Team ~= nil then
        return player.Team == LocalPlayer.Team
    end
    if player.TeamColor ~= nil and LocalPlayer.TeamColor ~= nil then
        return player.TeamColor == LocalPlayer.TeamColor
    end
    return false
end

local function IsVisibleWallCheck(targetPart, targetCharacter)
    if not Config.Aimbot_WallCheck then return true end
    local cam = Workspace.CurrentCamera
    if not cam then return false end

    local origin = cam.CFrame.Position
    local direction = targetPart.Position - origin

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    local filterList = {}
    if LocalPlayer.Character then
        table.insert(filterList, LocalPlayer.Character)
    end
    if targetCharacter then
        table.insert(filterList, targetCharacter)
    end
    rayParams.FilterDescendantsInstances = filterList
    rayParams.IgnoreWater = true

    local result = Workspace:Raycast(origin, direction, rayParams)
    return result == nil
end

local function GetClosestTarget()
    local cam = Workspace.CurrentCamera
    if not cam then return nil end

    local screenCenter = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
    local shortestDist = Config.Aimbot_FOV
    local bestPart = nil

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            if not (Config.Aimbot_TeamCheck and IsSameTeam(player)) then
                local char = player.Character
                if char then
                    local hum = char:FindFirstChildOfClass("Humanoid")
                    local targetPart = char:FindFirstChild(Config.Aimbot_TargetPart) or char:FindFirstChild("HumanoidRootPart")
                    if hum and hum.Health > 0 and targetPart then
                        local screenPos, onScreen = cam:WorldToViewportPoint(targetPart.Position)
                        if onScreen and screenPos.Z > 0 then
                            local distFromCenter = (Vector2.new(screenPos.X, screenPos.Y) - screenCenter).Magnitude
                            if distFromCenter <= shortestDist then
                                if IsVisibleWallCheck(targetPart, char) then
                                    shortestDist = distFromCenter
                                    bestPart = targetPart
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return bestPart
end

-- ============================================================================
-- ส่วนที่ 3: หมวดหมู่เมนู [ESP] และฟังก์ชันย่อย (ใช้ Drawing API ทั้งหมด)
-- ============================================================================

local function HidePlayerDrawings(espObj)
    if not espObj then return end
    pcall(function()
        espObj.BoxOutline.Visible = false
        espObj.Box.Visible = false
        espObj.Tracer.Visible = false
        espObj.Name.Visible = false
        espObj.Distance.Visible = false
        espObj.HealthOutline.Visible = false
        espObj.HealthBar.Visible = false
    end)
end

local function CreateESPForPlayer(player)
    if not DrawingSupported or player == LocalPlayer or ESP_Drawings[player] then return end

    local ok, espPack = pcall(function()
        local boxOutline = Drawing.new("Square")
        boxOutline.Visible = false
        boxOutline.Color = Color3.fromRGB(0, 0, 0)
        boxOutline.Thickness = 3
        boxOutline.Filled = false

        local box = Drawing.new("Square")
        box.Visible = false
        box.Color = Color3.fromRGB(255, 75, 75)
        box.Thickness = 1.5
        box.Filled = false

        local tracer = Drawing.new("Line")
        tracer.Visible = false
        tracer.Color = Color3.fromRGB(255, 255, 255)
        tracer.Thickness = 1.2

        local nameText = Drawing.new("Text")
        nameText.Visible = false
        nameText.Color = Color3.fromRGB(255, 255, 255)
        nameText.Size = 13
        nameText.Center = true
        nameText.Outline = true
        nameText.Font = 2

        local distText = Drawing.new("Text")
        distText.Visible = false
        distText.Color = Color3.fromRGB(180, 220, 255)
        distText.Size = 12
        distText.Center = true
        distText.Outline = true
        distText.Font = 2

        local healthOutline = Drawing.new("Line")
        healthOutline.Visible = false
        healthOutline.Color = Color3.fromRGB(0, 0, 0)
        healthOutline.Thickness = 4

        local healthBar = Drawing.new("Line")
        healthBar.Visible = false
        healthBar.Color = Color3.fromRGB(60, 230, 90)
        healthBar.Thickness = 2

        return {
            BoxOutline = boxOutline,
            Box = box,
            Tracer = tracer,
            Name = nameText,
            Distance = distText,
            HealthOutline = healthOutline,
            HealthBar = healthBar
        }
    end)

    if ok and espPack then
        ESP_Drawings[player] = espPack
    end
end

local function RemoveESPForPlayer(player)
    local espObj = ESP_Drawings[player]
    if espObj then
        pcall(function() espObj.BoxOutline:Remove() end)
        pcall(function() espObj.Box:Remove() end)
        pcall(function() espObj.Tracer:Remove() end)
        pcall(function() espObj.Name:Remove() end)
        pcall(function() espObj.Distance:Remove() end)
        pcall(function() espObj.HealthOutline:Remove() end)
        pcall(function() espObj.HealthBar:Remove() end)
        ESP_Drawings[player] = nil
    end
end

for _, plr in ipairs(Players:GetPlayers()) do
    CreateESPForPlayer(plr)
end

table.insert(Connections, Players.PlayerAdded:Connect(function(plr)
    CreateESPForPlayer(plr)
end))

table.insert(Connections, Players.PlayerRemoving:Connect(function(plr)
    RemoveESPForPlayer(plr)
end))

CreateToggle(ESPPage, "Master ESP Switch", "ESP_Enabled", function(state)
    if not state then
        for _, espObj in pairs(ESP_Drawings) do
            HidePlayerDrawings(espObj)
        end
    end
end)

CreateToggle(ESPPage, "2D Box", "ESP_Box")
CreateToggle(ESPPage, "Tracers (Bottom Screen)", "ESP_Tracers")
CreateToggle(ESPPage, "Distance [m]", "ESP_Distance")
CreateToggle(ESPPage, "Player Name", "ESP_Name")
CreateToggle(ESPPage, "Health Bar", "ESP_HealthBar")
CreateToggle(ESPPage, "Team Check", "ESP_TeamCheck")

-- ============================================================================
-- ส่วนที่ 4: หมวดหมู่เมนู [Speed & Jump] และฟังก์ชันย่อย
-- ============================================================================

local DefaultWalkSpeed = 16
local DefaultJumpPower = 50
local DefaultJumpHeight = 7.2

local function CacheDefaultHumanoidValues()
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        if not Config.Move_WalkSpeedEnabled then
            DefaultWalkSpeed = hum.WalkSpeed
        end
        if not Config.Move_JumpEnabled then
            DefaultJumpPower = hum.JumpPower
            DefaultJumpHeight = hum.JumpHeight
        end
    end
end

local function ApplyJumpValue(hum, val)
    if not hum then return end
    if hum.UseJumpPower then
        hum.JumpPower = val
    else
        hum.JumpHeight = DefaultJumpHeight * (val / 50)
    end
end

local RefreshWalkToggle = CreateToggle(MovementPage, "Enable WalkSpeed", "Move_WalkSpeedEnabled", function(state)
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        if state then
            hum.WalkSpeed = Config.Move_WalkSpeed
        else
            hum.WalkSpeed = DefaultWalkSpeed
        end
    end
end)

CreateStepper(MovementPage, "WalkSpeed (16 - 150)", "Move_WalkSpeed", 16, 150, 4, 0, function(val)
    if Config.Move_WalkSpeedEnabled then
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then
            hum.WalkSpeed = val
        end
    end
end)

local RefreshCFrameToggle = CreateToggle(MovementPage, "CFrame Speed Boost (Anti-Lock)", "Move_CFrameSpeedEnabled")

CreateStepper(MovementPage, "CFrame Speed (1 - 10)", "Move_CFrameSpeed", 1, 10, 1, 0)

local RefreshJumpToggle = CreateToggle(MovementPage, "Enable Jump Boost", "Move_JumpEnabled", function(state)
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        if state then
            ApplyJumpValue(hum, Config.Move_JumpPower)
        else
            if hum.UseJumpPower then
                hum.JumpPower = DefaultJumpPower
            else
                hum.JumpHeight = DefaultJumpHeight
            end
        end
    end
end)

CreateStepper(MovementPage, "Jump Power (50 - 250)", "Move_JumpPower", 50, 250, 10, 0, function(val)
    if Config.Move_JumpEnabled then
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then
            ApplyJumpValue(hum, val)
        end
    end
end)

local RefreshInfJumpToggle = CreateToggle(MovementPage, "Infinite Jump", "Move_InfiniteJump")

local RefreshNoclipToggle = CreateToggle(MovementPage, "Noclip (Walk Through Walls)", "Move_Noclip", function(state)
    if not state then
        local char = LocalPlayer.Character
        if char then
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") then
                    part.CanCollide = true
                end
            end
        end
    end
end)

CreateActionButton(MovementPage, "Reset All Movement", Color3.fromRGB(205, 65, 65), function()
    Config.Move_WalkSpeedEnabled = false
    Config.Move_CFrameSpeedEnabled = false
    Config.Move_JumpEnabled = false
    Config.Move_InfiniteJump = false
    Config.Move_Noclip = false

    RefreshWalkToggle()
    RefreshCFrameToggle()
    RefreshJumpToggle()
    RefreshInfJumpToggle()
    RefreshNoclipToggle()

    local char = LocalPlayer.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then
            hum.WalkSpeed = DefaultWalkSpeed
            if hum.UseJumpPower then
                hum.JumpPower = DefaultJumpPower
            else
                hum.JumpHeight = DefaultJumpHeight
            end
        end
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                part.CanCollide = true
            end
        end
    end
end)

table.insert(Connections, UserInputService.JumpRequest:Connect(function()
    if not Config.Move_InfiniteJump then return end
    pcall(function()
        local char = LocalPlayer.Character
        if not char then return end
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            hum:ChangeState(Enum.HumanoidStateType.Jumping)
        end
    end)
end))

-- ============================================================================
-- ลูปหลัก (RenderStepped & Heartbeat) ครอบด้วย pcall และจัดการ Respawn เสถียร
-- ============================================================================

table.insert(Connections, RunService.RenderStepped:Connect(function()
    pcall(function()
        local cam = Workspace.CurrentCamera
        if not cam then return end

        local viewportSize = cam.ViewportSize
        local screenCenter = Vector2.new(viewportSize.X / 2, viewportSize.Y / 2)

        if FOVCircle then
            FOVCircle.Position = screenCenter
            FOVCircle.Radius = Config.Aimbot_FOV
            FOVCircle.Visible = Config.Aimbot_Enabled
        end

        -- ระบบ Aimbot บน Android:
        -- 1. หากเปิด Mobile Aim Lock Button ให้ยึดตามสถานะปุ่ม LOCK ON/OFF
        -- 2. หากปิดปุ่มลอยไว้ จะล็อกเป้าอัตโนมัติเมื่อเปิด Enable Aimbot
        if Config.Aimbot_Enabled then
            local shouldAim = false
            if Config.Aimbot_MobileLockBtn then
                shouldAim = Config.Aimbot_MobileLocked
            else
                shouldAim = true
            end

            if shouldAim then
                local targetPart = GetClosestTarget()
                if targetPart then
                    local currentCFrame = cam.CFrame
                    local targetCFrame = CFrame.new(currentCFrame.Position, targetPart.Position)
                    cam.CFrame = currentCFrame:Lerp(targetCFrame, math.clamp(Config.Aimbot_Smoothness, 0.05, 1))
                end
            end
        end

        if not DrawingSupported or not Config.ESP_Enabled then
            for _, espObj in pairs(ESP_Drawings) do
                HidePlayerDrawings(espObj)
            end
            return
        end

        local myChar = LocalPlayer.Character
        local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")

        for player, espObj in pairs(ESP_Drawings) do
            if not player or not player.Parent then
                HidePlayerDrawings(espObj)
                continue
            end

            if Config.ESP_TeamCheck and IsSameTeam(player) then
                HidePlayerDrawings(espObj)
                continue
            end

            local char = player.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local head = char and char:FindFirstChild("Head")

            if not (char and hum and hum.Health > 0 and root) then
                HidePlayerDrawings(espObj)
                continue
            end

            local rootPos, onScreen = cam:WorldToViewportPoint(root.Position)
            if not onScreen or rootPos.Z <= 0 then
                HidePlayerDrawings(espObj)
                continue
            end

            local topWorld = (head and head.Position + Vector3.new(0, 0.6, 0)) or (root.Position + Vector3.new(0, 2.5, 0))
            local bottomWorld = root.Position - Vector3.new(0, 3.0, 0)

            local topScreen = cam:WorldToViewportPoint(topWorld)
            local bottomScreen = cam:WorldToViewportPoint(bottomWorld)

            local boxHeight = math.max(math.abs(bottomScreen.Y - topScreen.Y), 12)
            local boxWidth = boxHeight * 0.58
            local boxX = rootPos.X - (boxWidth / 2)
            local boxY = topScreen.Y

            if Config.ESP_Box then
                espObj.BoxOutline.Size = Vector2.new(boxWidth, boxHeight)
                espObj.BoxOutline.Position = Vector2.new(boxX, boxY)
                espObj.BoxOutline.Visible = true

                espObj.Box.Size = Vector2.new(boxWidth, boxHeight)
                espObj.Box.Position = Vector2.new(boxX, boxY)
                espObj.Box.Visible = true
            else
                espObj.BoxOutline.Visible = false
                espObj.Box.Visible = false
            end

            if Config.ESP_Tracers then
                espObj.Tracer.From = Vector2.new(viewportSize.X / 2, viewportSize.Y)
                espObj.Tracer.To = Vector2.new(rootPos.X, boxY + boxHeight)
                espObj.Tracer.Visible = true
            else
                espObj.Tracer.Visible = false
            end

            if Config.ESP_Name then
                espObj.Name.Text = player.DisplayName or player.Name
                espObj.Name.Position = Vector2.new(rootPos.X, boxY - 16)
                espObj.Name.Visible = true
            else
                espObj.Name.Visible = false
            end

            if Config.ESP_Distance then
                local studDist = myRoot and (myRoot.Position - root.Position).Magnitude or (cam.CFrame.Position - root.Position).Magnitude
                local meters = math.floor((studDist / 3.5) + 0.5)
                espObj.Distance.Text = string.format("[%d m]", meters)
                espObj.Distance.Position = Vector2.new(rootPos.X, boxY + boxHeight + 2)
                espObj.Distance.Visible = true
            else
                espObj.Distance.Visible = false
            end

            if Config.ESP_HealthBar then
                local maxHp = math.max(hum.MaxHealth, 1)
                local hpRatio = math.clamp(hum.Health / maxHp, 0, 1)
                local barX = boxX - 6
                local barBottomY = boxY + boxHeight
                local barTopY = barBottomY - (boxHeight * hpRatio)

                espObj.HealthOutline.From = Vector2.new(barX, barBottomY + 1)
                espObj.HealthOutline.To = Vector2.new(barX, boxY - 1)
                espObj.HealthOutline.Visible = true

                espObj.HealthBar.From = Vector2.new(barX, barBottomY)
                espObj.HealthBar.To = Vector2.new(barX, barTopY)
                espObj.HealthBar.Color = Color3.fromRGB(
                    math.floor(255 * (1 - hpRatio)),
                    math.floor(255 * hpRatio),
                    60
                )
                espObj.HealthBar.Visible = true
            else
                espObj.HealthOutline.Visible = false
                espObj.HealthBar.Visible = false
            end
        end
    end)
end))

table.insert(Connections, RunService.Heartbeat:Connect(function(deltaTime)
    pcall(function()
        local char = LocalPlayer.Character
        if not char then return end

        local hum = char:FindFirstChildOfClass("Humanoid")
        local root = char:FindFirstChild("HumanoidRootPart")

        if not (hum and hum.Health > 0) then return end

        if Config.Move_WalkSpeedEnabled then
            if hum.WalkSpeed ~= Config.Move_WalkSpeed then
                hum.WalkSpeed = Config.Move_WalkSpeed
            end
        end

        if Config.Move_CFrameSpeedEnabled and root then
            local moveDir = hum.MoveDirection
            if moveDir.Magnitude > 0 then
                local speedMultiplier = Config.Move_CFrameSpeed * 12
                root.CFrame = root.CFrame + (moveDir * speedMultiplier * deltaTime)
            end
        end

        if Config.Move_JumpEnabled then
            ApplyJumpValue(hum, Config.Move_JumpPower)
        end

        if Config.Move_Noclip then
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") and part.CanCollide then
                    part.CanCollide = false
                end
            end
        end
    end)
end))

table.insert(Connections, LocalPlayer.CharacterAdded:Connect(function(newChar)
    pcall(function()
        local hum = newChar:WaitForChild("Humanoid", 5)
        if hum then
            DefaultWalkSpeed = hum.WalkSpeed
            DefaultJumpPower = hum.JumpPower
            DefaultJumpHeight = hum.JumpHeight
        end
    end)
end))

CacheDefaultHumanoidValues()

getgenv().ChamberedDuelsCleanup = function()
    for _, conn in ipairs(Connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(Connections)

    if FOVCircle then
        pcall(function() FOVCircle:Remove() end)
    end

    for player, _ in pairs(ESP_Drawings) do
        RemoveESPForPlayer(player)
    end

    if ScreenGui and ScreenGui.Parent then
        pcall(function() ScreenGui:Destroy() end)
    end
end
