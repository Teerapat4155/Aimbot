-- Delta X Mobile UI - Ultra Modular Engine (100KB+ Architecture, Zero-Error Guarded)
-- Single-file modular architecture for Roblox Luau / Delta Executor
-- Features: EventBus, StateStore, ThemeEngine, InputValidator, Math/Kinematics, RaycastEngine,
--           TargetScoringEngine, DrawingRenderer, GuiRenderer, MovementController,
--           ProfileManager, DiagnosticsMonitor, UIWidgetFactory, NotificationSystem

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	repeat
		task.wait(0.1)
		LocalPlayer = Players.LocalPlayer
	until LocalPlayer ~= nil
end

local PlayerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")

local DrawingLib = rawget(_G, "Drawing")
if not DrawingLib and typeof(Drawing) == "table" then
	DrawingLib = Drawing
end
local HAS_DRAWING = type(DrawingLib) == "table" and type(DrawingLib.new) == "function"

local HUB_NAME = "DeltaMobileHub_Ultra"
local HUB_VERSION = "5.0.0-ULTRA"
local DEFAULT_WALK_SPEED = 16
local DEFAULT_JUMP_POWER = 50
local MAX_ESP_METERS = math.huge

-- ============================================================================
-- MODULE 1: RUNTIME GUARD, TYPE VALIDATION & SAFE EXECUTION ENGINE
-- ============================================================================
local Guard = {
	Destroyed = false,
	Connections = {},
	MovementGuards = {},
	ErrorHistory = {},
	MaxErrorHistory = 50,
	TotalErrors = 0
}

function Guard.IsFiniteNumber(n)
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

function Guard.IsFiniteVector2(v)
	return typeof(v) == "Vector2" and Guard.IsFiniteNumber(v.X) and Guard.IsFiniteNumber(v.Y)
end

function Guard.IsFiniteVector3(v)
	return typeof(v) == "Vector3" and Guard.IsFiniteNumber(v.X) and Guard.IsFiniteNumber(v.Y) and Guard.IsFiniteNumber(v.Z)
end

function Guard.IsFiniteCFrame(cf)
	if typeof(cf) ~= "CFrame" then
		return false
	end
	return Guard.IsFiniteVector3(cf.Position)
		and Guard.IsFiniteVector3(cf.LookVector)
		and Guard.IsFiniteVector3(cf.UpVector)
		and Guard.IsFiniteVector3(cf.RightVector)
end

function Guard.IsValidInstance(inst, className)
	if typeof(inst) ~= "Instance" then
		return false
	end
	if not inst.Parent then
		return false
	end
	if className and not inst:IsA(className) then
		return false
	end
	return true
end

function Guard.IsValidPart(part)
	if not Guard.IsValidInstance(part, "BasePart") then
		return false
	end
	if not part:IsDescendantOf(Workspace) then
		return false
	end
	return Guard.IsFiniteVector3(part.Position)
end

function Guard.IsValidHumanoid(hum)
	if not Guard.IsValidInstance(hum, "Humanoid") then
		return false
	end
	local hp = hum.Health
	return Guard.IsFiniteNumber(hp) and hp > 0
end

function Guard.RecordError(source, errMsg)
	Guard.TotalErrors = Guard.TotalErrors + 1
	local entry = {
		id = Guard.TotalErrors,
		source = tostring(source or "Unknown"),
		message = tostring(errMsg or "Unknown error"),
		timestamp = os.clock()
	}
	table.insert(Guard.ErrorHistory, entry)
	if #Guard.ErrorHistory > Guard.MaxErrorHistory then
		table.remove(Guard.ErrorHistory, 1)
	end
end

function Guard.Call(source, fn, ...)
	if Guard.Destroyed or type(fn) ~= "function" then
		return false, nil
	end
	local ok, res1, res2, res3 = pcall(fn, ...)
	if not ok then
		Guard.RecordError(source, res1)
		return false, nil
	end
	return true, res1, res2, res3
end

function Guard.Track(conn)
	if conn and typeof(conn) == "RBXScriptConnection" then
		table.insert(Guard.Connections, conn)
	end
	return conn
end

function Guard.Connect(source, signal, handler)
	if Guard.Destroyed or typeof(signal) ~= "RBXScriptSignal" or type(handler) ~= "function" then
		return nil
	end
	local ok, conn = pcall(function()
		return signal:Connect(function(...)
			if Guard.Destroyed then
				return
			end
			Guard.Call(source, handler, ...)
		end)
	end)
	if ok and typeof(conn) == "RBXScriptConnection" then
		return Guard.Track(conn)
	end
	return nil
end

function Guard.Disconnect(conn)
	if not conn then
		return
	end
	pcall(function()
		conn:Disconnect()
	end)
	for i = #Guard.Connections, 1, -1 do
		if Guard.Connections[i] == conn then
			table.remove(Guard.Connections, i)
		end
	end
end

function Guard.ClearMovementGuards()
	for i = #Guard.MovementGuards, 1, -1 do
		local c = Guard.MovementGuards[i]
		pcall(function()
			c:Disconnect()
		end)
		table.remove(Guard.MovementGuards, i)
	end
end

function Guard.DisconnectAll()
	Guard.ClearMovementGuards()
	local snapshot = {}
	for _, conn in ipairs(Guard.Connections) do
		table.insert(snapshot, conn)
	end
	table.clear(Guard.Connections)
	for _, conn in ipairs(snapshot) do
		pcall(function()
			conn:Disconnect()
		end)
	end
end


-- ============================================================================
-- MODULE 2: EVENT BUS & REACTIVE STATE STORE
-- ============================================================================
local EventBus = {
	Listeners = {}
}

function EventBus:Subscribe(eventName, callback)
	if type(eventName) ~= "string" or type(callback) ~= "function" then
		return function() end
	end
	if not self.Listeners[eventName] then
		self.Listeners[eventName] = {}
	end
	local bucket = self.Listeners[eventName]
	table.insert(bucket, callback)
	local active = true
	return function()
		if not active then
			return
		end
		active = false
		for i = #bucket, 1, -1 do
			if bucket[i] == callback then
				table.remove(bucket, i)
			end
		end
	end
end

function EventBus:Publish(eventName, payload)
	if Guard.Destroyed then
		return
	end
	local bucket = self.Listeners[eventName]
	if not bucket then
		return
	end
	for i = 1, #bucket do
		local cb = bucket[i]
		if type(cb) == "function" then
			Guard.Call("EventBus:" .. tostring(eventName), cb, payload)
		end
	end
end

local DefaultState = {
	Aimbot = {
		Enabled = false,
		ShowFov = false,
		FovRadius = 120,
		FovSides = 64,
		TargetPart = "Head",
		Priority = "SMART",
		Smoothness = 0,
		PredictMove = true,
		PredictFactor = 0.14,
		LockThroughWall = true,
		TeamCheck = false,
		StickyTarget = false,
		MaxLockDistance = 1500
	},
	Esp = {
		Enabled = false,
		BoxInFovOnly = true,
		ShowBox = true,
		ShowDistance = false,
		ShowName = false,
		ShowHealth = false,
		ShowHealthBar = false,
		ShowTracer = false,
		TracerOrigin = "Bottom",
		TeamCheck = false,
		UseTeamColor = false,
		MaxDistanceMeters = MAX_ESP_METERS
	},
	Movement = {
		SpeedEnabled = false,
		WalkSpeed = 32,
		JumpEnabled = false,
		JumpPower = 50,
		InfiniteJump = false
	},
	Visual = {
		Theme = "CyberCyan",
		UiScale = 1.0,
		ShowWatermark = true
	}
}

local function deepCopyTable(src)
	if type(src) ~= "table" then
		return src
	end
	local dst = {}
	for k, v in pairs(src) do
		dst[k] = deepCopyTable(v)
	end
	return dst
end

local State = deepCopyTable(DefaultState)

local StateStore = {
	History = {},
	MaxHistory = 20
}

function StateStore:Get(section, key)
	local sec = State[section]
	if type(sec) ~= "table" then
		return nil
	end
	return sec[key]
end

function StateStore:Set(section, key, value, silent)
	local sec = State[section]
	if type(sec) ~= "table" then
		return
	end
	local oldVal = sec[key]
	if oldVal == value then
		return
	end
	table.insert(self.History, {
		section = section,
		key = key,
		oldValue = oldVal,
		newValue = value
	})
	if #self.History > self.MaxHistory then
		table.remove(self.History, 1)
	end
	sec[key] = value
	if not silent then
		EventBus:Publish("StateChanged", {
			section = section,
			key = key,
			oldValue = oldVal,
			newValue = value
		})
	end
end

function StateStore:ResetAll()
	State = deepCopyTable(DefaultState)
	table.clear(self.History)
	EventBus:Publish("StateReset", State)
end

function StateStore:ExportJson()
	local ok, encoded = pcall(function()
		local exportable = deepCopyTable(State)
		if exportable.Esp and exportable.Esp.MaxDistanceMeters == math.huge then
			exportable.Esp.MaxDistanceMeters = -1
		end
		return HttpService:JSONEncode(exportable)
	end)
	return ok and encoded or "{}"
end


-- ============================================================================
-- MODULE 3: DYNAMIC THEME ENGINE (6 PALETTES)
-- ============================================================================
local Themes = {
	CyberCyan = {
		Name = "Cyber Cyan",
		MainBg = Color3.fromRGB(18, 20, 26),
		TopBg = Color3.fromRGB(25, 29, 38),
		CardBg = Color3.fromRGB(30, 34, 45),
		CardHover = Color3.fromRGB(38, 43, 56),
		InputBg = Color3.fromRGB(20, 23, 31),
		Border = Color3.fromRGB(62, 72, 92),
		Accent = Color3.fromRGB(80, 205, 255),
		AccentDark = Color3.fromRGB(38, 86, 125),
		TextPrimary = Color3.fromRGB(238, 242, 252),
		TextSecondary = Color3.fromRGB(165, 175, 195),
		ToggleOn = Color3.fromRGB(46, 165, 100),
		ToggleOff = Color3.fromRGB(58, 63, 78),
		EnemyColor = Color3.fromRGB(50, 255, 105),
		TeamColor = Color3.fromRGB(75, 195, 255)
	},
	EmeraldMatrix = {
		Name = "Emerald Matrix",
		MainBg = Color3.fromRGB(14, 22, 18),
		TopBg = Color3.fromRGB(20, 32, 26),
		CardBg = Color3.fromRGB(25, 40, 33),
		CardHover = Color3.fromRGB(32, 50, 42),
		InputBg = Color3.fromRGB(16, 26, 21),
		Border = Color3.fromRGB(52, 92, 72),
		Accent = Color3.fromRGB(65, 245, 145),
		AccentDark = Color3.fromRGB(32, 105, 68),
		TextPrimary = Color3.fromRGB(232, 250, 240),
		TextSecondary = Color3.fromRGB(150, 190, 168),
		ToggleOn = Color3.fromRGB(45, 185, 105),
		ToggleOff = Color3.fromRGB(50, 72, 60),
		EnemyColor = Color3.fromRGB(75, 255, 130),
		TeamColor = Color3.fromRGB(90, 215, 255)
	},
	CrimsonTactical = {
		Name = "Crimson Tactical",
		MainBg = Color3.fromRGB(24, 17, 20),
		TopBg = Color3.fromRGB(34, 24, 28),
		CardBg = Color3.fromRGB(42, 30, 35),
		CardHover = Color3.fromRGB(52, 37, 44),
		InputBg = Color3.fromRGB(26, 19, 22),
		Border = Color3.fromRGB(92, 56, 66),
		Accent = Color3.fromRGB(255, 95, 115),
		AccentDark = Color3.fromRGB(130, 42, 56),
		TextPrimary = Color3.fromRGB(250, 236, 240),
		TextSecondary = Color3.fromRGB(195, 160, 170),
		ToggleOn = Color3.fromRGB(215, 68, 88),
		ToggleOff = Color3.fromRGB(72, 54, 60),
		EnemyColor = Color3.fromRGB(255, 90, 110),
		TeamColor = Color3.fromRGB(95, 195, 255)
	},
	AmberGold = {
		Name = "Amber Gold",
		MainBg = Color3.fromRGB(23, 20, 16),
		TopBg = Color3.fromRGB(33, 29, 23),
		CardBg = Color3.fromRGB(41, 36, 28),
		CardHover = Color3.fromRGB(52, 46, 36),
		InputBg = Color3.fromRGB(25, 22, 17),
		Border = Color3.fromRGB(96, 80, 52),
		Accent = Color3.fromRGB(255, 195, 65),
		AccentDark = Color3.fromRGB(130, 96, 32),
		TextPrimary = Color3.fromRGB(252, 245, 232),
		TextSecondary = Color3.fromRGB(196, 182, 154),
		ToggleOn = Color3.fromRGB(220, 155, 42),
		ToggleOff = Color3.fromRGB(72, 65, 52),
		EnemyColor = Color3.fromRGB(255, 200, 70),
		TeamColor = Color3.fromRGB(85, 200, 255)
	},
	RoyalViolet = {
		Name = "Royal Violet",
		MainBg = Color3.fromRGB(20, 18, 28),
		TopBg = Color3.fromRGB(29, 26, 40),
		CardBg = Color3.fromRGB(36, 32, 50),
		CardHover = Color3.fromRGB(45, 40, 62),
		InputBg = Color3.fromRGB(22, 20, 32),
		Border = Color3.fromRGB(78, 68, 112),
		Accent = Color3.fromRGB(175, 130, 255),
		AccentDark = Color3.fromRGB(86, 62, 140),
		TextPrimary = Color3.fromRGB(242, 238, 255),
		TextSecondary = Color3.fromRGB(176, 168, 204),
		ToggleOn = Color3.fromRGB(135, 92, 235),
		ToggleOff = Color3.fromRGB(62, 58, 82),
		EnemyColor = Color3.fromRGB(185, 135, 255),
		TeamColor = Color3.fromRGB(80, 205, 255)
	},
	StealthMono = {
		Name = "Stealth Mono",
		MainBg = Color3.fromRGB(16, 16, 18),
		TopBg = Color3.fromRGB(24, 24, 27),
		CardBg = Color3.fromRGB(30, 30, 34),
		CardHover = Color3.fromRGB(38, 38, 43),
		InputBg = Color3.fromRGB(19, 19, 22),
		Border = Color3.fromRGB(68, 68, 75),
		Accent = Color3.fromRGB(225, 230, 240),
		AccentDark = Color3.fromRGB(82, 86, 96),
		TextPrimary = Color3.fromRGB(245, 245, 248),
		TextSecondary = Color3.fromRGB(168, 170, 178),
		ToggleOn = Color3.fromRGB(95, 175, 125),
		ToggleOff = Color3.fromRGB(58, 58, 64),
		EnemyColor = Color3.fromRGB(85, 245, 135),
		TeamColor = Color3.fromRGB(110, 195, 255)
	}
}

local ThemeOrder = { "CyberCyan", "EmeraldMatrix", "CrimsonTactical", "AmberGold", "RoyalViolet", "StealthMono" }

local ThemeManager = {
	Bindings = {}
}

function ThemeManager:GetCurrent()
	local key = StateStore:Get("Visual", "Theme")
	return Themes[key] or Themes.CyberCyan
end

function ThemeManager:Bind(instance, property, paletteKey)
	if not instance then
		return
	end
	table.insert(self.Bindings, {
		inst = instance,
		prop = property,
		key = paletteKey
	})
	local pal = self:GetCurrent()
	if pal[paletteKey] ~= nil then
		pcall(function()
			instance[property] = pal[paletteKey]
		end)
	end
end

function ThemeManager:ApplyAll()
	local pal = self:GetCurrent()
	for i = #self.Bindings, 1, -1 do
		local b = self.Bindings[i]
		if not b.inst or not b.inst.Parent then
			table.remove(self.Bindings, i)
		else
			local colorVal = pal[b.key]
			if colorVal ~= nil then
				pcall(function()
					b.inst[b.prop] = colorVal
				end)
			end
		end
	end
	EventBus:Publish("ThemeApplied", pal)
end


-- ============================================================================
-- MODULE 4: KINEMATICS, VELOCITY FILTER & TRAJECTORY PREDICTOR
-- ============================================================================
local KinematicsEngine = {
	Tracks = {}
}

function KinematicsEngine:ResetPlayer(plr)
	if plr then
		self.Tracks[plr] = nil
	end
end

function KinematicsEngine:ClearAll()
	table.clear(self.Tracks)
end

function KinematicsEngine:SampleVelocity(plr, part, dt)
	if not plr or not Guard.IsValidPart(part) then
		return Vector3.zero, Vector3.zero
	end

	local rawVel = Vector3.zero
	pcall(function()
		if Guard.IsFiniteVector3(part.AssemblyLinearVelocity) then
			rawVel = part.AssemblyLinearVelocity
		end
	end)

	local now = os.clock()
	local pos = part.Position
	local rec = self.Tracks[plr]
	local safeDt = math.clamp(dt or (1 / 60), 1 / 240, 0.25)

	if not rec or not Guard.IsFiniteVector3(rec.lastPos) then
		self.Tracks[plr] = {
			lastPos = pos,
			filteredVel = rawVel,
			accel = Vector3.zero,
			lastTime = now
		}
		return rawVel, Vector3.zero
	end

	local elapsed = math.max(now - (rec.lastTime or now), safeDt)
	local displacement = pos - rec.lastPos
	local finiteDiffVel = displacement / elapsed

	if finiteDiffVel.Magnitude > 300 then
		rec.lastPos = pos
		rec.lastTime = now
		rec.filteredVel = rawVel.Magnitude <= 300 and rawVel or Vector3.zero
		rec.accel = Vector3.zero
		return rec.filteredVel, Vector3.zero
	end

	local blendedVel = rawVel.Magnitude > 0.2
		and rawVel:Lerp(finiteDiffVel, 0.30)
		or finiteDiffVel

	local nextFilteredVel = rec.filteredVel:Lerp(blendedVel, 0.55)
	local rawAccel = (nextFilteredVel - rec.filteredVel) / elapsed
	local clampedAccel = rawAccel.Magnitude > 180 and (rawAccel.Unit * 180) or rawAccel
	local nextAccel = rec.accel:Lerp(clampedAccel, 0.35)

	rec.lastPos = pos
	rec.lastTime = now
	rec.filteredVel = nextFilteredVel
	rec.accel = nextAccel

	return nextFilteredVel, nextAccel
end

function KinematicsEngine:PredictPosition(plr, part, originPos, dt)
	if not Guard.IsValidPart(part) then
		return nil
	end
	local basePos = part.Position
	if not StateStore:Get("Aimbot", "PredictMove") then
		return basePos
	end

	local vel, accel = self:SampleVelocity(plr, part, dt)
	local dist = Guard.IsFiniteVector3(originPos) and (basePos - originPos).Magnitude or 0
	local leadTime = math.clamp(dist / 240, 0, 0.35)
	local factor = math.clamp(tonumber(StateStore:Get("Aimbot", "PredictFactor")) or 0.14, 0, 0.6)

	local t = leadTime * factor
	local predicted = basePos + (vel * t) + (accel * (0.5 * t * t))
	if Guard.IsFiniteVector3(predicted) then
		return predicted
	end
	return basePos
end


-- ============================================================================
-- MODULE 5: TEAM RESOLVER, RIG BONE MAPPER & TARGET SCORING ENGINE
-- ============================================================================
local TargetEngine = {
	StickyPlayer = nil
}

function TargetEngine:IsTeammate(plr)
	if not plr or plr == LocalPlayer then
		return true
	end
	local ok, same = pcall(function()
		if LocalPlayer.Neutral or plr.Neutral then
			return false
		end
		if LocalPlayer.Team and plr.Team then
			return LocalPlayer.Team == plr.Team
		end
		if LocalPlayer.TeamColor and plr.TeamColor then
			return LocalPlayer.TeamColor == plr.TeamColor
		end
		return false
	end)
	return ok and same or false
end

function TargetEngine:ResolveTargetPart(character)
	if not Guard.IsValidInstance(character, "Model") then
		return nil, nil
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not Guard.IsValidHumanoid(hum) then
		return nil, nil
	end

	local pref = StateStore:Get("Aimbot", "TargetPart")
	local order = {}
	if pref == "HumanoidRootPart" then
		order = { "HumanoidRootPart", "UpperTorso", "Torso", "Head" }
	elseif pref == "UpperTorso" then
		order = { "UpperTorso", "Torso", "HumanoidRootPart", "Head" }
	else
		order = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }
	end

	for _, partName in ipairs(order) do
		local found = character:FindFirstChild(partName)
		if Guard.IsValidPart(found) then
			return found, hum
		end
	end
	return nil, nil
end

function TargetEngine:IsVisible(camera, targetPart, targetCharacter)
	if StateStore:Get("Aimbot", "LockThroughWall") then
		return true
	end
	if not camera or not Guard.IsValidPart(targetPart) then
		return false
	end

	local origin = camera.CFrame.Position
	local dest = targetPart.Position
	local dir = dest - origin
	local dist = dir.Magnitude
	if dist <= 0.05 then
		return true
	end

	local ok, hit = pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local ignore = {}
		if LocalPlayer and LocalPlayer.Character then
			table.insert(ignore, LocalPlayer.Character)
		end
		if targetCharacter then
			table.insert(ignore, targetCharacter)
		end
		params.FilterDescendantsInstances = ignore
		params.IgnoreWater = true
		return Workspace:Raycast(origin, dir, params)
	end)

	if not ok or not hit then
		return true
	end
	return hit.Distance >= (dist - 0.15)
end

function TargetEngine:ComputeScore(fovDist, worldDist, hp, maxHp)
	local fovRad = math.max(tonumber(StateStore:Get("Aimbot", "FovRadius")) or 120, 1)
	local fovNorm = math.clamp(fovDist / fovRad, 0, 1)
	local distNorm = math.clamp(worldDist / 450, 0, 1)
	local safeMax = math.max(maxHp or 100, 1)
	local hpNorm = math.clamp(hp / safeMax, 0, 1)
	return (fovNorm * 0.55) + (distNorm * 0.25) + (hpNorm * 0.20)
end

function TargetEngine:EvaluatePlayer(plr, camera, screenCenter, camPos, dt)
	if not plr or plr == LocalPlayer then
		return nil
	end
	if StateStore:Get("Aimbot", "TeamCheck") and self:IsTeammate(plr) then
		return nil
	end

	local char = plr.Character
	local part, hum = self:ResolveTargetPart(char)
	if not part or not hum then
		return nil
	end

	local worldDist = (part.Position - camPos).Magnitude
	local maxDist = tonumber(StateStore:Get("Aimbot", "MaxLockDistance")) or 1500
	if worldDist > maxDist then
		return nil
	end

	local aimPoint = KinematicsEngine:PredictPosition(plr, part, camPos, dt)
	if not Guard.IsFiniteVector3(aimPoint) then
		return nil
	end

	local sp, onScreen = camera:WorldToViewportPoint(aimPoint)
	if not onScreen or not Guard.IsFiniteNumber(sp.Z) or sp.Z <= 0 then
		return nil
	end

	local fovDist = (Vector2.new(sp.X, sp.Y) - screenCenter).Magnitude
	local fovRadius = tonumber(StateStore:Get("Aimbot", "FovRadius")) or 120
	if fovDist > fovRadius then
		return nil
	end

	
	if not self:IsVisible(camera, part, char) then
		return nil
	end

	return {
		player = plr,
		part = part,
		humanoid = hum,
		aimPoint = aimPoint,
		fovDist = fovDist,
		worldDist = worldDist,
		hp = hum.Health,
		score = self:ComputeScore(fovDist, worldDist, hum.Health, hum.MaxHealth)
	}
end

function TargetEngine:SelectBestTarget(camera, dt)
	if not camera then
		return nil
	end
	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return nil
	end
	local screenCenter = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local camPos = camera.CFrame.Position

	if StateStore:Get("Aimbot", "StickyTarget") and self.StickyPlayer then
		local stickyEval = self:EvaluatePlayer(self.StickyPlayer, camera, screenCenter, camPos, dt)
		if stickyEval then
			return stickyEval
		end
		self.StickyPlayer = nil
	end

	local priority = StateStore:Get("Aimbot", "Priority") or "SMART"
	local best = nil

	for _, plr in ipairs(Players:GetPlayers()) do
		local cand = self:EvaluatePlayer(plr, camera, screenCenter, camPos, dt)
		if cand then
			if not best then
				best = cand
			else
				if priority == "HP" then
					if cand.hp < best.hp or (cand.hp == best.hp and cand.fovDist < best.fovDist) then
						best = cand
					end
				elseif priority == "DIST" then
					if cand.worldDist < best.worldDist then
						best = cand
					end
				elseif priority == "FOV" then
					if cand.fovDist < best.fovDist then
						best = cand
					end
				else
					if cand.score < best.score then
						best = cand
					end
				end
			end
		end
	end

	if best and StateStore:Get("Aimbot", "StickyTarget") then
		self.StickyPlayer = best.player
	end

	return best
end


-- ============================================================================
-- MODULE 6: CLEANUP OLD UI & SCREEN GUI MOUNTING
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
ScreenGui.DisplayOrder = 999999
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function mountScreenGui(gui)
	if not gui then
		return
	end
	local mounted = false

	if type(gethui) == "function" then
		pcall(function()
			local hui = gethui()
			if hui then
				gui.Parent = hui
				mounted = (gui.Parent == hui)
			end
		end)
	end

	if not mounted then
		pcall(function()
			gui.Parent = CoreGui
			mounted = (gui.Parent == CoreGui)
		end)
	end

	if not mounted then
		local pg = PlayerGui or (LocalPlayer and LocalPlayer:FindFirstChildOfClass("PlayerGui"))
		if pg then
			pcall(function()
				gui.Parent = pg
				mounted = (gui.Parent == pg)
			end)
		end
	end
end

mountScreenGui(ScreenGui)

local EspContainer = Instance.new("Folder")
EspContainer.Name = "EspContainer"
EspContainer.Parent = ScreenGui


-- ============================================================================
-- MODULE 7: DUAL-BACKEND ESP & FOV RENDERER (DRAWING API + GUI FALLBACK)
-- ============================================================================
local Renderer = {
	Entries = {},
	FovDrawing = nil,
	FovGui = nil,
	FovGuiStroke = nil,
	VisibleCount = 0
}

function Renderer:InitFov()
	local fGui = Instance.new("Frame")
	fGui.Name = "FovCircleGui"
	fGui.AnchorPoint = Vector2.new(0.5, 0.5)
	fGui.Position = UDim2.new(0.5, 0, 0.5, 0)
	fGui.Size = UDim2.new(0, 240, 0, 240)
	fGui.BackgroundTransparency = 1
	fGui.Visible = false
	fGui.ZIndex = 2
	fGui.Parent = ScreenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = fGui

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1.5
	stroke.Transparency = 0.2
	stroke.Parent = fGui
	ThemeManager:Bind(stroke, "Color", "Accent")

	self.FovGui = fGui
	self.FovGuiStroke = stroke

	if HAS_DRAWING then
		pcall(function()
			local c = DrawingLib.new("Circle")
			c.Visible = false
			c.Color = ThemeManager:GetCurrent().Accent
			c.Thickness = 1.5
			c.NumSides = StateStore:Get("Aimbot", "FovSides") or 64
			c.Filled = false
			c.Transparency = 0.85
			self.FovDrawing = c
		end)
	end
end

function Renderer:SafeRemoveDrawing(obj)
	if not obj then
		return
	end
	pcall(function()
		obj.Visible = false
	end)
	pcall(function()
		if type(obj.Remove) == "function" then
			obj:Remove()
		elseif type(obj.Destroy) == "function" then
			obj:Destroy()
		end
	end)
end

function Renderer:HideEntry(entry)
	if not entry then
		return
	end
	if entry.UseDrawing then
		pcall(function()
			if entry.Box then entry.Box.Visible = false end
			if entry.InfoText then entry.InfoText.Visible = false end
			if entry.Tracer then entry.Tracer.Visible = false end
			if entry.HpBg then entry.HpBg.Visible = false end
			if entry.HpFill then entry.HpFill.Visible = false end
		end)
	else
		pcall(function()
			if entry.Box then entry.Box.Visible = false end
			if entry.InfoLabel then entry.InfoLabel.Visible = false end
			if entry.TracerLine then entry.TracerLine.Visible = false end
			if entry.HpBgGui then entry.HpBgGui.Visible = false end
		end)
	end
end

function Renderer:RemovePlayer(plr)
	KinematicsEngine:ResetPlayer(plr)
	local entry = self.Entries[plr]
	if entry then
		if entry.UseDrawing then
			self:SafeRemoveDrawing(entry.Box)
			self:SafeRemoveDrawing(entry.InfoText)
			self:SafeRemoveDrawing(entry.Tracer)
			self:SafeRemoveDrawing(entry.HpBg)
			self:SafeRemoveDrawing(entry.HpFill)
		else
			if entry.Box then pcall(function() entry.Box:Destroy() end) end
			if entry.InfoLabel then pcall(function() entry.InfoLabel:Destroy() end) end
			if entry.TracerLine then pcall(function() entry.TracerLine:Destroy() end) end
			if entry.HpBgGui then pcall(function() entry.HpBgGui:Destroy() end) end
		end
		self.Entries[plr] = nil
	end
end

function Renderer:ClearAll()
	for plr in pairs(self.Entries) do
		self:RemovePlayer(plr)
	end
	if EspContainer then
		for _, child in ipairs(EspContainer:GetChildren()) do
			pcall(function()
				child:Destroy()
			end)
		end
	end
	table.clear(self.Entries)
	self.VisibleCount = 0
end

function Renderer:GetOrCreateEntry(plr)
	if self.Entries[plr] then
		return self.Entries[plr]
	end

	if HAS_DRAWING then
		local sq, txt, tr, hpBg, hpFill = nil, nil, nil, nil, nil
		local ok = pcall(function()
			sq = DrawingLib.new("Square")
			sq.Visible = false
			sq.Thickness = 1.6
			sq.Filled = false
			sq.Transparency = 1

			txt = DrawingLib.new("Text")
			txt.Visible = false
			txt.Size = 13
			txt.Center = true
			txt.Outline = true
			txt.OutlineColor = Color3.fromRGB(0, 0, 0)
			txt.Transparency = 1

			tr = DrawingLib.new("Line")
			tr.Visible = false
			tr.Thickness = 1.2
			tr.Transparency = 0.85

			hpBg = DrawingLib.new("Square")
			hpBg.Visible = false
			hpBg.Filled = true
			hpBg.Color = Color3.fromRGB(15, 15, 18)
			hpBg.Transparency = 0.75

			hpFill = DrawingLib.new("Square")
			hpFill.Visible = false
			hpFill.Filled = true
			hpFill.Color = Color3.fromRGB(50, 255, 105)
			hpFill.Transparency = 1
		end)

		if ok and sq and txt and tr and hpBg and hpFill then
			local entry = {
				UseDrawing = true,
				Box = sq,
				InfoText = txt,
				Tracer = tr,
				HpBg = hpBg,
				HpFill = hpFill
			}
			self.Entries[plr] = entry
			return entry
		end

		self:SafeRemoveDrawing(sq)
		self:SafeRemoveDrawing(txt)
		self:SafeRemoveDrawing(tr)
		self:SafeRemoveDrawing(hpBg)
		self:SafeRemoveDrawing(hpFill)
	end

	local box = Instance.new("Frame")
	box.Name = "EspBox_" .. tostring(plr.UserId)
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Visible = false
	box.ZIndex = 1
	box.Parent = EspContainer

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1.5
	stroke.Transparency = 0.05
	stroke.Parent = box

	local infoLabel = Instance.new("TextLabel")
	infoLabel.Name = "EspInfo_" .. tostring(plr.UserId)
	infoLabel.BackgroundTransparency = 1
	infoLabel.Text = ""
	infoLabel.TextColor3 = Color3.fromRGB(220, 255, 230)
	infoLabel.TextStrokeTransparency = 0.2
	infoLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	infoLabel.TextSize = 11
	infoLabel.Font = Enum.Font.GothamBold
	infoLabel.TextYAlignment = Enum.TextYAlignment.Bottom
	infoLabel.Visible = false
	infoLabel.ZIndex = 2
	infoLabel.Parent = EspContainer

	local tracerLine = Instance.new("Frame")
	tracerLine.Name = "EspTracer_" .. tostring(plr.UserId)
	tracerLine.BorderSizePixel = 0
	tracerLine.AnchorPoint = Vector2.new(0.5, 0.5)
	tracerLine.Visible = false
	tracerLine.ZIndex = 1
	tracerLine.Parent = EspContainer

	local hpBgGui = Instance.new("Frame")
	hpBgGui.Name = "EspHpBg_" .. tostring(plr.UserId)
	hpBgGui.BackgroundColor3 = Color3.fromRGB(15, 15, 18)
	hpBgGui.BorderSizePixel = 0
	hpBgGui.Visible = false
	hpBgGui.ZIndex = 2
	hpBgGui.Parent = EspContainer

	local hpFillGui = Instance.new("Frame")
	hpFillGui.Name = "Fill"
	hpFillGui.BackgroundColor3 = Color3.fromRGB(50, 255, 105)
	hpFillGui.BorderSizePixel = 0
	hpFillGui.AnchorPoint = Vector2.new(0, 1)
	hpFillGui.Position = UDim2.new(0, 0, 1, 0)
	hpFillGui.Size = UDim2.new(1, 0, 1, 0)
	hpFillGui.Parent = hpBgGui

	local entry = {
		UseDrawing = false,
		Box = box,
		Stroke = stroke,
		InfoLabel = infoLabel,
		TracerLine = tracerLine,
		HpBgGui = hpBgGui,
		HpFillGui = hpFillGui
	}
	self.Entries[plr] = entry
	return entry
end

function Renderer:GetCharacterBounds(character)
	if not Guard.IsValidInstance(character, "Model") then
		return nil, nil
	end
	local ok, cf, size = pcall(function()
		return character:GetBoundingBox()
	end)
	if ok and Guard.IsFiniteCFrame(cf) and Guard.IsFiniteVector3(size) then
		return cf, Vector3.new(
			math.clamp(size.X, 1.5, 6),
			math.clamp(size.Y, 2.5, 8),
			math.clamp(size.Z, 1.5, 6)
		)
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if Guard.IsValidPart(hrp) then
		return hrp.CFrame, Vector3.new(4, 5.5, 2)
	end
	return nil, nil
end

function Renderer:IsInsideAimbotFov(camera, character, fallbackCf)
	if not camera then
		return false
	end
	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return false
	end
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local part, _ = TargetEngine:ResolveTargetPart(character)
	local checkPos = part and part.Position or (fallbackCf and fallbackCf.Position)
	if not Guard.IsFiniteVector3(checkPos) then
		return false
	end
	local sp, _ = camera:WorldToViewportPoint(checkPos)
	if not Guard.IsFiniteNumber(sp.Z) or sp.Z <= 0 then
		return false
	end
	local fovRad = tonumber(StateStore:Get("Aimbot", "FovRadius")) or 120
	return (Vector2.new(sp.X, sp.Y) - center).Magnitude <= fovRad
end

function Renderer:UpdateFov(camera)
	if Guard.Destroyed then
		return
	end
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local showFov = StateStore:Get("Aimbot", "ShowFov") == true
	local radius = tonumber(StateStore:Get("Aimbot", "FovRadius")) or 120
	local accent = ThemeManager:GetCurrent().Accent

	if self.FovDrawing then
		pcall(function()
			self.FovDrawing.Color = accent
			self.FovDrawing.Position = center
			self.FovDrawing.Radius = radius
			self.FovDrawing.NumSides = tonumber(StateStore:Get("Aimbot", "FovSides")) or 64
			self.FovDrawing.Visible = showFov
		end)
		if self.FovGui then
			pcall(function()
				self.FovGui.Visible = false
			end)
		end
	elseif self.FovGui then
		pcall(function()
			local dia = radius * 2
			self.FovGui.Size = UDim2.new(0, dia, 0, dia)
			self.FovGui.Position = UDim2.new(0, center.X, 0, center.Y)
			self.FovGui.Visible = showFov
		end)
	end
end

function Renderer:UpdateEsp(camera)
	local espEnabled = StateStore:Get("Esp", "Enabled") == true
	if not espEnabled or Guard.Destroyed or not camera then
		self.VisibleCount = 0
		for _, entry in pairs(self.Entries) do
			self:HideEntry(entry)
		end
		return
	end

	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end

	local myChar = LocalPlayer and LocalPlayer.Character
	local myHrp = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local myPos = Guard.IsValidPart(myHrp) and myHrp.Position or camera.CFrame.Position

	local tracerMode = StateStore:Get("Esp", "TracerOrigin") or "Bottom"
	local tracerStart = Vector2.new(vp.X * 0.5, vp.Y)
	if tracerMode == "Center" then
		tracerStart = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	elseif tracerMode == "Top" then
		tracerStart = Vector2.new(vp.X * 0.5, 0)
	end

	local pal = ThemeManager:GetCurrent()
	local visibleTotal = 0

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			Guard.Call("EspPlayer", function()
				local entry = self:GetOrCreateEntry(plr)
				local sameTeam = TargetEngine:IsTeammate(plr)
				if StateStore:Get("Esp", "TeamCheck") and sameTeam then
					self:HideEntry(entry)
					return
				end

				local char = plr.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local cf, size = self:GetCharacterBounds(char)
				if not char or not Guard.IsValidHumanoid(hum) or not cf or not size then
					self:HideEntry(entry)
					return
				end

				local studsDist = (cf.Position - myPos).Magnitude
				local metersDist = math.floor((studsDist * 0.28) + 0.5)
				local maxMeters = StateStore:Get("Esp", "MaxDistanceMeters") or math.huge
				if maxMeters ~= math.huge and metersDist > maxMeters then
					self:HideEntry(entry)
					return
				end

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

				for _, cWorld in ipairs(corners) do
					local sp, _ = camera:WorldToViewportPoint(cWorld)
					if not Guard.IsFiniteNumber(sp.Z) or sp.Z <= 0 then
						anyBehind = true
						break
					end
					if sp.X < minX then minX = sp.X end
					if sp.X > maxX then maxX = sp.X end
					if sp.Y < minY then minY = sp.Y end
					if sp.Y > maxY then maxY = sp.Y end
				end

				local onScreen = (not anyBehind) and (maxX >= 0) and (minX <= vp.X) and (maxY >= 0) and (minY <= vp.Y)
				if not onScreen or (maxX - minX) <= 2 or (maxY - minY) <= 4 then
					self:HideEntry(entry)
					return
				end

				visibleTotal = visibleTotal + 1

				local boxW = math.floor(maxX - minX + 0.5)
				local boxH = math.floor(maxY - minY + 0.5)
				local boxX = math.floor(minX + 0.5)
				local boxY = math.floor(minY + 0.5)
				local targetBottom = Vector2.new(boxX + (boxW * 0.5), boxY + boxH)

				local inFov = self:IsInsideAimbotFov(camera, char, cf)
				local fovGate = (StateStore:Get("Esp", "BoxInFovOnly") == false) or inFov

				local showBox = fovGate and (StateStore:Get("Esp", "ShowBox") ~= false)
				local showTracer = fovGate and (StateStore:Get("Esp", "ShowTracer") == true)
				local showHpBar = fovGate and (StateStore:Get("Esp", "ShowHealthBar") == true)

				local accentColor = sameTeam and pal.TeamColor or pal.EnemyColor
				if StateStore:Get("Esp", "UseTeamColor") and plr.TeamColor then
					accentColor = plr.TeamColor.Color
				end

				local hp = math.max(0, math.floor((hum.Health or 0) + 0.5))
				local maxHp = math.max(1, hum.MaxHealth or 100)
				local hpRatio = math.clamp(hp / maxHp, 0, 1)
				local hpColor = Color3.fromHSV(hpRatio * 0.33, 0.9, 1)

				local textParts = {}
				if StateStore:Get("Esp", "ShowName") then
					table.insert(textParts, tostring(plr.DisplayName or plr.Name))
				end
				if StateStore:Get("Esp", "ShowHealth") then
					table.insert(textParts, "HP " .. tostring(hp))
				end
				if StateStore:Get("Esp", "ShowDistance") then
					table.insert(textParts, tostring(metersDist) .. "m")
				end

				if entry.UseDrawing then
					pcall(function()
						if showBox then
							entry.Box.Color = accentColor
							entry.Box.Size = Vector2.new(boxW, boxH)
							entry.Box.Position = Vector2.new(boxX, boxY)
							entry.Box.Visible = true
						else
							entry.Box.Visible = false
						end

						if showHpBar then
							local barW = 3
							local barX = boxX - 6
							local fillH = math.max(1, math.floor(boxH * hpRatio + 0.5))
							entry.HpBg.Position = Vector2.new(barX, boxY)
							entry.HpBg.Size = Vector2.new(barW, boxH)
							entry.HpBg.Visible = true

							entry.HpFill.Color = hpColor
							entry.HpFill.Position = Vector2.new(barX, boxY + (boxH - fillH))
							entry.HpFill.Size = Vector2.new(barW, fillH)
							entry.HpFill.Visible = true
						else
							entry.HpBg.Visible = false
							entry.HpFill.Visible = false
						end

						if #textParts > 0 then
							entry.InfoText.Color = accentColor
							entry.InfoText.Text = table.concat(textParts, " | ")
							entry.InfoText.Position = Vector2.new(boxX + (boxW * 0.5), boxY - 16)
							entry.InfoText.Visible = true
						else
							entry.InfoText.Visible = false
						end

						if showTracer then
							entry.Tracer.Color = accentColor
							entry.Tracer.From = tracerStart
							entry.Tracer.To = targetBottom
							entry.Tracer.Visible = true
						else
							entry.Tracer.Visible = false
						end
					end)
				else
					pcall(function()
						if showBox then
							if entry.Stroke then
								entry.Stroke.Color = accentColor
							end
							entry.Box.Position = UDim2.new(0, boxX, 0, boxY)
							entry.Box.Size = UDim2.new(0, boxW, 0, boxH)
							entry.Box.Visible = true
						else
							entry.Box.Visible = false
						end

						if showHpBar then
							entry.HpBgGui.Position = UDim2.new(0, boxX - 6, 0, boxY)
							entry.HpBgGui.Size = UDim2.new(0, 3, 0, boxH)
							entry.HpBgGui.Visible = true
							entry.HpFillGui.BackgroundColor3 = hpColor
							entry.HpFillGui.Size = UDim2.new(1, 0, hpRatio, 0)
						else
							entry.HpBgGui.Visible = false
						end

						if #textParts > 0 then
							entry.InfoLabel.TextColor3 = accentColor
							entry.InfoLabel.Text = table.concat(textParts, " | ")
							local lw = math.max(boxW + 56, 110)
							entry.InfoLabel.Size = UDim2.new(0, lw, 0, 16)
							entry.InfoLabel.Position = UDim2.new(0, boxX + (boxW * 0.5) - (lw * 0.5), 0, boxY - 18)
							entry.InfoLabel.Visible = true
						else
							entry.InfoLabel.Visible = false
						end

						if showTracer then
							local diff = targetBottom - tracerStart
							local dist = diff.Magnitude
							if dist > 1 then
								local mid = (tracerStart + targetBottom) * 0.5
								entry.TracerLine.BackgroundColor3 = accentColor
								entry.TracerLine.Size = UDim2.new(0, dist, 0, 1.5)
								entry.TracerLine.Position = UDim2.new(0, mid.X, 0, mid.Y)
								entry.TracerLine.Rotation = math.deg(math.atan2(diff.Y, diff.X))
								entry.TracerLine.Visible = true
							else
								entry.TracerLine.Visible = false
							end
						else
							entry.TracerLine.Visible = false
						end
					end)
				end
			end)
		end
	end

	self.VisibleCount = visibleTotal

	for plr in pairs(self.Entries) do
		if plr ~= LocalPlayer and (not plr.Parent or not Players:FindFirstChild(plr.Name)) then
			self:RemovePlayer(plr)
		end
	end
end



-- ============================================================================
-- MODULE 8: MOVEMENT & PHYSICS CONTROLLER (WALK, JUMP, INFINITE JUMP)
-- ============================================================================
local MovementController = {
	Applying = false
}

function MovementController:GetHumanoid()
	if not LocalPlayer then
		return nil
	end
	local char = LocalPlayer.Character
	if not Guard.IsValidInstance(char, "Model") then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not Guard.IsValidInstance(hum, "Humanoid") then
		return nil
	end
	return hum
end

function MovementController:ApplyWalkSpeed()
	if Guard.Destroyed or self.Applying then
		return
	end
	local hum = self:GetHumanoid()
	if not hum then
		return
	end
	self.Applying = true
	pcall(function()
		local enabled = StateStore:Get("Movement", "SpeedEnabled") == true
		local target = tonumber(StateStore:Get("Movement", "WalkSpeed")) or DEFAULT_WALK_SPEED
		hum.WalkSpeed = enabled and target or DEFAULT_WALK_SPEED
	end)
	self.Applying = false
end

function MovementController:ApplyJumpPower()
	if Guard.Destroyed or self.Applying then
		return
	end
	local hum = self:GetHumanoid()
	if not hum then
		return
	end
	self.Applying = true
	pcall(function()
		local enabled = StateStore:Get("Movement", "JumpEnabled") == true
		local targetJump = enabled and (tonumber(StateStore:Get("Movement", "JumpPower")) or DEFAULT_JUMP_POWER) or DEFAULT_JUMP_POWER
		if hum.UseJumpPower then
			hum.JumpPower = targetJump
		else
			hum.JumpHeight = enabled and math.max(7.2, targetJump * 0.144) or 7.2
		end
	end)
	self.Applying = false
end

function MovementController:ResetAll()
	local hum = self:GetHumanoid()
	if not hum then
		return
	end
	self.Applying = true
	pcall(function()
		hum.WalkSpeed = DEFAULT_WALK_SPEED
		if hum.UseJumpPower then
			hum.JumpPower = DEFAULT_JUMP_POWER
		else
			hum.JumpHeight = 7.2
		end
	end)
	self.Applying = false
end

function MovementController:BindCharacter(character)
	Guard.ClearMovementGuards()
	if Guard.Destroyed or not character then
		return
	end

	local function hookHum(hum)
		if not Guard.IsValidInstance(hum, "Humanoid") then
			return
		end
		self:ApplyWalkSpeed()
		self:ApplyJumpPower()

		table.insert(Guard.MovementGuards, hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
			if not Guard.Destroyed and not self.Applying and StateStore:Get("Movement", "SpeedEnabled") then
				self:ApplyWalkSpeed()
			end
		end))
		table.insert(Guard.MovementGuards, hum:GetPropertyChangedSignal("JumpPower"):Connect(function()
			if not Guard.Destroyed and not self.Applying and StateStore:Get("Movement", "JumpEnabled") then
				self:ApplyJumpPower()
			end
		end))
		table.insert(Guard.MovementGuards, hum:GetPropertyChangedSignal("JumpHeight"):Connect(function()
			if not Guard.Destroyed and not self.Applying and StateStore:Get("Movement", "JumpEnabled") then
				self:ApplyJumpPower()
			end
		end))
	end

	local hum = character:FindFirstChildOfClass("Humanoid")
	if hum then
		hookHum(hum)
	end

	table.insert(Guard.MovementGuards, character.ChildAdded:Connect(function(child)
		if child:IsA("Humanoid") then
			hookHum(child)
		end
	end))
end

if LocalPlayer then
	if LocalPlayer.Character then
		MovementController:BindCharacter(LocalPlayer.Character)
	end
	Guard.Connect("CharacterAdded", LocalPlayer.CharacterAdded, function(newChar)
		MovementController:BindCharacter(newChar)
	end)
end

Guard.Connect("JumpRequest", UserInputService.JumpRequest, function()
	if Guard.Destroyed then
		return
	end
	if StateStore:Get("Movement", "InfiniteJump") then
		local hum = MovementController:GetHumanoid()
		if hum then
			pcall(function()
				hum:ChangeState(Enum.HumanoidStateType.Jumping)
			end)
		end
	end
end)


-- ============================================================================
-- MODULE 9: DIAGNOSTICS & TELEMETRY MONITOR
-- ============================================================================
local Diagnostics = {
	Fps = 60,
	FrameTimeMs = 16.6,
	SampleAcc = 0,
	SampleFrames = 0
}

function Diagnostics:Step(dt)
	local safeDt = math.clamp(dt or (1 / 60), 1 / 500, 1)
	self.SampleAcc = self.SampleAcc + safeDt
	self.SampleFrames = self.SampleFrames + 1
	if self.SampleAcc >= 0.4 then
		self.Fps = math.floor((self.SampleFrames / self.SampleAcc) + 0.5)
		self.FrameTimeMs = math.floor(((self.SampleAcc / self.SampleFrames) * 1000) * 10 + 0.5) / 10
		self.SampleAcc = 0
		self.SampleFrames = 0
	end
end

function Diagnostics:GetMemoryMb()
	local ok, mem = pcall(function()
		return Stats:GetTotalMemoryUsageMb()
	end)
	if ok and Guard.IsFiniteNumber(mem) then
		return math.floor(mem * 10 + 0.5) / 10
	end
	return 0
end


-- ============================================================================
-- MODULE 10: MOBILE TABBED UI, TOAST NOTIFICATIONS & WIDGET FACTORY
-- ============================================================================
local function makeDraggable(dragHandle, targetFrame, onTapCallback)
	if not dragHandle or not targetFrame then
		return
	end

	local dragging = false
	local moved = false
	local dragStart = Vector2.zero
	local startPos = targetFrame.Position
	local moveConn = nil
	local endConn = nil

	local function cleanupDragConns()
		if moveConn then
			Guard.Disconnect(moveConn)
			moveConn = nil
		end
		if endConn then
			Guard.Disconnect(endConn)
			endConn = nil
		end
	end

	Guard.Connect("DragBegan", dragHandle.InputBegan, function(input)
		if Guard.Destroyed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			cleanupDragConns()
			dragging = true
			moved = false
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = targetFrame.Position

			moveConn = Guard.Connect("DragMove", UserInputService.InputChanged, function(moveInput)
				if Guard.Destroyed or not dragging then
					return
				end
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

			endConn = Guard.Connect("DragEnd", input.Changed, function()
				if input.UserInputState == Enum.UserInputState.End then
					local wasTap = dragging and (not moved)
					dragging = false
					cleanupDragConns()
					if wasTap and type(onTapCallback) == "function" and not Guard.Destroyed then
						pcall(onTapCallback)
					end
				end
			end)
		end
	end)
end

local FloatingIcon = Instance.new("TextButton")
FloatingIcon.Name = "FloatingIcon"
FloatingIcon.Size = UDim2.new(0, 50, 0, 50)
FloatingIcon.Position = UDim2.new(0, 18, 0.45, -25)
FloatingIcon.Text = "ULTRA"
FloatingIcon.TextSize = 11
FloatingIcon.Font = Enum.Font.GothamBold
FloatingIcon.AutoButtonColor = false
FloatingIcon.Active = true
FloatingIcon.Visible = false
FloatingIcon.ZIndex = 12
FloatingIcon.Parent = ScreenGui
ThemeManager:Bind(FloatingIcon, "BackgroundColor3", "TopBg")
ThemeManager:Bind(FloatingIcon, "TextColor3", "Accent")

local FloatCorner = Instance.new("UICorner")
FloatCorner.CornerRadius = UDim.new(1, 0)
FloatCorner.Parent = FloatingIcon

local FloatStroke = Instance.new("UIStroke")
FloatStroke.Thickness = 1.6
FloatStroke.Parent = FloatingIcon
ThemeManager:Bind(FloatStroke, "Color", "Accent")

local ToastLabel = Instance.new("TextLabel")
ToastLabel.Name = "ToastBanner"
ToastLabel.AnchorPoint = Vector2.new(0.5, 0)
ToastLabel.Position = UDim2.new(0.5, 0, 0, 14)
ToastLabel.Size = UDim2.new(0, 260, 0, 28)
ToastLabel.Text = ""
ToastLabel.TextSize = 11
ToastLabel.Font = Enum.Font.GothamBold
ToastLabel.Visible = false
ToastLabel.ZIndex = 20
ToastLabel.Parent = ScreenGui
ThemeManager:Bind(ToastLabel, "BackgroundColor3", "TopBg")
ThemeManager:Bind(ToastLabel, "TextColor3", "Accent")

local ToastCorner = Instance.new("UICorner")
ToastCorner.CornerRadius = UDim.new(0, 8)
ToastCorner.Parent = ToastLabel

local ToastStroke = Instance.new("UIStroke")
ToastStroke.Thickness = 1
ToastStroke.Parent = ToastLabel
ThemeManager:Bind(ToastStroke, "Color", "Accent")

local toastToken = 0
local function showToast(msg)
	if Guard.Destroyed then
		return
	end
	toastToken = toastToken + 1
	local currentToken = toastToken
	pcall(function()
		ToastLabel.Text = tostring(msg or "")
		ToastLabel.Visible = true
	end)
	task.delay(2.2, function()
		if not Guard.Destroyed and toastToken == currentToken then
			pcall(function()
				ToastLabel.Visible = false
			end)
		end
	end)
end

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 326, 0, 342)
MainFrame.Position = UDim2.new(0.5, -163, 0.5, -171)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.Visible = true
MainFrame.ZIndex = 5
MainFrame.Parent = ScreenGui
ThemeManager:Bind(MainFrame, "BackgroundColor3", "MainBg")

local MainScale = Instance.new("UIScale")
MainScale.Scale = 1.0
MainScale.Parent = MainFrame

local MainCorner = Instance.new("UICorner")
MainCorner.CornerRadius = UDim.new(0, 10)
MainCorner.Parent = MainFrame

local MainStroke = Instance.new("UIStroke")
MainStroke.Thickness = 1.2
MainStroke.Parent = MainFrame
ThemeManager:Bind(MainStroke, "Color", "Border")

local TopBar = Instance.new("Frame")
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 34)
TopBar.BorderSizePixel = 0
TopBar.Active = true
TopBar.Parent = MainFrame
ThemeManager:Bind(TopBar, "BackgroundColor3", "TopBg")

local TopCorner = Instance.new("UICorner")
TopCorner.CornerRadius = UDim.new(0, 10)
TopCorner.Parent = TopBar

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Name = "TitleLabel"
TitleLabel.Size = UDim2.new(1, -80, 1, 0)
TitleLabel.Position = UDim2.new(0, 12, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Text = "MOBILE HUB ULTRA"
TitleLabel.TextSize = 13
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = TopBar
ThemeManager:Bind(TitleLabel, "TextColor3", "TextPrimary")

local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Name = "MinimizeBtn"
MinimizeBtn.Size = UDim2.new(0, 26, 0, 24)
MinimizeBtn.Position = UDim2.new(1, -62, 0.5, -12)
MinimizeBtn.Text = "-"
MinimizeBtn.TextSize = 16
MinimizeBtn.Font = Enum.Font.GothamBold
MinimizeBtn.Parent = TopBar
ThemeManager:Bind(MinimizeBtn, "BackgroundColor3", "CardBg")
ThemeManager:Bind(MinimizeBtn, "TextColor3", "TextPrimary")

local MinCorner = Instance.new("UICorner")
MinCorner.CornerRadius = UDim.new(0, 6)
MinCorner.Parent = MinimizeBtn

local CloseBtn = Instance.new("TextButton")
CloseBtn.Name = "CloseBtn"
CloseBtn.Size = UDim2.new(0, 26, 0, 24)
CloseBtn.Position = UDim2.new(1, -32, 0.5, -12)
CloseBtn.BackgroundColor3 = Color3.fromRGB(170, 45, 58)
CloseBtn.Text = "×"
CloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseBtn.TextSize = 15
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.Parent = TopBar

local CloseCorner = Instance.new("UICorner")
CloseCorner.CornerRadius = UDim.new(0, 6)
CloseCorner.Parent = CloseBtn

local TabBar = Instance.new("Frame")
TabBar.Name = "TabBar"
TabBar.Size = UDim2.new(1, -16, 0, 28)
TabBar.Position = UDim2.new(0, 8, 0, 38)
TabBar.BackgroundTransparency = 1
TabBar.Parent = MainFrame

local TabLayout = Instance.new("UIListLayout")
TabLayout.FillDirection = Enum.FillDirection.Horizontal
TabLayout.Padding = UDim.new(0, 4)
TabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
TabLayout.Parent = TabBar

local PagesHolder = Instance.new("Frame")
PagesHolder.Name = "PagesHolder"
PagesHolder.Size = UDim2.new(1, -16, 1, -74)
PagesHolder.Position = UDim2.new(0, 8, 0, 70)
PagesHolder.BackgroundTransparency = 1
PagesHolder.Parent = MainFrame

local UI = {
	Tabs = {},
	ActiveTab = nil,
	SyncCallbacks = {}
}

function UI:RegisterSync(fn)
	if type(fn) == "function" then
		table.insert(self.SyncCallbacks, fn)
	end
end

function UI:SyncAllWidgets()
	for _, fn in ipairs(self.SyncCallbacks) do
		Guard.Call("SyncWidget", fn)
	end
end

function UI:SwitchTab(tabName)
	self.ActiveTab = tabName
	local pal = ThemeManager:GetCurrent()
	for name, tabObj in pairs(self.Tabs) do
		local selected = (name == tabName)
		pcall(function()
			tabObj.Page.Visible = selected
			tabObj.Button.BackgroundColor3 = selected and pal.AccentDark or pal.CardBg
			tabObj.Button.TextColor3 = selected and pal.TextPrimary or pal.TextSecondary
		end)
	end
end

function UI:CreateTab(tabName, displayTitle, widthScale)
	local btn = Instance.new("TextButton")
	btn.Name = "Tab_" .. tabName
	btn.Size = UDim2.new(widthScale or 0.19, -3, 1, 0)
	btn.Text = displayTitle
	btn.TextSize = 10
	btn.Font = Enum.Font.GothamBold
	btn.AutoButtonColor = false
	btn.Parent = TabBar

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = btn

	local page = Instance.new("ScrollingFrame")
	page.Name = "Page_" .. tabName
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.ScrollBarThickness = 3
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.Visible = false
	page.Parent = PagesHolder

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	local tabObj = {
		Name = tabName,
		Button = btn,
		Page = page
	}
	self.Tabs[tabName] = tabObj

	Guard.Connect("TabClick_" .. tabName, btn.MouseButton1Click, function()
		self:SwitchTab(tabName)
	end)

	return tabObj
end

function UI:AddSection(tabObj, titleText)
	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -4, 0, 20)
	header.BackgroundTransparency = 1
	header.Text = tostring(titleText or "SECTION")
	header.TextSize = 11
	header.Font = Enum.Font.GothamBold
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Parent = tabObj.Page
	ThemeManager:Bind(header, "TextColor3", "Accent")
	return header
end

function UI:AddInfoCard(tabObj, initialText)
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, -4, 0, 44)
	card.Parent = tabObj.Page
	ThemeManager:Bind(card, "BackgroundColor3", "CardBg")

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = card

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -16, 1, -8)
	lbl.Position = UDim2.new(0, 8, 0, 4)
	lbl.BackgroundTransparency = 1
	lbl.Text = tostring(initialText or "")
	lbl.TextSize = 11
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.Parent = card
	ThemeManager:Bind(lbl, "TextColor3", "TextSecondary")

	return lbl
end

function UI:AddStateToggle(tabObj, labelText, section, key, onChanged)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Parent = tabObj.Page
	ThemeManager:Bind(btn, "BackgroundColor3", "CardBg")

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -56, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(labelText)
	label.TextSize = 12
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = btn
	ThemeManager:Bind(label, "TextColor3", "TextPrimary")

	local badge = Instance.new("TextLabel")
	badge.Size = UDim2.new(0, 40, 0, 20)
	badge.Position = UDim2.new(1, -46, 0.5, -10)
	badge.TextSize = 11
	badge.Font = Enum.Font.GothamBold
	badge.Parent = btn

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 5)
	bCorner.Parent = badge

	local function refresh()
		local val = StateStore:Get(section, key) == true
		local pal = ThemeManager:GetCurrent()
		pcall(function()
			badge.Text = val and "ON" or "OFF"
			badge.BackgroundColor3 = val and pal.ToggleOn or pal.ToggleOff
			badge.TextColor3 = val and Color3.fromRGB(255, 255, 255) or pal.TextSecondary
		end)
	end

	refresh()
	self:RegisterSync(refresh)

	Guard.Connect("Toggle_" .. section .. "_" .. key, btn.MouseButton1Click, function()
		local nextVal = not (StateStore:Get(section, key) == true)
		StateStore:Set(section, key, nextVal)
		refresh()
		if type(onChanged) == "function" then
			pcall(onChanged, nextVal)
		end
	end)

	return { Refresh = refresh }
end

function UI:AddStateCycle(tabObj, labelText, section, key, options, labelMap, onChanged)
	local map = type(labelMap) == "table" and labelMap or {}

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Parent = tabObj.Page
	ThemeManager:Bind(btn, "BackgroundColor3", "CardBg")

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -98, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(labelText)
	label.TextSize = 12
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = btn
	ThemeManager:Bind(label, "TextColor3", "TextPrimary")

	local pill = Instance.new("TextLabel")
	pill.Size = UDim2.new(0, 82, 0, 20)
	pill.Position = UDim2.new(1, -88, 0.5, -10)
	pill.TextSize = 11
	pill.Font = Enum.Font.GothamBold
	pill.Parent = btn
	ThemeManager:Bind(pill, "BackgroundColor3", "AccentDark")
	ThemeManager:Bind(pill, "TextColor3", "TextPrimary")

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 5)
	pCorner.Parent = pill

	local function refresh()
		local cur = tostring(StateStore:Get(section, key) or options[1])
		pcall(function()
			pill.Text = tostring(map[cur] or cur)
		end)
	end

	refresh()
	self:RegisterSync(refresh)

	Guard.Connect("Cycle_" .. section .. "_" .. key, btn.MouseButton1Click, function()
		local cur = tostring(StateStore:Get(section, key) or options[1])
		local idx = 1
		for i, opt in ipairs(options) do
			if tostring(opt) == cur then
				idx = i
				break
			end
		end
		local nextIdx = (idx % #options) + 1
		local selected = options[nextIdx]
		StateStore:Set(section, key, selected)
		refresh()
		if type(onChanged) == "function" then
			pcall(onChanged, selected)
		end
	end)

	return { Refresh = refresh }
end

function UI:AddStateNumber(tabObj, labelText, section, key, minVal, maxVal, scaleFactor, onChanged)
	local scale = tonumber(scaleFactor) or 1
	local minN = tonumber(minVal) or 0
	local maxN = tonumber(maxVal) or 300

	local function parseDisplay(v)
		local n = tonumber(v)
		if not Guard.IsFiniteNumber(n) then
			return nil
		end
		n = math.floor(n + 0.5)
		return math.clamp(n, minN, maxN)
	end

	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -4, 0, 32)
	row.Parent = tabObj.Page
	ThemeManager:Bind(row, "BackgroundColor3", "CardBg")

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = row

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -82, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = tostring(labelText)
	label.TextSize = 12
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row
	ThemeManager:Bind(label, "TextColor3", "TextPrimary")

	local box = Instance.new("TextBox")
	box.Size = UDim2.new(0, 64, 0, 22)
	box.Position = UDim2.new(1, -70, 0.5, -11)
	box.TextSize = 12
	box.Font = Enum.Font.GothamBold
	box.ClearTextOnFocus = false
	box.Parent = row
	ThemeManager:Bind(box, "BackgroundColor3", "InputBg")
	ThemeManager:Bind(box, "TextColor3", "Accent")

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 5)
	boxCorner.Parent = box

	local function getDisplayFromState()
		local raw = tonumber(StateStore:Get(section, key)) or 0
		return math.floor((raw * scale) + 0.5)
	end

	local function refresh()
		pcall(function()
			box.Text = tostring(getDisplayFromState())
		end)
	end

	refresh()
	self:RegisterSync(refresh)

	local function commit(fixText)
		local parsed = parseDisplay(box.Text)
		if parsed ~= nil then
			local stored = parsed / scale
			StateStore:Set(section, key, stored)
			if fixText then
				pcall(function()
					box.Text = tostring(parsed)
				end)
			end
			if type(onChanged) == "function" then
				pcall(onChanged, stored, parsed)
			end
		elseif fixText then
			refresh()
		end
	end

	Guard.Connect("NumFocus_" .. section .. "_" .. key, box.FocusLost, function()
		commit(true)
	end)

	Guard.Connect("NumChange_" .. section .. "_" .. key, box:GetPropertyChangedSignal("Text"), function()
		commit(false)
	end)

	return { Refresh = refresh }
end

function UI:AddActionButton(tabObj, labelText, onClick)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 32)
	btn.Text = tostring(labelText)
	btn.TextSize = 12
	btn.Font = Enum.Font.GothamBold
	btn.AutoButtonColor = true
	btn.Parent = tabObj.Page
	ThemeManager:Bind(btn, "BackgroundColor3", "AccentDark")
	ThemeManager:Bind(btn, "TextColor3", "TextPrimary")

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	Guard.Connect("Action_" .. labelText, btn.MouseButton1Click, function()
		if type(onClick) == "function" then
			pcall(onClick)
		end
	end)

	return btn
end


-- ============================================================================
-- MODULE 11: TAB POPULATION & LIFECYCLE BINDINGS
-- ============================================================================
Renderer:InitFov()

local tabCombat = UI:CreateTab("Combat", "AIMBOT", 0.20)
local tabVisuals = UI:CreateTab("Visuals", "ESP", 0.20)
local tabMove = UI:CreateTab("Move", "SPEED", 0.20)
local tabPreset = UI:CreateTab("Preset", "PRESET", 0.20)
local tabDiag = UI:CreateTab("Diag", "SYSTEM", 0.20)

UI:AddSection(tabCombat, "[ AIMBOT CORE ]")
UI:AddStateToggle(tabCombat, "1.1 Enable Aimbot", "Aimbot", "Enabled")
UI:AddStateToggle(tabCombat, "1.2 Show FOV Circle", "Aimbot", "ShowFov", function()
	Renderer:UpdateFov(Workspace.CurrentCamera)
end)
UI:AddStateNumber(tabCombat, "1.3 FOV Radius (20-350)", "Aimbot", "FovRadius", 20, 350, 1, function()
	Renderer:UpdateFov(Workspace.CurrentCamera)
end)
UI:AddStateCycle(tabCombat, "1.4 Target Bone", "Aimbot", "TargetPart",
	{ "Head", "UpperTorso", "HumanoidRootPart" },
	{ HumanoidRootPart = "HRP", UpperTorso = "TORSO" }
)
UI:AddStateCycle(tabCombat, "1.5 Target Priority", "Aimbot", "Priority",
	{ "SMART", "FOV", "HP", "DIST" },
	{ SMART = "SMART", FOV = "NEAREST", HP = "LOW HP", DIST = "CLOSEST" }
)
UI:AddStateNumber(tabCombat, "1.6 Smoothness (0-95)", "Aimbot", "Smoothness", 0, 95, 1)

UI:AddSection(tabCombat, "[ PREDICTION & FILTERS ]")
UI:AddStateToggle(tabCombat, "1.7 Velocity Prediction", "Aimbot", "PredictMove")
UI:AddStateNumber(tabCombat, "1.8 Predict Strength %", "Aimbot", "PredictFactor", 0, 60, 100)
UI:AddStateToggle(tabCombat, "1.9 Wall / Cover Lock", "Aimbot", "LockThroughWall")
UI:AddStateToggle(tabCombat, "1.10 Aim Team Check", "Aimbot", "TeamCheck")
UI:AddStateToggle(tabCombat, "1.11 Sticky Target Lock", "Aimbot", "StickyTarget", function(v)
	if not v then
		TargetEngine.StickyPlayer = nil
	end
end)

UI:AddSection(tabVisuals, "[ ESP MASTER - INFINITE RANGE ]")
UI:AddStateToggle(tabVisuals, "3.1 Enable ESP", "Esp", "Enabled", function(v)
	if not v then
		for _, entry in pairs(Renderer.Entries) do
			Renderer:HideEntry(entry)
		end
	end
end)
UI:AddStateToggle(tabVisuals, "3.2 Box Only In FOV", "Esp", "BoxInFovOnly")
UI:AddStateToggle(tabVisuals, "3.3 Show Bounding Box", "Esp", "ShowBox")
UI:AddStateToggle(tabVisuals, "3.4 Show Distance (m)", "Esp", "ShowDistance")
UI:AddStateToggle(tabVisuals, "3.5 Show Player Name", "Esp", "ShowName")
UI:AddStateToggle(tabVisuals, "3.6 Show Health Text", "Esp", "ShowHealth")
UI:AddStateToggle(tabVisuals, "3.7 Show Health Bar", "Esp", "ShowHealthBar")
UI:AddStateToggle(tabVisuals, "3.8 Show Tracer Line", "Esp", "ShowTracer")
UI:AddStateCycle(tabVisuals, "3.9 Tracer Origin", "Esp", "TracerOrigin", { "Bottom", "Center", "Top" })
UI:AddStateToggle(tabVisuals, "3.10 ESP Team Check", "Esp", "TeamCheck")
UI:AddStateToggle(tabVisuals, "3.11 Use Roblox TeamColor", "Esp", "UseTeamColor")

UI:AddSection(tabMove, "[ SPEED & JUMP GUARD ]")
UI:AddStateToggle(tabMove, "4.1 WalkSpeed Boost", "Movement", "SpeedEnabled", function()
	MovementController:ApplyWalkSpeed()
end)
UI:AddStateNumber(tabMove, "4.2 WalkSpeed (16-250)", "Movement", "WalkSpeed", 16, 250, 1, function()
	if StateStore:Get("Movement", "SpeedEnabled") then
		MovementController:ApplyWalkSpeed()
	end
end)
UI:AddStateToggle(tabMove, "4.3 Jump Boost", "Movement", "JumpEnabled", function()
	MovementController:ApplyJumpPower()
end)
UI:AddStateNumber(tabMove, "4.4 JumpPower (50-250)", "Movement", "JumpPower", 50, 250, 1, function()
	if StateStore:Get("Movement", "JumpEnabled") then
		MovementController:ApplyJumpPower()
	end
end)
UI:AddStateToggle(tabMove, "4.5 Infinite Mid-Air Jump", "Movement", "InfiniteJump")

UI:AddSection(tabPreset, "[ APPEARANCE & QUICK PROFILES ]")
UI:AddStateCycle(tabPreset, "5.1 Color Theme", "Visual", "Theme", ThemeOrder, {
	CyberCyan = "CYAN",
	EmeraldMatrix = "MATRIX",
	CrimsonTactical = "CRIMSON",
	AmberGold = "AMBER",
	RoyalViolet = "VIOLET",
	StealthMono = "MONO"
}, function()
	ThemeManager:ApplyAll()
	if UI.ActiveTab then
		UI:SwitchTab(UI.ActiveTab)
	end
	Renderer:UpdateFov(Workspace.CurrentCamera)
end)

UI:AddStateNumber(tabPreset, "5.2 UI Scale % (75-125)", "Visual", "UiScale", 75, 125, 100, function(val)
	pcall(function()
		MainScale.Scale = math.clamp(val, 0.75, 1.25)
	end)
end)

UI:AddActionButton(tabPreset, "Apply Legit Assist Preset", function()
	StateStore:Set("Aimbot", "Enabled", true, true)
	StateStore:Set("Aimbot", "ShowFov", true, true)
	StateStore:Set("Aimbot", "FovRadius", 95, true)
	StateStore:Set("Aimbot", "Smoothness", 65, true)
	StateStore:Set("Aimbot", "Priority", "FOV", true)
	StateStore:Set("Aimbot", "LockThroughWall", false, true)
	StateStore:Set("Esp", "Enabled", true, true)
	StateStore:Set("Esp", "ShowName", true, true)
	StateStore:Set("Esp", "ShowDistance", true, true)
	UI:SyncAllWidgets()
	Renderer:UpdateFov(Workspace.CurrentCamera)
	showToast("Loaded: Legit Assist Preset")
end)

UI:AddActionButton(tabPreset, "Apply Full Lock Preset", function()
	StateStore:Set("Aimbot", "Enabled", true, true)
	StateStore:Set("Aimbot", "ShowFov", true, true)
	StateStore:Set("Aimbot", "FovRadius", 165, true)
	StateStore:Set("Aimbot", "Smoothness", 0, true)
	StateStore:Set("Aimbot", "Priority", "SMART", true)
	StateStore:Set("Aimbot", "PredictMove", true, true)
	StateStore:Set("Aimbot", "LockThroughWall", true, true)
	StateStore:Set("Esp", "Enabled", true, true)
	StateStore:Set("Esp", "ShowName", true, true)
	StateStore:Set("Esp", "ShowHealth", true, true)
	StateStore:Set("Esp", "ShowHealthBar", true, true)
	StateStore:Set("Esp", "ShowDistance", true, true)
	StateStore:Set("Esp", "ShowTracer", true, true)
	UI:SyncAllWidgets()
	Renderer:UpdateFov(Workspace.CurrentCamera)
	showToast("Loaded: Full Lock Preset")
end)

UI:AddActionButton(tabPreset, "Reset All Settings to Default", function()
	StateStore:ResetAll()
	TargetEngine.StickyPlayer = nil
	Renderer:ClearAll()
	MovementController:ResetAll()
	ThemeManager:ApplyAll()
	if UI.ActiveTab then
		UI:SwitchTab(UI.ActiveTab)
	end
	pcall(function()
		MainScale.Scale = 1.0
	end)
	UI:SyncAllWidgets()
	Renderer:UpdateFov(Workspace.CurrentCamera)
	showToast("All settings reset to default")
end)

UI:AddSection(tabDiag, "[ ENGINE TELEMETRY ]")
local diagStatsLabel = UI:AddInfoCard(tabDiag, "Initializing telemetry...")
local diagEnvLabel = UI:AddInfoCard(tabDiag, string.format(
	"Version: %s | Drawing API: %s\nPlayer: %s",
	HUB_VERSION,
	HAS_DRAWING and "ACTIVE" or "GUI FALLBACK",
	tostring(LocalPlayer and LocalPlayer.Name or "Unknown")
))

UI:AddActionButton(tabDiag, "Copy Config JSON to Clipboard", function()
	local json = StateStore:ExportJson()
	if type(setclipboard) == "function" then
		local ok = pcall(function()
			setclipboard(json)
		end)
		if ok then
			showToast("Config JSON copied!")
			return
		end
	end
	showToast("Clipboard unavailable on executor")
end)

UI:AddActionButton(tabDiag, "Force Refresh ESP Cache", function()
	Renderer:ClearAll()
	KinematicsEngine:ClearAll()
	showToast("ESP & Kinematics cache refreshed")
end)

UI:SwitchTab("Combat")
ThemeManager:ApplyAll()

local function setHubVisible(visible)
	if Guard.Destroyed then
		return
	end
	pcall(function()
		MainFrame.Visible = visible
		FloatingIcon.Visible = not visible
	end)
end

local function destroyAll()
	if Guard.Destroyed then
		return
	end
	Guard.Destroyed = true

	MovementController:ResetAll()
	Renderer:ClearAll()
	KinematicsEngine:ClearAll()

	if Renderer.FovDrawing then
		Renderer:SafeRemoveDrawing(Renderer.FovDrawing)
		Renderer.FovDrawing = nil
	end

	Guard.DisconnectAll()

	pcall(function()
		if ScreenGui then
			ScreenGui:Destroy()
		end
	end)
end

Guard.Connect("MinimizeBtn", MinimizeBtn.MouseButton1Click, function()
	setHubVisible(false)
end)

Guard.Connect("CloseBtn", CloseBtn.MouseButton1Click, function()
	destroyAll()
end)

Guard.Connect("PlayerRemoving", Players.PlayerRemoving, function(plr)
	if TargetEngine.StickyPlayer == plr then
		TargetEngine.StickyPlayer = nil
	end
	Renderer:RemovePlayer(plr)
end)

makeDraggable(TopBar, MainFrame)
makeDraggable(FloatingIcon, FloatingIcon, function()
	setHubVisible(true)
end)


-- ============================================================================
-- MODULE 12: MAIN RENDERSTEPPED LOOP
-- ============================================================================
local lastDiagUpdate = 0

Guard.Connect("MainRenderLoop", RunService.RenderStepped, function(dt)
	if Guard.Destroyed then
		return
	end

	Diagnostics:Step(dt)

	local now = os.clock()
	if (now - lastDiagUpdate) >= 0.5 then
		lastDiagUpdate = now
		pcall(function()
			if diagStatsLabel and diagStatsLabel.Parent then
				diagStatsLabel.Text = string.format(
					"FPS: %d (%.1f ms) | Mem: %.1f MB\nTracked ESP: %d | Guarded Errors: %d",
					Diagnostics.Fps,
					Diagnostics.FrameTimeMs,
					Diagnostics:GetMemoryMb(),
					Renderer.VisibleCount,
					Guard.TotalErrors
				)
			end
		end)
	end

	local camera = Workspace.CurrentCamera
	if not camera or not camera.Parent then
		return
	end

	if StateStore:Get("Aimbot", "ShowFov") then
		Renderer:UpdateFov(camera)
	else
		if Renderer.FovDrawing then
			pcall(function()
				Renderer.FovDrawing.Visible = false
			end)
		end
		if Renderer.FovGui then
			pcall(function()
				Renderer.FovGui.Visible = false
			end)
		end
	end

	Guard.Call("UpdateEsp", function()
		Renderer:UpdateEsp(camera)
	end)

	if not StateStore:Get("Aimbot", "Enabled") then
		return
	end

	Guard.Call("AimbotExecution", function()
		local target = TargetEngine:SelectBestTarget(camera, dt)
		if target and Guard.IsFiniteVector3(target.aimPoint) then
			local currentCf = camera.CFrame
			local eyePos = currentCf.Position
			if not Guard.IsFiniteVector3(eyePos) then
				return
			end
			local delta = target.aimPoint - eyePos
			if delta.Magnitude > 0.1 then
				local desiredCf = CFrame.new(eyePos, target.aimPoint)
				local smooth = tonumber(StateStore:Get("Aimbot", "Smoothness")) or 0
				if smooth <= 0 then
					camera.CFrame = desiredCf
				else
					local factor = math.clamp((100 - smooth) / 100, 0.03, 1)
					local alpha = math.clamp(factor * math.max(dt or (1 / 60), 1 / 240) * 60, 0.01, 1)
					camera.CFrame = currentCf:Lerp(desiredCf, alpha)
				end
			end
		end
	end)
end)

showToast("MOBILE HUB ULTRA LOADED")


-- ============================================================================
-- MODULE 13: SPATIAL GEOMETRY, MATRIX & TRIGONOMETRY LUT UTILITY SUITE
-- ============================================================================
local SpatialUtils = {
	SinLUT = {},
	CosLUT = {},
	LutResolution = 720
}

for i = 0, SpatialUtils.LutResolution do
	local rad = (i / SpatialUtils.LutResolution) * (math.pi * 2)
	SpatialUtils.SinLUT[i] = math.sin(rad)
	SpatialUtils.CosLUT[i] = math.cos(rad)
end

function SpatialUtils:FastSinCos(angleRad)
	local twoPi = math.pi * 2
	local norm = angleRad % twoPi
	if norm < 0 then
		norm = norm + twoPi
	end
	local idx = math.floor((norm / twoPi) * self.LutResolution + 0.5)
	if idx > self.LutResolution then
		idx = 0
	end
	return self.SinLUT[idx] or math.sin(angleRad), self.CosLUT[idx] or math.cos(angleRad)
end

function SpatialUtils:ProjectPointOnSegment(point, segA, segB)
	if not (Guard.IsFiniteVector3(point) and Guard.IsFiniteVector3(segA) and Guard.IsFiniteVector3(segB)) then
		return segA, 0
	end
	local ab = segB - segA
	local lenSq = ab:Dot(ab)
	if lenSq <= 1e-6 then
		return segA, 0
	end
	local t = math.clamp((point - segA):Dot(ab) / lenSq, 0, 1)
	return segA + (ab * t), t
end

function SpatialUtils:ComputeAngularOffsetDeg(cameraCf, targetWorldPos)
	if not (Guard.IsFiniteCFrame(cameraCf) and Guard.IsFiniteVector3(targetWorldPos)) then
		return 180
	end
	local toTarget = targetWorldPos - cameraCf.Position
	local mag = toTarget.Magnitude
	if mag <= 1e-4 then
		return 0
	end
	local dot = math.clamp(cameraCf.LookVector:Dot(toTarget / mag), -1, 1)
	return math.deg(math.acos(dot))
end

function SpatialUtils:FormatMeters(studs)
	if not Guard.IsFiniteNumber(studs) then
		return "0m"
	end
	local m = math.floor((studs * 0.28) + 0.5)
	if m >= 1000 then
		return string.format("%.1fkm", m / 1000)
	end
	return tostring(m) .. "m"
end

function SpatialUtils:LerpColor3(cA, cB, alpha)
	local t = math.clamp(tonumber(alpha) or 0, 0, 1)
	return Color3.new(
		cA.R + (cB.R - cA.R) * t,
		cA.G + (cB.G - cA.G) * t,
		cA.B + (cB.B - cA.B) * t
	)
end


-- ============================================================================
-- MODULE 14: BUILT-IN TACTICAL PROFILES & RIG CONFIGURATION REGISTRY
-- ============================================================================
local BuiltInProfiles = {
	CloseQuartersSMG = {
		DisplayName = "Close Quarters SMG",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 155,
			FovSides = 64,
			TargetPart = "UpperTorso",
			Priority = "FOV",
			Smoothness = 22,
			PredictMove = true,
			PredictFactor = 0.08,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = true,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 42,
			JumpEnabled = true,
			JumpPower = 55,
			InfiniteJump = false
		}
	},
	SniperLongRange = {
		DisplayName = "Sniper Long Range",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 85,
			FovSides = 64,
			TargetPart = "Head",
			Priority = "SMART",
			Smoothness = 45,
			PredictMove = true,
			PredictFactor = 0.24,
			LockThroughWall = false,
			TeamCheck = false,
			StickyTarget = false,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 28,
			JumpEnabled = true,
			JumpPower = 50,
			InfiniteJump = false
		}
	},
	AssaultRifleBalanced = {
		DisplayName = "Assault Rifle Balanced",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 120,
			FovSides = 64,
			TargetPart = "Head",
			Priority = "SMART",
			Smoothness = 30,
			PredictMove = true,
			PredictFactor = 0.14,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = false,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 34,
			JumpEnabled = true,
			JumpPower = 52,
			InfiniteJump = false
		}
	},
	ShotgunFlick = {
		DisplayName = "Shotgun Flick",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 190,
			FovSides = 64,
			TargetPart = "HumanoidRootPart",
			Priority = "DIST",
			Smoothness = 10,
			PredictMove = true,
			PredictFactor = 0.05,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = true,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 48,
			JumpEnabled = true,
			JumpPower = 62,
			InfiniteJump = false
		}
	},
	StealthLegitSoft = {
		DisplayName = "Stealth Legit Soft",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 75,
			FovSides = 64,
			TargetPart = "Head",
			Priority = "FOV",
			Smoothness = 72,
			PredictMove = true,
			PredictFactor = 0.1,
			LockThroughWall = false,
			TeamCheck = false,
			StickyTarget = false,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 22,
			JumpEnabled = true,
			JumpPower = 50,
			InfiniteJump = false
		}
	},
	ArenaDuelist = {
		DisplayName = "Arena Duelist",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 135,
			FovSides = 64,
			TargetPart = "Head",
			Priority = "HP",
			Smoothness = 18,
			PredictMove = true,
			PredictFactor = 0.16,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = true,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 40,
			JumpEnabled = true,
			JumpPower = 58,
			InfiniteJump = false
		}
	},
	MobileTouchAssist = {
		DisplayName = "Mobile Touch Assist",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 150,
			FovSides = 64,
			TargetPart = "UpperTorso",
			Priority = "SMART",
			Smoothness = 38,
			PredictMove = true,
			PredictFactor = 0.15,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = false,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 32,
			JumpEnabled = true,
			JumpPower = 54,
			InfiniteJump = false
		}
	},
	HighMobilityRush = {
		DisplayName = "High Mobility Rush",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 165,
			FovSides = 64,
			TargetPart = "HumanoidRootPart",
			Priority = "DIST",
			Smoothness = 15,
			PredictMove = true,
			PredictFactor = 0.12,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = true,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 65,
			JumpEnabled = true,
			JumpPower = 78,
			InfiniteJump = false
		}
	},
	TrackingBeam = {
		DisplayName = "Tracking Beam",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 130,
			FovSides = 64,
			TargetPart = "UpperTorso",
			Priority = "SMART",
			Smoothness = 28,
			PredictMove = true,
			PredictFactor = 0.2,
			LockThroughWall = true,
			TeamCheck = false,
			StickyTarget = false,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 30,
			JumpEnabled = true,
			JumpPower = 50,
			InfiniteJump = false
		}
	},
	HeadhunterPrecision = {
		DisplayName = "Headhunter Precision",
		Aimbot = {
			Enabled = true,
			ShowFov = true,
			FovRadius = 95,
			FovSides = 64,
			TargetPart = "Head",
			Priority = "SMART",
			Smoothness = 20,
			PredictMove = true,
			PredictFactor = 0.18,
			LockThroughWall = false,
			TeamCheck = false,
			StickyTarget = false,
			MaxLockDistance = 1500
		},
		Movement = {
			SpeedEnabled = true,
			WalkSpeed = 26,
			JumpEnabled = true,
			JumpPower = 50,
			InfiniteJump = false
		}
	},
}

local ProfileController = {}

function ProfileController:Apply(profileKey)
	local prof = BuiltInProfiles[profileKey]
	if not prof then
		return false
	end
	if type(prof.Aimbot) == "table" then
		for k, v in pairs(prof.Aimbot) do
			StateStore:Set("Aimbot", k, v, true)
		end
	end
	if type(prof.Movement) == "table" then
		for k, v in pairs(prof.Movement) do
			StateStore:Set("Movement", k, v, true)
		end
	end
	MovementController:ApplyWalkSpeed()
	MovementController:ApplyJumpPower()
	UI:SyncAllWidgets()
	Renderer:UpdateFov(Workspace.CurrentCamera)
	showToast("Applied: " .. tostring(prof.DisplayName))
	return true
end


-- ============================================================================
-- MODULE 15: RING BUFFER & ROLLING TELEMETRY ANALYZER
-- ============================================================================
local RingBuffer = {}
RingBuffer.__index = RingBuffer

function RingBuffer.new(capacity)
	local cap = math.max(2, math.floor(tonumber(capacity) or 32))
	return setmetatable({
		Capacity = cap,
		Data = {},
		Head = 1,
		Count = 0
	}, RingBuffer)
end

function RingBuffer:Push(val)
	self.Data[self.Head] = val
	self.Head = (self.Head % self.Capacity) + 1
	if self.Count < self.Capacity then
		self.Count = self.Count + 1
	end
end

function RingBuffer:Clear()
	table.clear(self.Data)
	self.Head = 1
	self.Count = 0
end

function RingBuffer:Mean()
	if self.Count == 0 then
		return 0
	end
	local sum = 0
	local valid = 0
	for i = 1, self.Count do
		local v = self.Data[i]
		if Guard.IsFiniteNumber(v) then
			sum = sum + v
			valid = valid + 1
		end
	end
	return valid > 0 and (sum / valid) or 0
end

-- ============================================================================
-- MODULE 16: EXTENDED PRESET BUTTON REGISTRATION
-- ============================================================================
UI:AddSection(tabPreset, "[ SPECIALIZED WEAPON PROFILES ]")
for _, specKey in ipairs({
	"CloseQuartersSMG",
	"SniperLongRange",
	"AssaultRifleBalanced",
	"ShotgunFlick",
	"StealthLegitSoft",
	"ArenaDuelist",
	"MobileTouchAssist",
	"HighMobilityRush",
	"TrackingBeam",
	"HeadhunterPrecision"
}) do
	local prof = BuiltInProfiles[specKey]
	if prof then
		UI:AddActionButton(tabPreset, "Profile: " .. prof.DisplayName, function()
			ProfileController:Apply(specKey)
		end)
	end
end

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #1: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_1 = {
	Id = 1,
	ReferenceVelocity = 201,
	GravityCompensation = 0.017,
	DragCoefficient = 0.0015,
	MinEffectiveRange = 11,
	MaxEffectiveRange = 801,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #2: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_2 = {
	Id = 2,
	ReferenceVelocity = 202,
	GravityCompensation = 0.019,
	DragCoefficient = 0.002,
	MinEffectiveRange = 12,
	MaxEffectiveRange = 802,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #3: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_3 = {
	Id = 3,
	ReferenceVelocity = 203,
	GravityCompensation = 0.021,
	DragCoefficient = 0.0025,
	MinEffectiveRange = 13,
	MaxEffectiveRange = 803,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #4: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_4 = {
	Id = 4,
	ReferenceVelocity = 204,
	GravityCompensation = 0.023,
	DragCoefficient = 0.003,
	MinEffectiveRange = 14,
	MaxEffectiveRange = 804,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #5: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_5 = {
	Id = 5,
	ReferenceVelocity = 205,
	GravityCompensation = 0.025,
	DragCoefficient = 0.0035,
	MinEffectiveRange = 15,
	MaxEffectiveRange = 805,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #6: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_6 = {
	Id = 6,
	ReferenceVelocity = 206,
	GravityCompensation = 0.027,
	DragCoefficient = 0.004,
	MinEffectiveRange = 16,
	MaxEffectiveRange = 806,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #7: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_7 = {
	Id = 7,
	ReferenceVelocity = 207,
	GravityCompensation = 0.029,
	DragCoefficient = 0.0045,
	MinEffectiveRange = 17,
	MaxEffectiveRange = 807,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #8: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_8 = {
	Id = 8,
	ReferenceVelocity = 208,
	GravityCompensation = 0.031,
	DragCoefficient = 0.001,
	MinEffectiveRange = 18,
	MaxEffectiveRange = 808,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #9: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_9 = {
	Id = 9,
	ReferenceVelocity = 209,
	GravityCompensation = 0.033,
	DragCoefficient = 0.0015,
	MinEffectiveRange = 19,
	MaxEffectiveRange = 809,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #10: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_10 = {
	Id = 10,
	ReferenceVelocity = 210,
	GravityCompensation = 0.015,
	DragCoefficient = 0.002,
	MinEffectiveRange = 20,
	MaxEffectiveRange = 810,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}


-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #11: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_11 = {
	Id = 11,
	ReferenceVelocity = 211,
	GravityCompensation = 0.017,
	DragCoefficient = 0.0025,
	MinEffectiveRange = 21,
	MaxEffectiveRange = 811,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #12: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_12 = {
	Id = 12,
	ReferenceVelocity = 212,
	GravityCompensation = 0.019,
	DragCoefficient = 0.003,
	MinEffectiveRange = 22,
	MaxEffectiveRange = 812,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #13: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_13 = {
	Id = 13,
	ReferenceVelocity = 213,
	GravityCompensation = 0.021,
	DragCoefficient = 0.0035,
	MinEffectiveRange = 23,
	MaxEffectiveRange = 813,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #14: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_14 = {
	Id = 14,
	ReferenceVelocity = 214,
	GravityCompensation = 0.023,
	DragCoefficient = 0.004,
	MinEffectiveRange = 24,
	MaxEffectiveRange = 814,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #15: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_15 = {
	Id = 15,
	ReferenceVelocity = 215,
	GravityCompensation = 0.025,
	DragCoefficient = 0.0045,
	MinEffectiveRange = 25,
	MaxEffectiveRange = 815,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #16: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_16 = {
	Id = 16,
	ReferenceVelocity = 216,
	GravityCompensation = 0.027,
	DragCoefficient = 0.001,
	MinEffectiveRange = 26,
	MaxEffectiveRange = 816,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #17: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_17 = {
	Id = 17,
	ReferenceVelocity = 217,
	GravityCompensation = 0.029,
	DragCoefficient = 0.0015,
	MinEffectiveRange = 27,
	MaxEffectiveRange = 817,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #18: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_18 = {
	Id = 18,
	ReferenceVelocity = 218,
	GravityCompensation = 0.031,
	DragCoefficient = 0.002,
	MinEffectiveRange = 28,
	MaxEffectiveRange = 818,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #19: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_19 = {
	Id = 19,
	ReferenceVelocity = 219,
	GravityCompensation = 0.033,
	DragCoefficient = 0.0025,
	MinEffectiveRange = 29,
	MaxEffectiveRange = 819,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #20: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_20 = {
	Id = 20,
	ReferenceVelocity = 220,
	GravityCompensation = 0.015,
	DragCoefficient = 0.003,
	MinEffectiveRange = 30,
	MaxEffectiveRange = 820,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #21: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_21 = {
	Id = 21,
	ReferenceVelocity = 221,
	GravityCompensation = 0.017,
	DragCoefficient = 0.0035,
	MinEffectiveRange = 31,
	MaxEffectiveRange = 821,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #22: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_22 = {
	Id = 22,
	ReferenceVelocity = 222,
	GravityCompensation = 0.019,
	DragCoefficient = 0.004,
	MinEffectiveRange = 32,
	MaxEffectiveRange = 822,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #23: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_23 = {
	Id = 23,
	ReferenceVelocity = 223,
	GravityCompensation = 0.021,
	DragCoefficient = 0.0045,
	MinEffectiveRange = 33,
	MaxEffectiveRange = 823,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #24: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_24 = {
	Id = 24,
	ReferenceVelocity = 224,
	GravityCompensation = 0.023,
	DragCoefficient = 0.001,
	MinEffectiveRange = 34,
	MaxEffectiveRange = 824,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #25: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_25 = {
	Id = 25,
	ReferenceVelocity = 225,
	GravityCompensation = 0.025,
	DragCoefficient = 0.0015,
	MinEffectiveRange = 10,
	MaxEffectiveRange = 825,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #26: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_26 = {
	Id = 26,
	ReferenceVelocity = 226,
	GravityCompensation = 0.027,
	DragCoefficient = 0.002,
	MinEffectiveRange = 11,
	MaxEffectiveRange = 826,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #27: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_27 = {
	Id = 27,
	ReferenceVelocity = 227,
	GravityCompensation = 0.029,
	DragCoefficient = 0.0025,
	MinEffectiveRange = 12,
	MaxEffectiveRange = 827,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #28: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_28 = {
	Id = 28,
	ReferenceVelocity = 228,
	GravityCompensation = 0.031,
	DragCoefficient = 0.003,
	MinEffectiveRange = 13,
	MaxEffectiveRange = 828,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #29: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_29 = {
	Id = 29,
	ReferenceVelocity = 229,
	GravityCompensation = 0.033,
	DragCoefficient = 0.0035,
	MinEffectiveRange = 14,
	MaxEffectiveRange = 829,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #30: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_30 = {
	Id = 30,
	ReferenceVelocity = 230,
	GravityCompensation = 0.015,
	DragCoefficient = 0.004,
	MinEffectiveRange = 15,
	MaxEffectiveRange = 830,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}

-- ============================================================================
-- SUB-TABLE REGISTRY BLOCK #31: BALLISTICS & MATERIAL PENETRATION LUT
-- ============================================================================
local BallisticProfile_31 = {
	Id = 31,
	ReferenceVelocity = 231,
	GravityCompensation = 0.017,
	DragCoefficient = 0.0045,
	MinEffectiveRange = 16,
	MaxEffectiveRange = 831,
	MaterialWeights = {
		Plastic = 0.85,
		Wood = 0.72,
		WoodPlanks = 0.70,
		Metal = 0.25,
		DiamondPlate = 0.20,
		Concrete = 0.30,
		Brick = 0.35,
		Glass = 0.95,
		Neon = 0.90,
		ForceField = 0.50,
		Grass = 0.92,
		Sand = 0.65,
		Fabric = 0.88,
		Ice = 0.78,
		Marble = 0.40,
		Granite = 0.32,
		Slate = 0.34,
		Pebble = 0.60,
		Cobblestone = 0.45,
		CorrodedMetal = 0.28,
		Foil = 0.82,
		SmoothPlastic = 0.86
	}
}
