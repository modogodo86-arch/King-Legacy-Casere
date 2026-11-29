--==================================================
-- SELECTOR E INSPECTOR DE NPCS (NOMBRE, RUTA, CARACTERISTICAS)
--==================================================

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")

local Player = Players.LocalPlayer

local scannedNPCs = {}      -- [model] = dataTable
local selectedNPCs = {}     -- [model] = true
local lastRenderSig = ""

--==================================================
-- INSPECCION Y DETECCION DE NPCS
--==================================================

local function isAliveNPC(obj)
	if not obj or not obj.Parent then return false end
	if not obj:IsA("Model") then return false end
	if obj == Player.Character then return false end
	local hum = obj:FindFirstChildOfClass("Humanoid")
	local root = obj:FindFirstChild("HumanoidRootPart")
	return hum ~= nil and hum.Health > 0 and root ~= nil
end

local function inspectNPCModel(model)
	local hum = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")

	local hp = hum and math.floor(hum.Health + 0.5) or 0
	local maxHp = hum and math.floor(hum.MaxHealth + 0.5) or 0
	local speed = hum and math.floor(hum.WalkSpeed * 10 + 0.5) / 10 or 0
	local jump = hum and math.floor(hum.JumpPower * 10 + 0.5) / 10 or 0
	local pos = root and root.Position or Vector3.zero

	local attrs = {}
	for k, v in pairs(model:GetAttributes()) do
		table.insert(attrs, tostring(k) .. "=" .. tostring(v))
	end
	if hum then
		for k, v in pairs(hum:GetAttributes()) do
			table.insert(attrs, "Hum." .. tostring(k) .. "=" .. tostring(v))
		end
	end
	table.sort(attrs)

	local partsCount = 0
	local accessories = {}
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			partsCount += 1
		elseif desc:IsA("Accessory") then
			table.insert(accessories, desc.Name)
		end
	end

	local fullPath = model:GetFullName()
	local parentName = model.Parent and model.Parent.Name or "Workspace"

	local shortSpecs = string.format(
		"HP:%d/%d | Spd:%s | Pos:(%.1f, %.1f, %.1f) | Parts:%d",
		hp, maxHp, tostring(speed), pos.X, pos.Y, pos.Z, partsCount
	)

	local fullReport = table.concat({
		"Nombre: " .. model.Name,
		"RutaCompleta: " .. fullPath,
		"Padre: " .. parentName,
		string.format("Vida: %d / %d", hp, maxHp),
		string.format("WalkSpeed: %s | JumpPower: %s", tostring(speed), tostring(jump)),
		string.format("Posicion: %.2f, %.2f, %.2f", pos.X, pos.Y, pos.Z),
		"Partes: " .. tostring(partsCount),
		"Accesorios: " .. (#accessories > 0 and table.concat(accessories, ", ") or "Ninguno"),
		"Atributos: " .. (#attrs > 0 and table.concat(attrs, " | ") or "Ninguno")
	}, "\n")

	return {
		model = model,
		name = model.Name,
		shortSpecs = shortSpecs,
		fullReport = fullReport
	}
end

local function scanWorkspace()
	table.clear(scannedNPCs)
	for _, obj in ipairs(Workspace:GetDescendants()) do
		if isAliveNPC(obj) then
			scannedNPCs[obj] = inspectNPCModel(obj)
		end
	end

	-- Limpiar referencias de modelos que ya no existan
	for model, _ in pairs(selectedNPCs) do
		if not scannedNPCs[model] then
			selectedNPCs[model] = nil
		end
	end
end

--==================================================
-- INTERFAZ GRAFICA
--==================================================

local gui = Instance.new("ScreenGui")
gui.Name = "NpcSelectorInspector"
gui.ResetOnSpawn = false
gui.DisplayOrder = 150
gui.Parent = game:GetService("CoreGui")

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(560, 510)
main.Position = UDim2.new(0.5, -280, 0.5, -255)
main.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
main.BorderSizePixel = 1
main.BorderColor3 = Color3.fromRGB(65, 72, 92)
main.Active = true
main.Parent = gui

local top = Instance.new("Frame")
top.Size = UDim2.new(1, 0, 0, 32)
top.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
top.BorderSizePixel = 0
top.Active = true
top.Parent = main

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -40, 1, 0)
title.Position = UDim2.fromOffset(10, 0)
title.BackgroundTransparency = 1
title.Text = "SELECTOR E INSPECTOR DE NPCS"
title.TextColor3 = Color3.new(1, 1, 1)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = top

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(26, 22)
closeBtn.Position = UDim2.new(1, -30, 0, 5)
closeBtn.BackgroundColor3 = Color3.fromRGB(150, 45, 45)
closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 11
closeBtn.Parent = top

closeBtn.MouseButton1Click:Connect(function()
	gui:Destroy()
end)

local searchBox = Instance.new("TextBox")
searchBox.Size = UDim2.new(1, -120, 0, 26)
searchBox.Position = UDim2.fromOffset(10, 40)
searchBox.PlaceholderText = "Buscar NPC por nombre..."
searchBox.Text = ""
searchBox.BackgroundColor3 = Color3.fromRGB(36, 40, 50)
searchBox.BorderSizePixel = 1
searchBox.BorderColor3 = Color3.fromRGB(60, 68, 88)
searchBox.TextColor3 = Color3.new(1, 1, 1)
searchBox.PlaceholderColor3 = Color3.fromRGB(150, 160, 180)
searchBox.Font = Enum.Font.Gotham
searchBox.TextSize = 11
searchBox.ClearTextOnFocus = false
searchBox.Parent = main

local scanBtn = Instance.new("TextButton")
scanBtn.Size = UDim2.fromOffset(96, 26)
scanBtn.Position = UDim2.new(1, -106, 0, 40)
scanBtn.BackgroundColor3 = Color3.fromRGB(40, 110, 175)
scanBtn.BorderSizePixel = 0
scanBtn.Text = "ESCANEAR"
scanBtn.TextColor3 = Color3.new(1, 1, 1)
scanBtn.Font = Enum.Font.GothamBold
scanBtn.TextSize = 11
scanBtn.Parent = main

local content = Instance.new("Frame")
content.Size = UDim2.new(1, -20, 1, -112)
content.Position = UDim2.fromOffset(10, 72)
content.BackgroundTransparency = 1
content.Parent = main

-- Lista izquierda: NPCs disponibles
local leftBox = Instance.new("Frame")
leftBox.Size = UDim2.new(0.46, -4, 1, 0)
leftBox.Position = UDim2.fromOffset(0, 0)
leftBox.BackgroundColor3 = Color3.fromRGB(26, 29, 38)
leftBox.BorderSizePixel = 1
leftBox.BorderColor3 = Color3.fromRGB(55, 62, 80)
leftBox.Parent = content

local leftTitle = Instance.new("TextLabel")
leftTitle.Size = UDim2.new(1, 0, 0, 24)
leftTitle.BackgroundTransparency = 1
leftTitle.Text = "NPCS DETECTADOS"
leftTitle.TextColor3 = Color3.fromRGB(130, 205, 255)
leftTitle.Font = Enum.Font.GothamBold
leftTitle.TextSize = 11
leftTitle.Parent = leftBox

local leftScroll = Instance.new("ScrollingFrame")
leftScroll.Size = UDim2.new(1, -10, 1, -30)
leftScroll.Position = UDim2.fromOffset(5, 25)
leftScroll.BackgroundTransparency = 1
leftScroll.BorderSizePixel = 0
leftScroll.CanvasSize = UDim2.new()
leftScroll.ScrollBarThickness = 4
leftScroll.Parent = leftBox

local leftLayout = Instance.new("UIListLayout")
leftLayout.Padding = UDim.new(0, 3)
leftLayout.Parent = leftScroll

-- Categoria aparte derecha: NPCs seleccionados con caracteristicas
local rightBox = Instance.new("Frame")
rightBox.Size = UDim2.new(0.54, -4, 1, 0)
rightBox.Position = UDim2.new(0.46, 4, 0, 0)
rightBox.BackgroundColor3 = Color3.fromRGB(26, 29, 38)
rightBox.BorderSizePixel = 1
rightBox.BorderColor3 = Color3.fromRGB(55, 62, 80)
rightBox.Parent = content

local rightTitle = Instance.new("TextLabel")
rightTitle.Size = UDim2.new(1, 0, 0, 24)
rightTitle.BackgroundTransparency = 1
rightTitle.Text = "SELECCIONADOS (0)"
rightTitle.TextColor3 = Color3.fromRGB(120, 230, 160)
rightTitle.Font = Enum.Font.GothamBold
rightTitle.TextSize = 11
rightTitle.Parent = rightBox

local rightScroll = Instance.new("ScrollingFrame")
rightScroll.Size = UDim2.new(1, -10, 1, -30)
rightScroll.Position = UDim2.fromOffset(5, 25)
rightScroll.BackgroundTransparency = 1
rightScroll.BorderSizePixel = 0
rightScroll.CanvasSize = UDim2.new()
rightScroll.ScrollBarThickness = 4
rightScroll.Parent = rightBox

local rightLayout = Instance.new("UIListLayout")
rightLayout.Padding = UDim.new(0, 4)
rightLayout.Parent = rightScroll

-- Boton inferior para copiar nombre entero y caracteristicas
local copyBtn = Instance.new("TextButton")
copyBtn.Size = UDim2.new(1, -20, 0, 28)
copyBtn.Position = UDim2.new(0, 10, 1, -34)
copyBtn.BackgroundColor3 = Color3.fromRGB(40, 130, 80)
copyBtn.BorderSizePixel = 0
copyBtn.Text = "COPIAR NOMBRE ENTERO Y CARACTERISTICAS"
copyBtn.TextColor3 = Color3.new(1, 1, 1)
copyBtn.Font = Enum.Font.GothamBold
copyBtn.TextSize = 11
copyBtn.Parent = main

--==================================================
-- RENDERIZADO
--==================================================

local function getSortedSelectedData()
	local list = {}
	for model, isSel in pairs(selectedNPCs) do
		if isSel and scannedNPCs[model] then
			table.insert(list, scannedNPCs[model])
		end
	end
	table.sort(list, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.model:GetDebugId() < b.model:GetDebugId()
	end)
	return list
end

local function refreshUI(force)
	local query = string.lower(string.gsub(searchBox.Text, "^%s*(.-)%s*$", "%1"))
	local available = {}

	for model, info in pairs(scannedNPCs) do
		if not selectedNPCs[model] then
			if query == "" or string.find(string.lower(info.name), query, 1, true) then
				table.insert(available, info)
			end
		end
	end

	table.sort(available, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.model:GetDebugId() < b.model:GetDebugId()
	end)

	local selected = getSortedSelectedData()
	local sigParts = { query, tostring(#available), tostring(#selected) }
	for _, info in ipairs(available) do
		table.insert(sigParts, info.name .. ":" .. info.shortSpecs)
	end
	for _, info in ipairs(selected) do
		table.insert(sigParts, "SEL:" .. info.name .. ":" .. info.shortSpecs)
	end
	local signature = table.concat(sigParts, "|")

	if not force and signature == lastRenderSig then return end
	lastRenderSig = signature

	rightTitle.Text = "SELECCIONADOS (" .. tostring(#selected) .. ")"

	for _, ch in ipairs(leftScroll:GetChildren()) do
		if ch:IsA("TextButton") then ch:Destroy() end
	end
	for _, ch in ipairs(rightScroll:GetChildren()) do
		if ch:IsA("Frame") then ch:Destroy() end
	end

	for _, info in ipairs(available) do
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(1, -6, 0, 24)
		btn.BackgroundColor3 = Color3.fromRGB(38, 42, 54)
		btn.BorderSizePixel = 0
		btn.Text = "  + " .. info.name
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Font = Enum.Font.Gotham
		btn.TextSize = 11
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.Parent = leftScroll

		btn.MouseButton1Click:Connect(function()
			selectedNPCs[info.model] = true
			refreshUI(true)
		end)
	end

	for _, info in ipairs(selected) do
		local card = Instance.new("Frame")
		card.Size = UDim2.new(1, -6, 0, 56)
		card.BackgroundColor3 = Color3.fromRGB(32, 37, 48)
		card.BorderSizePixel = 1
		card.BorderColor3 = Color3.fromRGB(60, 120, 85)
		card.Parent = rightScroll

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(1, -66, 0, 18)
		nameLbl.Position = UDim2.fromOffset(6, 2)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Text = info.name
		nameLbl.TextColor3 = Color3.fromRGB(130, 235, 170)
		nameLbl.Font = Enum.Font.GothamBold
		nameLbl.TextSize = 11
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.Parent = card

		local specsLbl = Instance.new("TextLabel")
		specsLbl.Size = UDim2.new(1, -12, 0, 32)
		specsLbl.Position = UDim2.fromOffset(6, 20)
		specsLbl.BackgroundTransparency = 1
		specsLbl.Text = info.shortSpecs .. "\nRuta: " .. info.model:GetFullName()
		specsLbl.TextColor3 = Color3.fromRGB(185, 198, 218)
		specsLbl.Font = Enum.Font.Gotham
		specsLbl.TextSize = 9
		specsLbl.TextXAlignment = Enum.TextXAlignment.Left
		specsLbl.TextWrapped = true
		specsLbl.Parent = card

		local removeBtn = Instance.new("TextButton")
		removeBtn.Size = UDim2.fromOffset(54, 18)
		removeBtn.Position = UDim2.new(1, -60, 0, 3)
		removeBtn.BackgroundColor3 = Color3.fromRGB(140, 45, 45)
		removeBtn.BorderSizePixel = 0
		removeBtn.Text = "Quitar"
		removeBtn.TextColor3 = Color3.new(1, 1, 1)
		removeBtn.Font = Enum.Font.GothamBold
		removeBtn.TextSize = 10
		removeBtn.Parent = card

		removeBtn.MouseButton1Click:Connect(function()
			selectedNPCs[info.model] = nil
			refreshUI(true)
		end)
	end

	leftScroll.CanvasSize = UDim2.fromOffset(0, leftLayout.AbsoluteContentSize.Y + 6)
	rightScroll.CanvasSize = UDim2.fromOffset(0, rightLayout.AbsoluteContentSize.Y + 6)
end

--==================================================
-- EVENTOS
--==================================================

scanBtn.MouseButton1Click:Connect(function()
	scanWorkspace()
	refreshUI(true)
end)

searchBox:GetPropertyChangedSignal("Text"):Connect(function()
	refreshUI(false)
end)

copyBtn.MouseButton1Click:Connect(function()
	local selected = getSortedSelectedData()
	if #selected == 0 then
		copyBtn.Text = "NO HAS SELECCIONADO NINGUN NPC"
		task.delay(1.5, function()
			copyBtn.Text = "COPIAR NOMBRE ENTERO Y CARACTERISTICAS"
		end)
		return
	end

	local blocks = {}
	for i, info in ipairs(selected) do
		table.insert(blocks, "--- NPC #" .. tostring(i) .. " ---\n" .. info.fullReport)
	end
	local finalText = table.concat(blocks, "\n\n")

	if type(setclipboard) == "function" then
		setclipboard(finalText)
		copyBtn.Text = "¡COPIADO! (" .. tostring(#selected) .. " NPCS)"
	else
		copyBtn.Text = "LISTO PARA COPIAR (" .. tostring(#selected) .. ")"
	end

	task.delay(2, function()
		copyBtn.Text = "COPIAR NOMBRE ENTERO Y CARACTERISTICAS"
	end)
end)

local dragging, dragStart, startPos
top.InputBegan:Connect(function(input)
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

scanWorkspace()
refreshUI(true)
