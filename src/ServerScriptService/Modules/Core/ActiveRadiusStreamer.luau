--!strict
--[[
    ActiveRadiusStreamer.luau
    Ubicación: ServerScriptService.Modules.Core.ActiveRadiusStreamer
    Propósito:
    Streaming 3D por Radio Activo en el Servidor (Opción 2).
    Mantiene instanciadas en Workspace.ProceduralMap3D.Rooms únicamente las salas
    dentro de la unión de radios activos de:
      - Oficina (anclada permanentemente)
      - Todos los jugadores (BFS <= radioCarga / histéresis radioMantener)
      - Salas observadas por cámaras de seguridad (BFS <= 1)
      - Salas actuales/objetivo de animatrónicos (BFS <= 1)
    Cuando una sala sale del radio de histéresis durante >= cooldownDespawn,
    se desinstancia del 3D manteniendo su nodo intacto en el grafo lógico.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local MapGraph = require(Shared:WaitForChild("MapGraph"))
local ProceduralMapGenerator = require(Shared:WaitForChild("ProceduralMapGenerator"))

local Map3DSpawner = require(script.Parent:WaitForChild("Map3DSpawner"))

export type ActiveRadiusStreamerType = {
    outsideKeepSince: { [string]: number },
    radioCargaJugador: number,
    radioMantenerJugador: number,
    cooldownDespawn: number,
    reiniciar: (self: ActiveRadiusStreamerType) -> (),
    calcularConjuntos: (
        self: ActiveRadiusStreamerType,
        mapa: MapGraph.MapGraphType,
        playerRooms: { string },
        cameraRooms: { string },
        animatronicRooms: { string }
    ) -> ({ [string]: boolean }, { [string]: boolean }),
    sincronizar: (
        self: ActiveRadiusStreamerType,
        layout: ProceduralMapGenerator.GeneratedMapLayout,
        mapa: MapGraph.MapGraphType,
        playerRooms: { string },
        cameraRooms: { string },
        animatronicRooms: { string },
        dt: number
    ) -> (),
}

local ActiveRadiusStreamer = {}
ActiveRadiusStreamer.__index = ActiveRadiusStreamer

local function expandirDesdeFuentesBFS(
    mapa: MapGraph.MapGraphType,
    fuentes: { string },
    maxDist: number,
    outSet: { [string]: boolean }
)
    local dist: { [string]: number } = {}
    local cola: { string } = {}
    for _, roomId in ipairs(fuentes) do
        if mapa.nodos[roomId] and dist[roomId] == nil then
            dist[roomId] = 0
            outSet[roomId] = true
            table.insert(cola, roomId)
        end
    end

    local head = 1
    while head <= #cola do
        local u = cola[head]
        head += 1
        local du = dist[u]
        if du < maxDist then
            for _, v in ipairs(mapa:obtenerVecinosSinFiltro(u)) do
                if dist[v] == nil then
                    dist[v] = du + 1
                    outSet[v] = true
                    table.insert(cola, v)
                end
            end
        end
    end
end

function ActiveRadiusStreamer.new(): ActiveRadiusStreamerType
    local self = setmetatable({}, ActiveRadiusStreamer)
    self.outsideKeepSince = {}
    self.radioCargaJugador = GameConfig.STREAM_RADIO_CARGA_JUGADOR or 3
    self.radioMantenerJugador = GameConfig.STREAM_RADIO_MANTENER_JUGADOR or 5
    self.cooldownDespawn = GameConfig.STREAM_COOLDOWN_DESPAWN or 3.0
    return (self :: any) :: ActiveRadiusStreamerType
end

function ActiveRadiusStreamer:reiniciar()
    self.outsideKeepSince = {}
end

function ActiveRadiusStreamer:calcularConjuntos(
    mapa: MapGraph.MapGraphType,
    playerRooms: { string },
    cameraRooms: { string },
    animatronicRooms: { string }
): ({ [string]: boolean }, { [string]: boolean })
    local loadSet: { [string]: boolean } = { Oficina = true }
    local keepSet: { [string]: boolean } = { Oficina = true }

    if #playerRooms > 0 then
        expandirDesdeFuentesBFS(mapa, playerRooms, self.radioCargaJugador, loadSet)
        expandirDesdeFuentesBFS(mapa, playerRooms, self.radioMantenerJugador, keepSet)
    end
    if #cameraRooms > 0 then
        expandirDesdeFuentesBFS(mapa, cameraRooms, 1, loadSet)
        expandirDesdeFuentesBFS(mapa, cameraRooms, 2, keepSet)
    end
    if #animatronicRooms > 0 then
        expandirDesdeFuentesBFS(mapa, animatronicRooms, 1, loadSet)
        expandirDesdeFuentesBFS(mapa, animatronicRooms, 2, keepSet)
    end

    return loadSet, keepSet
end

function ActiveRadiusStreamer:sincronizar(
    layout: ProceduralMapGenerator.GeneratedMapLayout,
    mapa: MapGraph.MapGraphType,
    playerRooms: { string },
    cameraRooms: { string },
    animatronicRooms: { string },
    dt: number
)
    local loadSet, keepSet = self:calcularConjuntos(mapa, playerRooms, cameraRooms, animatronicRooms)

    -- 1. Instanciar las salas que entran en el radio de carga
    for roomId in pairs(loadSet) do
        self.outsideKeepSince[roomId] = nil
        if not Map3DSpawner.estaSalaInstanciada(roomId) then
            local mod = layout.modulesById[roomId]
            if mod then
                Map3DSpawner.instanciarSala3D(mod, layout)
            end
        end
    end

    -- 2. Histéresis de descarga para salas actualmente instanciadas
    local stepDt = math.max(0, dt)
    for _, roomId in ipairs(Map3DSpawner.obtenerSalasInstanciadas()) do
        if roomId == "Oficina" or keepSet[roomId] then
            self.outsideKeepSince[roomId] = nil
        else
            local elapsed = (self.outsideKeepSince[roomId] or 0) + stepDt
            self.outsideKeepSince[roomId] = elapsed
            if elapsed >= self.cooldownDespawn then
                self.outsideKeepSince[roomId] = nil
                Map3DSpawner.desinstanciarSala3D(roomId)
            end
        end
    end
end

return ActiveRadiusStreamer
