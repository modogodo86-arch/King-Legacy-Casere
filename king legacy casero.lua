--==================================================
-- BOSS HUNTER V13 (MULTI-TARGET + NORMAL/RAID + SAVES + FOLLOW MACRO + TELEPORT)
-- FOLLOW MODES: ARRIBA (DOWN) / ATRAS / ABAJO
-- SELECTABLE SCREEN GRID + WORD DETECTOR
-- VERTICAL 2-COLUMN UI
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local VirtualInputManager = pcall(function() return game:GetService("VirtualInputManager") end) and game:GetService("VirtualInputManager") or nil

local Player = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

--==================================================
-- CONFIGURACION GENERAL
--==================================================

local selected = nil
local selectedTargets = {} -- [npcName] = true
local npcCategory = "NORMAL" -- "NORMAL" o "RAID"
local raidRotateInterval = 0.22
local lastRaidRotateTime = 0
local raidRotateIndex = 1

local locked = false
local following = false
local followArmed = false
local followMode = "ARRIBA" -- "ARRIBA", "ATRAS", "ABAJO"
local minimized = false
local waitingForKey = nil
local uiVisible = true
local running = true
local activeTab = "Hunter"

local toggleKey = Enum.KeyCode.RightShift
local lockKey = Enum.KeyCode.Q

local height = 15
local AUTO_SCAN_INTERVAL = 1.5
local scanned = {}
local learnedNPCs = {} -- [npcName] = true
local savedPresets = {} -- { { name = "Carpeta1", targets = { ["Pirata"] = true } } }
local lastListSignature = ""
local lastPresetSignature = ""

-- Ubicaciones de Teletransporte (Teleport / Island)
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
				table.insert(clean, {
					name = trimmedName,
					targets = cleanTargets
				})
			end
		end
	end
	return clean
end

local function persistPresetsToDisk()
	if not canUseLocalFileIO() then
		return false
	end

	local fileName = getUserSaveFileName()
	local payload = sanitizePresetsData(savedPresets)
	local okEncode, encoded = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if not okEncode or type(encoded) ~= "string" then
		return false
	end

	local okWrite = pcall(function()
		writefile(fileName, encoded)
	end)
	return okWrite
end

local function loadPresetsFromDisk()
	if not canUseLocalFileIO() then
		return {}
	end

	local fileName = getUserSaveFileName()
	local exists = false
	local okExists, resExists = pcall(function()
		return isfile(fileName)
	end)
	if okExists and resExists then
		exists = true
	end

	if not exists then
		return {}
	end

	local okRead, content = pcall(function()
		return readfile(fileName)
	end)
	if not okRead or type(content) ~= "string" or content == "" then
		return {}
	end

	local okDecode, decoded = pcall(function()
		return HttpService:JSONDecode(content)
	end)
	if not okDecode or type(decoded) ~= "table" then
		return {}
	end

	return sanitizePresetsData(decoded)
end

local walkSpeedValue = 16
local flySpeedValue = 80
local walkSpeedEnabled = false
local flying = false

-- Cuadricula y detector de palabra
local gridWatchEnabled = false
local targetWord = ""
local gridCooldown = 0.35
local lastWordClickTime = 0
local gridPos = UDim2.fromOffset(220, 140)
local gridSize = UDim2.fromOffset(260, 140)

local WALK_MIN, WALK_MAX = 16, 500
local FLY_MIN, FLY_MAX = 20, 500

--==================================================
-- MACRO VINCULADO AL FOLLOW (ACTIVO SOLO CON NPC EN FOLLOW)
--==================================================

local macroSteps = {
	{ kind = "M1", value = "MouseLeft", delay = 0.12 },
	{ kind = "KEY", value = "One", delay = 0.12 },
	{ kind = "M1", value = "MouseLeft", delay = 0.12 },
	{ kind = "KEY", value = "Two", delay = 0.12 },
	{ kind = "KEY", value = "Z", delay = 0.12 },
	{ kind = "KEY", value = "X", delay = 0.12 },
	{ kind = "KEY", value = "C", delay = 0.12 },
}

local macroAutoWithFollow = true -- Si esta ON, corre cuando hay NPC en follow y se apaga si no hay NPC en follow
local macroRunning = false
local macroStepDelay = 0.12
local capturingMacroKey = false

local flyVelocity = nil
local flyGyro = nil
local flyAttachment = nil
local flyConnection = nil

--==================================================
-- INTERFAZ PRINCIPAL VERTICAL POR COLUMNAS (CUADRADA)
--==================================================

local gui = Instance.new("ScreenGui")
gui.Name = "BossHunterV13"
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = game:GetService("CoreGui")

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(540, 585)
main.Position = UDim2.new(0.5, -270, 0.5, -292)
main.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
main.BorderSizePixel = 1
main.BorderColor3 = Color3.fromRGB(70, 76, 96)
main.Active = true
main.Parent = gui

local function create(class, props, parent)
	local obj = Instance.new(class)
	for k, v in pairs(props) do
		obj[k] = v
	end
	obj.Parent = parent
	return obj
end

-- Barra superior
local topBar = create("Frame", {
	Size = UDim2.new(1, 0, 0, 36),
	Position = UDim2.fromOffset(0, 0),
	BackgroundColor3 = Color3.fromRGB(26, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(70, 76, 96),
	Active = true
}, main)

local title = create("TextLabel", {
	Size = UDim2.new(1, -80, 1, 0),
	Position = UDim2.fromOffset(10, 0),
	BackgroundTransparency = 1,
	Text = "BOSS HUNTER V13  |  SAVES + FOLLOW MACRO + TP",
	TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold,
	TextSize = 13,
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

-- Contenedor principal en 2 columnas
local columnsContainer = create("Frame", {
	Size = UDim2.new(1, 0, 1, -60),
	Position = UDim2.fromOffset(0, 36),
	BackgroundTransparency = 1,
	BorderSizePixel = 0
}, main)

local leftColumn = create("Frame", {
	Size = UDim2.new(0, 156, 1, 0),
	Position = UDim2.fromOffset(0, 0),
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

--==================================================
-- HELPERS DE UI
--==================================================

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
		TextSize = 11,
		AutoButtonColor = true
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
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFromX(input.Position.X)
		end
	end)

	knob.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
		end
	end)

	UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			setFromX(input.Position.X)
		end
	end)

	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

--==================================================
-- CUADRICULA SELECCIONABLE EN PANTALLA
--==================================================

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
	Position = UDim2.fromOffset(0, 0),
	BackgroundColor3 = Color3.fromRGB(20, 45, 70),
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
	Text = "CUADRICULA (ARRASTRAR)",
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

local draggingGrid = false
local resizingGrid = false
local gridDragOffset = Vector2.zero
local resizeStartMouse = Vector2.zero
local resizeStartSize = Vector2.zero

gridHeader.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		draggingGrid = true
		gridDragOffset = Vector2.new(input.Position.X, input.Position.Y) - gridFrame.AbsolutePosition
	end
end)

resizeHandle.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		resizingGrid = true
		resizeStartMouse = Vector2.new(input.Position.X, input.Position.Y)
		resizeStartSize = gridFrame.AbsoluteSize
	end
end)

UIS.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch then
		if draggingGrid then
			local nx = input.Position.X - gridDragOffset.X
			local ny = input.Position.Y - gridDragOffset.Y
			gridFrame.Position = UDim2.fromOffset(nx, ny)
			gridPos = gridFrame.Position
		elseif resizingGrid then
			local dx = input.Position.X - resizeStartMouse.X
			local dy = input.Position.Y - resizeStartMouse.Y
			local nw = math.max(80, resizeStartSize.X + dx)
			local nh = math.max(50, resizeStartSize.Y + dy)
			gridFrame.Size = UDim2.fromOffset(nw, nh)
			gridSize = gridFrame.Size
		end
	end
end)

UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		draggingGrid = false
		resizingGrid = false
	end
end)

--==================================================
-- PESTAÑAS VERTICALES + CONTROL RAPIDO
--==================================================

local tabFrames = {}
local tabButtons = {}

local tabsOrder = {
	{ id = "Hunter", label = "NPC & FOLLOW" },
	{ id = "Saves", label = "SAVES NPC" },
	{ id = "Teleport", label = "TELEPORT" },
	{ id = "Macros", label = "MACRO FOLLOW" },
	{ id = "GridWord", label = "CUADRICULA PALABRA" },
	{ id = "Player", label = "PLAYER & FLY" },
	{ id = "Settings", label = "BINDS & INFO" },
}

local function switchTab(tabId)
	activeTab = tabId
	for id, frame in pairs(tabFrames) do
		frame.Visible = (id == tabId)
	end
	for id, btn in pairs(tabButtons) do
		local isActive = (id == tabId)
		btn.BackgroundColor3 = isActive and Color3.fromRGB(40, 105, 165) or Color3.fromRGB(34, 38, 49)
		btn.BorderColor3 = isActive and Color3.fromRGB(110, 180, 245) or Color3.fromRGB(65, 72, 92)
	end
end

for i, info in ipairs(tabsOrder) do
	local btn = create("TextButton", {
		Size = UDim2.new(1, -12, 0, 26),
		Position = UDim2.fromOffset(6, 5 + (i - 1) * 30),
		Text = info.label,
		BackgroundColor3 = Color3.fromRGB(34, 38, 49),
		BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(65, 72, 92),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 10
	}, leftColumn)

	tabButtons[info.id] = btn

	local panel = create("ScrollingFrame", {
		Size = UDim2.new(1, -8, 1, -8),
		Position = UDim2.fromOffset(4, 4),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.fromOffset(0, 520),
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Color3.fromRGB(100, 110, 135),
		Visible = false
	}, rightColumn)

	tabFrames[info.id] = panel

	btn.MouseButton1Click:Connect(function()
		switchTab(info.id)
	end)
end

makeLabel(leftColumn, "CONTROL RAPIDO", 8, 220, 140, 18, Color3.fromRGB(150, 170, 195), true)
local sideFollowToggle = makeButton(leftColumn, "FOLLOW: OFF", 6, 240, 144, 28, Color3.fromRGB(35, 100, 150))
local sideLockToggle = makeButton(leftColumn, "CAM LOCK: OFF", 6, 273, 144, 28, Color3.fromRGB(35, 110, 75))
local sideMacroBadge = makeButton(leftColumn, "MACRO: AUTO-OFF", 6, 306, 144, 26, Color3.fromRGB(70, 62, 95))
sideMacroBadge.AutoButtonColor = false

local W_RIGHT = 356

--==================================================
-- TAB 1: NPC & FOLLOW (NORMAL / RAID + MEMORIA)
--==================================================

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
	Size = UDim2.fromOffset(W_RIGHT, 104),
	Position = UDim2.fromOffset(6, 79),
	BackgroundColor3 = Color3.fromRGB(29, 31, 40),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, hunterTab)

local layout = create("UIListLayout", {
	Padding = UDim.new(0, 3)
}, list)

local targetLabel = makeLabel(hunterTab, "Seleccionados (0): Ninguno", 8, 187, W_RIGHT, 26, Color3.fromRGB(130, 220, 170), true)
targetLabel.TextWrapped = true

makeLabel(hunterTab, "CATEGORIA NPC:", 8, 216, 130, 16, Color3.fromRGB(185, 200, 220), true)
local catNormalBtn = makeButton(hunterTab, "NORMAL", 6, 234, 174, 24, Color3.fromRGB(40, 110, 170))
local catRaidBtn = makeButton(hunterTab, "RAID (ROTAR)", 186, 234, 174, 24, Color3.fromRGB(48, 54, 70))

local lock = makeButton(hunterTab, "CAM LOCK: OFF", 6, 263, 174, 26, Color3.fromRGB(35, 110, 75))
local clear = makeButton(hunterTab, "LIMPIAR SEL", 186, 263, 174, 26, Color3.fromRGB(130, 50, 50))

makeLabel(hunterTab, "POSICION DE FOLLOW:", 8, 293, 220, 16, Color3.fromRGB(185, 200, 220), true)
local modeTopBtn = makeButton(hunterTab, "ARRIBA (ABAJO)", 6, 311, 114, 24, Color3.fromRGB(40, 110, 170))
local modeBackBtn = makeButton(hunterTab, "ATRAS", 124, 311, 114, 24, Color3.fromRGB(48, 54, 70))
local modeBottomBtn = makeButton(hunterTab, "ABAJO", 242, 311, 118, 24, Color3.fromRGB(48, 54, 70))

local tp = makeButton(hunterTab, "TP FOLLOW: OFF", 6, 340, 246, 28, Color3.fromRGB(35, 100, 150))

makeLabel(hunterTab, "DISTANCIA / ALTURA", 258, 334, 102, 14, Color3.fromRGB(175, 185, 205), false)
local distance = create("TextBox", {
	Size = UDim2.fromOffset(102, 20),
	Position = UDim2.fromOffset(258, 348),
	Text = "15",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(78, 84, 106),
	TextColor3 = Color3.new(1, 1, 1),
	TextSize = 11
}, hunterTab)

makeLabel(hunterTab, "Cuando el Follow tenga un NPC activo, el macro arrancara solo; si no hay NPC en Follow, el macro se apagara.", 8, 373, W_RIGHT, 34, Color3.fromRGB(155, 168, 188), false).TextWrapped = true
hunterTab.CanvasSize = UDim2.fromOffset(0, 415)

--==================================================
-- TAB 2: SAVES NPC (CARPETAS / PRESETS DE SELECCION)
--==================================================

local savesTab = tabFrames["Saves"]

makeLabel(savesTab, "NOMBRE DEL SAVE / CARPETA:", 8, 6, W_RIGHT, 18, Color3.new(1, 1, 1), true)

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

local presetsLayout = create("UIListLayout", {
	Padding = UDim.new(0, 4)
}, presetsScroll)

savesTab.CanvasSize = UDim2.fromOffset(0, 395)

--==================================================
-- TAB 3: TELEPORT / ISLAND
--==================================================

local teleportTab = tabFrames["Teleport"]

makeLabel(teleportTab, "TELEPORT / ISLAND", 8, 6, W_RIGHT, 18, Color3.fromRGB(130, 215, 255), true)
makeLabel(teleportTab, "Selecciona una isla o ubicacion para teletransportarte.", 8, 24, W_RIGHT, 18, Color3.fromRGB(165, 180, 200), false)

local tpSearchBox = create("TextBox", {
	Size = UDim2.fromOffset(W_RIGHT, 26),
	Position = UDim2.fromOffset(6, 46),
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
	Size = UDim2.fromOffset(W_RIGHT, 295),
	Position = UDim2.fromOffset(6, 78),
	BackgroundColor3 = Color3.fromRGB(27, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, teleportTab)

local tpListLayout = create("UIListLayout", {
	Padding = UDim.new(0, 4)
}, tpListScroll)

teleportTab.CanvasSize = UDim2.fromOffset(0, 390)

--==================================================
-- TAB 4: MACRO FOLLOW (ACTIVO SOLO CON NPC EN FOLLOW)
--==================================================

local macrosTab = tabFrames["Macros"]

local macroAutoToggle = makeButton(macrosTab, "VINCULAR CON FOLLOW: ON", 6, 6, 174, 28, Color3.fromRGB(40, 125, 80))
local macroRunToggle = makeButton(macrosTab, "MACRO ESTADO: OFF", 186, 6, 174, 28, Color3.fromRGB(50, 110, 165))

makeSlider(macrosTab, "DELAY ENTRE PASOS MACRO (ms x50)", 6, 40, W_RIGHT, 1, 20, 3, function(value)
	macroStepDelay = math.max(0.03, value * 0.05)
	for _, st in ipairs(macroSteps) do
		st.delay = macroStepDelay
	end
end)

local addM1Btn = makeButton(macrosTab, "+ M1 (CLICK)", 6, 86, 112, 26, Color3.fromRGB(165, 125, 25))
local captureKeyBtn = makeButton(macrosTab, "+ CAPTURAR TECLA", 124, 86, 140, 26, Color3.fromRGB(45, 130, 85))
local clearMacroBtn = makeButton(macrosTab, "VACIAR", 270, 86, 90, 26, Color3.fromRGB(125, 48, 48))

local keyInputBox = create("TextBox", {
	Size = UDim2.fromOffset(260, 24),
	Position = UDim2.fromOffset(6, 117),
	PlaceholderText = "O escribe tecla (ej: Z, X, C, One, Two, Three)...",
	Text = "",
	BackgroundColor3 = Color3.fromRGB(42, 45, 56),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(78, 84, 106),
	TextColor3 = Color3.new(1, 1, 1),
	PlaceholderColor3 = Color3.fromRGB(155, 162, 180),
	TextSize = 11,
	ClearTextOnFocus = false
}, macrosTab)

local addTypedKeyBtn = makeButton(macrosTab, "+ AÑADIR", 272, 117, 88, 24, Color3.fromRGB(58, 66, 90))

local macroScroll = create("ScrollingFrame", {
	Size = UDim2.fromOffset(W_RIGHT, 225),
	Position = UDim2.fromOffset(6, 148),
	BackgroundColor3 = Color3.fromRGB(27, 29, 37),
	BorderSizePixel = 1,
	BorderColor3 = Color3.fromRGB(68, 74, 94),
	CanvasSize = UDim2.new(),
	ScrollBarThickness = 4
}, macrosTab)

local macroLayout = create("UIListLayout", {
	Padding = UDim.new(0, 3)
}, macroScroll)

makeLabel(macrosTab, "Si VINCULAR CON FOLLOW esta ON, el macro se activa cuando Follow tiene un NPC y se desactiva si no tiene NPC.", 8, 378, W_RIGHT, 30, Color3.fromRGB(165, 180, 200), false).TextWrapped = true
macrosTab.CanvasSize = UDim2.fromOffset(0, 420)

--==================================================
-- TAB 5: CUADRICULA + PALABRA
--==================================================

local gridTab = tabFrames["GridWord"]

local gridToggleBtn = makeButton(gridTab, "DETECTOR PALABRA: OFF", 6, 6, 174, 30, Color3.fromRGB(145, 55, 55))
local gridVisToggle = makeButton(gridTab, "MOSTRAR CUADRICULA: OFF", 186, 6, 174, 30, Color3.fromRGB(50, 105, 155))

makeLabel(gridTab, "PALABRA A DETECTAR DENTRO DE LA CUADRICULA:", 8, 44, W_RIGHT, 18, Color3.new(1, 1, 1), true)

local wordInput = create("TextBox", {
	Size = UDim2.fromOffset(262, 28),
	Position = UDim2.fromOffset(6, 64),
	PlaceholderText = "Ej: Claim, Accept, Retry, Fight, Next...",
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

makeLabel(gridTab, "1. Activa MOSTRAR CUADRICULA y acomodala.\n2. Escribe la palabra y guarda.\n3. Activa DETECTOR PALABRA para detectar coincidencias dentro del area.", 8, 180, W_RIGHT, 58, Color3.fromRGB(165, 180, 200), false).TextWrapped = true

gridTab.CanvasSize = UDim2.fromOffset(0, 260)

--==================================================
-- TAB 6: PLAYER & FLY
--==================================================

local playerTab = tabFrames["Player"]

local walkToggle = makeButton(playerTab, "WALK SPEED: OFF", 6, 8, W_RIGHT, 28, Color3.fromRGB(45, 105, 75))
makeSlider(playerTab, "WALK SPEED", 6, 42, W_RIGHT, WALK_MIN, WALK_MAX, walkSpeedValue, function(value)
	walkSpeedValue = value
	if walkSpeedEnabled then
		local character = Player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then humanoid.WalkSpeed = value end
	end
end)

local flyToggle = makeButton(playerTab, "FLY: OFF", 6, 92, W_RIGHT, 28, Color3.fromRGB(45, 90, 145))
makeSlider(playerTab, "FLY SPEED", 6, 126, W_RIGHT, FLY_MIN, FLY_MAX, flySpeedValue, function(value)
	flySpeedValue = value
	if flyVelocity then
		flyVelocity.Velocity = Vector3.zero
	end
end)

makeLabel(playerTab, "Controles Fly: WASD + Espacio (subir) + Ctrl (bajar)", 8, 176, W_RIGHT, 22, Color3.fromRGB(170, 188, 210), false)
playerTab.CanvasSize = UDim2.fromOffset(0, 220)

--==================================================
-- TAB 7: BINDS & INFO
--==================================================

local settingsTab = tabFrames["Settings"]

local keyButton = makeButton(settingsTab, "TECLA INTERFAZ: RIGHTSHIFT", 6, 8, W_RIGHT, 30, Color3.fromRGB(55, 65, 90))
local lockKeyButton = makeButton(settingsTab, "TECLA NPC LOCK: Q", 6, 44, W_RIGHT, 30, Color3.fromRGB(55, 65, 90))

makeLabel(settingsTab, "Usa SAVES NPC para guardar grupos de NPCs con el nombre que quieras y cargarlos con un clic.", 8, 86, W_RIGHT, 44, Color3.fromRGB(165, 180, 200), false).TextWrapped = true
settingsTab.CanvasSize = UDim2.fromOffset(0, 160)

switchTab("Hunter")

--==================================================
-- LOGICA DE TELEPORT / ISLAND
--==================================================

local function teleportToLocation(loc)
	if not loc or typeof(loc.pos) ~= "Vector3" then return end
	local character = Player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		status.Text = "No se encontro tu personaje para teletransportar"
		return
	end

	local dest = loc.pos + Vector3.new(0, 3, 0)
	root.CFrame = CFrame.new(dest)
	status.Text = string.format("TP a %s (%.1f, %.1f, %.1f)", loc.name, loc.pos.X, loc.pos.Y, loc.pos.Z)
end

local function refreshTeleportList()
	for _, child in ipairs(tpListScroll:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end

	local q = string.lower(string.gsub(tpSearchBox.Text, "^%s*(.-)%s*$", "%1"))

	for _, loc in ipairs(teleportLocations) do
		if q == "" or string.find(string.lower(loc.name), q, 1, true) then
			local row = create("Frame", {
				Size = UDim2.new(1, -6, 0, 40),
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
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd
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

			local goBtn = create("TextButton", {
				Size = UDim2.fromOffset(60, 26),
				Position = UDim2.new(1, -68, 0, 7),
				BackgroundColor3 = Color3.fromRGB(35, 105, 165),
				BorderSizePixel = 1,
				BorderColor3 = Color3.fromRGB(95, 165, 225),
				Text = "TP",
				TextColor3 = Color3.new(1, 1, 1),
				Font = Enum.Font.GothamBold,
				TextSize = 11
			}, row)

			goBtn.MouseButton1Click:Connect(function()
				teleportToLocation(loc)
			end)
		end
	end

	tpListScroll.CanvasSize = UDim2.fromOffset(0, tpListLayout.AbsoluteContentSize.Y + 6)
end

tpSearchBox:GetPropertyChangedSignal("Text"):Connect(function()
	refreshTeleportList()
end)

refreshTeleportList()

--==================================================
-- LOGICA DE MACRO VINCULADO AL FOLLOW
--==================================================

local function updateMacroStatusUI()
	if macroRunning then
		macroRunToggle.Text = "MACRO ESTADO: ON"
		macroRunToggle.BackgroundColor3 = Color3.fromRGB(35, 130, 85)
		sideMacroBadge.Text = "MACRO: ON"
		sideMacroBadge.BackgroundColor3 = Color3.fromRGB(35, 130, 85)
	else
		macroRunToggle.Text = macroAutoWithFollow and "MACRO ESTADO: OFF (FOLLOW)" or "MACRO ESTADO: OFF"
		macroRunToggle.BackgroundColor3 = Color3.fromRGB(50, 110, 165)
		sideMacroBadge.Text = macroAutoWithFollow and "MACRO: AUTO-OFF" or "MACRO: OFF"
		sideMacroBadge.BackgroundColor3 = Color3.fromRGB(70, 62, 95)
	end
end

local function syncMacroWithFollow()
	if macroAutoWithFollow then
		local shouldRun = following and (selected ~= nil)
		if macroRunning ~= shouldRun then
			macroRunning = shouldRun
			updateMacroStatusUI()
		end
	end
end

macroAutoToggle.MouseButton1Click:Connect(function()
	macroAutoWithFollow = not macroAutoWithFollow
	macroAutoToggle.Text = "VINCULAR CON FOLLOW: " .. (macroAutoWithFollow and "ON" or "OFF")
	macroAutoToggle.BackgroundColor3 = macroAutoWithFollow and Color3.fromRGB(40, 125, 80) or Color3.fromRGB(125, 55, 55)
	if not macroAutoWithFollow then
		macroRunning = false
	end
	syncMacroWithFollow()
	updateMacroStatusUI()
end)

macroRunToggle.MouseButton1Click:Connect(function()
	if macroAutoWithFollow then
		status.Text = "Macro vinculado al Follow: se activa solo al enganchar un NPC"
		return
	end
	macroRunning = not macroRunning
	updateMacroStatusUI()
end)

local function resolveKeyCode(name)
	if typeof(name) == "EnumItem" then return name end
	if type(name) ~= "string" then return nil end

	local aliases = {
		["1"] = Enum.KeyCode.One, ["2"] = Enum.KeyCode.Two, ["3"] = Enum.KeyCode.Three,
		["4"] = Enum.KeyCode.Four, ["5"] = Enum.KeyCode.Five, ["6"] = Enum.KeyCode.Six,
		["7"] = Enum.KeyCode.Seven, ["8"] = Enum.KeyCode.Eight, ["9"] = Enum.KeyCode.Nine,
		["0"] = Enum.KeyCode.Zero, ["N1"] = Enum.KeyCode.One, ["N2"] = Enum.KeyCode.Two,
		["N3"] = Enum.KeyCode.Three, ["N4"] = Enum.KeyCode.Four,
		["SPACE"] = Enum.KeyCode.Space, ["SHIFT"] = Enum.KeyCode.LeftShift,
		["CTRL"] = Enum.KeyCode.LeftControl,
	}

	local upper = string.upper(name)
	if aliases[upper] then return aliases[upper] end
	if aliases[name] then return aliases[name] end

	for _, kc in ipairs(Enum.KeyCode:GetEnumItems()) do
		if string.lower(kc.Name) == string.lower(name) then
			return kc
		end
	end
	return nil
end

local function triggerKeyPress(keyName)
	local kc = resolveKeyCode(keyName)
	if not kc then return end

	if VirtualInputManager then
		pcall(function()
			VirtualInputManager:SendKeyEvent(true, kc, false, game)
			task.defer(function()
				if VirtualInputManager then
					VirtualInputManager:SendKeyEvent(false, kc, false, game)
				end
			end)
		end)
	elseif typeof(keypress) == "function" and typeof(keyrelease) == "function" then
		pcall(function()
			keypress(kc.KeyCode or kc)
			task.defer(function()
				keyrelease(kc.KeyCode or kc)
			end)
		end)
	end
end

local function executeMacroStep(step)
	if not step then return end
	if step.kind == "M1" then
		local center = Camera.ViewportSize * 0.5
		if VirtualInputManager then
			pcall(function()
				VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 1)
				task.defer(function()
					if VirtualInputManager then
						VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 1)
					end
				end)
			end)
		elseif typeof(mouse1click) == "function" then
			pcall(mouse1click)
		end
	elseif step.kind == "KEY" then
		triggerKeyPress(step.value)
	end
end

local function refreshMacroList()
	for _, child in ipairs(macroScroll:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end

	for idx, step in ipairs(macroSteps) do
		local row = create("Frame", {
			Size = UDim2.new(1, -6, 0, 26),
			BackgroundColor3 = Color3.fromRGB(36, 39, 50),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(64, 70, 88)
		}, macroScroll)

		create("TextLabel", {
			Size = UDim2.fromOffset(22, 26),
			Position = UDim2.fromOffset(0, 0),
			BackgroundColor3 = Color3.fromRGB(46, 50, 64),
			BorderSizePixel = 0,
			Text = tostring(idx),
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 11
		}, row)

		local isM1 = (step.kind == "M1")
		create("TextLabel", {
			Size = UDim2.fromOffset(36, 20),
			Position = UDim2.fromOffset(26, 3),
			BackgroundColor3 = isM1 and Color3.fromRGB(160, 120, 20) or Color3.fromRGB(45, 130, 80),
			BorderSizePixel = 0,
			Text = isM1 and "M1" or "KEY",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 10
		}, row)

		local downBtn = create("TextButton", {
			Size = UDim2.fromOffset(20, 20),
			Position = UDim2.fromOffset(66, 3),
			BackgroundColor3 = Color3.fromRGB(52, 57, 72),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(80, 88, 108),
			Text = "↓",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 11
		}, row)

		local upBtn = create("TextButton", {
			Size = UDim2.fromOffset(20, 20),
			Position = UDim2.fromOffset(88, 3),
			BackgroundColor3 = Color3.fromRGB(52, 57, 72),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(80, 88, 108),
			Text = "↑",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 11
		}, row)

		create("TextLabel", {
			Size = UDim2.new(1, -142, 1, 0),
			Position = UDim2.fromOffset(114, 0),
			BackgroundTransparency = 1,
			Text = isM1 and "MouseLeft (M1)" or tostring(step.value),
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left
		}, row)

		local delBtn = create("TextButton", {
			Size = UDim2.fromOffset(22, 20),
			Position = UDim2.new(1, -26, 0, 3),
			BackgroundColor3 = Color3.fromRGB(135, 45, 45),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(180, 70, 70),
			Text = "X",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 10
		}, row)

		downBtn.MouseButton1Click:Connect(function()
			if idx < #macroSteps then
				macroSteps[idx], macroSteps[idx + 1] = macroSteps[idx + 1], macroSteps[idx]
				refreshMacroList()
			end
		end)

		upBtn.MouseButton1Click:Connect(function()
			if idx > 1 then
				macroSteps[idx], macroSteps[idx - 1] = macroSteps[idx - 1], macroSteps[idx]
				refreshMacroList()
			end
		end)

		delBtn.MouseButton1Click:Connect(function()
			table.remove(macroSteps, idx)
			refreshMacroList()
		end)
	end

	macroScroll.CanvasSize = UDim2.fromOffset(0, macroLayout.AbsoluteContentSize.Y + 6)
end

refreshMacroList()
updateMacroStatusUI()

addM1Btn.MouseButton1Click:Connect(function()
	table.insert(macroSteps, { kind = "M1", value = "MouseLeft", delay = macroStepDelay })
	refreshMacroList()
	status.Text = "Agregado paso M1 (MouseLeft)"
end)

captureKeyBtn.MouseButton1Click:Connect(function()
	capturingMacroKey = true
	captureKeyBtn.Text = "PRESIONA TECLA..."
	status.Text = "Presiona cualquier tecla para agregar al macro"
end)

addTypedKeyBtn.MouseButton1Click:Connect(function()
	local txt = string.gsub(keyInputBox.Text, "^%s*(.-)%s*$", "%1")
	if txt == "" then
		status.Text = "Escribe una tecla primero"
		return
	end
	local resolved = resolveKeyCode(txt)
	local finalName = resolved and resolved.Name or txt
	table.insert(macroSteps, { kind = "KEY", value = finalName, delay = macroStepDelay })
	keyInputBox.Text = ""
	refreshMacroList()
	status.Text = "Agregada tecla: " .. finalName
end)

clearMacroBtn.MouseButton1Click:Connect(function()
	table.clear(macroSteps)
	refreshMacroList()
	status.Text = "Secuencia de macro vaciada"
end)

task.spawn(function()
	while running and gui.Parent do
		if macroRunning and #macroSteps > 0 then
			for i = 1, #macroSteps do
				if not macroRunning or not running or not gui.Parent then break end
				local step = macroSteps[i]
				executeMacroStep(step)
				task.wait((step and step.delay) or macroStepDelay)
			end
		else
			task.wait(0.08)
		end
	end
end)

--==================================================
-- LOGICA DE CATEGORIA (NORMAL / RAID) Y MODO FOLLOW
--==================================================

local function updateCategoryButtons()
	local activeNormal = Color3.fromRGB(40, 110, 170)
	local activeRaid = Color3.fromRGB(175, 95, 35)
	local idleCol = Color3.fromRGB(48, 54, 70)

	catNormalBtn.BackgroundColor3 = (npcCategory == "NORMAL") and activeNormal or idleCol
	catRaidBtn.BackgroundColor3 = (npcCategory == "RAID") and activeRaid or idleCol
end

local function setNpcCategory(newCat)
	npcCategory = newCat
	raidRotateIndex = 1
	lastRaidRotateTime = 0
	updateCategoryButtons()
	status.Text = "Categoria NPC: " .. npcCategory
end

catNormalBtn.MouseButton1Click:Connect(function()
	setNpcCategory("NORMAL")
end)

catRaidBtn.MouseButton1Click:Connect(function()
	setNpcCategory("RAID")
end)

updateCategoryButtons()

local function updateFollowModeButtons()
	local activeCol = Color3.fromRGB(40, 110, 170)
	local idleCol = Color3.fromRGB(48, 54, 70)
	modeTopBtn.BackgroundColor3 = (followMode == "ARRIBA") and activeCol or idleCol
	modeBackBtn.BackgroundColor3 = (followMode == "ATRAS") and activeCol or idleCol
	modeBottomBtn.BackgroundColor3 = (followMode == "ABAJO") and activeCol or idleCol
end

local function setFollowMode(newMode)
	followMode = newMode
	updateFollowModeButtons()
	status.Text = "Modo de Follow: " .. followMode
end

modeTopBtn.MouseButton1Click:Connect(function()
	setFollowMode("ARRIBA")
end)

modeBackBtn.MouseButton1Click:Connect(function()
	setFollowMode("ATRAS")
end)

modeBottomBtn.MouseButton1Click:Connect(function()
	setFollowMode("ABAJO")
end)

updateFollowModeButtons()

local function computeFollowCFrame(targetRoot)
	local tPos = targetRoot.Position
	if followMode == "ARRIBA" then
		local pos = tPos + Vector3.new(0, height, 0)
		return CFrame.new(pos) * CFrame.Angles(math.rad(-90), 0, 0)
	elseif followMode == "ATRAS" then
		local backVec = -targetRoot.CFrame.LookVector
		local flatBack = Vector3.new(backVec.X, 0, backVec.Z)
		if flatBack.Magnitude < 0.001 then
			flatBack = Vector3.new(0, 0, -1)
		else
			flatBack = flatBack.Unit
		end
		local pos = tPos + (flatBack * height)
		return CFrame.lookAt(pos, tPos)
	elseif followMode == "ABAJO" then
		local pos = tPos + Vector3.new(0, -height, 0)
		return CFrame.lookAt(pos, tPos + Vector3.new(0, 1, 0))
	end
	return CFrame.new(tPos + Vector3.new(0, height, 0)) * CFrame.Angles(math.rad(-90), 0, 0)
end

--==================================================
-- DETECTOR DE PALABRA EN CUADRICULA
--==================================================

local function isGuiVisible(guiObj)
	local cur = guiObj
	while cur do
		if cur:IsA("GuiObject") and not cur.Visible then
			return false
		end
		if cur:IsA("LayerCollector") and not cur.Enabled then
			return false
		end
		cur = cur.Parent
	end
	return true
end

local function isPointInsideGrid(px, py)
	local gPos = gridFrame.AbsolutePosition
	local gSz = gridFrame.AbsoluteSize
	return px >= gPos.X and px <= (gPos.X + gSz.X)
		and py >= gPos.Y and py <= (gPos.Y + gSz.Y)
end

local function findWordInGrid()
	local needle = string.lower(string.gsub(targetWord, "^%s*(.-)%s*$", "%1"))
	if needle == "" then return nil end

	local containers = {}
	local playerGui = Player:FindFirstChildOfClass("PlayerGui")
	if playerGui then table.insert(containers, playerGui) end
	local coreGui = game:FindFirstChild("CoreGui")
	if coreGui then table.insert(containers, coreGui) end

	for _, rootContainer in ipairs(containers) do
		for _, obj in ipairs(rootContainer:GetDescendants()) do
			if obj == gridFrame or obj:IsDescendantOf(gridFrame)
				or obj == main or obj:IsDescendantOf(main) then
				continue
			end

			local textVal = nil
			if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
				textVal = obj.Text
			end

			if textVal and textVal ~= "" and string.find(string.lower(textVal), needle, 1, true) then
				if isGuiVisible(obj) and obj:IsA("GuiObject") then
					local center = obj.AbsolutePosition + (obj.AbsoluteSize * 0.5)
					if isPointInsideGrid(center.X, center.Y) then
						return center.X, center.Y, obj.Text
					end
				end
			end
		end
	end

	return nil
end

local function setGridWatchState(state)
	gridWatchEnabled = state
	gridToggleBtn.Text = "DETECTOR PALABRA: " .. (gridWatchEnabled and "ON" or "OFF")
	gridToggleBtn.BackgroundColor3 = gridWatchEnabled and Color3.fromRGB(40, 130, 80) or Color3.fromRGB(145, 55, 55)
	status.Text = gridWatchEnabled and "Buscando palabra en cuadricula..." or "Detector de palabra: OFF"
end

saveWordBtn.MouseButton1Click:Connect(function()
	targetWord = string.gsub(wordInput.Text, "^%s*(.-)%s*$", "%1")
	matchInfoLabel.Text = "Palabra activa: [" .. (targetWord ~= "" and targetWord or "ninguna") .. "] | Ultima deteccion: guardada"
	status.Text = targetWord ~= "" and ("Palabra configurada: " .. targetWord) or "Palabra vacia"
end)

wordInput.FocusLost:Connect(function()
	targetWord = string.gsub(wordInput.Text, "^%s*(.-)%s*$", "%1")
	matchInfoLabel.Text = "Palabra activa: [" .. (targetWord ~= "" and targetWord or "ninguna") .. "] | Ultima deteccion: lista"
end)

gridToggleBtn.MouseButton1Click:Connect(function()
	if not gridWatchEnabled and string.gsub(wordInput.Text, "^%s*(.-)%s*$", "%1") == "" and targetWord == "" then
		status.Text = "Escribe una palabra primero"
		return
	end
	if targetWord == "" then
		targetWord = string.gsub(wordInput.Text, "^%s*(.-)%s*$", "%1")
	end
	setGridWatchState(not gridWatchEnabled)
end)

gridVisToggle.MouseButton1Click:Connect(function()
	gridFrame.Visible = not gridFrame.Visible
	gridVisToggle.Text = "MOSTRAR CUADRICULA: " .. (gridFrame.Visible and "ON" or "OFF")
end)

--==================================================
-- NPC SCANNER + MEMORIA + SAVES + RAID ROTATION + FOLLOW
--==================================================

local function isAliveNPC(obj)
	if not obj or not obj.Parent then return false end
	if not obj:IsA("Model") then return false end
	if obj == Player.Character then return false end
	local humanoid = obj:FindFirstChildOfClass("Humanoid")
	local root = obj:FindFirstChild("HumanoidRootPart")
	return humanoid ~= nil and humanoid.Health > 0 and root ~= nil
end

local function getMyRootPosition()
	local char = Player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return root and root.Position or Camera.CFrame.Position
end

local function getSelectedNamesList()
	local names = {}
	for name, isSel in pairs(selectedTargets) do
		if isSel then
			table.insert(names, name)
		end
	end
	table.sort(names)
	return names
end

local function hasAnySelectedTarget()
	for _, isSel in pairs(selectedTargets) do
		if isSel then return true end
	end
	return false
end

local function getMatchingAliveNPCs()
	if not hasAnySelectedTarget() then return {} end
	local matches = {}
	for _, npc in ipairs(scanned) do
		if isAliveNPC(npc) and selectedTargets[npc.Name] then
			table.insert(matches, npc)
		end
	end

	local origin = getMyRootPosition()
	table.sort(matches, function(a, b)
		if a.Name ~= b.Name then
			return a.Name < b.Name
		end
		local rootA = a:FindFirstChild("HumanoidRootPart")
		local rootB = b:FindFirstChild("HumanoidRootPart")
		if not rootA then return false end
		if not rootB then return true end
		return (rootA.Position - origin).Magnitude < (rootB.Position - origin).Magnitude
	end)

	return matches
end

local function refreshFollowVisual()
	if followArmed then
		local modeTag = npcCategory .. "/" .. followMode
		tp.Text = following
			and ("FOLLOW (" .. modeTag .. "): ON")
			or ("FOLLOW (" .. modeTag .. "): ESPERANDO")
		tp.BackgroundColor3 = following and Color3.fromRGB(35, 130, 90) or Color3.fromRGB(130, 105, 35)
		sideFollowToggle.Text = following and ("FOLLOW (" .. npcCategory .. "): ON") or "FOLLOW: WAIT"
		sideFollowToggle.BackgroundColor3 = following and Color3.fromRGB(35, 130, 90) or Color3.fromRGB(130, 105, 35)
	else
		tp.Text = "FOLLOW (" .. npcCategory .. "/" .. followMode .. "): OFF"
		tp.BackgroundColor3 = Color3.fromRGB(35, 100, 150)
		sideFollowToggle.Text = "FOLLOW: OFF"
		sideFollowToggle.BackgroundColor3 = Color3.fromRGB(35, 100, 150)
	end
	syncMacroWithFollow()
end

local function refreshSelectionSummary(matches)
	local names = getSelectedNamesList()
	if #names == 0 then
		targetLabel.Text = "Seleccionados (0): Ninguno"
		return
	end
	local shown = table.concat(names, ", ")
	if #shown > 38 then
		shown = string.sub(shown, 1, 35) .. "..."
	end
	local currentName = (selected and isAliveNPC(selected)) and selected.Name or "sin vivos"
	targetLabel.Text = string.format("Sel (%d) [%s]: %s | %d vivos (%s)", #names, npcCategory, shown, #matches, currentName)
end

local function syncTargets(reason)
	local matches = getMatchingAliveNPCs()
	local previousTarget = selected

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
		if followArmed then
			status.Text = "Sin NPCs seleccionados vivos -> Follow y Macro en pausa (seleccion guardada)"
		end
		refreshFollowVisual()
		return
	end

	if npcCategory == "RAID" then
		if not isAliveNPC(selected) or not selectedTargets[selected.Name] then
			raidRotateIndex = 1
			selected = matches[1]
		else
			if raidRotateIndex > #matches then
				raidRotateIndex = 1
			end
			selected = matches[raidRotateIndex]
		end
	else
		if not isAliveNPC(selected) or not selectedTargets[selected.Name] then
			selected = matches[1]
		end
	end

	if selected and isAliveNPC(selected) then
		refreshSelectionSummary(matches)
		if followArmed and (not following or previousTarget ~= selected) then
			following = true
			if reason == "respawn_or_new" then
				status.Text = "Objetivo " .. selected.Name .. " detectado -> Follow y Macro activos"
			elseif reason == "death_swap" then
				status.Text = "Objetivo eliminado -> Cambiando a " .. selected.Name
			end
		end
	end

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

	for _, pr in ipairs(savedPresets) do
		if type(pr.targets) == "table" then
			for npcName, isSel in pairs(pr.targets) do
				if isSel and type(npcName) == "string" and npcName ~= "" then
					learnedNPCs[npcName] = true
				end
			end
		end
	end

	local uniqueNames = {}
	local totalAlive = 0
	for name, cnt in pairs(aliveCounts) do
		totalAlive += cnt
	end
	for name, _ in pairs(learnedNPCs) do
		table.insert(uniqueNames, name)
	end

	table.sort(uniqueNames, function(a, b) return a < b end)

	local orderedGroups = {}
	for _, name in ipairs(uniqueNames) do
		table.insert(orderedGroups, {
			name = name,
			count = aliveCounts[name] or 0
		})
	end

	return orderedGroups, totalAlive, #uniqueNames
end

local function getSelectionSignature()
	local names = getSelectedNamesList()
	return table.concat(names, ",")
end

local function updateList(forceRedraw)
	local groups, totalAlive, totalLearned = getLearnedGroups()
	local query = string.lower(search.Text)
	local filtered = {}

	for _, g in ipairs(groups) do
		if query == "" or string.find(string.lower(g.name), query, 1, true) then
			table.insert(filtered, g)
		end
	end

	local signatureParts = { tostring(totalAlive), tostring(totalLearned), getSelectionSignature(), query }
	for _, g in ipairs(filtered) do
		table.insert(signatureParts, g.name .. ":" .. tostring(g.count))
	end
	local signature = table.concat(signatureParts, "|")

	if not forceRedraw and signature == lastListSignature then return end
	lastListSignature = signature

	count.Text = string.format("Vivos: %d | Guardados: %d", totalAlive, totalLearned)

	for _, v in ipairs(list:GetChildren()) do
		if v:IsA("TextButton") then v:Destroy() end
	end

	for _, g in ipairs(filtered) do
		local isSelectedGroup = selectedTargets[g.name] == true
		local prefix = isSelectedGroup and "[✓] " or "[ ] "
		local labelText = string.format("%s%s  [x%d]", prefix, g.name, g.count)

		local isAliveGroup = g.count > 0
		local bgColor
		if isSelectedGroup then
			bgColor = isAliveGroup and Color3.fromRGB(30, 110, 75) or Color3.fromRGB(85, 70, 30)
		else
			bgColor = isAliveGroup and Color3.fromRGB(48, 51, 64) or Color3.fromRGB(36, 38, 46)
		end

		local b = create("TextButton", {
			Size = UDim2.new(1, -6, 0, 24),
			Text = labelText,
			BackgroundColor3 = bgColor,
			BorderSizePixel = 1,
			BorderColor3 = isSelectedGroup and Color3.fromRGB(80, 200, 130) or Color3.fromRGB(72, 78, 96),
			TextColor3 = isAliveGroup and Color3.new(1, 1, 1) or Color3.fromRGB(165, 172, 188),
			TextSize = 11,
			Font = isSelectedGroup and Enum.Font.GothamBold or Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Left
		}, list)

		b.MouseButton1Click:Connect(function()
			if selectedTargets[g.name] then
				selectedTargets[g.name] = nil
				status.Text = "Quitado de seleccion: " .. g.name
			else
				selectedTargets[g.name] = true
				status.Text = "Agregado a seleccion: " .. g.name
			end
			syncTargets("manual_toggle")
			updateList(true)
		end)
	end

	list.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 4)
end

--==================================================
-- SISTEMA DE SAVES / CARPETAS DE NPCS (PERSISTENTE)
--==================================================

local function refreshPresetsUI(force)
	local sigParts = {}
	for idx, pr in ipairs(savedPresets) do
		local cnt = 0
		for _ in pairs(pr.targets) do cnt += 1 end
		table.insert(sigParts, tostring(idx) .. ":" .. pr.name .. ":" .. tostring(cnt))
	end
	local sig = table.concat(sigParts, "|")
	if not force and sig == lastPresetSignature then return end
	lastPresetSignature = sig

	for _, ch in ipairs(presetsScroll:GetChildren()) do
		if ch:IsA("Frame") then ch:Destroy() end
	end

	for idx, pr in ipairs(savedPresets) do
		local names = {}
		for n in pairs(pr.targets) do table.insert(names, n) end
		table.sort(names)

		local row = create("Frame", {
			Size = UDim2.new(1, -6, 0, 40),
			BackgroundColor3 = Color3.fromRGB(36, 40, 52),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(68, 76, 98)
		}, presetsScroll)

		create("TextLabel", {
			Size = UDim2.new(1, -132, 0, 18),
			Position = UDim2.fromOffset(6, 2),
			BackgroundTransparency = 1,
			Text = pr.name .. " (" .. tostring(#names) .. " NPCs)",
			TextColor3 = Color3.fromRGB(130, 220, 175),
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left
		}, row)

		create("TextLabel", {
			Size = UDim2.new(1, -132, 0, 16),
			Position = UDim2.fromOffset(6, 20),
			BackgroundTransparency = 1,
			Text = (#names > 0) and table.concat(names, ", ") or "Vacio",
			TextColor3 = Color3.fromRGB(175, 185, 205),
			Font = Enum.Font.Gotham,
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd
		}, row)

		local loadBtn = create("TextButton", {
			Size = UDim2.fromOffset(64, 26),
			Position = UDim2.new(1, -124, 0, 7),
			BackgroundColor3 = Color3.fromRGB(35, 105, 165),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(95, 165, 225),
			Text = "CARGAR",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 10
		}, row)

		local delBtn = create("TextButton", {
			Size = UDim2.fromOffset(52, 26),
			Position = UDim2.new(1, -56, 0, 7),
			BackgroundColor3 = Color3.fromRGB(135, 45, 45),
			BorderSizePixel = 1,
			BorderColor3 = Color3.fromRGB(185, 75, 75),
			Text = "BORRAR",
			TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold,
			TextSize = 10
		}, row)

		loadBtn.MouseButton1Click:Connect(function()
			table.clear(selectedTargets)
			for n, isSel in pairs(pr.targets) do
				if isSel then
					selectedTargets[n] = true
					learnedNPCs[n] = true
				end
			end
			raidRotateIndex = 1
			lastRaidRotateTime = 0
			syncTargets("preset_loaded")
			updateList(true)
			saveInfoLabel.Text = "Cargado save: [" .. pr.name .. "]"
			status.Text = "Save cargado: " .. pr.name
		end)

		delBtn.MouseButton1Click:Connect(function()
			local removedName = pr.name
			table.remove(savedPresets, idx)
			local savedOk = persistPresetsToDisk()
			refreshPresetsUI(true)
			updateList(true)
			if savedOk then
				saveInfoLabel.Text = "Save eliminado localmente: [" .. removedName .. "]"
				status.Text = "Save borrado del disco: " .. removedName
			else
				saveInfoLabel.Text = "Save eliminado: [" .. removedName .. "]"
				status.Text = "Save borrado: " .. removedName
			end
		end)
	end

	presetsScroll.CanvasSize = UDim2.fromOffset(0, presetsLayout.AbsoluteContentSize.Y + 6)
end

savePresetBtn.MouseButton1Click:Connect(function()
	local rawName = string.gsub(saveNameBox.Text, "^%s*(.-)%s*$", "%1")
	if not hasAnySelectedTarget() then
		saveInfoLabel.Text = "Selecciona al menos 1 NPC primero antes de guardar."
		status.Text = "No hay NPCs seleccionados para guardar"
		return
	end
	if rawName == "" then
		rawName = "Save #" .. tostring(#savedPresets + 1)
	end

	local copyTargets = {}
	for n, isSel in pairs(selectedTargets) do
		if isSel then
			copyTargets[n] = true
			learnedNPCs[n] = true
		end
	end

	local replaced = false
	for _, pr in ipairs(savedPresets) do
		if string.lower(pr.name) == string.lower(rawName) then
			pr.name = rawName
			pr.targets = {}
			for n, isSel in pairs(copyTargets) do
				if isSel then
					pr.targets[n] = true
				end
			end
			replaced = true
			break
		end
	end

	if not replaced then
		table.insert(savedPresets, {
			name = rawName,
			targets = copyTargets
		})
	end

	local savedOk = persistPresetsToDisk()
	saveNameBox.Text = ""
	refreshPresetsUI(true)
	updateList(true)
	if savedOk then
		saveInfoLabel.Text = (replaced and "Actualizado en disco: [" or "Guardado en disco: [") .. rawName .. "]"
		status.Text = "Save guardado localmente: " .. rawName
	else
		saveInfoLabel.Text = (replaced and "Actualizado save: [" or "Guardado save: [") .. rawName .. "]"
		status.Text = "Save guardado: " .. rawName
	end
end)

savedPresets = loadPresetsFromDisk()
for _, pr in ipairs(savedPresets) do
	if type(pr.targets) == "table" then
		for n, isSel in pairs(pr.targets) do
			if isSel and type(n) == "string" and n ~= "" then
				learnedNPCs[n] = true
			end
		end
	end
end
refreshPresetsUI(true)
if #savedPresets > 0 then
	saveInfoLabel.Text = "Cargados " .. tostring(#savedPresets) .. " saves locales del usuario."
end

local function scanNPCs(reason)
	local hadPreviousSelected = (selected ~= nil)
	local fresh = {}

	for _, obj in ipairs(Workspace:GetDescendants()) do
		if isAliveNPC(obj) then
			learnedNPCs[obj.Name] = true
			table.insert(fresh, obj)
		end
	end

	scanned = fresh

	local swapReason = reason
	if not swapReason and hasAnySelectedTarget() then
		if not isAliveNPC(selected) and hadPreviousSelected then
			swapReason = "death_swap"
		elseif not selected and followArmed then
			swapReason = "respawn_or_new"
		end
	end

	syncTargets(swapReason)
	updateList(false)
end

scan.MouseButton1Click:Connect(function()
	scanNPCs("manual_scan")
	status.Text = "Escaneo completado (" .. #scanned .. " vivos)"
end)

selectAllBtn.MouseButton1Click:Connect(function()
	local groups = getLearnedGroups()
	for _, g in ipairs(groups) do
		selectedTargets[g.name] = true
	end
	syncTargets("select_all")
	updateList(true)
	status.Text = "Todos los NPCs guardados seleccionados (" .. #groups .. ")"
end)

refresh.MouseButton1Click:Connect(function()
	scanNPCs("manual_refresh")
	updateList(true)
	status.Text = "Lista actualizada (memoria intacta)"
end)

search:GetPropertyChangedSignal("Text"):Connect(function()
	updateList(true)
end)

local function setCameraLock(state)
	if state and not hasAnySelectedTarget() then
		status.Text = "Selecciona al menos 1 NPC primero"
		return
	end
	locked = state
	lock.Text = "CAM LOCK: " .. (locked and "ON" or "OFF")
	sideLockToggle.Text = "CAM LOCK: " .. (locked and "ON" or "OFF")
	sideLockToggle.BackgroundColor3 = locked and Color3.fromRGB(30, 135, 85) or Color3.fromRGB(35, 110, 75)
	if locked and not isAliveNPC(selected) then
		syncTargets("lock_sync")
	end
end

lock.MouseButton1Click:Connect(function()
	setCameraLock(not locked)
end)

sideLockToggle.MouseButton1Click:Connect(function()
	setCameraLock(not locked)
end)

lockKeyButton.MouseButton1Click:Connect(function()
	waitingForKey = "lock"
	lockKeyButton.Text = "PRESIONA UNA TECLA..."
end)

clear.MouseButton1Click:Connect(function()
	table.clear(selectedTargets)
	selected = nil
	locked = false
	following = false
	followArmed = false
	raidRotateIndex = 1
	lock.Text = "CAM LOCK: OFF"
	sideLockToggle.Text = "CAM LOCK: OFF"
	sideLockToggle.BackgroundColor3 = Color3.fromRGB(35, 110, 75)
	refreshSelectionSummary({})
	refreshFollowVisual()
	status.Text = "Seleccion limpiada (NPCs guardados siguen en lista)"
	updateList(true)
end)

distance.FocusLost:Connect(function()
	local value = tonumber(distance.Text)
	if value then height = math.clamp(value, 5, 100) end
	distance.Text = tostring(height)
end)

local function toggleFollow()
	if not hasAnySelectedTarget() then
		status.Text = "Selecciona al menos 1 NPC primero"
		return
	end

	followArmed = not followArmed
	raidRotateIndex = 1
	lastRaidRotateTime = 0
	if followArmed then
		syncTargets("respawn_or_new")
		status.Text = following
			and ("Follow (" .. npcCategory .. "/" .. followMode .. ") activo -> Macro ON")
			or ("Follow (" .. npcCategory .. "/" .. followMode .. ") armado (sin vivos -> Macro OFF)")
	else
		following = false
		refreshFollowVisual()
		status.Text = "Follow detenido -> Macro desactivado"
	end
end

tp.MouseButton1Click:Connect(toggleFollow)
sideFollowToggle.MouseButton1Click:Connect(toggleFollow)

local function applyWalkSpeed()
	local character = Player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = walkSpeedEnabled and walkSpeedValue or 16
	end
end

walkToggle.MouseButton1Click:Connect(function()
	walkSpeedEnabled = not walkSpeedEnabled
	walkToggle.Text = "WALK SPEED: " .. (walkSpeedEnabled and "ON" or "OFF")
	applyWalkSpeed()
end)

Player.CharacterAdded:Connect(function()
	task.wait(0.5)
	applyWalkSpeed()
end)

local function stopFly()
	flying = false
	if flyConnection then
		flyConnection:Disconnect()
		flyConnection = nil
	end

	if flyVelocity then flyVelocity:Destroy() flyVelocity = nil end
	if flyGyro then flyGyro:Destroy() flyGyro = nil end
	if flyAttachment then flyAttachment:Destroy() flyAttachment = nil end

	local character = Player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end

	flyToggle.Text = "FLY: OFF"
end

local function startFly()
	local character = Player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")

	if not humanoid or not root then
		status.Text = "No se encontro tu personaje"
		return
	end

	stopFly()
	flying = true

	flyAttachment = Instance.new("Attachment")
	flyAttachment.Name = "BossHunterFlyAttachment"
	flyAttachment.Parent = root

	flyVelocity = Instance.new("LinearVelocity")
	flyVelocity.Name = "BossHunterFlyVelocity"
	flyVelocity.Attachment0 = flyAttachment
	flyVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	flyVelocity.MaxForce = math.huge
	flyVelocity.VectorVelocity = Vector3.zero
	flyVelocity.Parent = root

	flyGyro = Instance.new("AlignOrientation")
	flyGyro.Name = "BossHunterFlyOrientation"
	flyGyro.Attachment0 = flyAttachment
	flyGyro.Mode = Enum.OrientationAlignmentMode.OneAttachment
	flyGyro.MaxTorque = math.huge
	flyGyro.Responsiveness = 25
	flyGyro.Parent = root

	humanoid.PlatformStand = true
	flyToggle.Text = "FLY: ON"

	flyConnection = RunService.RenderStepped:Connect(function()
		if not flying or not root.Parent then
			stopFly()
			return
		end

		local direction = Vector3.zero
		local cam = Workspace.CurrentCamera
		local forward = cam.CFrame.LookVector
		local right = cam.CFrame.RightVector

		if UIS:IsKeyDown(Enum.KeyCode.W) then direction += forward end
		if UIS:IsKeyDown(Enum.KeyCode.S) then direction -= forward end
		if UIS:IsKeyDown(Enum.KeyCode.D) then direction += right end
		if UIS:IsKeyDown(Enum.KeyCode.A) then direction -= right end
		if UIS:IsKeyDown(Enum.KeyCode.Space) then direction += Vector3.yAxis end
		if UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.RightControl) then
			direction -= Vector3.yAxis
		end

		if direction.Magnitude > 0 then direction = direction.Unit end
		flyVelocity.VectorVelocity = direction * flySpeedValue

		local look = cam.CFrame.LookVector
		flyGyro.CFrame = CFrame.lookAt(Vector3.zero, Vector3.new(look.X, 0, look.Z))
	end)
end

flyToggle.MouseButton1Click:Connect(function()
	if flying then
		stopFly()
		status.Text = "Vuelo desactivado"
	else
		startFly()
		if flying then status.Text = "Vuelo activado" end
	end
end)

Player.CharacterAdded:Connect(function()
	if flying then stopFly() end
end)

--==================================================
-- LOOPS PRINCIPALES
--==================================================

RunService:BindToRenderStep(
	"BossHunterV13Camera",
	Enum.RenderPriority.Camera.Value + 1,
	function()
		if locked and hasAnySelectedTarget() then
			if not isAliveNPC(selected) then
				syncTargets("death_swap")
			end

			if isAliveNPC(selected) then
				local part = selected:FindFirstChild("Head")
					or selected:FindFirstChild("HumanoidRootPart")
				if part then
					Camera.CFrame = CFrame.lookAt(Camera.CFrame.Position, part.Position)
				end
			end
		end
	end
)

RunService.Heartbeat:Connect(function()
	if followArmed and hasAnySelectedTarget() then
		local matches = getMatchingAliveNPCs()

		if #matches == 0 then
			selected = nil
			if following then
				following = false
				refreshFollowVisual()
				refreshSelectionSummary(matches)
				status.Text = "Sin NPCs vivos -> Follow y Macro desactivados (seleccion guardada)"
			end
		else
			local wasFollowing = following
			following = true

			if npcCategory == "RAID" and #matches > 1 then
				local now = os.clock()
				if (now - lastRaidRotateTime) >= raidRotateInterval then
					lastRaidRotateTime = now
					raidRotateIndex += 1
					if raidRotateIndex > #matches then
						raidRotateIndex = 1
					end
					selected = matches[raidRotateIndex]
					refreshSelectionSummary(matches)
				end
			elseif not isAliveNPC(selected) or not selectedTargets[selected.Name] then
				selected = matches[1]
				refreshSelectionSummary(matches)
			end

			if not wasFollowing then
				refreshFollowVisual()
			else
				syncMacroWithFollow()
			end

			if isAliveNPC(selected) then
				local character = Player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local targetRoot = selected:FindFirstChild("HumanoidRootPart")
				if root and targetRoot then
					root.CFrame = computeFollowCFrame(targetRoot)
				end
			end
		end
	elseif following then
		following = false
		refreshFollowVisual()
	else
		syncMacroWithFollow()
	end

	if gridWatchEnabled and not draggingGrid and not resizingGrid and targetWord ~= "" then
		local now = os.clock()
		if (now - lastWordClickTime) >= gridCooldown then
			local x, y, matchedText = findWordInGrid()
			if x and y then
				lastWordClickTime = now
				matchInfoLabel.Text = "Palabra activa: [" .. targetWord .. "] | Detectado: " .. tostring(matchedText)
				status.Text = "Detectado '" .. tostring(matchedText) .. "' en cuadricula"
			end
		end
	end
end)

task.spawn(function()
	while running and gui.Parent do
		scanNPCs()
		task.wait(AUTO_SCAN_INTERVAL)
	end
end)

--==================================================
-- MINIMIZAR / DRAG / KEYBINDS / LIMPIEZA
--==================================================

local function setMinimized(state)
	minimized = state
	columnsContainer.Visible = not minimized
	footer.Visible = not minimized
	main.Size = minimized and UDim2.fromOffset(540, 36) or UDim2.fromOffset(540, 585)
	minimize.Text = minimized and "+" or "-"
end

minimize.MouseButton1Click:Connect(function()
	setMinimized(not minimized)
end)

keyButton.MouseButton1Click:Connect(function()
	waitingForKey = "ui"
	keyButton.Text = "PRESIONA UNA TECLA..."
end)

close.MouseButton1Click:Connect(function()
	uiVisible = false
	main.Visible = false
end)

local dragging = false
local dragStart, startPos

topBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = true
		dragStart = input.Position
		startPos = main.Position
	end
end)

UIS.InputChanged:Connect(function(input)
	if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
		local delta = input.Position - dragStart
		main.Position = UDim2.new(
			startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y
		)
	end
end)

UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = false
	end
end)

UIS.InputBegan:Connect(function(input, processed)
	if input.UserInputType ~= Enum.UserInputType.Keyboard then return end

	if capturingMacroKey then
		if input.KeyCode ~= Enum.KeyCode.Unknown then
			table.insert(macroSteps, { kind = "KEY", value = input.KeyCode.Name, delay = macroStepDelay })
			refreshMacroList()
			status.Text = "Capturada tecla para macro: " .. input.KeyCode.Name
		end
		capturingMacroKey = false
		captureKeyBtn.Text = "+ CAPTURAR TECLA"
		return
	end

	if waitingForKey then
		local key = input.KeyCode
		if key == Enum.KeyCode.Unknown then return end

		if waitingForKey == "ui" then
			toggleKey = key
			keyButton.Text = "TECLA INTERFAZ: " .. key.Name
		elseif waitingForKey == "lock" then
			lockKey = key
			lockKeyButton.Text = "TECLA NPC LOCK: " .. key.Name
		end

		waitingForKey = nil
		return
	end

	if input.KeyCode == toggleKey then
		uiVisible = not uiVisible
		main.Visible = uiVisible
		return
	end

	if input.KeyCode == lockKey and not processed then
		setCameraLock(not locked)
	end
end)

gui.Destroying:Connect(function()
	running = false
	macroRunning = false
	gridWatchEnabled = false
	stopFly()
	RunService:UnbindFromRenderStep("BossHunterV13Camera")
	applyWalkSpeed()
end)

scanNPCs("initial")
status.Text = "BOSS HUNTER V13 ACTIVO"
