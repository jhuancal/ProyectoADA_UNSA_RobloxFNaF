--!strict
--[[
    NetworkProtocol.luau
    Ubicación: ReplicatedStorage.Shared.NetworkProtocol
    Propósito (Arquitectura Cliente-Servidor y Lobby):
    Define los RemoteEvents para el flujo Lobby -> Partida en curso y replicación Delta 5D.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetworkProtocol = {}

export type GameStateType = "LOBBY" | "PLAYING" | "ENDED"
export type ServerModeType = "PUBLIC_LOBBY" | "PRIVATE_SERVER_MATCH" | "RESERVED_MATCH" | "STUDIO_LOCAL_MATCH"

export type PartyRoomSummary = {
    roomId: string,
    hostName: string,
    maxPlayers: number,
    currentPlayers: number,
    memberNames: { string },
    status: string,
}

export type LobbyStatePayload = {
    serverMode: ServerModeType,
    rooms: { PartyRoomSummary },
    myRoomId: string?,
    maxLobbyPlayers: number,
}

export type MatchBootstrapPayload = {
    serverMode: ServerModeType,
    gameState: GameStateType,
    partySize: number,
    layout: any,
}

export type DeltaPayload = {
    lineaId: string,
    tiempo: number,
    relojVectorial: string,
    energiaActual: number,
    puertaIzquierdaCerrada: boolean,
    puertaDerechaCerrada: boolean,
    ubicacionAnimatronicos: { [string]: string },
    objetosEscenario: { [string]: { nodo: string, estado: string } },
    enJaqueTemporal: boolean,
}

export type HudPayload = {
    estado: GameStateType,
    energia: number,
    consumo: number,
    tiempo: number,
    duracion: number,
    horaTexto: string,
    noche: number,
    lineaActual: string,
    totalLineas: number,
    puertaIzq: boolean,
    puertaDer: boolean,
    apagon: boolean,
    camaraActiva: boolean,
}

export type VictoryPayload = {
    noche: number,
    energiaRestante: number,
    tiempoTotal: number,
}

export type PowerOutagePayload = {
    fase: "APAGON" | "MUSICA" | "FIN",
}

function NetworkProtocol.obtenerRemotos()
    local isServer = RunService:IsServer()
    local carpetaRemotos = ReplicatedStorage:FindFirstChild("MultiverseRemotes")
    if not carpetaRemotos then
        if isServer then
            carpetaRemotos = Instance.new("Folder")
            carpetaRemotos.Name = "MultiverseRemotes"
            carpetaRemotos.Parent = ReplicatedStorage
        else
            carpetaRemotos = ReplicatedStorage:WaitForChild("MultiverseRemotes", 15)
            if not carpetaRemotos then
                carpetaRemotos = Instance.new("Folder")
                carpetaRemotos.Name = "MultiverseRemotes"
                carpetaRemotos.Parent = ReplicatedStorage
            end
        end
    end

    local function asegurarEvento(parent: Instance, nombre: string): RemoteEvent
        local ev = parent:FindFirstChild(nombre)
        if not ev then
            if isServer then
                ev = Instance.new("RemoteEvent")
                ev.Name = nombre
                ev.Parent = parent
            else
                ev = parent:WaitForChild(nombre, 10)
                if not ev then
                    ev = Instance.new("RemoteEvent")
                    ev.Name = nombre
                    ev.Parent = parent
                end
            end
        end
        return ev :: RemoteEvent
    end

    local function asegurarFuncion(parent: Instance, nombre: string): RemoteFunction
        local fn = parent:FindFirstChild(nombre)
        if not fn then
            if isServer then
                fn = Instance.new("RemoteFunction")
                fn.Name = nombre
                fn.Parent = parent
            else
                fn = parent:WaitForChild(nombre, 10)
                if not fn then
                    fn = Instance.new("RemoteFunction")
                    fn.Name = nombre
                    fn.Parent = parent
                end
            end
        end
        return fn :: RemoteFunction
    end

    -- Carpeta Debug para compatibilidad con MultiverseDebugGui
    local carpetaDebug = carpetaRemotos:FindFirstChild("Debug")
    if not carpetaDebug then
        if isServer then
            carpetaDebug = Instance.new("Folder")
            carpetaDebug.Name = "Debug"
            carpetaDebug.Parent = carpetaRemotos
        else
            carpetaDebug = carpetaRemotos:WaitForChild("Debug", 10)
            if not carpetaDebug then
                carpetaDebug = Instance.new("Folder")
                carpetaDebug.Name = "Debug"
                carpetaDebug.Parent = carpetaRemotos
            end
        end
    end

    return {
        -- Ciclo de vida del Lobby y Partida
        StartGame           = asegurarEvento(carpetaRemotos, "StartGame"),
        OnGameStateChanged  = asegurarEvento(carpetaRemotos, "OnGameStateChanged"),
        OnDefeat            = asegurarEvento(carpetaRemotos, "OnDefeat"),
        OnVictory           = asegurarEvento(carpetaRemotos, "OnVictory"),
        OnHudUpdate         = asegurarEvento(carpetaRemotos, "OnHudUpdate"),
        OnPowerOutage       = asegurarEvento(carpetaRemotos, "OnPowerOutage"),
        OnPlayerEliminated  = asegurarEvento(carpetaRemotos, "OnPlayerEliminated"),
        -- Sincronización de Mapa Infinito, Streaming y Matchmaking ReserveServer
        GetMatchBootstrap   = asegurarFuncion(carpetaRemotos, "GetMatchBootstrap"),
        OnLayoutReplaced    = asegurarEvento(carpetaRemotos, "OnLayoutReplaced"),
        OnFrontierExpanded  = asegurarEvento(carpetaRemotos, "OnFrontierExpanded"),
        LobbyAction         = asegurarEvento(carpetaRemotos, "LobbyAction"),
        OnLobbyStateUpdated = asegurarEvento(carpetaRemotos, "OnLobbyStateUpdated"),
        -- Replicación del Multiverso 5D
        OnTimelineDelta     = asegurarEvento(carpetaRemotos, "OnTimelineDelta"),
        OnBranchCreated     = asegurarEvento(carpetaRemotos, "OnBranchCreated"),
        OnCausalRipple      = asegurarEvento(carpetaRemotos, "OnCausalRipple"),
        RequestPlayerAction = asegurarEvento(carpetaRemotos, "RequestPlayerAction"),
        -- Remotos de Debug
        DebugEvento         = asegurarEvento(carpetaDebug, "DebugEvento"),
        DebugControl        = asegurarEvento(carpetaDebug, "DebugControl"),
        DebugGetEstado      = asegurarFuncion(carpetaDebug, "DebugGetEstado"),
    }
end

return NetworkProtocol
