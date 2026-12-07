--!strict
--[[
    MatchmakingService.luau
    Ubicación: ServerScriptService.Modules.Core.MatchmakingService
    Propósito:
    Gestiona el flujo unificado Lobby Público (hasta 40 jugadores, grupos 1/2/4/6/8)
    -> ReserveServer (TeleportAsync con ShouldReserveServer = true) -> Servidor de Partida,
    así como servidores privados VIP directos (sin pasar por colas del Lobby).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))

type PartyRoomInternal = {
    roomId: string,
    hostUserId: number,
    hostName: string,
    maxPlayers: number,
    members: { Player },
    status: string,
    launching: boolean,
}

local MatchmakingService = {}

local serverMode: NetworkProtocol.ServerModeType = "PUBLIC_LOBBY"
local sesionRef: any = nil
local remotos: any = nil

local roomsById: { [string]: PartyRoomInternal } = {}
local playerRoomId: { [number]: string } = {}
local roomCounter = 0

local reservedPartySize = GameConfig.MAX_JUGADORES_PARTIDA or 8
local reservedExpectedUsers: { [number]: boolean } = {}
local reservedSeedApplied = false
local reservedAutoStartScheduled = false

local function detectarModoServidor(): NetworkProtocol.ServerModeType
    if game.PrivateServerId ~= "" then
        if game.PrivateServerOwnerId == 0 then
            return "RESERVED_MATCH"
        end
        return "PRIVATE_SERVER_MATCH"
    end
    return "PUBLIC_LOBBY"
end

function MatchmakingService.esTamanoGrupoValido(n: any): boolean
    if type(n) ~= "number" then
        return false
    end
    for _, allowed in ipairs(GameConfig.TAMANOS_GRUPO_PERMITIDOS or { 1, 2, 4, 6, 8 }) do
        if allowed == n then
            return true
        end
    end
    return false
end

function MatchmakingService.obtenerModoServidor(): NetworkProtocol.ServerModeType
    return serverMode
end

function MatchmakingService.obtenerTamanoGrupoActual(): number
    return reservedPartySize
end

local function construirResumenSalas(): { NetworkProtocol.PartyRoomSummary }
    local lista: { NetworkProtocol.PartyRoomSummary } = {}
    for _, room in pairs(roomsById) do
        local memberNames: { string } = {}
        for _, m in ipairs(room.members) do
            table.insert(memberNames, m.Name)
        end
        table.insert(lista, {
            roomId = room.roomId,
            hostName = room.hostName,
            maxPlayers = room.maxPlayers,
            currentPlayers = #room.members,
            memberNames = memberNames,
            status = room.status,
        })
    end
    table.sort(lista, function(a, b)
        return a.roomId < b.roomId
    end)
    return lista
end

local function emitirEstadoLobby()
    if not remotos or not remotos.OnLobbyStateUpdated then
        return
    end
    local roomsSummary = construirResumenSalas()
    for _, p in ipairs(Players:GetPlayers()) do
        local payload: NetworkProtocol.LobbyStatePayload = {
            serverMode = serverMode,
            rooms = roomsSummary,
            myRoomId = playerRoomId[p.UserId],
            maxLobbyPlayers = GameConfig.MAX_JUGADORES_LOBBY or 40,
        }
        remotos.OnLobbyStateUpdated:FireClient(p, payload)
    end
end

local function removerJugadorDeSala(player: Player)
    local rId = playerRoomId[player.UserId]
    if not rId then
        return
    end
    playerRoomId[player.UserId] = nil
    local room = roomsById[rId]
    if not room then
        return
    end
    for i = #room.members, 1, -1 do
        if room.members[i] == player then
            table.remove(room.members, i)
        end
    end
    if #room.members == 0 then
        roomsById[rId] = nil
    elseif room.hostUserId == player.UserId then
        room.hostUserId = room.members[1].UserId
        room.hostName = room.members[1].Name
    end
end

local function lanzarSalaAReserveServer(room: PartyRoomInternal)
    if room.launching or #room.members == 0 then
        return
    end
    room.launching = true
    room.status = "TELETRANSPORTANDO..."
    emitirEstadoLobby()

    local partyPlayers = table.clone(room.members)
    local expectedUserIds: { number } = {}
    for _, p in ipairs(partyPlayers) do
        table.insert(expectedUserIds, p.UserId)
    end

    local matchSeed = math.random(100000, 999999)

    if RunService:IsStudio() then
        -- En Studio TeleportService no puede reservar servidores; ejecutamos localmente para pruebas
        for _, p in ipairs(partyPlayers) do
            playerRoomId[p.UserId] = nil
        end
        roomsById[room.roomId] = nil
        serverMode = "STUDIO_LOCAL_MATCH"
        reservedPartySize = room.maxPlayers
        emitirEstadoLobby()
        if sesionRef and sesionRef:obtenerEstado() ~= "PLAYING" then
            sesionRef:aplicarSemillaPartida(matchSeed)
            sesionRef:iniciar()
        end
        return
    end

    local teleportOptions = Instance.new("TeleportOptions")
    teleportOptions.ShouldReserveServer = true
    teleportOptions:SetTeleportData({
        matchMode = "RESERVED",
        partySize = room.maxPlayers,
        expectedUserIds = expectedUserIds,
        seed = matchSeed,
    })

    local ok, err = pcall(function()
        TeleportService:TeleportAsync(game.PlaceId, partyPlayers, teleportOptions)
    end)

    if not ok then
        warn("[MatchmakingService] Error al reservar servidor con TeleportAsync:", err)
        room.launching = false
        room.status = "ERROR AL RESERVAR"
        emitirEstadoLobby()
    else
        for _, p in ipairs(partyPlayers) do
            playerRoomId[p.UserId] = nil
        end
        roomsById[room.roomId] = nil
        emitirEstadoLobby()
    end
end

function MatchmakingService.crearSalaParaJugador(player: Player, maxPlayers: number): string?
    if serverMode ~= "PUBLIC_LOBBY" then
        return nil
    end
    if not MatchmakingService.esTamanoGrupoValido(maxPlayers) then
        return nil
    end

    removerJugadorDeSala(player)
    roomCounter += 1
    local rId = string.format("Grupo_%02d", roomCounter)
    local room: PartyRoomInternal = {
        roomId = rId,
        hostUserId = player.UserId,
        hostName = player.Name,
        maxPlayers = maxPlayers,
        members = { player },
        status = "ESPERANDO",
        launching = false,
    }
    roomsById[rId] = room
    playerRoomId[player.UserId] = rId
    emitirEstadoLobby()

    if maxPlayers == 1 then
        task.defer(lanzarSalaAReserveServer, room)
    end
    return rId
end

function MatchmakingService.unirseASala(player: Player, roomId: string): boolean
    if serverMode ~= "PUBLIC_LOBBY" then
        return false
    end
    local room = roomsById[roomId]
    if not room or room.launching or #room.members >= room.maxPlayers then
        return false
    end
    if playerRoomId[player.UserId] == roomId then
        return true
    end
    removerJugadorDeSala(player)
    table.insert(room.members, player)
    playerRoomId[player.UserId] = roomId
    emitirEstadoLobby()

    if #room.members >= room.maxPlayers then
        task.defer(lanzarSalaAReserveServer, room)
    end
    return true
end

function MatchmakingService.procesarAccionLobby(player: Player, data: any)
    if type(data) ~= "table" then
        return
    end
    local act = data.action
    if act == "CREATE_ROOM" then
        local maxP = tonumber(data.maxPlayers) or 1
        MatchmakingService.crearSalaParaJugador(player, maxP)
    elseif act == "JOIN_ROOM" and type(data.roomId) == "string" then
        MatchmakingService.unirseASala(player, data.roomId)
    elseif act == "LEAVE_ROOM" then
        removerJugadorDeSala(player)
        emitirEstadoLobby()
    elseif act == "START_ROOM" then
        local rId = playerRoomId[player.UserId]
        local room = rId and roomsById[rId]
        if room and room.hostUserId == player.UserId and not room.launching then
            lanzarSalaAReserveServer(room)
        end
    elseif act == "RETURN_TO_LOBBY" then
        if RunService:IsStudio() then
            serverMode = "PUBLIC_LOBBY"
            emitirEstadoLobby()
        else
            pcall(function()
                TeleportService:TeleportAsync(game.PlaceId, { player })
            end)
        end
    end
end

local function verificarAutoInicioReservado()
    if serverMode ~= "RESERVED_MATCH" or not sesionRef or sesionRef:obtenerEstado() ~= "LOBBY" then
        return
    end
    local todosLlegaron = true
    local hayEsperados = false
    for uid in pairs(reservedExpectedUsers) do
        hayEsperados = true
        if not Players:GetPlayerByUserId(uid) then
            todosLlegaron = false
            break
        end
    end
    if hayEsperados and todosLlegaron then
        sesionRef:iniciar()
    elseif not reservedAutoStartScheduled then
        reservedAutoStartScheduled = true
        task.delay(10, function()
            if serverMode == "RESERVED_MATCH" and sesionRef and sesionRef:obtenerEstado() == "LOBBY" and #Players:GetPlayers() > 0 then
                sesionRef:iniciar()
            end
        end)
    end
end

function MatchmakingService.alEntrarJugador(player: Player)
    if serverMode == "RESERVED_MATCH" then
        local joinData = player:GetJoinData()
        local td = joinData and joinData.TeleportData
        if type(td) == "table" then
            if type(td.partySize) == "number" then
                reservedPartySize = math.clamp(math.floor(td.partySize), 1, GameConfig.MAX_JUGADORES_PARTIDA or 8)
            end
            if type(td.expectedUserIds) == "table" then
                for _, uid in ipairs(td.expectedUserIds) do
                    if type(uid) == "number" then
                        reservedExpectedUsers[uid] = true
                    end
                end
            end
            if not reservedSeedApplied and type(td.seed) == "number" and td.seed > 0 and sesionRef and sesionRef:obtenerEstado() == "LOBBY" then
                reservedSeedApplied = true
                sesionRef:aplicarSemillaPartida(td.seed)
            end
        end
        verificarAutoInicioReservado()
    end
    emitirEstadoLobby()
end

function MatchmakingService.alSalirJugador(player: Player)
    removerJugadorDeSala(player)
    emitirEstadoLobby()
end

function MatchmakingService.obtenerEstadoBootstrap(player: Player?): NetworkProtocol.MatchBootstrapPayload
    local rId = if player then playerRoomId[player.UserId] else nil
    local _ = rId
    return {
        serverMode = serverMode,
        gameState = if sesionRef then sesionRef:obtenerEstado() else "LOBBY",
        partySize = reservedPartySize,
        layout = if sesionRef then sesionRef.layoutActual else nil,
    }
end

function MatchmakingService.obtenerEstadoLobbyParaJugador(player: Player): NetworkProtocol.LobbyStatePayload
    return {
        serverMode = serverMode,
        rooms = construirResumenSalas(),
        myRoomId = playerRoomId[player.UserId],
        maxLobbyPlayers = GameConfig.MAX_JUGADORES_LOBBY or 40,
    }
end

function MatchmakingService.inicializar(sesion: any)
    sesionRef = sesion
    remotos = NetworkProtocol.obtenerRemotos()
    serverMode = detectarModoServidor()
    roomsById = {}
    playerRoomId = {}

    if remotos.LobbyAction then
        remotos.LobbyAction.OnServerEvent:Connect(function(player: Player, data: any)
            MatchmakingService.procesarAccionLobby(player, data)
        end)
    end

    print(string.format("[MatchmakingService] Modo de servidor detectado: %s", serverMode))
end

return MatchmakingService
