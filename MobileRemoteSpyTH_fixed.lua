-- Mobile Remote Spy (ภาษาไทย + ระบุตำแหน่ง Path แบบละเอียด)
-- แก้ไขจุดผิดพลาด/จุดที่อาจเออเร่อ:
--   1) สตริงข้อความข้ามบรรทัดในเครื่องหมาย " (Lua คอมไพล์ไม่ผ่าน: unfinished string)
--   2) เช็ค existence ของ checkcaller / getnamecallmethod ก่อนเรียก
--   3) ทดสอบการแนบ UI ลง CoreGui ด้วย pcall จริง ก่อน fallback ไป PlayerGui
--   4) รองรับคลิปบอร์ดหลายฟังก์ชันที่ Executor นิยมใช้
--   5) ลากหน้าต่างได้ด้วยนิ้วสัมผัสบนมือถือ (Draggable เดิมรองรับแค่เมาส์)
--   6) ปุ่มรายการปรับความสูงอัตโนมัติ ไม่ตัดข้อความยาว
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local isSpying = true
local logCount = 0

-- ฟังก์ชันสร้าง Path แบบเป๊ะๆ ตั้งแต่ game:GetService(...) จนถึงตัว Remote หรือ Instance
local function getExactPath(inst)
	if typeof(inst) ~= "Instance" then
		return tostring(inst)
	end
	if inst == game then
		return "game"
	end

	local parts = {}
	local current = inst

	while current and current ~= game do
		local parent = current.Parent
		if parent == game then
			-- ถ้าอยู่ใต้ game โดยตรง ให้เรียกผ่าน GetService เพื่อความแม่นยำ
			table.insert(parts, 1, string.format('game:GetService("%s")', current.ClassName))
			break
		elseif parent == nil then
			-- Instance ที่ถูกถอดออกจากต้นไม้ (detached) ไม่มี parent ต่อ หยุดวนได้เลย
			break
		else
			-- เช็กว่าชื่อมีอักขระพิเศษหรือเว้นวรรคไหม
			if string.match(current.Name, "^[%a_][%w_]*$") then
				table.insert(parts, 1, "." .. current.Name)
			else
				table.insert(parts, 1, string.format('[%q]', current.Name))
			end
		end
		current = parent
	end

	if #parts == 0 then
		return "nil --[[ ไม่มี Parent ]]"
	end

	return table.concat(parts, "")
end

-- ฟังก์ชันแปลงค่า Argument ทุกชนิดให้เป็นโค้ด Lua แบบละเอียด
local function serializeValue(v, depth)
	depth = depth or 0
	if depth > 2 then
		return "{...}"
	end

	local t = typeof(v)
	if t == "string" then
		return string.format("%q", v)
	elseif t == "number" or t == "boolean" then
		return tostring(v)
	elseif t == "nil" then
		return "nil"
	elseif t == "Instance" then
		return getExactPath(v)
	elseif t == "Vector3" then
		return string.format("Vector3.new(%s, %s, %s)", tostring(v.X), tostring(v.Y), tostring(v.Z))
	elseif t == "Vector2" then
		return string.format("Vector2.new(%s, %s)", tostring(v.X), tostring(v.Y))
	elseif t == "CFrame" then
		return string.format("CFrame.new(%s)", tostring(v))
	elseif t == "Color3" then
		return string.format("Color3.fromRGB(%d, %d, %d)", math.floor(v.R * 255), math.floor(v.G * 255), math.floor(v.B * 255))
	elseif t == "EnumItem" then
		return tostring(v)
	elseif t == "table" then
		local items = {}
		local count = 0
		for k, val in pairs(v) do
			count += 1
			if count > 8 then
				table.insert(items, "--[[ มีข้อมูลเพิ่มอีก ]]")
				break
			end
			local keyStr = (type(k) == "string" and string.match(k, "^[%a_][%w_]*$")) and k or ("[" .. serializeValue(k, depth + 1) .. "]")
			table.insert(items, keyStr .. " = " .. serializeValue(val, depth + 1))
		end
		return "{" .. table.concat(items, ", ") .. "}"
	else
		return string.format("nil --[[ ชนิดข้อมูล: %s ]]", t)
	end
end

-- แปลงรายการ Arguments ทั้งหมดเป็นข้อความ
local function formatArgs(args)
	if #args == 0 then
		return "ไม่มีข้อมูลส่งไป (ว่าง)"
	end
	local parts = {}
	for i = 1, #args do
		table.insert(parts, serializeValue(args[i], 0))
	end
	return table.concat(parts, ", ")
end

-- สร้างโค้ดพร้อมรันเมื่อกดคัดลอก
local function buildReadyCode(remote, isFunc, args)
	local exactPath = getExactPath(remote)
	local method = isFunc and "InvokeServer" or "FireServer"
	local argParts = {}
	for i = 1, #args do
		table.insert(argParts, serializeValue(args[i], 0))
	end
	local argCode = table.concat(argParts, ", ")

	-- แก้: ใช้ \n แทนการขึ้นบรรทัดดิบในสตริง (เดิม Lua คอมไพล์ไม่ผ่าน)
	return string.format(
		"-- ตำแหน่งเต็ม: %s\nlocal remote = %s\nremote:%s(%s)",
		remote:GetFullName(),
		exactPath,
		method,
		argCode
	)
end

-- ทดสอบว่า Executor แนบ UI ลง CoreGui ได้จริงไหม ถ้าไม่ได้ค่อยใช้ PlayerGui
local parentGui = player:WaitForChild("PlayerGui")
local coreGuiOk = false
pcall(function()
	local testGui = Instance.new("ScreenGui")
	testGui.Parent = CoreGui
	testGui:Destroy()
	coreGuiOk = true
end)
if coreGuiOk then
	parentGui = CoreGui
end

if parentGui:FindFirstChild("MobileRemoteSpyTH") then
	parentGui.MobileRemoteSpyTH:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "MobileRemoteSpyTH"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = parentGui

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 340, 0, 240)
mainFrame.Position = UDim2.new(0.5, -170, 0.12, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(22, 25, 30)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = mainFrame

-- แถบหัวข้อด้านบน
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 38)
topBar.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
topBar.BorderSizePixel = 0
topBar.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(0.52, -8, 1, 0)
titleLabel.Position = UDim2.new(0, 10, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "ดักจับ Remote (มือถือ)"
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = topBar

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(0, 74, 0, 26)
toggleBtn.Position = UDim2.new(1, -158, 0.5, -13)
toggleBtn.BackgroundColor3 = Color3.fromRGB(46, 160, 67)
toggleBtn.Text = "กำลังดักจับ"
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 11
toggleBtn.Parent = topBar

local clearBtn = Instance.new("TextButton")
clearBtn.Size = UDim2.new(0, 72, 0, 26)
clearBtn.Position = UDim2.new(1, -78, 0.5, -13)
clearBtn.BackgroundColor3 = Color3.fromRGB(65, 72, 85)
clearBtn.Text = "ล้างรายการ"
clearBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
clearBtn.Font = Enum.Font.GothamBold
clearBtn.TextSize = 11
clearBtn.Parent = topBar

-- กล่องแสดงรายการแบบเลื่อนขึ้นลงได้
local scrollFrame = Instance.new("ScrollingFrame")
scrollFrame.Size = UDim2.new(1, -12, 1, -48)
scrollFrame.Position = UDim2.new(0, 6, 0, 42)
scrollFrame.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
scrollFrame.BorderSizePixel = 0
scrollFrame.ScrollBarThickness = 5
scrollFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
scrollFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollFrame.Parent = mainFrame

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 5)
listLayout.Parent = scrollFrame

toggleBtn.MouseButton1Click:Connect(function()
	isSpying = not isSpying
	toggleBtn.Text = isSpying and "กำลังดักจับ" or "หยุดพัก"
	toggleBtn.BackgroundColor3 = isSpying and Color3.fromRGB(46, 160, 67) or Color3.fromRGB(185, 55, 55)
end)

clearBtn.MouseButton1Click:Connect(function()
	for _, child in ipairs(scrollFrame:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	logCount = 0
end)

-- รองรับการลากด้วยทั้งเมาส์และนิ้วสัมผัส (Draggable เดิมทำงานเฉพาะเมาส์)
local dragging = nil
local dragStart = nil
local startPos = nil
mainFrame.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = input
		dragStart = input.Position
		startPos = mainFrame.Position
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				dragging = nil
			end
		end)
	end
end)
mainFrame.InputChanged:Connect(function(input)
	if input == dragging and dragStart and startPos then
		local delta = input.Position - dragStart
		mainFrame.Position = UDim2.new(
			startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y
		)
	end
end)

-- ฟังก์ชันเขียนคลิปบอร์ด: รองรับหลายชื่อที่ Executor นิยมใช้
local function writeClipboard(text)
	local writer = setclipboard or set_clipboard or setclipboard or toclipboard
	if typeof(syn) == "table" and typeof(syn.write_clipboard) == "function" then
		writer = syn.write_clipboard
	end
	if typeof(writer) == "function" then
		writer(text)
		return true
	end
	return false
end

local function addLog(remote, isFunc, args)
	if not isSpying then return end
	logCount += 1
	local currentIndex = logCount
	local typeThai = isFunc and "ฟังก์ชัน (InvokeServer)" or "อีเวนต์ (FireServer)"
	local exactPath = getExactPath(remote)
	local argText = formatArgs(args)

	task.defer(function()
		pcall(function()
			local itemBtn = Instance.new("TextButton")
			-- แก้: ความสูงปรับอัตโนมัติ ข้อความยาวจะได้ไม่ถูกตัดที่ 64px
			itemBtn.Size = UDim2.new(1, -6, 0, 0)
			itemBtn.AutomaticSize = Enum.AutomaticSize.Y
			itemBtn.BackgroundColor3 = Color3.fromRGB(28, 32, 39)
			itemBtn.AutoButtonColor = false
			itemBtn.TextColor3 = Color3.fromRGB(235, 240, 248)
			itemBtn.Font = Enum.Font.Gotham
			itemBtn.TextSize = 11
			itemBtn.TextWrapped = true
			itemBtn.TextXAlignment = Enum.TextXAlignment.Left
			itemBtn.TextYAlignment = Enum.TextYAlignment.Top
			-- แก้: ใช้ \n แทนการขึ้นบรรทัดดิบในสตริง
			itemBtn.Text = string.format(
				" ลำดับ #%d | ชื่อ: %s [%s]\n ที่อยู่เป๊ะ: %s\n ค่าที่ส่ง: %s",
				currentIndex,
				remote.Name,
				typeThai,
				exactPath,
				argText
			)
			itemBtn.Parent = scrollFrame

			local itemCorner = Instance.new("UICorner")
			itemCorner.CornerRadius = UDim.new(0, 6)
			itemCorner.Parent = itemBtn

			-- แตะที่รายการเพื่อคัดลอกโค้ดพร้อมรันลงคลิปบอร์ด
			itemBtn.MouseButton1Click:Connect(function()
				local readyCode = buildReadyCode(remote, isFunc, args)
				local oldText = itemBtn.Text
				if writeClipboard(readyCode) then
					itemBtn.BackgroundColor3 = Color3.fromRGB(35, 110, 60)
					itemBtn.Text = " คัดลอกโค้ดแบบเป๊ะๆ ลงคลิปบอร์ดเรียบร้อยแล้ว!"
					task.delay(0.8, function()
						if itemBtn and itemBtn.Parent then
							itemBtn.BackgroundColor3 = Color3.fromRGB(28, 32, 39)
							itemBtn.Text = oldText
						end
					end)
				end
				-- แก้: ใช้ \n แทนการขึ้นบรรทัดดิบในสตริง
				warn("=== [ดักจับ Remote #" .. currentIndex .. "] ===\n" .. readyCode)
			end)
		end)
	end)
end

-- ดักจับการเรียกใช้ Remote ผ่าน __namecall
if typeof(hookmetamethod) == "function" and typeof(getnamecallmethod) == "function" then
	local oldNamecall
	oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
		local method = getnamecallmethod()
		-- แก้: บาง Executor มี hookmetamethod แต่ไม่มี checkcaller ต้องเช็คก่อนเรียก
		local callerAllowed = (typeof(checkcaller) ~= "function") or (not checkcaller())
		if method and callerAllowed and isSpying and typeof(self) == "Instance" then
			if method == "FireServer" and self:IsA("RemoteEvent") then
				addLog(self, false, { ... })
			elseif method == "InvokeServer" and self:IsA("RemoteFunction") then
				addLog(self, true, { ... })
			end
		end
		return oldNamecall(self, ...)
	end)
else
	warn("ตัวรันสคริปต์ (Executor) ไม่รองรับ hookmetamethod หรือ getnamecallmethod")
end
