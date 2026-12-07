--!strict
--[[
    MinimapHud.client.luau
    Ubicación: StarterPlayer.StarterPlayerScripts.MinimapHud
    Propósito:
    - Minimapa táctico estilo GTA / R.E.P.O. en el HUD (esquina inferior derecha):
      * Niebla de guerra (se va revelando conforme avanzas por el mapa).
      * El jugador permanece siempre en el centro del minimapa.
      * Flecha direccional que rota según la dirección de la cámara.
    - Mapa completo con atajo [M] (muestra únicamente el mapa explorado + posición y dirección).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local RSC = require(Shared:WaitForChild("RoomSpaceConfig"))
local remotos = NetworkProtocol.obtenerRemotos()

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local prev = playerGui:FindFirstChild("FnafMinimapHud")
if prev then
    prev:Destroy()
end

-- Configuración del radar y niebla de guerra
local MINI_CELL_PX = 16
local REVEAL_RADIUS = 5
local SMOOTH_SPEED = 14

local estadoActual: NetworkProtocol.GameStateType = "LOBBY"
local fullMapOpen = false

-- Estado del mapa y descubrimiento (coordenadas ancladas al mundo + tiles perezosos)
local minGx = RSC.MIN_GX
local maxGx = RSC.MAX_GX
local minGy = RSC.MIN_GY
local maxGy = RSC.MAX_GY
local spanX = math.max(1, maxGx - minGx + 1)
local spanY = math.max(1, maxGy - minGy + 1)
local miniTiles: { [string]: Frame } = {}
local fullTiles: { [string]: Frame } = {}
local tileCoords: { [string]: { gx: number, gy: number } } = {}
local fullRoomLabels: { [string]: TextLabel } = {}
local discoveredCells: { [string]: boolean } = {}
local discoveredRooms: { [string]: boolean } = {}

local lastGridX: number? = nil
local lastGridY: number? = nil
local smoothGx = RSC.CENTER_CELL
local smoothGy = RSC.CENTER_CELL
local smoothInitialized = false

local function cellKey(gx: number, gy: number): string
    return tostring(gx) .. "," .. tostring(gy)
end

local function addCorner(obj: GuiObject, radius: number, scale: number?)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(scale or 0, radius)
    c.Parent = obj
end

local function addStroke(obj: GuiObject, color: Color3, thickness: number, transparency: number?)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    if transparency then
        s.Transparency = transparency
    end
    s.Parent = obj
end

local function tileColor(celda: any): Color3?
    local tipo = celda.tipo
    if tipo == "VOID" then
        return nil
    elseif tipo == "WALL" or tipo == "WALL_PLUG" then
        return Color3.fromRGB(52, 70, 96)
    elseif tipo == "DOOR" then
        if celda.puerta and celda.puerta.ladoSeguridad then
            return Color3.fromRGB(245, 175, 65)
        end
        return Color3.fromRGB(175, 125, 78)
    elseif tipo == "DOOR_BUTTON" then
        return Color3.fromRGB(70, 200, 230)
    elseif tipo == "PROP" then
        return Color3.fromRGB(34, 46, 62)
    elseif tipo == "FLOOR" then
        local salaCfg = celda.sala and RSC.SALAS[celda.sala]
        local base = if salaCfg and salaCfg.colorPiso then salaCfg.colorPiso else Color3.fromRGB(95, 115, 135)
        -- Mezcla con tono táctico oscuro para lectura clara sobre radar
        local tinted = base:Lerp(Color3.fromRGB(24, 34, 48), 0.58)
        if (celda.x + celda.y) % 2 == 1 then
            tinted = tinted:Lerp(Color3.fromRGB(14, 20, 30), 0.12)
        end
        return tinted
    end
    return nil
end

-- ============================================================================
-- 1. SCREEN GUI PRINCIPAL
-- ============================================================================
local gui = Instance.new("ScreenGui")
gui.Name = "FnafMinimapHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 130
gui.Parent = playerGui

-- ============================================================================
-- 2. MINIMAPA CIRCULAR EN HUD (ESQUINA INFERIOR DERECHA)
-- ============================================================================
local minimapFrame = Instance.new("Frame")
minimapFrame.Name = "MinimapPanel"
minimapFrame.AnchorPoint = Vector2.new(1, 1)
minimapFrame.Position = UDim2.new(1, -24, 1, -20)
minimapFrame.Size = UDim2.fromOffset(220, 250)
minimapFrame.BackgroundTransparency = 1
minimapFrame.Visible = false
minimapFrame.Parent = gui

local radarRing = Instance.new("Frame")
radarRing.Name = "RadarRing"
radarRing.AnchorPoint = Vector2.new(0.5, 0)
radarRing.Position = UDim2.new(0.5, 0, 0, 2)
radarRing.Size = UDim2.fromOffset(214, 214)
radarRing.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
radarRing.BackgroundTransparency = 0.12
radarRing.Parent = minimapFrame
addCorner(radarRing, 0, 1)
addStroke(radarRing, Color3.fromRGB(68, 130, 168), 2.2)

-- CanvasGroup permite recorte circular real de los tiles del mapa
local radarViewport = Instance.new("CanvasGroup")
radarViewport.Name = "RadarViewport"
radarViewport.AnchorPoint = Vector2.new(0.5, 0.5)
radarViewport.Position = UDim2.fromScale(0.5, 0.5)
radarViewport.Size = UDim2.new(1, -10, 1, -10)
radarViewport.BackgroundColor3 = Color3.fromRGB(6, 9, 15)
radarViewport.BorderSizePixel = 0
radarViewport.Parent = radarRing
addCorner(radarViewport, 0, 1)

-- Líneas guía y anillo sutil de radar
local crossH = Instance.new("Frame")
crossH.AnchorPoint = Vector2.new(0.5, 0.5)
crossH.Position = UDim2.fromScale(0.5, 0.5)
crossH.Size = UDim2.new(1, 0, 0, 1)
crossH.BackgroundColor3 = Color3.fromRGB(70, 140, 180)
crossH.BackgroundTransparency = 0.86
crossH.BorderSizePixel = 0
crossH.ZIndex = 1
crossH.Parent = radarViewport

local crossV = Instance.new("Frame")
crossV.AnchorPoint = Vector2.new(0.5, 0.5)
crossV.Position = UDim2.fromScale(0.5, 0.5)
crossV.Size = UDim2.new(0, 1, 1, 0)
crossV.BackgroundColor3 = Color3.fromRGB(70, 140, 180)
crossV.BackgroundTransparency = 0.86
crossV.BorderSizePixel = 0
crossV.ZIndex = 1
crossV.Parent = radarViewport

local innerRing = Instance.new("Frame")
innerRing.AnchorPoint = Vector2.new(0.5, 0.5)
innerRing.Position = UDim2.fromScale(0.5, 0.5)
innerRing.Size = UDim2.fromScale(0.56, 0.56)
innerRing.BackgroundTransparency = 1
innerRing.BorderSizePixel = 0
innerRing.ZIndex = 2
innerRing.Parent = radarViewport
addCorner(innerRing, 0, 1)
addStroke(innerRing, Color3.fromRGB(70, 140, 180), 1, 0.84)

local miniWorld = Instance.new("Frame")
miniWorld.Name = "MiniWorld"
miniWorld.Size = UDim2.fromOffset(1, 1)
miniWorld.BackgroundTransparency = 1
miniWorld.BorderSizePixel = 0
miniWorld.ClipsDescendants = false
miniWorld.ZIndex = 3
miniWorld.Parent = radarViewport

-- Marcador de jugador centrado con flecha de dirección de cámara
local function crearMarcadorJugador(parent: Instance, sizePx: number, zIndex: number): Frame
    local marker = Instance.new("Frame")
    marker.Name = "PlayerMarker"
    marker.AnchorPoint = Vector2.new(0.5, 0.5)
    marker.Position = UDim2.fromScale(0.5, 0.5)
    marker.Size = UDim2.fromOffset(sizePx, sizePx)
    marker.BackgroundTransparency = 1
    marker.ZIndex = zIndex
    marker.Parent = parent

    local halo = Instance.new("Frame")
    halo.Name = "Halo"
    halo.AnchorPoint = Vector2.new(0.5, 0.5)
    halo.Position = UDim2.fromScale(0.5, 0.5)
    halo.Size = UDim2.fromOffset(math.floor(sizePx * 0.78), math.floor(sizePx * 0.78))
    halo.BackgroundColor3 = Color3.fromRGB(8, 16, 26)
    halo.BackgroundTransparency = 0.22
    halo.BorderSizePixel = 0
    halo.ZIndex = zIndex
    halo.Parent = marker
    addCorner(halo, 0, 1)
    addStroke(halo, Color3.fromRGB(80, 240, 255), 1.6)

    local arrow = Instance.new("TextLabel")
    arrow.Name = "Arrow"
    arrow.AnchorPoint = Vector2.new(0.5, 0.5)
    arrow.Position = UDim2.new(0.5, 0, 0.5, -1)
    arrow.Size = UDim2.fromScale(1, 1)
    arrow.BackgroundTransparency = 1
    arrow.Font = Enum.Font.GothamBlack
    arrow.Text = "▲"
    arrow.TextColor3 = Color3.fromRGB(255, 255, 255)
    arrow.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    arrow.TextStrokeTransparency = 0
    arrow.TextSize = math.floor(sizePx * 0.76)
    arrow.ZIndex = zIndex + 1
    arrow.Parent = marker

    return marker
end

local miniPlayerMarker = crearMarcadorJugador(radarViewport, 24, 12)

-- Etiqueta Norte en el borde superior del círculo
local northBadge = Instance.new("TextLabel")
northBadge.Name = "NorthBadge"
northBadge.AnchorPoint = Vector2.new(0.5, 0.5)
northBadge.Position = UDim2.new(0.5, 0, 0, 2)
northBadge.Size = UDim2.fromOffset(22, 22)
northBadge.BackgroundColor3 = Color3.fromRGB(10, 16, 26)
northBadge.BackgroundTransparency = 0.08
northBadge.Font = Enum.Font.GothamBold
northBadge.TextSize = 11
northBadge.TextColor3 = Color3.fromRGB(165, 225, 250)
northBadge.Text = "N"
northBadge.ZIndex = 15
northBadge.Parent = radarRing
addCorner(northBadge, 0, 1)
addStroke(northBadge, Color3.fromRGB(68, 130, 168), 1.4)

-- Barra inferior limpia bajo el radar: sala actual + atajo [M]
local bottomBar = Instance.new("Frame")
bottomBar.Name = "BottomBar"
bottomBar.AnchorPoint = Vector2.new(0.5, 1)
bottomBar.Position = UDim2.new(0.5, 0, 1, 0)
bottomBar.Size = UDim2.new(1, 0, 0, 26)
bottomBar.BackgroundTransparency = 1
bottomBar.ZIndex = 14
bottomBar.Parent = minimapFrame

local roomNameLabel = Instance.new("TextLabel")
roomNameLabel.Name = "RoomNameLabel"
roomNameLabel.Position = UDim2.fromOffset(0, 0)
roomNameLabel.Size = UDim2.new(1, -74, 1, 0)
roomNameLabel.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
roomNameLabel.BackgroundTransparency = 0.16
roomNameLabel.Font = Enum.Font.GothamBold
roomNameLabel.TextSize = 11
roomNameLabel.TextColor3 = Color3.fromRGB(215, 235, 250)
roomNameLabel.Text = "EXPLORANDO..."
roomNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
roomNameLabel.ZIndex = 14
roomNameLabel.Parent = bottomBar
addCorner(roomNameLabel, 6)
addStroke(roomNameLabel, Color3.fromRGB(58, 110, 145), 1.2)

local mapHintBtn = Instance.new("TextButton")
mapHintBtn.Name = "MapHintButton"
mapHintBtn.AnchorPoint = Vector2.new(1, 0)
mapHintBtn.Position = UDim2.new(1, 0, 0, 0)
mapHintBtn.Size = UDim2.fromOffset(68, 26)
mapHintBtn.BackgroundColor3 = Color3.fromRGB(12, 22, 36)
mapHintBtn.BackgroundTransparency = 0.12
mapHintBtn.Font = Enum.Font.Code
mapHintBtn.TextSize = 11
mapHintBtn.TextColor3 = Color3.fromRGB(120, 235, 255)
mapHintBtn.Text = "[M] MAPA"
mapHintBtn.AutoButtonColor = true
mapHintBtn.ZIndex = 14
mapHintBtn.Parent = bottomBar
addCorner(mapHintBtn, 6)
addStroke(mapHintBtn, Color3.fromRGB(60, 140, 175), 1.2)

-- ============================================================================
-- 3. MAPA COMPLETO (ATAJO [M] — SOLO EL MAPA)
-- ============================================================================
local fullMapOverlay = Instance.new("Frame")
fullMapOverlay.Name = "FullMapOverlay"
fullMapOverlay.Size = UDim2.fromScale(1, 1)
fullMapOverlay.BackgroundColor3 = Color3.fromRGB(4, 7, 12)
fullMapOverlay.BackgroundTransparency = 0.16
fullMapOverlay.BorderSizePixel = 0
fullMapOverlay.Visible = false
fullMapOverlay.ZIndex = 30
fullMapOverlay.Parent = gui

local fullMapCard = Instance.new("Frame")
fullMapCard.Name = "FullMapCard"
fullMapCard.AnchorPoint = Vector2.new(0.5, 0.5)
fullMapCard.Position = UDim2.fromScale(0.5, 0.5)
fullMapCard.Size = UDim2.new(0.76, 0, 0.82, 0)
fullMapCard.BackgroundColor3 = Color3.fromRGB(9, 13, 20)
fullMapCard.BackgroundTransparency = 0.06
fullMapCard.ZIndex = 31
fullMapCard.Parent = fullMapOverlay
addCorner(fullMapCard, 14)
addStroke(fullMapCard, Color3.fromRGB(68, 135, 175), 2)

local fullHeader = Instance.new("Frame")
fullHeader.Name = "Header"
fullHeader.Size = UDim2.new(1, 0, 0, 42)
fullHeader.BackgroundTransparency = 1
fullHeader.ZIndex = 32
fullHeader.Parent = fullMapCard

local fullTitle = Instance.new("TextLabel")
fullTitle.Position = UDim2.fromOffset(18, 0)
fullTitle.Size = UDim2.new(0.6, 0, 1, 0)
fullTitle.BackgroundTransparency = 1
fullTitle.Font = Enum.Font.GothamBold
fullTitle.TextSize = 18
fullTitle.TextXAlignment = Enum.TextXAlignment.Left
fullTitle.TextColor3 = Color3.fromRGB(220, 240, 255)
fullTitle.Text = "MAPA"
fullTitle.ZIndex = 32
fullTitle.Parent = fullHeader

local fullCloseBtn = Instance.new("TextButton")
fullCloseBtn.Name = "CloseMapButton"
fullCloseBtn.AnchorPoint = Vector2.new(1, 0.5)
fullCloseBtn.Position = UDim2.new(1, -14, 0.5, 0)
fullCloseBtn.Size = UDim2.fromOffset(112, 28)
fullCloseBtn.BackgroundColor3 = Color3.fromRGB(18, 30, 46)
fullCloseBtn.Font = Enum.Font.Code
fullCloseBtn.TextSize = 13
fullCloseBtn.TextColor3 = Color3.fromRGB(130, 235, 255)
fullCloseBtn.Text = "[M] CERRAR"
fullCloseBtn.ZIndex = 33
fullCloseBtn.Parent = fullHeader
addCorner(fullCloseBtn, 6)
addStroke(fullCloseBtn, Color3.fromRGB(60, 140, 175), 1.2)

local fullCanvasHost = Instance.new("Frame")
fullCanvasHost.Name = "CanvasHost"
fullCanvasHost.Position = UDim2.fromOffset(14, 44)
fullCanvasHost.Size = UDim2.new(1, -28, 1, -58)
fullCanvasHost.BackgroundColor3 = Color3.fromRGB(5, 8, 14)
fullCanvasHost.BorderSizePixel = 0
fullCanvasHost.ZIndex = 32
fullCanvasHost.Parent = fullMapCard
addCorner(fullCanvasHost, 10)
addStroke(fullCanvasHost, Color3.fromRGB(36, 56, 78), 1)

local fullMapCanvas = Instance.new("Frame")
fullMapCanvas.Name = "FullMapCanvas"
fullMapCanvas.AnchorPoint = Vector2.new(0.5, 0.5)
fullMapCanvas.Position = UDim2.fromScale(0.5, 0.5)
fullMapCanvas.Size = UDim2.fromScale(0.96, 0.96)
fullMapCanvas.BackgroundTransparency = 1
fullMapCanvas.ZIndex = 33
fullMapCanvas.Parent = fullCanvasHost

local fullAspect = Instance.new("UIAspectRatioConstraint")
fullAspect.AspectRatio = math.max(1, spanX) / math.max(1, spanY)
fullAspect.AspectType = Enum.AspectType.FitWithinMaxSize
fullAspect.Parent = fullMapCanvas

local fullTilesLayer = Instance.new("Frame")
fullTilesLayer.Name = "TilesLayer"
fullTilesLayer.Size = UDim2.fromScale(1, 1)
fullTilesLayer.BackgroundTransparency = 1
fullTilesLayer.ZIndex = 34
fullTilesLayer.Parent = fullMapCanvas

local fullLabelsLayer = Instance.new("Frame")
fullLabelsLayer.Name = "LabelsLayer"
fullLabelsLayer.Size = UDim2.fromScale(1, 1)
fullLabelsLayer.BackgroundTransparency = 1
fullLabelsLayer.ZIndex = 36
fullLabelsLayer.Parent = fullMapCanvas

local fullPlayerMarker = crearMarcadorJugador(fullMapCanvas, 26, 38)

-- ============================================================================
-- 4. CONSTRUCCIÓN DEL MAPA Y NIEBLA DE GUERRA
-- ============================================================================
local function limpiarHijos(frame: Instance)
    for _, child in ipairs(frame:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end
end

local function actualizarLimitesYReposicionar()
    minGx = RSC.MIN_GX
    maxGx = RSC.MAX_GX
    minGy = RSC.MIN_GY
    maxGy = RSC.MAX_GY
    spanX = math.max(1, maxGx - minGx + 1)
    spanY = math.max(1, maxGy - minGy + 1)
    fullAspect.AspectRatio = spanX / spanY

    for key, fTile in pairs(fullTiles) do
        local coords = tileCoords[key]
        if coords then
            fTile.Position = UDim2.fromScale((coords.gx - minGx) / spanX, (coords.gy - minGy) / spanY)
            fTile.Size = UDim2.fromScale(1 / spanX + 0.001, 1 / spanY + 0.001)
        end
    end

    for salaId, lbl in pairs(fullRoomLabels) do
        local cfg = RSC.SALAS[salaId]
        if cfg and cfg.labelPos then
            lbl.Position = UDim2.fromScale((cfg.labelPos.x - minGx + 0.5) / spanX, (cfg.labelPos.y - minGy + 0.5) / spanY)
        end
    end
end

local function crearORefrescarTile(gx: number, gy: number)
    local key = cellKey(gx, gy)
    local celda = RSC.obtenerCelda(gx, gy)
    local col = if celda then tileColor(celda) else nil
    if not col then
        return
    end

    tileCoords[key] = { gx = gx, gy = gy }

    local mTile = miniTiles[key]
    if not mTile then
        mTile = Instance.new("Frame")
        mTile.Name = "T_" .. key
        mTile.Position = UDim2.fromOffset((gx - 1) * MINI_CELL_PX, (gy - 1) * MINI_CELL_PX)
        mTile.Size = UDim2.fromOffset(MINI_CELL_PX, MINI_CELL_PX)
        mTile.BorderSizePixel = 0
        mTile.ZIndex = 3
        mTile.Parent = miniWorld
        miniTiles[key] = mTile
    end
    mTile.BackgroundColor3 = col
    mTile.Visible = true

    local fTile = fullTiles[key]
    if not fTile then
        fTile = Instance.new("Frame")
        fTile.Name = "F_" .. key
        fTile.BorderSizePixel = 0
        fTile.ZIndex = 34
        fTile.Parent = fullTilesLayer
        fullTiles[key] = fTile
    end
    fTile.Position = UDim2.fromScale((gx - minGx) / spanX, (gy - minGy) / spanY)
    fTile.Size = UDim2.fromScale(1 / spanX + 0.001, 1 / spanY + 0.001)
    fTile.BackgroundColor3 = col
    fTile.Visible = true
end

local function asegurarLabelSala(salaId: string, cfg: any)
    if fullRoomLabels[salaId] or not cfg or not cfg.labelPos then
        return
    end
    local lbl = Instance.new("TextLabel")
    lbl.Name = "Room_" .. salaId
    lbl.AnchorPoint = Vector2.new(0.5, 0.5)
    lbl.Position = UDim2.fromScale((cfg.labelPos.x - minGx + 0.5) / spanX, (cfg.labelPos.y - minGy + 0.5) / spanY)
    lbl.Size = UDim2.fromOffset(110, 18)
    lbl.BackgroundColor3 = Color3.fromRGB(6, 10, 16)
    lbl.BackgroundTransparency = 0.35
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 10
    lbl.TextColor3 = Color3.fromRGB(220, 238, 255)
    lbl.Text = string.upper(cfg.nombreVisible or salaId)
    lbl.Visible = discoveredRooms[salaId] == true
    lbl.ZIndex = 36
    lbl.Parent = fullLabelsLayer
    addCorner(lbl, 4)
    fullRoomLabels[salaId] = lbl
end

local function reconstruirMapa(reiniciarNiebla: boolean)
    limpiarHijos(miniWorld)
    limpiarHijos(fullTilesLayer)
    limpiarHijos(fullLabelsLayer)

    miniTiles = {}
    fullTiles = {}
    tileCoords = {}
    fullRoomLabels = {}

    if reiniciarNiebla then
        discoveredCells = {}
        discoveredRooms = {}
        lastGridX = nil
        lastGridY = nil
        smoothInitialized = false
    end

    actualizarLimitesYReposicionar()

    for salaId, cfg in pairs(RSC.SALAS) do
        asegurarLabelSala(salaId, cfg)
    end

    for key in pairs(discoveredCells) do
        local sep = string.find(key, ",", 1, true)
        if sep then
            local gx = tonumber(string.sub(key, 1, sep - 1))
            local gy = tonumber(string.sub(key, sep + 1))
            if gx and gy then
                crearORefrescarTile(gx, gy)
            end
        end
    end
end

local function revelarAlrededor(cx: number, cy: number, salaActual: string?)
    local r2 = REVEAL_RADIUS * REVEAL_RADIUS
    local rMinX = math.max(minGx, cx - REVEAL_RADIUS)
    local rMaxX = math.min(maxGx, cx + REVEAL_RADIUS)
    local rMinY = math.max(minGy, cy - REVEAL_RADIUS)
    local rMaxY = math.min(maxGy, cy + REVEAL_RADIUS)

    for gy = rMinY, rMaxY do
        local dy = gy - cy
        for gx = rMinX, rMaxX do
            local dx = gx - cx
            if (dx * dx + dy * dy) <= r2 then
                local key = cellKey(gx, gy)
                if not discoveredCells[key] then
                    discoveredCells[key] = true
                    crearORefrescarTile(gx, gy)
                end
            end
        end
    end

    if salaActual and not discoveredRooms[salaActual] then
        discoveredRooms[salaActual] = true
        local cfg = RSC.SALAS[salaActual]
        if cfg then
            asegurarLabelSala(salaActual, cfg)
        end
        local lbl = fullRoomLabels[salaActual]
        if lbl then
            lbl.Visible = true
        end
    end
end

local function actualizarVisibilidadHUD()
    local jugando = (estadoActual == "PLAYING")
    if not jugando then
        fullMapOpen = false
    end
    fullMapOverlay.Visible = jugando and fullMapOpen
    minimapFrame.Visible = jugando and (not fullMapOpen)
end

local function alternarMapaCompleto()
    if estadoActual ~= "PLAYING" then
        return
    end
    fullMapOpen = not fullMapOpen
    actualizarVisibilidadHUD()
end

mapHintBtn.MouseButton1Click:Connect(alternarMapaCompleto)
fullCloseBtn.MouseButton1Click:Connect(alternarMapaCompleto)

-- ============================================================================
-- 5. ACTUALIZACIÓN EN TIEMPO REAL (POSICIÓN + DIRECCIÓN DE CÁMARA)
-- ============================================================================
local function obtenerPosicionJugador(): Vector3?
    local char = player.Character
    if char then
        local hrp = char:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") then
            return hrp.Position
        end
        local head = char:FindFirstChild("Head")
        if head and head:IsA("BasePart") then
            return head.Position
        end
    end
    local cam = workspace.CurrentCamera
    if cam then
        return cam.CFrame.Position
    end
    return nil
end

local function obtenerSpawnPorDefecto(): (string?, number, number)
    local oficina = RSC.SALAS["Oficina"]
    if oficina and oficina.spawn then
        return "Oficina", oficina.spawn.x, oficina.spawn.y
    end
    for salaId, cfg in pairs(RSC.SALAS) do
        if cfg and cfg.spawn then
            return salaId, cfg.spawn.x, cfg.spawn.y
        end
    end
    return nil, RSC.CENTER_CELL, RSC.CENTER_CELL
end

RunService.RenderStepped:Connect(function(dt: number)
    if estadoActual ~= "PLAYING" then
        return
    end

    local pos3D = obtenerPosicionJugador()
    local salaId: string? = nil
    local gx: number? = nil
    local gy: number? = nil

    if pos3D then
        salaId, gx, gy = RSC.worldPosACelda(pos3D)
    end
    if not gx or not gy then
        if lastGridX and lastGridY then
            gx, gy = lastGridX, lastGridY
        else
            salaId, gx, gy = obtenerSpawnPorDefecto()
        end
    end

    if gx and gy then
        if not smoothInitialized then
            smoothGx = gx
            smoothGy = gy
            smoothInitialized = true
        else
            local alpha = math.clamp(dt * SMOOTH_SPEED, 0, 1)
            smoothGx += (gx - smoothGx) * alpha
            smoothGy += (gy - smoothGy) * alpha
        end

        if gx ~= lastGridX or gy ~= lastGridY then
            lastGridX = gx
            lastGridY = gy
            revelarAlrededor(gx, gy, salaId)
        end

        if salaId and RSC.SALAS[salaId] then
            roomNameLabel.Text = string.upper(RSC.SALAS[salaId].nombreVisible or salaId)
        end

        -- Centrar el minimapa exactamente sobre el jugador
        miniWorld.Position = UDim2.new(
            0.5,
            -((smoothGx - 0.5) * MINI_CELL_PX),
            0.5,
            -((smoothGy - 0.5) * MINI_CELL_PX)
        )

        -- Posicionar marcador del jugador en el mapa completo
        fullPlayerMarker.Position = UDim2.fromScale(
            (smoothGx - minGx + 0.5) / spanX,
            (smoothGy - minGy + 0.5) / spanY
        )
    end

    -- Rotación de la flecha según la dirección de la cámara
    local cam = workspace.CurrentCamera
    if cam then
        local look = cam.CFrame.LookVector
        local angleDeg = math.deg(math.atan2(look.X, -look.Z))
        miniPlayerMarker.Rotation = angleDeg
        fullPlayerMarker.Rotation = angleDeg
    end
end)

-- ============================================================================
-- 6. EVENTOS DE RED Y ATAJO [M]
-- ============================================================================
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
    if processed or estadoActual ~= "PLAYING" then
        return
    end
    if input.KeyCode == Enum.KeyCode.M then
        alternarMapaCompleto()
    elseif input.KeyCode == Enum.KeyCode.Escape and fullMapOpen then
        fullMapOpen = false
        actualizarVisibilidadHUD()
    end
end)

if remotos.OnGameStateChanged then
    remotos.OnGameStateChanged.OnClientEvent:Connect(function(nuevoEstado: NetworkProtocol.GameStateType)
        estadoActual = nuevoEstado
        if nuevoEstado == "PLAYING" then
            fullMapOpen = false
            reconstruirMapa(true)
            -- Revelado inicial inmediato en la posición actual o spawn
            local pos3D = obtenerPosicionJugador()
            local salaId, gx, gy = nil, nil, nil
            if pos3D then
                salaId, gx, gy = RSC.worldPosACelda(pos3D)
            end
            if not gx or not gy then
                salaId, gx, gy = obtenerSpawnPorDefecto()
            end
            if gx and gy then
                smoothGx = gx
                smoothGy = gy
                smoothInitialized = true
                lastGridX = gx
                lastGridY = gy
                revelarAlrededor(gx, gy, salaId)
            end
        end
        actualizarVisibilidadHUD()
    end)
end

if remotos.OnHudUpdate then
    remotos.OnHudUpdate.OnClientEvent:Connect(function(payload: NetworkProtocol.HudPayload)
        if type(payload) ~= "table" then
            return
        end
        if payload.estado ~= estadoActual then
            estadoActual = payload.estado
            actualizarVisibilidadHUD()
        end
    end)
end

if remotos.OnVictory then
    remotos.OnVictory.OnClientEvent:Connect(function()
        fullMapOpen = false
        estadoActual = "VICTORY"
        actualizarVisibilidadHUD()
    end)
end

if remotos.OnDefeat then
    remotos.OnDefeat.OnClientEvent:Connect(function()
        fullMapOpen = false
        estadoActual = "DEFEAT"
        actualizarVisibilidadHUD()
    end)
end

-- Sincronización si el layout cambia dinámicamente en runtime o se expande la frontera
local function aplicarDeltaFronteraCliente(delta: any)
    local layout = RSC.LAYOUT_ACTUAL
    if not layout or type(delta) ~= "table" then
        return
    end
    for _, mod in ipairs(delta.addedModules or {}) do
        if not layout.modulesById[mod.id] then
            layout.modulesById[mod.id] = mod
            table.insert(layout.modules, mod)
        end
    end
    for _, conn in ipairs(delta.addedConnections or {}) do
        table.insert(layout.connections, conn)
        local mA = layout.modulesById[conn.a]
        local mB = layout.modulesById[conn.b]
        if mA then
            mA.connectedConnectors[conn.conNameA] = conn.b
            mA.pluggedConnectors[conn.conNameA] = nil
        end
        if mB then
            mB.connectedConnectors[conn.conNameB] = conn.a
            mB.pluggedConnectors[conn.conNameB] = nil
        end
    end

    RSC.aplicarLayout(layout)
    actualizarLimitesYReposicionar()

    for _, mod in ipairs(delta.addedModules or {}) do
        local cfg = RSC.SALAS[mod.id]
        if cfg then
            asegurarLabelSala(mod.id, cfg)
        end
    end

    -- Refrescar colores en celdas ya descubiertas de salas tocadas (ej. WALL_PLUG -> DOOR)
    for key in pairs(discoveredCells) do
        local sep = string.find(key, ",", 1, true)
        if sep then
            local gx = tonumber(string.sub(key, 1, sep - 1))
            local gy = tonumber(string.sub(key, sep + 1))
            if gx and gy then
                crearORefrescarTile(gx, gy)
            end
        end
    end
end

if remotos.OnLayoutReplaced then
    remotos.OnLayoutReplaced.OnClientEvent:Connect(function(layout: any)
        if layout then
            RSC.aplicarLayout(layout)
            reconstruirMapa(true)
        end
    end)
end

if remotos.OnFrontierExpanded then
    remotos.OnFrontierExpanded.OnClientEvent:Connect(aplicarDeltaFronteraCliente)
end

if remotos.DebugEvento then
    remotos.DebugEvento.OnClientEvent:Connect(function(ev: any)
        if type(ev) == "table" and ev.tipo == "MAPA_CAMBIADO" and ev.layout then
            RSC.aplicarLayout(ev.layout)
            reconstruirMapa(true)
        end
    end)
end

-- Sincronización inicial con el layout real del servidor
task.spawn(function()
    if remotos.GetMatchBootstrap then
        local ok, boot = pcall(function()
            return remotos.GetMatchBootstrap:InvokeServer()
        end)
        if ok and type(boot) == "table" then
            if boot.layout then
                RSC.aplicarLayout(boot.layout)
                reconstruirMapa(true)
            end
            if boot.gameState then
                estadoActual = boot.gameState
                actualizarVisibilidadHUD()
            end
            return
        end
    end
    reconstruirMapa(true)
    actualizarVisibilidadHUD()
end)

-- Construcción inicial de respaldo mientras llega el bootstrap
reconstruirMapa(true)
actualizarVisibilidadHUD()
