--!strict
--[[
    LobbyClient.client.luau
    Ubicación: StarterGui.LobbyGui.LobbyClient
    Propósito (Controlador del Botón Iniciar en el GUI):
    Conecta el botón "Iniciar" del Lobby GUI con el servidor mediante el RemoteEvent 'StartGame'.
    Al iniciar la partida ("PLAYING"), oculta el botón/panel del Lobby y da paso a la vista del juego.
    Además, se coordina con MultiverseDebugGui: cuando el panel de Debug está abierto, cede el
    control al botón "▶ Iniciar Noche 5D" integrado en la barra superior del Debug para evitar
    superposiciones visuales; cuando el Debug se oculta, muestra el botón en la vista 3D.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local remotos = NetworkProtocol.obtenerRemotos()
local screenGui = script.Parent :: ScreenGui
screenGui.DisplayOrder = 110

local botonIniciar = screenGui:WaitForChild("BotonIniciar") :: TextButton
local estadoJuegoActual: NetworkProtocol.GameStateType = "LOBBY"
local modoServidorActual: NetworkProtocol.ServerModeType = "PUBLIC_LOBBY"
local ultimoLobbyPayload: NetworkProtocol.LobbyStatePayload? = nil

-- Panel de Matchmaking (Grupos 1, 2, 4, 6, 8 + ReserveServer)
local oldPanel = screenGui:FindFirstChild("MatchmakingPanel")
if oldPanel then
    oldPanel:Destroy()
end

local partyPanel = Instance.new("Frame")
partyPanel.Name = "MatchmakingPanel"
partyPanel.AnchorPoint = Vector2.new(0, 0.5)
partyPanel.Position = UDim2.new(0, 24, 0.5, 0)
partyPanel.Size = UDim2.fromOffset(310, 340)
partyPanel.BackgroundColor3 = Color3.fromRGB(9, 13, 21)
partyPanel.BackgroundTransparency = 0.1
partyPanel.BorderSizePixel = 0
partyPanel.Visible = false
partyPanel.Parent = screenGui

local pCorner = Instance.new("UICorner")
pCorner.CornerRadius = UDim.new(0, 10)
pCorner.Parent = partyPanel

local pStroke = Instance.new("UIStroke")
pStroke.Color = Color3.fromRGB(64, 130, 175)
pStroke.Thickness = 1.6
pStroke.Parent = partyPanel

local panelHeader = Instance.new("TextLabel")
panelHeader.Position = UDim2.fromOffset(12, 8)
panelHeader.Size = UDim2.new(1, -24, 0, 24)
panelHeader.BackgroundTransparency = 1
panelHeader.Font = Enum.Font.GothamBold
panelHeader.TextSize = 14
panelHeader.TextXAlignment = Enum.TextXAlignment.Left
panelHeader.TextColor3 = Color3.fromRGB(220, 240, 255)
panelHeader.Text = "LOBBY (40) — CREAR GRUPO"
panelHeader.Parent = partyPanel

local sizesRow = Instance.new("Frame")
sizesRow.Position = UDim2.fromOffset(12, 36)
sizesRow.Size = UDim2.new(1, -24, 0, 32)
sizesRow.BackgroundTransparency = 1
sizesRow.Parent = partyPanel

local sizesLayout = Instance.new("UIListLayout")
sizesLayout.FillDirection = Enum.FillDirection.Horizontal
sizesLayout.Padding = UDim.new(0, 6)
sizesLayout.Parent = sizesRow

for _, sz in ipairs({ 1, 2, 4, 6, 8 }) do
    local sBtn = Instance.new("TextButton")
    sBtn.Name = "Size_" .. tostring(sz)
    sBtn.Size = UDim2.fromOffset(52, 30)
    sBtn.BackgroundColor3 = Color3.fromRGB(18, 32, 48)
    sBtn.Font = Enum.Font.GothamBold
    sBtn.TextSize = 12
    sBtn.TextColor3 = Color3.fromRGB(140, 235, 255)
    sBtn.Text = if sz == 1 then "1 (Solo)" else tostring(sz) .. "P"
    sBtn.Parent = sizesRow
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = sBtn
    sBtn.MouseButton1Click:Connect(function()
        if remotos.LobbyAction then
            remotos.LobbyAction:FireServer({ action = "CREATE_ROOM", maxPlayers = sz })
        end
    end)
end

local roomsTitle = Instance.new("TextLabel")
roomsTitle.Position = UDim2.fromOffset(12, 74)
roomsTitle.Size = UDim2.new(1, -24, 0, 20)
roomsTitle.BackgroundTransparency = 1
roomsTitle.Font = Enum.Font.Code
roomsTitle.TextSize = 12
roomsTitle.TextXAlignment = Enum.TextXAlignment.Left
roomsTitle.TextColor3 = Color3.fromRGB(150, 185, 210)
roomsTitle.Text = "SALAS DISPONIBLES:"
roomsTitle.Parent = partyPanel

local roomsScroll = Instance.new("ScrollingFrame")
roomsScroll.Position = UDim2.fromOffset(12, 98)
roomsScroll.Size = UDim2.new(1, -24, 1, -148)
roomsScroll.BackgroundColor3 = Color3.fromRGB(6, 9, 15)
roomsScroll.BackgroundTransparency = 0.25
roomsScroll.BorderSizePixel = 0
roomsScroll.ScrollBarThickness = 4
roomsScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
roomsScroll.CanvasSize = UDim2.fromOffset(0, 0)
roomsScroll.Parent = partyPanel

local rLayout = Instance.new("UIListLayout")
rLayout.Padding = UDim.new(0, 6)
rLayout.Parent = roomsScroll

local leaveBtn = Instance.new("TextButton")
leaveBtn.Position = UDim2.new(0, 12, 1, -40)
leaveBtn.Size = UDim2.fromOffset(132, 28)
leaveBtn.BackgroundColor3 = Color3.fromRGB(70, 26, 30)
leaveBtn.Font = Enum.Font.GothamBold
leaveBtn.TextSize = 11
leaveBtn.TextColor3 = Color3.fromRGB(255, 205, 205)
leaveBtn.Text = "SALIR DEL GRUPO"
leaveBtn.Visible = false
leaveBtn.Parent = partyPanel
local lc = Instance.new("UICorner")
lc.CornerRadius = UDim.new(0, 6)
lc.Parent = leaveBtn
leaveBtn.MouseButton1Click:Connect(function()
    if remotos.LobbyAction then
        remotos.LobbyAction:FireServer({ action = "LEAVE_ROOM" })
    end
end)

local startRoomBtn = Instance.new("TextButton")
startRoomBtn.Position = UDim2.new(1, -144, 1, -40)
startRoomBtn.Size = UDim2.fromOffset(132, 28)
startRoomBtn.BackgroundColor3 = Color3.fromRGB(28, 105, 65)
startRoomBtn.Font = Enum.Font.GothamBold
startRoomBtn.TextSize = 11
startRoomBtn.TextColor3 = Color3.fromRGB(235, 255, 240)
startRoomBtn.Text = "LANZAR AHORA"
startRoomBtn.Visible = false
startRoomBtn.Parent = partyPanel
local sc = Instance.new("UICorner")
sc.CornerRadius = UDim.new(0, 6)
sc.Parent = startRoomBtn
startRoomBtn.MouseButton1Click:Connect(function()
    if remotos.LobbyAction then
        remotos.LobbyAction:FireServer({ action = "START_ROOM" })
    end
end)

local modeBadge = Instance.new("TextLabel")
modeBadge.Name = "ServerModeBadge"
modeBadge.AnchorPoint = Vector2.new(0.5, 0)
modeBadge.Position = UDim2.new(0.5, 0, 0, 14)
modeBadge.Size = UDim2.fromOffset(360, 28)
modeBadge.BackgroundColor3 = Color3.fromRGB(10, 15, 24)
modeBadge.BackgroundTransparency = 0.2
modeBadge.Font = Enum.Font.Code
modeBadge.TextSize = 12
modeBadge.TextColor3 = Color3.fromRGB(145, 230, 255)
modeBadge.Text = "MODO: LOBBY PÚBLICO"
modeBadge.Visible = false
modeBadge.Parent = screenGui
local mbc = Instance.new("UICorner")
mbc.CornerRadius = UDim.new(0, 6)
mbc.Parent = modeBadge

local function esPanelDebugAbierto(): boolean
    local debugGui = playerGui:FindFirstChild("MultiverseDebug")
    if debugGui then
        local attr = debugGui:GetAttribute("PanelVisible")
        if type(attr) == "boolean" then
            return attr
        end
        local root = debugGui:FindFirstChild("Root")
        if root and root:IsA("GuiObject") then
            return root.Visible
        end
    end
    return false
end

local function esPantallaFinVisible(): boolean
    local gameHud = playerGui:FindFirstChild("FnafGameHud")
    if gameHud and gameHud:GetAttribute("EndScreenVisible") == true then
        return true
    end
    return false
end

local function refrescarListaSalas(payload: NetworkProtocol.LobbyStatePayload?)
    for _, ch in ipairs(roomsScroll:GetChildren()) do
        if ch:IsA("Frame") then
            ch:Destroy()
        end
    end
    if not payload then
        leaveBtn.Visible = false
        startRoomBtn.Visible = false
        return
    end
    modoServidorActual = payload.serverMode
    local myRoomId = payload.myRoomId
    local soyHost = false

    for _, r in ipairs(payload.rooms or {}) do
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -6, 0, 44)
        row.BackgroundColor3 = if r.roomId == myRoomId then Color3.fromRGB(20, 45, 62) else Color3.fromRGB(14, 21, 32)
        row.BorderSizePixel = 0
        row.Parent = roomsScroll
        local rc = Instance.new("UICorner")
        rc.CornerRadius = UDim.new(0, 6)
        rc.Parent = row

        local info = Instance.new("TextLabel")
        info.Position = UDim2.fromOffset(8, 4)
        info.Size = UDim2.new(1, -92, 1, -8)
        info.BackgroundTransparency = 1
        info.Font = Enum.Font.GothamBold
        info.TextSize = 11
        info.TextXAlignment = Enum.TextXAlignment.Left
        info.TextColor3 = Color3.fromRGB(220, 235, 250)
        info.Text = string.format("%s (%d/%d) — %s", r.hostName, r.currentPlayers, r.maxPlayers, r.status)
        info.Parent = row

        if r.roomId == myRoomId and r.hostName == localPlayer.Name then
            soyHost = true
        end

        if r.roomId ~= myRoomId and r.currentPlayers < r.maxPlayers then
            local joinBtn = Instance.new("TextButton")
            joinBtn.AnchorPoint = Vector2.new(1, 0.5)
            joinBtn.Position = UDim2.new(1, -6, 0.5, 0)
            joinBtn.Size = UDim2.fromOffset(74, 26)
            joinBtn.BackgroundColor3 = Color3.fromRGB(32, 98, 138)
            joinBtn.Font = Enum.Font.GothamBold
            joinBtn.TextSize = 11
            joinBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
            joinBtn.Text = "UNIRSE"
            joinBtn.Parent = row
            local jc = Instance.new("UICorner")
            jc.CornerRadius = UDim.new(0, 5)
            jc.Parent = joinBtn
            joinBtn.MouseButton1Click:Connect(function()
                if remotos.LobbyAction then
                    remotos.LobbyAction:FireServer({ action = "JOIN_ROOM", roomId = r.roomId })
                end
            end)
        end
    end

    leaveBtn.Visible = myRoomId ~= nil
    startRoomBtn.Visible = soyHost
end

local function actualizarUIEstadoLobby(nuevoEstado: NetworkProtocol.GameStateType)
    estadoJuegoActual = nuevoEstado
    local debugAbierto = esPanelDebugAbierto()
    local finVisible = esPantallaFinVisible()

    if modoServidorActual == "PRIVATE_SERVER_MATCH" then
        modeBadge.Text = "SERVIDOR PRIVADO — PARTIDA DIRECTA (1-8 JUGADORES)"
    elseif modoServidorActual == "RESERVED_MATCH" then
        modeBadge.Text = "SERVIDOR RESERVADO — ESPERANDO GRUPO"
    elseif modoServidorActual == "STUDIO_LOCAL_MATCH" then
        modeBadge.Text = "MODO STUDIO — PARTIDA LOCAL"
    else
        modeBadge.Text = "LOBBY PÚBLICO (HASTA 40) — ELIGE GRUPO 1/2/4/6/8"
    end

    local mostrarPanelMatchmaking = (nuevoEstado == "LOBBY")
        and (modoServidorActual == "PUBLIC_LOBBY")
        and (not debugAbierto)
        and (not finVisible)

    partyPanel.Visible = mostrarPanelMatchmaking
    modeBadge.Visible = (nuevoEstado == "LOBBY") and (not debugAbierto) and (not finVisible)

    if nuevoEstado == "LOBBY" then
        screenGui.Enabled = true
        botonIniciar.Visible = not debugAbierto and not finVisible
        botonIniciar.Active = true
        botonIniciar.Text = if modoServidorActual == "PUBLIC_LOBBY" then "JUGAR SOLO (1P)" else "INICIAR NOCHE"
    elseif nuevoEstado == "PLAYING" then
        screenGui.Enabled = false
        botonIniciar.Visible = false
        partyPanel.Visible = false
        modeBadge.Visible = false
    elseif nuevoEstado == "ENDED" then
        screenGui.Enabled = not finVisible
        botonIniciar.Visible = not debugAbierto and not finVisible
        botonIniciar.Active = true
        botonIniciar.Text = "REINICIAR NOCHE"
        partyPanel.Visible = false
        modeBadge.Visible = false
    end
end

local function conectarObservadorHud(gui: Instance)
    if gui.Name == "MultiverseDebug" then
        gui:GetAttributeChangedSignal("PanelVisible"):Connect(function()
            actualizarUIEstadoLobby(estadoJuegoActual)
        end)
        actualizarUIEstadoLobby(estadoJuegoActual)
    elseif gui.Name == "FnafGameHud" then
        gui:GetAttributeChangedSignal("EndScreenVisible"):Connect(function()
            actualizarUIEstadoLobby(estadoJuegoActual)
        end)
        actualizarUIEstadoLobby(estadoJuegoActual)
    end
end

local debugExistente = playerGui:FindFirstChild("MultiverseDebug")
if debugExistente then
    conectarObservadorHud(debugExistente)
end
local hudExistente = playerGui:FindFirstChild("FnafGameHud")
if hudExistente then
    conectarObservadorHud(hudExistente)
end
playerGui.ChildAdded:Connect(conectarObservadorHud)

-- 1. Disparar el inicio de la partida al hacer clic en el botón
botonIniciar.MouseButton1Click:Connect(function()
    if estadoJuegoActual == "PLAYING" then
        return
    end
    botonIniciar.Active = false
    botonIniciar.Text = "Iniciando..."
    if remotos.StartGame then
        remotos.StartGame:FireServer()
    end
end)

-- 2. Reaccionar a los cambios de estado del servidor (LOBBY -> PLAYING -> ENDED)
if remotos.OnGameStateChanged then
    remotos.OnGameStateChanged.OnClientEvent:Connect(function(nuevoEstado: NetworkProtocol.GameStateType)
        if nuevoEstado == "PLAYING" then
            print("[CLIENTE - LOBBY] ¡Partida iniciada! Ocultando menú de Lobby.")
        elseif nuevoEstado == "ENDED" then
            print("[CLIENTE - LOBBY] Noche concluida. Lobby listo para nueva partida.")
        end
        actualizarUIEstadoLobby(nuevoEstado)
    end)
end

if remotos.OnLobbyStateUpdated then
    remotos.OnLobbyStateUpdated.OnClientEvent:Connect(function(payload: NetworkProtocol.LobbyStatePayload)
        ultimoLobbyPayload = payload
        refrescarListaSalas(payload)
        actualizarUIEstadoLobby(estadoJuegoActual)
    end)
end

-- 3. Sincronización inicial con el estado actual del servidor (GetMatchBootstrap funciona en producción y Studio)
task.spawn(function()
    if remotos.GetMatchBootstrap then
        local ok, boot = pcall(function()
            return remotos.GetMatchBootstrap:InvokeServer()
        end)
        if ok and type(boot) == "table" then
            if boot.serverMode then
                modoServidorActual = boot.serverMode
            end
            if boot.gameState then
                actualizarUIEstadoLobby(boot.gameState)
                return
            end
        end
    end
    if RunService:IsStudio() and remotos.DebugGetEstado then
        local ok, data = pcall(function()
            return remotos.DebugGetEstado:InvokeServer()
        end)
        if ok and type(data) == "table" and data.estadoJuego then
            actualizarUIEstadoLobby(data.estadoJuego)
            return
        end
    end
    actualizarUIEstadoLobby(estadoJuegoActual)
end)
