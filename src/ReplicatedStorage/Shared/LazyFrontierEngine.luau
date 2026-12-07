--!strict
--[[
    LazyFrontierEngine.luau
    Ubicación: ReplicatedStorage.Shared.LazyFrontierEngine
    Propósito:
    Expansión perezosa de frontera (Lazy Frontier) sobre el grafo espacial del mapa.
    Mantiene un SpatialHash2D en O(1) para validar colisiones 3D AABB y expande
    conectores libres cercanos a los jugadores (radio BFS R), cerrando ciclos
    automáticos cuando conectores opuestos quedan alineados cara a cara.
]]

local RoomPrefabCatalog = require(script.Parent:WaitForChild("RoomPrefabCatalog"))
local ProceduralMapGenerator = require(script.Parent:WaitForChild("ProceduralMapGenerator"))
local SpatialHash2D = require(script.Parent:WaitForChild("SpatialHash2D"))

export type FrontierDelta = {
    addedModules: { ProceduralMapGenerator.PlacedModule },
    addedConnections: { ProceduralMapGenerator.MapConnection },
    updatedRoomIds: { string },
}

export type LazyFrontierEngineType = {
    layout: ProceduralMapGenerator.GeneratedMapLayout,
    spatialHash: SpatialHash2D.SpatialHash2DType,
    adj: { [string]: { string } },
    usedConnectors: { [string]: boolean },
    exhaustedConnectors: { [string]: boolean },
    nextIndex: number,
    stepCounter: number,
    reconstruirIndices: (self: LazyFrontierEngineType, layout: ProceduralMapGenerator.GeneratedMapLayout) -> (),
    expandirAlrededorDeSalas: (
        self: LazyFrontierEngineType,
        anchorRoomIds: { string },
        bfsRadius: number?,
        maxNewModules: number?
    ) -> FrontierDelta?,
}

local LazyFrontierEngine = {}
LazyFrontierEngine.__index = LazyFrontierEngine

local OPPOSITE_DIR = RoomPrefabCatalog.OPPOSITE_DIR

local CORRIDOR_PREFABS = {
    "PasilloEntrada_Extraido",
    "PasilloSafeRoom_Extraido",
    "PasilloBanos_Extraido",
    "EntradaRecepcion_Extraida",
    "PasilloOeste_Extraido",
    "PasilloEste_Extraido",
}

local ROOM_PREFABS = {
    "Comedor_Extraido",
    "Backstage_Extraido",
    "BanoHombres_Extraido",
    "BanoMujeres_Extraido",
    "Closet_Extraido",
    "Cocina_Extraida",
    "OficinaGerente_Extraida",
    "PartsAndService_Extraido",
    "ZonaCarga_Extraida",
    "ZonaPeluches_Extraida",
}

local function shuffleInPlace<T>(arr: { T }, rng: Random)
    for i = #arr, 2, -1 do
        local j = rng:NextInteger(1, i)
        arr[i], arr[j] = arr[j], arr[i]
    end
end

local function conectoresSonCompatibles(wA: number, wB: number): boolean
    if wA > 8.0 or wB > 8.0 then
        return math.abs(wA - wB) <= 1.2
    end
    return math.abs(wA - wB) <= 2.6
end

local function connKey(roomId: string, conName: string): string
    return roomId .. ":" .. conName
end

function LazyFrontierEngine.new(initialLayout: ProceduralMapGenerator.GeneratedMapLayout): LazyFrontierEngineType
    local self = setmetatable({}, LazyFrontierEngine)
    self.spatialHash = SpatialHash2D.new(40)
    self.adj = {}
    self.usedConnectors = {}
    self.exhaustedConnectors = {}
    self.nextIndex = 1
    self.stepCounter = 0
    self:reconstruirIndices(initialLayout)
    return (self :: any) :: LazyFrontierEngineType
end

function LazyFrontierEngine:reconstruirIndices(layout: ProceduralMapGenerator.GeneratedMapLayout)
    self.layout = layout
    self.spatialHash:limpiar()
    self.adj = {}
    self.usedConnectors = {}
    self.exhaustedConnectors = {}
    self.nextIndex = #layout.modules + 1
    self.stepCounter = 0

    for _, mod in ipairs(layout.modules) do
        self.adj[mod.id] = {}
        local boxes = mod.floorRects3D or { mod.floorRect3D }
        self.spatialHash:insertarModulo(mod.id, boxes)
    end

    for _, conn in ipairs(layout.connections) do
        self.usedConnectors[connKey(conn.a, conn.conNameA)] = true
        self.usedConnectors[connKey(conn.b, conn.conNameB)] = true
        if self.adj[conn.a] and self.adj[conn.b] then
            if not table.find(self.adj[conn.a], conn.b) then
                table.insert(self.adj[conn.a], conn.b)
            end
            if not table.find(self.adj[conn.b], conn.a) then
                table.insert(self.adj[conn.b], conn.a)
            end
        end
    end
end

function LazyFrontierEngine:_recolectarSalasEnRadio(anchorRoomIds: { string }, bfsRadius: number): { string }
    local dist: { [string]: number } = {}
    local cola: { string } = {}
    for _, roomId in ipairs(anchorRoomIds) do
        if self.adj[roomId] and dist[roomId] == nil then
            dist[roomId] = 0
            table.insert(cola, roomId)
        end
    end

    local head = 1
    while head <= #cola do
        local u = cola[head]
        head += 1
        local du = dist[u]
        if du < bfsRadius then
            for _, v in ipairs(self.adj[u] or {}) do
                if dist[v] == nil then
                    dist[v] = du + 1
                    table.insert(cola, v)
                end
            end
        end
    end

    return cola
end

function LazyFrontierEngine:_buscarConexionesReciprocasParaModulo(
    newMod: ProceduralMapGenerator.PlacedModule,
    excludeKey: string,
    toleranceStuds: number
): ({ ProceduralMapGenerator.MapConnection }, { [string]: boolean })
    local extraConns: { ProceduralMapGenerator.MapConnection } = {}
    local partners: { [string]: boolean } = {}
    local newCons = RoomPrefabCatalog.obtenerConectoresMundiales(newMod.prefabId, newMod.worldPos, newMod.rot)
    local newBoxes = newMod.floorRects3D or { newMod.floorRect3D }

    local candidateIds = self.spatialHash:obtenerCandidatos(newBoxes, 3.0)
    for candId in pairs(candidateIds) do
        if candId ~= newMod.id and candId ~= "Oficina" then
            local candMod = self.layout.modulesById[candId]
            if candMod then
                local candCons = RoomPrefabCatalog.obtenerConectoresMundiales(candMod.prefabId, candMod.worldPos, candMod.rot)
                for _, cA in ipairs(newCons) do
                    local keyA = connKey(newMod.id, cA.name)
                    if keyA ~= excludeKey and not self.usedConnectors[keyA] then
                        for _, cB in ipairs(candCons) do
                            local keyB = connKey(candMod.id, cB.name)
                            if not self.usedConnectors[keyB] and cB.dir == OPPOSITE_DIR[cA.dir] then
                                local dx = math.abs(cA.worldX - cB.worldX)
                                local dz = math.abs(cA.worldZ - cB.worldZ)
                                if dx <= toleranceStuds and dz <= toleranceStuds and conectoresSonCompatibles(cA.width, cB.width) then
                                    partners[candId] = true
                                    table.insert(extraConns, {
                                        a = newMod.id,
                                        b = candMod.id,
                                        dirA = cA.dir,
                                        dirB = cB.dir,
                                        conNameA = cA.name,
                                        conNameB = cB.name,
                                        doorPos3D = {
                                            x = (cA.worldX + cB.worldX) * 0.5,
                                            z = (cA.worldZ + cB.worldZ) * 0.5,
                                        },
                                        ladoSeguridad = nil,
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return extraConns, partners
end

function LazyFrontierEngine:_reconstruirEstadosConectores(touchedIds: { [string]: boolean })
    for roomId in pairs(touchedIds) do
        local mod = self.layout.modulesById[roomId]
        if mod then
            mod.connectedConnectors = {}
            mod.pluggedConnectors = {}
        end
    end

    for _, conn in ipairs(self.layout.connections) do
        if touchedIds[conn.a] then
            local mA = self.layout.modulesById[conn.a]
            if mA then
                mA.connectedConnectors[conn.conNameA] = conn.b
            end
        end
        if touchedIds[conn.b] then
            local mB = self.layout.modulesById[conn.b]
            if mB then
                mB.connectedConnectors[conn.conNameB] = conn.a
            end
        end
    end

    -- Reconstruir wallPlugs manteniendo los no tocados y regenerando los tocados
    local nuevosPlugs: { ProceduralMapGenerator.WallPlugEntry } = {}
    for _, wp in ipairs(self.layout.wallPlugs) do
        if not touchedIds[wp.roomId] then
            table.insert(nuevosPlugs, wp)
        end
    end
    for roomId in pairs(touchedIds) do
        local mod = self.layout.modulesById[roomId]
        if mod then
            local worldCons = RoomPrefabCatalog.obtenerConectoresMundiales(mod.prefabId, mod.worldPos, mod.rot)
            for _, con in ipairs(worldCons) do
                if not mod.connectedConnectors[con.name] then
                    mod.pluggedConnectors[con.name] = true
                    table.insert(nuevosPlugs, {
                        roomId = mod.id,
                        conName = con.name,
                        dir = con.dir,
                        pos3D = { x = con.worldX, y = con.worldY, z = con.worldZ },
                    })
                end
            end
        end
    end
    self.layout.wallPlugs = nuevosPlugs
end

function LazyFrontierEngine:_intentarExpandirSlot(
    parentMod: ProceduralMapGenerator.PlacedModule,
    slotCon: RoomPrefabCatalog.WorldConnector,
    rng: Random
): (ProceduralMapGenerator.PlacedModule?, { ProceduralMapGenerator.MapConnection }, { [string]: boolean })
    local prefabPool = {}
    if parentMod.esPasillo then
        for _, p in ipairs(ROOM_PREFABS) do table.insert(prefabPool, p) end
        shuffleInPlace(prefabPool, rng)
        local extraCorridors = table.clone(CORRIDOR_PREFABS)
        shuffleInPlace(extraCorridors, rng)
        for i = 1, math.min(3, #extraCorridors) do
            table.insert(prefabPool, extraCorridors[i])
        end
    else
        for _, p in ipairs(CORRIDOR_PREFABS) do table.insert(prefabPool, p) end
        shuffleInPlace(prefabPool, rng)
        local extraRooms = table.clone(ROOM_PREFABS)
        shuffleInPlace(extraRooms, rng)
        for i = 1, math.min(4, #extraRooms) do
            table.insert(prefabPool, extraRooms[i])
        end
    end

    local rots = { 0, 1, 2, 3 }
    shuffleInPlace(rots, rng)

    for _, prefabId in ipairs(prefabPool) do
        local spec = RoomPrefabCatalog.PREFABS[prefabId]
        if spec then
            local conIndices = {}
            for i = 1, #spec.connectors do
                table.insert(conIndices, i)
            end
            shuffleInPlace(conIndices, rng)

            for _, rot in ipairs(rots) do
                for _, idx in ipairs(conIndices) do
                    local conSpec = spec.connectors[idx]
                    local dirRot = RoomPrefabCatalog.rotarDireccion(conSpec.side, rot)
                    if dirRot == OPPOSITE_DIR[slotCon.dir] and conectoresSonCompatibles(slotCon.width, conSpec.width) then
                        local rx, rz = RoomPrefabCatalog.rotarVectorXZ(conSpec.relX, conSpec.relZ, rot)
                        local candPos = {
                            x = slotCon.worldX - rx,
                            y = spec.origPPY,
                            z = slotCon.worldZ - rz,
                        }
                        local candBoxes = RoomPrefabCatalog.obtenerFloorBoxesMundiales(prefabId, candPos, rot)
                        local tempId = string.format("Sec%d_%s", self.nextIndex, spec.canonicalRoomId)
                        local tempMod: ProceduralMapGenerator.PlacedModule = {
                            id = tempId,
                            prefabId = prefabId,
                            nombreVisible = string.format("%s #%d", spec.nombreVisible, self.nextIndex),
                            esPasillo = spec.esPasillo,
                            rot = rot % 4,
                            worldPos = candPos,
                            floorRect3D = RoomPrefabCatalog.obtenerFloorBoxMundial(prefabId, candPos, rot),
                            floorRects3D = candBoxes,
                            connectedConnectors = {},
                            pluggedConnectors = {},
                        }

                        local primaryConnKey = connKey(tempId, conSpec.name)
                        local extraConns, loopPartners = self:_buscarConexionesReciprocasParaModulo(tempMod, primaryConnKey, 0.5)
                        local partners = table.clone(loopPartners)
                        partners[parentMod.id] = true

                        if not self.spatialHash:hayColisionAABB(candBoxes, partners, 2.2) then
                            self.nextIndex += 1
                            local connsList: { ProceduralMapGenerator.MapConnection } = {
                                {
                                    a = parentMod.id,
                                    b = tempMod.id,
                                    dirA = slotCon.dir,
                                    dirB = dirRot,
                                    conNameA = slotCon.name,
                                    conNameB = conSpec.name,
                                    doorPos3D = { x = slotCon.worldX, z = slotCon.worldZ },
                                    ladoSeguridad = nil,
                                },
                            }
                            for _, ec in ipairs(extraConns) do
                                table.insert(connsList, ec)
                            end
                            local touched: { [string]: boolean } = {
                                [parentMod.id] = true,
                                [tempMod.id] = true,
                            }
                            for pId in pairs(loopPartners) do
                                touched[pId] = true
                            end
                            return tempMod, connsList, touched
                        end
                    end
                end
            end
        end
    end

    return nil, {}, {}
end

function LazyFrontierEngine:expandirAlrededorDeSalas(
    anchorRoomIds: { string },
    bfsRadius: number?,
    maxNewModules: number?
): FrontierDelta?
    local radio = math.max(0, bfsRadius or 2)
    local limite = math.max(1, maxNewModules or 6)
    self.stepCounter += 1
    local rng = Random.new(self.layout.seed * 31 + self.stepCounter)

    local addedModules: { ProceduralMapGenerator.PlacedModule } = {}
    local addedConnections: { ProceduralMapGenerator.MapConnection } = {}
    local touchedAll: { [string]: boolean } = {}

    local salasOrdenadas = self:_recolectarSalasEnRadio(anchorRoomIds, radio)
    for _, roomId in ipairs(salasOrdenadas) do
        if #addedModules >= limite then
            break
        end
        if roomId ~= "Oficina" then
            local mod = self.layout.modulesById[roomId]
            if mod then
                local worldCons = RoomPrefabCatalog.obtenerConectoresMundiales(mod.prefabId, mod.worldPos, mod.rot)
                shuffleInPlace(worldCons, rng)
                for _, con in ipairs(worldCons) do
                    if #addedModules >= limite then
                        break
                    end
                    local sKey = connKey(mod.id, con.name)
                    if not self.usedConnectors[sKey] and not self.exhaustedConnectors[sKey] then
                        local newMod, newConns, touched = self:_intentarExpandirSlot(mod, con, rng)
                        if newMod then
                            table.insert(self.layout.modules, newMod)
                            self.layout.modulesById[newMod.id] = newMod
                            self.adj[newMod.id] = {}
                            self.spatialHash:insertarModulo(newMod.id, newMod.floorRects3D or { newMod.floorRect3D })

                            table.insert(addedModules, newMod)
                            for _, c in ipairs(newConns) do
                                table.insert(self.layout.connections, c)
                                table.insert(addedConnections, c)
                                self.usedConnectors[connKey(c.a, c.conNameA)] = true
                                self.usedConnectors[connKey(c.b, c.conNameB)] = true
                                if not table.find(self.adj[c.a], c.b) then
                                    table.insert(self.adj[c.a], c.b)
                                end
                                if not table.find(self.adj[c.b], c.a) then
                                    table.insert(self.adj[c.b], c.a)
                                end
                            end
                            for tId in pairs(touched) do
                                touchedAll[tId] = true
                            end
                        else
                            self.exhaustedConnectors[sKey] = true
                        end
                    end
                end
            end
        end
    end

    if #addedModules == 0 and #addedConnections == 0 then
        return nil
    end

    self:_reconstruirEstadosConectores(touchedAll)
    self.layout.stats.totalModules = #self.layout.modules
    self.layout.stats.totalConnections = #self.layout.connections
    self.layout.stats.totalWallPlugs = #self.layout.wallPlugs

    local updatedRoomIds: { string } = {}
    for tId in pairs(touchedAll) do
        table.insert(updatedRoomIds, tId)
    end

    return {
        addedModules = addedModules,
        addedConnections = addedConnections,
        updatedRoomIds = updatedRoomIds,
    }
end

return LazyFrontierEngine
