-- Mobile Remote Spy (ภาษาไทย + ระบุตำแหน่ง Path แบบละเอียด) v2
-- แก้ไข/เพิ่มเติมจาก v1:
--   1) สตริงขึ้นบรรทัดใหม่ดิบในเครื่องหมาย " -> ใช้ \n (เดิม Lua คอมไพล์ไม่ผ่าน)
--   2) แถบสถานะบน UI แสดงว่า hook ติดตั้งได้หรือไม่ (มือถืออ่าน warn ในคอนโซลไม่ได้)
--   3) ปุ่ม "สแกน Remote" เดินหา RemoteEvent/RemoteFunction ในเกม + คัดลอก Path ได้เลย
--   4) ฟังขาเข้า OnClientEvent (เซิร์ฟเวอร์ส่งหา client) ซึ่ง namecall hook จับไม่ได้
--   5) รองรับชื่อฟังก์ชัน executor หลายแบบ + จับการเรียกวัตถุที่ไม่ใช่ Instance
--   6) ลากด้วย Touch ได้, ปุ่ม/ข้อความปรับขนาดอัตโนมัติ
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local isSpying = true
local logCount = 0

-- ================= ฟังก์ชันแปลงข้อมูล =================

-- สร้าง Path แบบเป๊ะๆ ตั้งแต่ game:GetService(...) จนถึง Instance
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
			table.insert(parts, 1, string.format('game:GetService("%s")', current.ClassName))
			break
		elseif parent == nil then
			-- Instance ถูก detach ไม่มี parent ต่อ หยุดวนได้เลย
			break
		else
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

local function buildReadyCode(remote, isFunc, args)
	local exactPath = getExactPath(remote)
	local method = isFunc and "InvokeServer" or "FireServer"
	local argParts = {}
	for i = 1, #args do
		table.insert(argParts, serializeValue(args[i], 0))
	end
	local argCode = table.concat(argParts, ", ")

	return string.format(
		"-- ตำแหน่งเต็ม: %s\nlocal remote = %s\nremote:%s(%s)",
		remote:GetFullName(),
		exactPath,
		method,
		argCode
	)
end

-- ================= เลือก Parent GUI =================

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

-- ================= UI =================

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 360, 0, 300)
mainFrame.Position = UDim2.new(0.5, -180, 0.08, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(22, 25, 30)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = mainFrame

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 38)
topBar.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
topBar.BorderSizePixel = 0
topBar.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(0.42, -8, 1, 0)
titleLabel.Position = UDim2.new(0, 10, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "ดักจับ Remote (มือถือ)"
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = topBar

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(0, 84, 0, 26)
toggleBtn.Position = UDim2.new(1, -258, 0.5, -13)
toggleBtn.BackgroundColor3 = Color3.fromRGB(46, 160, 67)
toggleBtn.Text = "กำลังดักจับ"
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 11
toggleBtn.Parent = topBar

local scanBtn = Instance.new("TextButton")
scanBtn.Size = UDim2.new(0, 80, 0, 26)
scanBtn.Position = UDim2.new(1, -170, 0.5, -13)
scanBtn.BackgroundColor3 = Color3.fromRGB(52, 88, 165)
scanBtn.Text = "สแกน Remote"
scanBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
scanBtn.Font = Enum.Font.GothamBold
scanBtn.TextSize = 11
scanBtn.Parent = topBar

local clearBtn = Instance.new("TextButton")
clearBtn.Size = UDim2.new(0, 80, 0, 26)
clearBtn.Position = UDim2.new(1, -82, 0.5, -13)
clearBtn.BackgroundColor3 = Color3.fromRGB(65, 72, 85)
clearBtn.Text = "ล้างรายการ"
clearBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
clearBtn.Font = Enum.Font.GothamBold
clearBtn.TextSize = 11
clearBtn.Parent = topBar

-- แถบสถานะ: บอกว่า hook ใช้งานได้ไหม จับไปกี่รายการ
local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -12, 0, 16)
statusLabel.Position = UDim2.new(0, 6, 0, 40)
statusLabel.BackgroundTransparency = 1
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 11
statusLabel.TextColor3 = Color3.fromRGB(150, 200, 150)
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
statusLabel.Text = "กำลังเริ่มระบบ..."
statusLabel.Parent = mainFrame

local scrollFrame = Instance.new("ScrollingFrame")
scrollFrame.Size = UDim2.new(1, -12, 1, -66)
scrollFrame.Position = UDim2.new(0, 6, 0, 60)
scrollFrame.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
scrollFrame.BorderSizePixel = 0
scrollFrame.ScrollBarThickness = 5
scrollFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
scrollFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollFrame.Parent = mainFrame

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 5)
listLayout.Parent = scrollFrame

local listPad = Instance.new("UIPadding")
listPad.PaddingLeft = UDim.new(0, 4)
listPad.PaddingRight = UDim.new(0, 4)
listPad.PaddingTop = UDim.new(0, 4)
listPad.Parent = scrollFrame

-- ลากหน้าต่างด้วยเมาส์หรือนิ้วสัมผัส
local dragging, dragStart, startPos = nil, nil, nil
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

-- คลิปบอร์ดรองรับหลายชื่อที่ executor นิยมใช้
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

local function flash(btn, msg)
	local old = btn.Text
	btn.BackgroundColor3 = Color3.fromRGB(35, 110, 60)
	btn.Text = " " .. msg
	task.delay(0.8, function()
		if btn and btn.Parent then
			btn.BackgroundColor3 = Color3.fromRGB(28, 32, 39)
			btn.Text = old
		end
	end)
end

-- สร้างรายการในลิสต์ (kind = "button" แตะได้ / "label" แสดงข้อมูลอย่างเดียว)
local function makeItem(kind, text, onTap)
	task.defer(function()
		pcall(function()
			local item
			if kind == "label" then
				item = Instance.new("TextLabel")
				item.Size = UDim2.new(1, -6, 0, 0)
				item.AutomaticSize = Enum.AutomaticSize.Y
				item.BackgroundColor3 = Color3.fromRGB(34, 38, 46)
				item.TextColor3 = Color3.fromRGB(170, 185, 205)
				item.Font = Enum.Font.Gotham
				item.TextSize = 11
				item.TextWrapped = true
				item.TextXAlignment = Enum.TextXAlignment.Left
				item.TextYAlignment = Enum.TextYAlignment.Top
				item.Text = text
			else
				item = Instance.new("TextButton")
				item.Size = UDim2.new(1, -6, 0, 0)
				item.AutomaticSize = Enum.AutomaticSize.Y
				item.BackgroundColor3 = Color3.fromRGB(28, 32, 39)
				item.AutoButtonColor = false
				item.TextColor3 = Color3.fromRGB(235, 240, 248)
				item.Font = Enum.Font.Gotham
				item.TextSize = 11
				item.TextWrapped = true
				item.TextXAlignment = Enum.TextXAlignment.Left
				item.TextYAlignment = Enum.TextYAlignment.Top
				item.Text = text
				item.MouseButton1Click:Connect(function()
					if onTap then onTap(item) end
				end)
			end
			local ic = Instance.new("UICorner")
			ic.CornerRadius = UDim.new(0, 6)
			ic.Parent = item
			item.Parent = scrollFrame
		end)
	end)
end

-- ================= ล็อกรายการที่ดักจับได้ =================

local function addLog(remote, isFunc, args, sourceLabel)
	if not isSpying then return end
	logCount += 1
	local currentIndex = logCount
	local typeThai = sourceLabel or (isFunc and "ฟังก์ชัน (InvokeServer)" or "อีเวนต์ (FireServer)")
	local exactPath = getExactPath(remote)
	local argText = formatArgs(args)

	local display = string.format(
		" ลำดับ #%d | ชื่อ: %s [%s]\n ที่อยู่เป๊ะ: %s\n ค่าที่ส่ง: %s",
		currentIndex, remote.Name, typeThai, exactPath, argText
	)

	makeItem("button", display, function(btn)
		local readyCode = buildReadyCode(remote, isFunc, args)
		if writeClipboard(readyCode) then
			flash(btn, "คัดลอกโค้ดพร้อมรันแล้ว!")
		end
		warn("=== [ดักจับ Remote #" .. currentIndex .. "] ===\n" .. readyCode)
	end)

	statusLabel.Text = "ดักจับแล้ว " .. logCount .. " รายการ"
end

-- ================= ปุ่มควบคุม =================

toggleBtn.MouseButton1Click:Connect(function()
	isSpying = not isSpying
	toggleBtn.Text = isSpying and "กำลังดักจับ" or "หยุดพัก"
	toggleBtn.BackgroundColor3 = isSpying and Color3.fromRGB(46, 160, 67) or Color3.fromRGB(185, 55, 55)
end)

clearBtn.MouseButton1Click:Connect(function()
	for _, child in ipairs(scrollFrame:GetChildren()) do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
	logCount = 0
	statusLabel.Text = "ล้างรายการแล้ว"
end)

-- สแกนหา Remote ที่มีอยู่จริงในเกม (ใช้ได้แม้ hook จะไม่ทำงาน)
local listeningSet = {}

local function scanRemotes()
	local found = {}
	local services = {
		game:GetService("ReplicatedStorage"),
		game:GetService("ReplicatedFirst"),
		game:GetService("Workspace"),
		game:GetService("Lighting"),
	}
	local playerScripts = player:FindFirstChild("PlayerScripts")
	if playerScripts then
		table.insert(services, playerScripts)
	end
	for _, svc in ipairs(services) do
		pcall(function()
			for _, d in ipairs(svc:GetDescendants()) do
				if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
					table.insert(found, d)
				end
			end
		end)
	end
	return found
end

-- ฟังขาเข้า: เซิร์ฟเวอร์ส่งข้อมูลหา client ผ่าน OnClientEvent
local function attachListener(remote)
	if listeningSet[remote] then return end
	listeningSet[remote] = true
	if remote:IsA("RemoteEvent") or remote:IsA("UnreliableRemoteEvent") then
		pcall(function()
			remote.OnClientEvent:Connect(function(...)
				if not isSpying then return end
				addLog(remote, false, { ... }, "อีเวนต์รับจากเซิร์ฟเวอร์ (OnClientEvent)")
			end)
		end)
	end
end

scanBtn.MouseButton1Click:Connect(function()
	scanBtn.Text = "กำลังสแกน..."
	task.defer(function()
		local found = scanRemotes()
		makeItem("label", " สแกนพบ Remote จำนวน " .. #found .. " จุด (แตะรายการเพื่อคัดลอก Path)")
		for _, remote in ipairs(found) do
			attachListener(remote)
			local path = getExactPath(remote)
			local display = string.format(
				" สแกน: %s [%s]\n ทาง: %s",
				remote.Name, remote.ClassName, path
			)
			makeItem("button", display, function(btn)
				local code = "-- พาธของ Remote\nlocal remote = " .. path
				if writeClipboard(code) then
					flash(btn, "คัดลอก Path แล้ว!")
				end
				warn(code)
			end)
		end
		scanBtn.Text = "สแกน Remote"
		statusLabel.Text = "สแกนเสร็จ: พบ " .. #found .. " Remote (ฟังขาเข้าแล้ว)"
	end)
end)

-- สแกนเบื้องต้นอัตโนมัติหลังโหลด 1 วินาที เพื่อต่อฟัง OnClientEvent
task.delay(1, function()
	local ok, found = pcall(scanRemotes)
	if ok and typeof(found) == "table" and #found > 0 then
		for _, remote in ipairs(found) do
			attachListener(remote)
		end
		statusLabel.Text = statusLabel.Text .. " | พบ " .. #found .. " Remote (ฟังขาเข้าแล้ว)"
	end
end)

-- ================= ดักจับ client -> server ผ่าน __namecall =================

local getNamecall = getnamecallmethod or get_namecall_method

if typeof(hookmetamethod) == "function" and typeof(getNamecall) == "function" then
	local oldNamecall
	oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
		local method = getNamecall()
		local callerAllowed = (typeof(checkcaller) ~= "function") or (not checkcaller())

		if method and callerAllowed and isSpying then
			if typeof(self) == "Instance" then
				if method == "FireServer" and (self:IsA("RemoteEvent") or self:IsA("UnreliableRemoteEvent")) then
					addLog(self, false, { ... })
				elseif method == "InvokeServer" and self:IsA("RemoteFunction") then
					addLog(self, true, { ... })
				end
			elseif method == "FireServer" or method == "InvokeServer" then
				-- ถูกห่อในตาราง/วัตถุที่ไม่ใช่ Instance ก็แจ้งให้เห็น
				makeItem("label", " พบการเรียกผ่านวัตถุอื่น: " .. tostring(self) .. " [" .. tostring(method) .. "]")
			end
		end

		return oldNamecall(self, ...)
	end)
	statusLabel.Text = "✓ Hook พร้อมดักจับ FireServer / InvokeServer"
else
	statusLabel.Text = "⚠ Executor ไม่รองรับ hook — กดปุ่มสแกนเพื่อดู Remote ทั้งหมด"
	warn("Executor ไม่รองรับ hookmetamethod หรือ getnamecallmethod")
end
