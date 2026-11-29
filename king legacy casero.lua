--==================================================
-- BOSS HUNTER V13 (SAFE LAUNCH + CLEAN CORE + RAID + DUNGEON FAST CYCLE + MOUSE TP)
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")

local Player = Players.LocalPlayer
local Camera = Workspace.CurrentCamera
local Mouse = Player:GetMouse()

-- Limpiar instancias previas
for _, container in ipairs({
	pcall(function() return game:GetService("CoreGui") end) and game:GetService("CoreGui") or nil,
	Player and Player:FindFirstChildOfClass("PlayerGui") or nil
}) do
	if container then
		pcall(function()
			local old = container:FindFirstChild("BossHunterV13")
			if old then old:Destroy() end
		end)
	end
end

--==================================================
-- CONFIGURACION GENERAL
--==================================================

local selected = nil
local selectedTargets = {}
local npcCategory = "NORMAL" -- "NORMAL" o "RAID" (para NPCs normales)
local raidRotateInterval = 0.22
local lastRaidRotateTime = 0
local raidRotateIndex = 1

local dungeonActive = false
local dungeonPausedByTP = false
local dungeonTpKey = Enum.KeyCode.T
local waitingForDungeonTpKey = false
local dungeonTargets = {
	["Imprisoned Pirate [Lv. 750]"] = true,
	["Pirate Gunner [Lv. 1000]"] = true,
	["Warden's Bane [Lv. 1500]"] = true,
	["Dark Warden [Lv. 5000]"] = true,
	["Flame Warden [Lv. 5000]"] = true,
	["Gravity Warden [Lv. 4000]"] = true,
	["Ice Warden [Lv. 5000]"] = true,
	["Chaos Crab [Lv. 10000]"] = true,
	["Craberno [Lv. 15000]"] = true,
}
local dungeonStayMs = 30
local lastDungeonStepTime = 0
local dungeonCycleIndex = 1

local locked = false
local following = false
local followArmed = false
local followMode = "ARRIBA"
local minimized = false
local waitingForKey = nil
local uiVisible = true
local running = true

local toggleKey = Enum.KeyCode.LeftControl
local lockKey = nil

local height = 15
local AUTO_SCAN_INTERVAL = 1.5
local scanned = {}
local learnedNPCs = {}
local savedPresets = {}
local lastListSignature = ""
local lastPresetSignature = ""

local teleportLocations = {
	{ name = "The Unearthly", pos = Vector3.new(2187.3, 35.6, 1302.4) },
	{ name = "The Shallow", pos = Vector3.new(3764.1, 45.2, 8742.2) },
	{ name = "Dungeon", pos = Vector3.new(10966.5, 133.9, 1300.9) },
	{ name = "Crawnfall Isle", pos = Vector3.new(6651.3, 49.6, -5747.7) },
	{ name = "Drakenhold Fortress", pos = Vector3.new(-946.5, 18.5, -7711) },
	{ name = "Forgotten Colieum", pos = Vector3.new(-4451.7, 22.3, 516.9) },
	{ name = "Primeval Isle", pos = Vector3.new(-7004.2, 67.6, 10923.3) },
}

-- Persistencia local por usuario
local function getUserSaveFileName()
	local userId = (Player and Player.UserId) and tostring(Player.UserId) or "0"
	return "BossHunterV13_Saves_User_" .. userId .. ".json"
end

local function canUseLocalFileIO()
	return type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
end

local function sanitizePresetsData(rawList)
	local clean = {}
	if type(rawList) ~= "table" then return clean end
	local seenNames = {}
	for _, entry in ipairs(rawList) do
		if type(entry) == "table" and type(entry.name) == "string" then
			local trimmedName = string.gsub(entry.name, "^%s*(.-)%s*$", "%1")
			local nameKey = string.lower(trimmedName)
			if trimmedName ~= "" and not seenNames[nameKey] then
				seenNames[nameKey] = true
				local cleanTargets = {}
				if type(entry.targets) == "table" then
					for npcName, isSel in pairs(entry.targets) do
						if type(npcName) == "string" and isSel then
							local cleanNpc = string.gsub(npcName, "^%s*(.-)%s*$", "%1")
							if cleanNpc ~= "" then
								cleanTargets[cleanNpc] = true
							end
						end
					end
				end
				table.insert(clean, { name = trimmedName, targets = cleanTargets })
			end
		end
	end
	return clean
end

local function persistPresetsToDisk()
	if not canUseLocalFileIO() then return false end
	local payload = sanitizePresetsData(savedPresets)
	local okEncode, encoded = pcall(function() return HttpService:JSONEncode(payload) end)
	if not okEncode or type(encoded) ~= "string" then return false end
	return pcall(function() writefile(getUserSaveFileName(), encoded) end)
end

local function loadPresetsFromDisk()
	if not canUseLocalFileIO() then return {} end
	local fileName = getUserSaveFileName()
	local okExists, exists = pcall(function() return isfile(fileName) end)
	if not okExists or not exists then return {} end
	local okRead, content = pcall(function() return readfile(fileName) end)
	if not okRead or type(content) ~= "string" or content == "" then return {} end
	local okDecode, decoded = pcall(function() return HttpService:JSONDecode(content) end)
	if not okDecode or type(decoded) ~= "table" then return {} end
	return sanitizePresetsData(decoded)
end

local walkSpeedValue = 16
local flySpeedValue = 80
local walkSpeedEnabled = false
local flying = false

local gridWatchEnabled = false
local targetWord = ""
local gridCooldown = 0.35
local lastWordClickTime = 0
local gridPos = UDim2.fromOffset(220, 140)
local gridSize = UDim2.fromOffset(260, 140)

local WALK_MIN, WALK_MAX = 16, 500
local FLY_MIN, FLY_MAX = 20, 500

local flyVelocity, flyGyro, flyAttachment, flyConnection

--==================================================
-- CREACION SEGURA DE UI
--==================================================

local gui = Instance.new("ScreenGui")
gui.Name = "BossHunterV13"
gui.ResetOnSpawn = false
gui.DisplayOrder = 999
gui.IgnoreGuiInset = true

local mounted = false
pcall(function()
	gui.Parent = game:GetService("CoreGui")
	mounted = true
end)
if not mounted or not gui.Parent then
	local pGui = Player and (Player:FindFirstChildOfClass("PlayerGui") or Player:WaitForChild("PlayerGui", 5))
	if pGui then
		gui.Parent = pGui
		mounted = true
	end
end

if not mounted or not gui.Parent then
	warn("[BossHunterV13] No se pudo montar ScreenGui en CoreGui ni en PlayerGui.")
	return
end

local function create(class, props, parent)
	local obj = Instance.new(class)
	for k, v in pairs(props) do
		obj[k] = v
	end
	obj.Parent = parent
	return obj
end

local main = create("Frame", {
	Size = UDim2.fromOffset(540, 560),
	Position = UDim2.new(0.5, -270, 0.5, -280),
	BackgroundColor3 = Color3.fromRGB(20, 22, 28),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(70, 76, 96),
	Active = true,
	Visible = true
}, gui)

local topBar = create("Frame", {
	Size = UDim2.new(1, 0, 0, 36),
	BackgroundColor3 = Color3.fromRGB(26, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(70, 76, 96),
	Active = true
}, main)

create("TextLabel", {
	Size = UDim2.new(1, -80, 1, 0),
	Position = UDim2.fromOffset(10, 0),
	BackgroundTransparency = 1,
	Text = "BOSS HUNTER V13  |  RAID + DUNGEON + SAVES + TELEPORT",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left
}, topBar)

local minimize = create("TextButton", {
	Size = UDim2.fromOffset(30, 24),
	Position = UDim2.new(1, -66, 0, 6),
	Text = "-",
	BackgroundColor3 = Color3.fromRGB(52, 58, 74),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(88, 96, 118),
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold,
	TextSize = 14
}, topBar)

local close = create("TextButton", {
	Size = UDim2.fromOffset(30, 24),
	Position = UDim2.new(1, -33, 0, 6),
	Text = "X",
	BackgroundColor3 = Color3.fromRGB(150, 45, 45),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(195, 75, 75),
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold,
	TextSize = 12
}, topBar)

local columnsContainer = create("Frame", {
	Size = UDim2.new(1, 0, 1, -60),
	Position = UDim2.fromOffset(0, 36),
	BackgroundTransparency = 1
}, main)

local leftColumn = create("Frame", {
	Size = UDim2.new(0, 156, 1, 0),
	BackgroundColor3 = Color3.fromRGB(24, 27, 35),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(65, 72, 92)
}, columnsContainer)

local rightColumn = create("Frame", {
	Size = UDim2.new(1, -164, 1, 0),
	Position = UDim2.fromOffset(164, 0),
	BackgroundColor3 = Color3.fromRGB(22, 24, 31),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(65, 72, 92)
}, columnsContainer)

local footer = create("Frame", {
	Size = UDim2.new(1, 0, 0, 24),
	Position = UDim2.new(0, 0, 1, -24),
	BackgroundColor3 = Color3.fromRGB(25, 28, 36),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(65, 72, 92)
}, main)

local status = create("TextLabel", {
	Size = UDim2.new(1, -12, 1, 0),
	Position = UDim2.fromOffset(8, 0),
	BackgroundTransparency = 1,
	Text = "Estado: Listo",
	TextColor3 = Color3.fromRGB(185, 198, 215),
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left
}, footer)

local function makeLabel(parent, text, x, y, w, h, color, bold)
	return create("TextLabel", {
		Size = UDim2.fromOffset(w, h or 20),
		Position = UDim2.fromOffset(x, y),
		Text = text,
		BackgroundTransparency = 1,
		TextColor3 = color or Color3.new(1, 1, 1),
		TextSize = 11,
		Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left
	}, parent)
end

local function makeButton(parent, text, x, y, w, h, color)
	return create("TextButton", {
		Size = UDim2.fromOffset(w, h or 28),
		Position = UDim2.fromOffset(x, y),
		Text = text,
		BackgroundColor3 = color or Color3.fromRGB(48, 54, 70),
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(82, 90, 114),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 11
	}, parent)
end

local function makeSlider(parent, labelText, x, y, w, minValue, maxValue, initialValue, callback)
	makeLabel(parent, labelText, x, y, w - 65, 18, Color3.new(1, 1, 1), false)
	local valueLabel = create("TextLabel", {
		Size = UDim2.fromOffset(60, 18),
		Position = UDim2.fromOffset(x + w - 60, y),
		BackgroundTransparency = 1,
		Text = tostring(math.floor(initialValue)),
		TextColor3 = Color3.fromRGB(120, 200, 255),
		TextSize = 11,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Right
	}, parent)

	local track = create("Frame", {
		Size = UDim2.fromOffset(w, 10),
		Position = UDim2.fromOffset(x, y + 21),
		BackgroundColor3 = Color3.fromRGB(45, 48, 60),
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(78, 84, 106),
		Active = true
	}, parent)

	local fill = create("Frame", {
		Size = UDim2.new((initialValue - minValue) / (maxValue - minValue), 0, 1, 0),
		BackgroundColor3 = Color3.fromRGB(40, 145, 220),
		BorderSizePixel = 0
	}, track)

	local knob = create("Frame", {
		Size = UDim2.fromOffset(12, 16),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new((initialValue - minValue) / (maxValue - minValue), 0, 0.5, 0),
		BackgroundColor3 = Color3.fromRGB(235, 240, 255),
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(30, 35, 45),
		Active = true
	}, track)

	local dragging = false
	local function setFromX(px)
		local alpha = math.clamp((px - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
		local value = math.floor(minValue + (maxValue - minValue) * alpha)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		valueLabel.Text = tostring(value)
		callback(value)
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFromX(input.Position.X)
		end
	end)
	knob.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
		end
	end)
	UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFromX(input.Position.X)
		end
	end)
	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

-- Cuadricula
local gridFrame = create("Frame", {
	Name = "SelectableGridBox",
	Size = gridSize,
	Position = gridPos,
	BackgroundColor3 = Color3.fromRGB(30, 130, 220),
	BackgroundTransparency = 0.82,
	BorderSizePixel = 2,
	BorderColor3 = Color3.fromRGB(80, 210, 255),
	Visible = false,
	ZIndex = 40,
	Active = true
}, gui)

local gridHeader = create("TextLabel", {
	Size = UDim2.new(1, -24, 0, 18),
	BackgroundColor3 = Color3.fromRGB(20, 45, 70),
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
	Text = "⊞ CUADRICULA (ARRASTRAR)",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold,
	TextSize = 10,
	ZIndex = 41
}, gridFrame)

local resizeHandle = create("TextButton", {
	Size = UDim2.fromOffset(22, 18),
	Position = UDim2.new(1, -22, 1, -18),
	BackgroundColor3 = Color3.fromRGB(230, 150, 30),
	BorderSizePixel = 1,
	BorderColor3 = Color3.new(1, 1, 1),
	Text = "↘",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold,
	TextSize = 11,
	ZIndex = 42
}, gridFrame)

local draggingGrid, resizingGrid = false, false
local gridDragOffset, resizeStartMouse, resizeStartSize = Vector2.zero, Vector2.zero, Vector2.zero

gridHeader.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingGrid = true
		gridDragOffset = Vector2.new(input.Position.X, input.Position.Y) - gridFrame.AbsolutePosition
	end
end)
resizeHandle.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		resizingGrid = true
		resizeStartMouse = Vector2.new(input.Position.X, input.Position.Y)
		resizeStartSize = gridFrame.AbsoluteSize
	end
end)
UIS.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		if draggingGrid then
			gridFrame.Position = UDim2.fromOffset(input.Position.X - gridDragOffset.X, input.Position.Y - gridDragOffset.Y)
			gridPos = gridFrame.Position
		elseif resizingGrid then
			local nw = math.max(80, resizeStartSize.X + (input.Position.X - resizeStartMouse.X))
			local nh = math.max(50, resizeStartSize.Y + (input.Position.Y - resizeStartMouse.Y))
			gridFrame.Size = UDim2.fromOffset(nw, nh)
			gridSize = gridFrame.Size
		end
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingGrid = false
		resizingGrid = false
	end
end)

-- Pestañas
local tabFrames, tabButtons = {}, {}
local tabsOrder = {
	{ id = "Hunter", label = "⚔ NPC & FOLLOW" },
	{ id = "Dungeon", label = "☠ DUNGEON" },
	{ id = "Saves", label = "💾 SAVES NPC" },
	{ id = "Teleport", label = "🌀 TELEPORT" },
	{ id = "GridWord", label = "⊞ CUADRICULA PALABRA" },
	{ id = "Player", label = "🕊 PLAYER & FLY" },
	{ id = "Settings", label = "⚙ BINDS & INFO" },
}

local function switchTab(tabId)
	for id, frame in pairs(tabFrames) do frame.Visible = (id == tabId) end
	for id, btn in pairs(tabButtons) do
		local isActive = (id == tabId)
		btn.BackgroundColor3 = isActive and Color3.fromRGB(40, 105, 165) or Color3.fromRGB(34, 38, 49)
		btn.BorderColor3 = isActive and Color3.fromRGB(110, 180, 245) or Color3.fromRGB(65, 72, 92)
	end
end

local tabListScroll = create("ScrollingFrame", {
	Size = UDim2.new(1, -6, 0, 210),
	Position = UDim2.fromOffset(3, 3),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.fromOffset(0, #tabsOrder * 26 + 4),
	ScrollBarThickness = 3
}, leftColumn)
create("UIListLayout", { Padding = UDim.new(0, 2) }, tabListScroll)

for _, info in ipairs(tabsOrder) do
	local btn = create("TextButton", {
		Size = UDim2.new(1, -6, 0, 24),
		Text = info.label,
		BackgroundColor3 = Color3.fromRGB(34, 38, 49),
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(65, 72, 92),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left
	}, tabListScroll)
	tabButtons[info.id] = btn
	local panel = create("ScrollingFrame", {
		Size = UDim2.new(1, -8, 1, -8),
		Position = UDim2.fromOffset(4, 4),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.fromOffset(0, 520),
		ScrollBarThickness = 4,
		Visible = false
	}, rightColumn)
	tabFrames[info.id] = panel
	btn.MouseButton1Click:Connect(function() switchTab(info.id) end)
end

-- Control rapido solo con Follow
local quickControlBox = create("Frame", {
	Size = UDim2.new(1, -8, 0, 56),
	Position = UDim2.fromOffset(4, 220),
	BackgroundColor3 = Color3.fromRGB(21, 23, 30),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(55, 60, 78)
}, leftColumn)

makeLabel(quickControlBox, "◈ CONTROL RAPIDO", 6, 2, 134, 16, Color3.fromRGB(150, 170, 195), true)
local sideFollowToggle = makeButton(quickControlBox, "⚔ FOLLOW: OFF", 4, 20, 140, 28, Color3.fromRGB(35, 100, 150))

local W_RIGHT = 356

-- Tab 1: Hunter (con NORMAL y RAID)
local hunterTab = tabFrames["Hunter"]
local search = create("TextBox", {
	Size = UDim2.fromOffset(W_RIGHT, 26),
	Position = UDim2.fromOffset(6, 4),
	PlaceholderText = "Buscar NPC o Boss guardado...",
	Text = "",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(78, 84, 106),
	TextColor3 = Color3.new(1, 1, 1),
	PlaceholderColor3 = Color3.fromRGB(165, 172, 190),
	TextSize = 11,
	ClearTextOnFocus = false
}, hunterTab)
local scan = makeButton(hunterTab, "ESCANEAR (AUTO)", 6, 34, 116, 24, Color3.fromRGB(35, 100, 165))
local selectAllBtn = makeButton(hunterTab, "TODOS", 126, 34, 116, 24, Color3.fromRGB(55, 95, 135))
local refresh = makeButton(hunterTab, "ACTUALIZAR", 246, 34, 114, 24, Color3.fromRGB(52, 58, 74))
local count = makeLabel(hunterTab, "Vivos: 0 | Guardados: 0", 8, 61, W_RIGHT, 16, Color3.fromRGB(180, 195, 215), false)
local list = create("ScrollingFrame", {
	Size = UDim2.fromOffset(W_RIGHT, 96),
	Position = UDim2.fromOffset(6, 79),
	BackgroundColor3 = Color3.fromRGB(29, 31, 40),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, hunterTab)
local layout = create("UIListLayout", { Padding = UDim.new(0, 3) }, list)
local targetLabel = makeLabel(hunterTab, "Seleccionados (0): Ninguno", 8, 178, W_RIGHT, 24, Color3.fromRGB(130, 220, 170), true)
targetLabel.TextWrapped = true

makeLabel(hunterTab, "MODO NPC:", 8, 204, 120, 16, Color3.fromRGB(185, 200, 220), true)
local catNormalBtn = makeButton(hunterTab, "NORMAL", 6, 222, 174, 24, Color3.fromRGB(40, 110, 170))
local catRaidBtn = makeButton(hunterTab, "RAID (ROTAR)", 186, 222, 174, 24, Color3.fromRGB(48, 54, 70))

local lock = makeButton(hunterTab, "CAM LOCK: OFF", 6, 250, 174, 26, Color3.fromRGB(35, 110, 75))
local clear = makeButton(hunterTab, "LIMPIAR SEL", 186, 250, 174, 26, Color3.fromRGB(130, 50, 50))
makeLabel(hunterTab, "POSICION DE FOLLOW:", 8, 280, 220, 16, Color3.fromRGB(185, 200, 220), true)
local modeTopBtn = makeButton(hunterTab, "ARRIBA (ABAJO)", 6, 298, 114, 24, Color3.fromRGB(40, 110, 170))
local modeBackBtn = makeButton(hunterTab, "ATRAS", 124, 298, 114, 24, Color3.fromRGB(48, 54, 70))
local modeBottomBtn = makeButton(hunterTab, "ABAJO", 242, 298, 118, 24, Color3.fromRGB(48, 54, 70))
local tp = makeButton(hunterTab, "TP FOLLOW: OFF", 6, 326, 246, 28, Color3.fromRGB(35, 100, 150))
makeLabel(hunterTab, "DISTANCIA / ALTURA", 258, 320, 102, 14, Color3.fromRGB(175, 185, 205), false)
local distance = create("TextBox", {
	Size = UDim2.fromOffset(102, 20),
	Position = UDim2.fromOffset(258, 334),
	Text = "15",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(78, 84, 106),
	TextColor3 = Color3.new(1, 1, 1),
	TextSize = 11
}, hunterTab)

-- Tab 2: Dungeon (recorrido rapido + tecla teleport al mouse)
local dungeonTab = tabFrames["Dungeon"]
makeLabel(dungeonTab, "☠ CATEGORIA DUNGEON", 8, 6, W_RIGHT, 18, Color3.fromRGB(255, 175, 95), true)
makeLabel(dungeonTab, "Pasa por todos los NPCs vivos de Dungeon rapidamente y salta al siguiente tras X ms.", 8, 24, W_RIGHT, 28, Color3.fromRGB(170, 185, 205), false).TextWrapped = true
local dungeonToggleBtn = makeButton(dungeonTab, "DUNGEON: OFF", 6, 54, 174, 30, Color3.fromRGB(48, 54, 70))
local dungeonTpKeyBtn = makeButton(dungeonTab, "TECLA TELEPORT: T", 186, 54, 176, 30, Color3.fromRGB(55, 65, 90))
makeSlider(dungeonTab, "TIEMPO POR NPC DUNGEON (ms)", 6, 88, W_RIGHT, 10, 500, dungeonStayMs, function(value)
	dungeonStayMs = math.max(10, value)
end)
local dungeonListScroll = create("ScrollingFrame", {
	Size = UDim2.fromOffset(W_RIGHT, 215),
	Position = UDim2.fromOffset(6, 138),
	BackgroundColor3 = Color3.fromRGB(27, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, dungeonTab)
local dungeonListLayout = create("UIListLayout", { Padding = UDim.new(0, 3) }, dungeonListScroll)

-- Tab 3: Saves
local savesTab = tabFrames["Saves"]
makeLabel(savesTab, "💾 NOMBRE DEL SAVE / CARPETA:", 8, 6, W_RIGHT, 18, Color3.new(1, 1, 1), true)
local saveNameBox = create("TextBox", {
	Size = UDim2.fromOffset(244, 28),
	Position = UDim2.fromOffset(6, 26),
	PlaceholderText = "Ej: Piratas 4, Bosses Isla...",
	Text = "",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(82, 92, 118),
	TextColor3 = Color3.new(1, 1, 1),
	PlaceholderColor3 = Color3.fromRGB(155, 165, 185),
	TextSize = 11,
	ClearTextOnFocus = false
}, savesTab)
local savePresetBtn = makeButton(savesTab, "GUARDAR SAVE", 256, 26, 104, 28, Color3.fromRGB(40, 125, 80))
local saveInfoLabel = makeLabel(savesTab, "Selecciona NPCs en NPC & FOLLOW, pon un nombre y guarda.", 8, 60, W_RIGHT, 22, Color3.fromRGB(165, 210, 185), false)
saveInfoLabel.TextWrapped = true
local presetsScroll = create("ScrollingFrame", {
	Size = UDim2.fromOffset(W_RIGHT, 290),
	Position = UDim2.fromOffset(6, 86),
	BackgroundColor3 = Color3.fromRGB(27, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, savesTab)
local presetsLayout = create("UIListLayout", { Padding = UDim.new(0, 4) }, presetsScroll)

-- Tab 4: Teleport
local teleportTab = tabFrames["Teleport"]
makeLabel(teleportTab, "🌀 TELEPORT / ISLAND", 8, 6, W_RIGHT, 18, Color3.fromRGB(130, 215, 255), true)
local tpSearchBox = create("TextBox", {
	Size = UDim2.fromOffset(W_RIGHT, 26),
	Position = UDim2.fromOffset(6, 30),
	PlaceholderText = "Buscar isla o ubicacion...",
	Text = "",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(78, 84, 106),
	TextColor3 = Color3.new(1, 1, 1),
	PlaceholderColor3 = Color3.fromRGB(155, 165, 185),
	TextSize = 11,
	ClearTextOnFocus = false
}, teleportTab)
local tpListScroll = create("ScrollingFrame", {
	Size = UDim2.fromOffset(W_RIGHT, 310),
	Position = UDim2.fromOffset(6, 62),
	BackgroundColor3 = Color3.fromRGB(27, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, teleportTab)
local tpListLayout = create("UIListLayout", { Padding = UDim.new(0, 4) }, tpListScroll)

-- Tab 5: GridWord
local gridTab = tabFrames["GridWord"]
local gridToggleBtn = makeButton(gridTab, "DETECTOR PALABRA: OFF", 6, 6, 174, 30, Color3.fromRGB(145, 55, 55))
local gridVisToggle = makeButton(gridTab, "MOSTRAR CUADRICULA: OFF", 186, 6, 174, 30, Color3.fromRGB(50, 105, 155))
makeLabel(gridTab, "⊞ PALABRA A DETECTAR DENTRO DE LA CUADRICULA:", 8, 44, W_RIGHT, 18, Color3.new(1, 1, 1), true)
local wordInput = create("TextBox", {
	Size = UDim2.fromOffset(262, 28),
	Position = UDim2.fromOffset(6, 64),
	PlaceholderText = "Ej: Claim, Accept, Retry...",
	Text = "",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(82, 92, 118),
	TextColor3 = Color3.new(1, 1, 1),
	PlaceholderColor3 = Color3.fromRGB(155, 165, 185),
	TextSize = 12,
	ClearTextOnFocus = false
}, gridTab)
local saveWordBtn = makeButton(gridTab, "GUARDAR", 274, 64, 86, 28, Color3.fromRGB(40, 125, 80))
makeSlider(gridTab, "INTERVALO DE DETECCION (x0.1s)", 6, 102, W_RIGHT, 1, 20, 4, function(val)
	gridCooldown = math.max(0.1, val * 0.1)
end)
local matchInfoLabel = makeLabel(gridTab, "Palabra activa: [ninguna] | Ultima deteccion: ninguna", 8, 150, W_RIGHT, 24, Color3.fromRGB(130, 220, 175), false)
matchInfoLabel.TextWrapped = true

-- Tab 6: Player
local playerTab = tabFrames["Player"]
local walkToggle = makeButton(playerTab, "WALK SPEED: OFF", 6, 8, W_RIGHT, 28, Color3.fromRGB(45, 105, 75))
makeSlider(playerTab, "WALK SPEED", 6, 42, W_RIGHT, WALK_MIN, WALK_MAX, walkSpeedValue, function(value)
	walkSpeedValue = value
	if walkSpeedEnabled then
		local hum = Player.Character and Player.Character:FindFirstChildOfClass("Humanoid")
		if hum then hum.WalkSpeed = value end
	end
end)
local flyToggle = makeButton(playerTab, "FLY: OFF", 6, 92, W_RIGHT, 28, Color3.fromRGB(45, 90, 145))
makeSlider(playerTab, "FLY SPEED", 6, 126, W_RIGHT, FLY_MIN, FLY_MAX, flySpeedValue, function(value)
	flySpeedValue = value
end)
makeLabel(playerTab, "🕊 Controles Fly: WASD + Espacio + Ctrl", 8, 176, W_RIGHT, 22, Color3.fromRGB(170, 188, 210), false)

-- Tab 7: Settings
local settingsTab = tabFrames["Settings"]
local keyButton = makeButton(settingsTab, "TECLA INTERFAZ: LEFTCONTROL", 6, 8, W_RIGHT, 30, Color3.fromRGB(55, 65, 90))
local lockKeyButton = makeButton(settingsTab, "TECLA NPC LOCK: NONE", 6, 44, W_RIGHT, 30, Color3.fromRGB(55, 65, 90))

switchTab("Hunter")

--==================================================
-- FUNCIONES PRINCIPALES
--==================================================

local function teleportToLocation(loc)
	local root = Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
	if not root or not loc then return end
	root.CFrame = CFrame.new(loc.pos + Vector3.new(0, 3, 0))
	status.Text = "TP a " .. loc.name
end

local function refreshTeleportList()
	for _, child in ipairs(tpListScroll:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end
	local q = string.lower(string.gsub(tpSearchBox.Text, "^%s*(.-)%s*$", "%1"))
	for _, loc in ipairs(teleportLocations) do
		if q == "" or string.find(string.lower(loc.name), q, 1, true) then
			local row = create("Frame", {
				Size = UDim2.new(1, -6, 0, 38),
				BackgroundColor3 = Color3.fromRGB(36, 40, 52),
				BorderSizePixel = 1,
				BorderColor3 = Color3.fromRGB(68, 76, 98)
			}, tpListScroll)
			create("TextLabel", {
				Size = UDim2.new(1, -76, 0, 18),
				Position = UDim2.fromOffset(8, 2),
				BackgroundTransparency = 1,
				Text = loc.name,
				TextColor3 = Color3.fromRGB(130, 220, 175),
				Font = Enum.Font.GothamBold,
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left
			}, row)
			create("TextLabel", {
				Size = UDim2.new(1, -76, 0, 16),
				Position = UDim2.fromOffset(8, 20),
				BackgroundTransparency = 1,
				Text = string.format("X: %.1f | Y: %.1f | Z: %.1f", loc.pos.X, loc.pos.Y, loc.pos.Z),
				TextColor3 = Color3.fromRGB(175, 185, 205),
				Font = Enum.Font.Gotham,
				TextSize = 10,
				TextXAlignment = Enum.TextXAlignment.Left
			}, row)
			local goBtn = makeButton(row, "TP", 0, 6, 56, 26, Color3.fromRGB(35, 105, 165))
			goBtn.Position = UDim2.new(1, -62, 0, 6)
			goBtn.MouseButton1Click:Connect(function() teleportToLocation(loc) end)
		end
	end
	tpListScroll.CanvasSize = UDim2.fromOffset(0, tpListLayout.AbsoluteContentSize.Y + 6)
end
tpSearchBox:GetPropertyChangedSignal("Text"):Connect(refreshTeleportList)
refreshTeleportList()

local function isAliveNPC(obj)
	if not obj or not obj.Parent or not obj:IsA("Model") or obj == Player.Character then return false end
	local hum = obj:FindFirstChildOfClass("Humanoid")
	local root = obj:FindFirstChild("HumanoidRootPart")
	return hum ~= nil and hum.Health > 0 and root ~= nil
end

local function hasAnySelectedTarget()
	for _, v in pairs(selectedTargets) do if v then return true end end
	return false
end

local function getSelectedNamesList()
	local n = {}
	for k, v in pairs(selectedTargets) do if v then table.insert(n, k) end end
	table.sort(n)
	return n
end

local function getMatchingAliveNPCs()
	if not hasAnySelectedTarget() then return {} end
	local m = {}
	for _, npc in ipairs(scanned) do
		if isAliveNPC(npc) and selectedTargets[npc.Name] then table.insert(m, npc) end
	end
	return m
end

local function updateCategoryButtons()
	catNormalBtn.BackgroundColor3 = (npcCategory == "NORMAL") and Color3.fromRGB(40, 110, 170) or Color3.fromRGB(48, 54, 70)
	catRaidBtn.BackgroundColor3 = (npcCategory == "RAID") and Color3.fromRGB(175, 95, 35) or Color3.fromRGB(48, 54, 70)
end

local function setNpcCategory(newCat)
	npcCategory = newCat
	raidRotateIndex = 1
	lastRaidRotateTime = 0
	updateCategoryButtons()
	status.Text = "Modo NPC: " .. npcCategory
end

catNormalBtn.MouseButton1Click:Connect(function() setNpcCategory("NORMAL") end)
catRaidBtn.MouseButton1Click:Connect(function() setNpcCategory("RAID") end)
updateCategoryButtons()

local function refreshFollowVisual()
	local modeTag = dungeonActive and ("DUNGEON/" .. followMode) or (npcCategory .. "/" .. followMode)
	if followArmed then
		tp.Text = following and ("FOLLOW (" .. modeTag .. "): ON") or ("FOLLOW (" .. modeTag .. "): ESPERANDO")
		tp.BackgroundColor3 = following and Color3.fromRGB(35, 130, 90) or Color3.fromRGB(130, 105, 35)
		sideFollowToggle.Text = following and ("⚔ FOLLOW: ON") or "⚔ FOLLOW: WAIT"
	else
		tp.Text = "FOLLOW (" .. modeTag .. "): OFF"
		tp.BackgroundColor3 = Color3.fromRGB(35, 100, 150)
		sideFollowToggle.Text = "⚔ FOLLOW: OFF"
	end
end

local function refreshSelectionSummary(matches)
	local names = getSelectedNamesList()
	if #names == 0 then
		targetLabel.Text = "Seleccionados (0): Ninguno"
		return
	end
	local currentName = (selected and isAliveNPC(selected)) and selected.Name or "sin vivos"
	targetLabel.Text = string.format("Sel (%d) [%s]: %s | %d vivos (%s)", #names, dungeonActive and "DUNGEON" or npcCategory, table.concat(names, ", "), #matches, currentName)
end

local function syncTargets()
	local matches = getMatchingAliveNPCs()
	if not hasAnySelectedTarget() then
		selected = nil
		following = false
		refreshSelectionSummary({})
		refreshFollowVisual()
		return
	end
	if #matches == 0 then
		selected = nil
		following = false
		refreshSelectionSummary(matches)
		refreshFollowVisual()
		return
	end

	if dungeonActive then
		if dungeonCycleIndex > #matches then
			dungeonCycleIndex = 1
		end
		selected = matches[dungeonCycleIndex]
	elseif npcCategory == "RAID" then
		if raidRotateIndex > #matches then
			raidRotateIndex = 1
		end
		selected = matches[raidRotateIndex]
	else
		if not isAliveNPC(selected) or not selectedTargets[selected.Name] then
			selected = matches[1]
		end
	end

	if followArmed then following = true end
	refreshSelectionSummary(matches)
	refreshFollowVisual()
end

local function getLearnedGroups()
	local aliveCounts = {}
	for _, npc in ipairs(scanned) do
		if isAliveNPC(npc) then
			learnedNPCs[npc.Name] = true
			aliveCounts[npc.Name] = (aliveCounts[npc.Name] or 0) + 1
		end
	end
	local names = {}
	for name in pairs(learnedNPCs) do table.insert(names, name) end
	table.sort(names)
	local out, totalAlive = {}, 0
	for _, c in pairs(aliveCounts) do totalAlive += c end
	for _, n in ipairs(names) do table.insert(out, { name = n, count = aliveCounts[n] or 0 }) end
	return out, totalAlive, #names
end

local function updateList(forceRedraw)
	local groups, totalAlive, totalLearned = getLearnedGroups()
	local q = string.lower(search.Text)
	local filtered = {}
	for _, g in ipairs(groups) do
		if q == "" or string.find(string.lower(g.name), q, 1, true) then table.insert(filtered, g) end
	end
	local sig = tostring(totalAlive) .. "|" .. tostring(totalLearned) .. "|" .. table.concat(getSelectedNamesList(), ",") .. "|" .. q
	if not forceRedraw and sig == lastListSignature then return end
	lastListSignature = sig
	count.Text = string.format("Vivos: %d | Guardados: %d", totalAlive, totalLearned)
	for _, v in ipairs(list:GetChildren()) do if v:IsA("TextButton") then v:Destroy() end end
	for _, g in ipairs(filtered) do
		local isSel = selectedTargets[g.name] == true
		local b = makeButton(list, (isSel and "[✓] " or "[ ] ") .. g.name .. " [x" .. tostring(g.count) .. "]", 0, 0, 340, 24, isSel and Color3.fromRGB(30, 110, 75) or Color3.fromRGB(48, 51, 64))
		b.Size = UDim2.new(1, -6, 0, 24)
		b.MouseButton1Click:Connect(function()
			selectedTargets[g.name] = not selectedTargets[g.name] or nil
			syncTargets()
			updateList(true)
		end)
	end
	list.CanvasSize = UDim2.fromOffset(0, #filtered * 27 + 4)
end

-- Dungeon UI
local function refreshDungeonListUI()
	for _, ch in ipairs(dungeonListScroll:GetChildren()) do if ch:IsA("Frame") then ch:Destroy() end end
	local names = {}
	for npcName, en in pairs(dungeonTargets) do
		if en then table.insert(names, npcName); learnedNPCs[npcName] = true end
	end
	table.sort(names)
	for idx, npcName in ipairs(names) do
		local row = create("Frame", { Size = UDim2.new(1, -6, 0, 24), BackgroundColor3 = Color3.fromRGB(35, 39, 51), BorderSizePixel = 1, BorderColor3 = Color3.fromRGB(68, 76, 98) }, dungeonListScroll)
		create("TextLabel", { Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(8, 0), BackgroundTransparency = 1, Text = tostring(idx) .. ". " .. npcName, TextColor3 = dungeonActive and Color3.fromRGB(130, 235, 170) or Color3.fromRGB(190, 200, 220), Font = Enum.Font.GothamBold, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left }, row)
	end
	dungeonListScroll.CanvasSize = UDim2.fromOffset(0, #names * 27 + 6)
end

local function updateDungeonTpKeyButton()
	dungeonTpKeyBtn.Text = "TECLA TELEPORT: " .. (dungeonTpKey and dungeonTpKey.Name or "NONE")
end

local function setDungeonCategoryState(state)
	dungeonActive = state
	dungeonPausedByTP = false
	dungeonCycleIndex = 1
	lastDungeonStepTime = os.clock()
	if dungeonActive then
		dungeonToggleBtn.Text = "DUNGEON: ON (FOLLOW ACTIVO)"
		dungeonToggleBtn.BackgroundColor3 = Color3.fromRGB(175, 95, 35)
		table.clear(selectedTargets)
		for npcName, en in pairs(dungeonTargets) do
			if en then selectedTargets[npcName] = true; learnedNPCs[npcName] = true end
		end
		followArmed = true
		updateList(true)
		syncTargets()
		status.Text = "DUNGEON ACTIVADO -> Rotando cada " .. tostring(dungeonStayMs) .. " ms"
	else
		dungeonToggleBtn.Text = "DUNGEON: OFF"
		dungeonToggleBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 70)
		followArmed = false
		following = false
		selected = nil
		refreshFollowVisual()
		refreshSelectionSummary({})
		status.Text = "DUNGEON DESACTIVADO"
	end
	refreshDungeonListUI()
end

dungeonToggleBtn.MouseButton1Click:Connect(function() setDungeonCategoryState(not dungeonActive) end)
dungeonTpKeyBtn.MouseButton1Click:Connect(function()
	waitingForDungeonTpKey = true
	dungeonTpKeyBtn.Text = "PRESIONA TECLA TP..."
end)
updateDungeonTpKeyButton()
refreshDungeonListUI()

local function triggerDungeonMouseTeleport()
	if not dungeonActive then return end
	local root = Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local hitPos = nil
	pcall(function()
		if Mouse and Mouse.Hit then
			hitPos = Mouse.Hit.Position
		end
	end)
	if not hitPos then return end

	root.CFrame = CFrame.new(hitPos + Vector3.new(0, 3, 0))
	dungeonPausedByTP = true
	followArmed = false
	following = false
	refreshFollowVisual()
	status.Text = string.format("TP Mouse (%.1f, %.1f, %.1f) -> Follow Dungeon pausado (mueve o presiona otra tecla)", hitPos.X, hitPos.Y, hitPos.Z)
end

local function resumeDungeonFollowIfPaused()
	if dungeonActive and dungeonPausedByTP then
		dungeonPausedByTP = false
		followArmed = true
		dungeonCycleIndex = 1
		lastDungeonStepTime = os.clock()
		syncTargets()
		status.Text = "Follow Dungeon reactivado"
	end
end

-- Saves UI
local function refreshPresetsUI(force)
	local sig = tostring(#savedPresets)
	if not force and sig == lastPresetSignature then return end
	lastPresetSignature = sig
	for _, ch in ipairs(presetsScroll:GetChildren()) do if ch:IsA("Frame") then ch:Destroy() end end
	for idx, pr in ipairs(savedPresets) do
		local names = {}
		for n in pairs(pr.targets) do table.insert(names, n) end
		table.sort(names)
		local row = create("Frame", { Size = UDim2.new(1, -6, 0, 38), BackgroundColor3 = Color3.fromRGB(36, 40, 52), BorderSizePixel = 1, BorderColor3 = Color3.fromRGB(68, 76, 98) }, presetsScroll)
		create("TextLabel", { Size = UDim2.new(1, -126, 1, 0), Position = UDim2.fromOffset(8, 0), BackgroundTransparency = 1, Text = pr.name .. " (" .. tostring(#names) .. ")", TextColor3 = Color3.fromRGB(130, 220, 175), Font = Enum.Font.GothamBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left }, row)
		local loadBtn = makeButton(row, "CARGAR", 0, 6, 60, 26, Color3.fromRGB(35, 105, 165))
		loadBtn.Position = UDim2.new(1, -118, 0, 6)
		local delBtn = makeButton(row, "BORRAR", 0, 6, 50, 26, Color3.fromRGB(135, 45, 45))
		delBtn.Position = UDim2.new(1, -54, 0, 6)
		loadBtn.MouseButton1Click:Connect(function()
			table.clear(selectedTargets)
			for n, v in pairs(pr.targets) do if v then selectedTargets[n] = true; learnedNPCs[n] = true end end
			syncTargets()
			updateList(true)
			saveInfoLabel.Text = "Cargado save: [" .. pr.name .. "]"
		end)
		delBtn.MouseButton1Click:Connect(function()
			table.remove(savedPresets, idx)
			persistPresetsToDisk()
			refreshPresetsUI(true)
		end)
	end
	presetsScroll.CanvasSize = UDim2.fromOffset(0, #savedPresets * 42 + 6)
end

savePresetBtn.MouseButton1Click:Connect(function()
	local rawName = string.gsub(saveNameBox.Text, "^%s*(.-)%s*$", "%1")
	if not hasAnySelectedTarget() then saveInfoLabel.Text = "Selecciona al menos 1 NPC primero."; return end
	if rawName == "" then rawName = "Save #" .. tostring(#savedPresets + 1) end
	local copyT = {}
	for n, v in pairs(selectedTargets) do if v then copyT[n] = true end end
	table.insert(savedPresets, { name = rawName, targets = copyT })
	persistPresetsToDisk()
	saveNameBox.Text = ""
	refreshPresetsUI(true)
	saveInfoLabel.Text = "Guardado: [" .. rawName .. "]"
end)
savedPresets = loadPresetsFromDisk()
refreshPresetsUI(true)

local function scanNPCs()
	local fresh = {}
	for _, obj in ipairs(Workspace:GetDescendants()) do
		if isAliveNPC(obj) then
			learnedNPCs[obj.Name] = true
			table.insert(fresh, obj)
		end
	end
	scanned = fresh
	syncTargets()
	updateList(false)
end

scan.MouseButton1Click:Connect(function() scanNPCs(); updateList(true) end)
selectAllBtn.MouseButton1Click:Connect(function()
	for n in pairs(learnedNPCs) do selectedTargets[n] = true end
	syncTargets(); updateList(true)
end)
refresh.MouseButton1Click:Connect(function() scanNPCs(); updateList(true) end)
search:GetPropertyChangedSignal("Text"):Connect(function() updateList(true) end)

local function setCameraLock(state)
	locked = state
	lock.Text = "CAM LOCK: " .. (locked and "ON" or "OFF")
end
lock.MouseButton1Click:Connect(function() setCameraLock(not locked) end)

keyButton.MouseButton1Click:Connect(function()
	waitingForKey = "ui"
	keyButton.Text = "PRESIONA UNA TECLA..."
end)

lockKeyButton.MouseButton1Click:Connect(function()
	waitingForKey = "lock"
	lockKeyButton.Text = "PRESIONA UNA TECLA..."
end)

clear.MouseButton1Click:Connect(function()
	table.clear(selectedTargets)
	selected = nil
	followArmed = false
	following = false
	dungeonPausedByTP = false
	refreshSelectionSummary({})
	refreshFollowVisual()
	updateList(true)
end)

distance.FocusLost:Connect(function()
	local v = tonumber(distance.Text)
	if v then height = math.clamp(v, 5, 100) end
	distance.Text = tostring(height)
end)

local function toggleFollow()
	if not hasAnySelectedTarget() then status.Text = "Selecciona al menos 1 NPC primero"; return end
	followArmed = not followArmed
	dungeonPausedByTP = false
	dungeonCycleIndex = 1
	raidRotateIndex = 1
	lastDungeonStepTime = os.clock()
	lastRaidRotateTime = os.clock()
	if followArmed then syncTargets() else following = false; refreshFollowVisual() end
end
tp.MouseButton1Click:Connect(toggleFollow)
sideFollowToggle.MouseButton1Click:Connect(toggleFollow)

modeTopBtn.MouseButton1Click:Connect(function() followMode = "ARRIBA" end)
modeBackBtn.MouseButton1Click:Connect(function() followMode = "ATRAS" end)
modeBottomBtn.MouseButton1Click:Connect(function() followMode = "ABAJO" end)

walkToggle.MouseButton1Click:Connect(function()
	walkSpeedEnabled = not walkSpeedEnabled
	walkToggle.Text = "WALK SPEED: " .. (walkSpeedEnabled and "ON" or "OFF")
	local hum = Player.Character and Player.Character:FindFirstChildOfClass("Humanoid")
	if hum then hum.WalkSpeed = walkSpeedEnabled and walkSpeedValue or 16 end
end)

local function stopFly()
	flying = false
	if flyConnection then flyConnection:Disconnect() flyConnection = nil end
	if flyVelocity then flyVelocity:Destroy() flyVelocity = nil end
	if flyGyro then flyGyro:Destroy() flyGyro = nil end
	if flyAttachment then flyAttachment:Destroy() flyAttachment = nil end
	local hum = Player.Character and Player.Character:FindFirstChildOfClass("Humanoid")
	if hum then hum.PlatformStand = false end
	flyToggle.Text = "FLY: OFF"
end

local function startFly()
	local char = Player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not root then return end
	stopFly()
	flying = true
	flyAttachment = Instance.new("Attachment", root)
	flyVelocity = Instance.new("LinearVelocity", root)
	flyVelocity.Attachment0 = flyAttachment
	flyVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	flyVelocity.MaxForce = math.huge
	flyGyro = Instance.new("AlignOrientation", root)
	flyGyro.Attachment0 = flyAttachment
	flyGyro.Mode = Enum.OrientationAlignmentMode.OneAttachment
	flyGyro.MaxTorque = math.huge
	hum.PlatformStand = true
	flyToggle.Text = "FLY: ON"
	flyConnection = RunService.RenderStepped:Connect(function()
		if not flying or not root.Parent then stopFly() return end
		local dir = Vector3.zero
		local cam = Workspace.CurrentCamera
		if UIS:IsKeyDown(Enum.KeyCode.W) then dir += cam.CFrame.LookVector end
		if UIS:IsKeyDown(Enum.KeyCode.S) then dir -= cam.CFrame.LookVector end
		if UIS:IsKeyDown(Enum.KeyCode.D) then dir += cam.CFrame.RightVector end
		if UIS:IsKeyDown(Enum.KeyCode.A) then dir -= cam.CFrame.RightVector end
		if UIS:IsKeyDown(Enum.KeyCode.Space) then dir += Vector3.yAxis end
		if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir -= Vector3.yAxis end
		if dir.Magnitude > 0 then dir = dir.Unit end
		flyVelocity.VectorVelocity = dir * flySpeedValue
	end)
end

flyToggle.MouseButton1Click:Connect(function()
	if flying then stopFly() else startFly() end
end)

RunService:BindToRenderStep(
	"BossHunterV13Camera",
	Enum.RenderPriority.Camera.Value + 1,
	function()
		if locked and hasAnySelectedTarget() then
			if not isAliveNPC(selected) then
				syncTargets()
			end
			if isAliveNPC(selected) then
				local part = selected:FindFirstChild("Head") or selected:FindFirstChild("HumanoidRootPart")
				if part then
					Camera.CFrame = CFrame.lookAt(Camera.CFrame.Position, part.Position)
				end
			end
		end
	end
)

RunService.Heartbeat:Connect(function()
	if dungeonActive and dungeonPausedByTP then
		local hum = Player.Character and Player.Character:FindFirstChildOfClass("Humanoid")
		if hum and hum.MoveDirection.Magnitude > 0.05 then
			resumeDungeonFollowIfPaused()
		end
	end

	if followArmed and hasAnySelectedTarget() then
		local matches = getMatchingAliveNPCs()
		if #matches == 0 then
			selected = nil
			following = false
			refreshFollowVisual()
		else
			following = true
			local now = os.clock()

			if dungeonActive then
				if #matches > 1 and (now - lastDungeonStepTime) >= (dungeonStayMs / 1000) then
					lastDungeonStepTime = now
					dungeonCycleIndex += 1
					if dungeonCycleIndex > #matches then
						dungeonCycleIndex = 1
					end
				elseif dungeonCycleIndex > #matches then
					dungeonCycleIndex = 1
				end
				selected = matches[dungeonCycleIndex]
				refreshSelectionSummary(matches)
			elseif npcCategory == "RAID" then
				if #matches > 1 and (now - lastRaidRotateTime) >= raidRotateInterval then
					lastRaidRotateTime = now
					raidRotateIndex += 1
					if raidRotateIndex > #matches then
						raidRotateIndex = 1
					end
				elseif raidRotateIndex > #matches then
					raidRotateIndex = 1
				end
				selected = matches[raidRotateIndex]
				refreshSelectionSummary(matches)
			else
				if not isAliveNPC(selected) or not selectedTargets[selected.Name] then
					selected = matches[1]
					refreshSelectionSummary(matches)
				end
			end

			refreshFollowVisual()
			local root = Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
			local tRoot = selected and selected:FindFirstChild("HumanoidRootPart")
			if root and tRoot then
				if followMode == "ARRIBA" then
					root.CFrame = CFrame.new(tRoot.Position + Vector3.new(0, height, 0)) * CFrame.Angles(math.rad(-90), 0, 0)
				elseif followMode == "ATRAS" then
					local back = -tRoot.CFrame.LookVector
					local pos = tRoot.Position + (Vector3.new(back.X, 0, back.Z).Unit * height)
					root.CFrame = CFrame.lookAt(pos, tRoot.Position)
				else
					root.CFrame = CFrame.lookAt(tRoot.Position + Vector3.new(0, -height, 0), tRoot.Position + Vector3.new(0, 1, 0))
				end
			end
		end
	elseif following then
		following = false
		refreshFollowVisual()
	end
end)

task.spawn(function()
	while running and gui.Parent do
		scanNPCs()
		task.wait(AUTO_SCAN_INTERVAL)
	end
end)

minimize.MouseButton1Click:Connect(function()
	minimized = not minimized
	columnsContainer.Visible = not minimized
	footer.Visible = not minimized
	main.Size = minimized and UDim2.fromOffset(540, 36) or UDim2.fromOffset(540, 560)
	minimize.Text = minimized and "+" or "-"
end)

close.MouseButton1Click:Connect(function()
	uiVisible = false
	main.Visible = false
end)

local dragging, dragStart, startPos
topBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = true
		dragStart = input.Position
		startPos = main.Position
	end
end)
UIS.InputChanged:Connect(function(input)
	if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
		local d = input.Position - dragStart
		main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
end)

UIS.InputBegan:Connect(function(input, processed)
	if input.UserInputType ~= Enum.UserInputType.Keyboard then return end

	if waitingForDungeonTpKey then
		if input.KeyCode ~= Enum.KeyCode.Unknown then
			dungeonTpKey = input.KeyCode
			updateDungeonTpKeyButton()
			status.Text = "Tecla Teleport Dungeon asignada: " .. input.KeyCode.Name
		end
		waitingForDungeonTpKey = false
		return
	end

	if waitingForKey then
		if input.KeyCode ~= Enum.KeyCode.Unknown then
			if waitingForKey == "ui" then
				toggleKey = input.KeyCode
				keyButton.Text = "TECLA INTERFAZ: " .. input.KeyCode.Name
			elseif waitingForKey == "lock" then
				lockKey = input.KeyCode
				lockKeyButton.Text = "TECLA NPC LOCK: " .. input.KeyCode.Name
			end
		end
		waitingForKey = nil
		return
	end

	if input.KeyCode == toggleKey then
		uiVisible = not uiVisible
		main.Visible = uiVisible
		return
	end

	if lockKey and input.KeyCode == lockKey and not processed then
		setCameraLock(not locked)
		return
	end

	if dungeonActive then
		if dungeonTpKey and input.KeyCode == dungeonTpKey then
			triggerDungeonMouseTeleport()
			return
		end

		if dungeonPausedByTP and not processed then
			resumeDungeonFollowIfPaused()
		end
	end
end)

gui.Destroying:Connect(function()
	running = false
	stopFly()
	pcall(function() RunService:UnbindFromRenderStep("BossHunterV13Camera") end)
end)

scanNPCs()
status.Text = "BOSS HUNTER V13 LISTO"
