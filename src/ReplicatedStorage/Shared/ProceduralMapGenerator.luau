--!strict
--[[
    ProceduralMapGenerator.luau
    Ubicación: ReplicatedStorage.Shared.ProceduralMapGenerator
    Propósito:
    Generador espacial 3D + 2D estilo R.E.P.O. / Lethal Company sobre los 20 prefabs
    reales extraídos en ServerStorage.RoomPrefabs (RoomPrefabCatalog):
    1. generarPizzeriaCanonica(): Capa de prueba / comparación que ensambla los 20
       prefabs conectándose por sus Conector (0.00 studs de error) exactamente
       sobre las coordenadas de FreddyFazbearPizza.
    2. generar(seed, numModulosObjetivo): Generación espontánea tipo R.E.P.O. en 3D
       con rotación (0/90/180/270°), encaje por conectores compatibles, chequeo de
       colisiones AABB 3D, preservación de ciclos (>=2), salas obligatorias para
       animatrónicos, FuenteEnergia a distancia BFS >= 3 y sellado de huecos.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RoomPrefabCatalog = require(script.Parent:WaitForChild("RoomPrefabCatalog"))

export type Direction = RoomPrefabCatalog.Direction
export type FloorBox = RoomPrefabCatalog.FloorBox

export type PlacedModule = {
    id: string,
    prefabId: string,
    nombreVisible: string,
    esPasillo: boolean,
    rot: number,
    worldPos: { x: number, y: number, z: number },
    floorRect3D: FloorBox,
    floorRects3D: { FloorBox }?,
    connectedConnectors: { [string]: string },
    pluggedConnectors: { [string]: boolean },
}

export type MapConnection = {
    a: string,
    b: string,
    dirA: Direction,
    dirB: Direction,
    conNameA: string,
    conNameB: string,
    doorPos3D: { x: number, z: number },
    ladoSeguridad: ("Izquierda" | "Derecha" | "Norte")?,
}

export type WallPlugEntry = {
    roomId: string,
    conName: string,
    dir: Direction,
    pos3D: { x: number, y: number, z: number },
}

export type GeneratedMapLayout = {
    seed: number,
    modo: "CANONICO" | "REPO_3D",
    modules: { PlacedModule },
    modulesById: { [string]: PlacedModule },
    connections: { MapConnection },
    wallPlugs: { WallPlugEntry },
    stats: {
        totalModules: number,
        totalConnections: number,
        cyclesCount: number,
        fuenteDistancia: number,
        fuenteGrado: number,
        totalWallPlugs: number,
    },
}

local ProceduralMapGenerator = {}

local OPPOSITE_DIR = RoomPrefabCatalog.OPPOSITE_DIR
local OFFICE_ORIGIN = { x = -20.00, y = 9.54, z = 577.00 }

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

local function aabbGap2D(a: FloorBox, b: FloorBox): (number, number)
    local ox = math.min(a.maxX, b.maxX) - math.max(a.minX, b.minX)
    local oz = math.min(a.maxZ, b.maxZ) - math.max(a.minZ, b.minZ)
    return ox, oz
end

local function hayColisionAABB(
    modules: { PlacedModule },
    candBoxes: { FloorBox },
    connectedPartnerIds: { [string]: boolean },
    unconnectedMinGap: number
): boolean
    for _, mod in ipairs(modules) do
        local modBoxes = mod.floorRects3D or { mod.floorRect3D }
        -- Módulos conectados comparten muro de 1.5 studs (gap >= 1.35); no conectados exigen margen mayor
        local minGap = if connectedPartnerIds[mod.id] then 1.35 else unconnectedMinGap
        for _, cBox in ipairs(candBoxes) do
            for _, mBox in ipairs(modBoxes) do
                local ox, oz = aabbGap2D(cBox, mBox)
                if ox > -minGap and oz > -minGap then
                    return true
                end
            end
        end
    end
    return false
end

local function construirLayoutFinal(
    seed: number,
    modo: "CANONICO" | "REPO_3D",
    modules: { PlacedModule },
    modulesById: { [string]: PlacedModule },
    connections: { MapConnection }
): (GeneratedMapLayout, { [string]: number })
    -- Limpiar estados de conectores y reconstruir desde connections
    for _, mod in ipairs(modules) do
        mod.connectedConnectors = {}
        mod.pluggedConnectors = {}
    end

    local adj: { [string]: { string } } = {}
    local grado: { [string]: number } = {}
    for _, mod in ipairs(modules) do
        adj[mod.id] = {}
        grado[mod.id] = 0
    end

    for _, conn in ipairs(connections) do
        local mA = modulesById[conn.a]
        local mB = modulesById[conn.b]
        if mA and mB then
            mA.connectedConnectors[conn.conNameA] = mB.id
            mB.connectedConnectors[conn.conNameB] = mA.id
            if not table.find(adj[conn.a], conn.b) then
                table.insert(adj[conn.a], conn.b)
                table.insert(adj[conn.b], conn.a)
                grado[conn.a] += 1
                grado[conn.b] += 1
            end
        end
    end

    -- BFS desde Oficina
    local dist: { [string]: number } = {}
    if modulesById["Oficina"] then
        dist["Oficina"] = 0
        local q = { "Oficina" }
        local head = 1
        while head <= #q do
            local u = q[head]
            head += 1
            for _, v in ipairs(adj[u] or {}) do
                if dist[v] == nil then
                    dist[v] = dist[u] + 1
                    table.insert(q, v)
                end
            end
        end
    end

    -- Componentes conectados para cálculo exacto de ciclos (E - V + C)
    local visitado: { [string]: boolean } = {}
    local componentes = 0
    for _, mod in ipairs(modules) do
        if not visitado[mod.id] then
            componentes += 1
            visitado[mod.id] = true
            local q = { mod.id }
            local head = 1
            while head <= #q do
                local u = q[head]
                head += 1
                for _, v in ipairs(adj[u] or {}) do
                    if not visitado[v] then
                        visitado[v] = true
                        table.insert(q, v)
                    end
                end
            end
        end
    end

    -- Recolectar conectores no conectados como WallPlugs
    local wallPlugs: { WallPlugEntry } = {}
    for _, mod in ipairs(modules) do
        local worldCons = RoomPrefabCatalog.obtenerConectoresMundiales(mod.prefabId, mod.worldPos, mod.rot)
        for _, con in ipairs(worldCons) do
            if not mod.connectedConnectors[con.name] then
                mod.pluggedConnectors[con.name] = true
                table.insert(wallPlugs, {
                    roomId = mod.id,
                    conName = con.name,
                    dir = con.dir,
                    pos3D = { x = con.worldX, y = con.worldY, z = con.worldZ },
                })
            end
        end
    end

    local cyclesCount = math.max(0, #connections - #modules + componentes)
    local fuenteDist = dist["FuenteEnergia"] or 0
    local fuenteGrado = grado["FuenteEnergia"] or 0

    local layout: GeneratedMapLayout = {
        seed = seed,
        modo = modo,
        modules = modules,
        modulesById = modulesById,
        connections = connections,
        wallPlugs = wallPlugs,
        stats = {
            totalModules = #modules,
            totalConnections = #connections,
            cyclesCount = cyclesCount,
            fuenteDistancia = fuenteDist,
            fuenteGrado = fuenteGrado,
            totalWallPlugs = #wallPlugs,
        },
    }

    return layout, dist
end

local function registrarModulo(
    modules: { PlacedModule },
    modulesById: { [string]: PlacedModule },
    id: string,
    prefabId: string,
    worldPos: { x: number, y: number, z: number },
    rot: number,
    nombreVisibleOverride: string?
): PlacedModule
    local spec = RoomPrefabCatalog.PREFABS[prefabId]
    assert(spec, "Prefab faltante: " .. tostring(prefabId))
    local mod: PlacedModule = {
        id = id,
        prefabId = prefabId,
        nombreVisible = nombreVisibleOverride or spec.nombreVisible,
        esPasillo = spec.esPasillo,
        rot = rot % 4,
        worldPos = { x = worldPos.x, y = worldPos.y, z = worldPos.z },
        floorRect3D = RoomPrefabCatalog.obtenerFloorBoxMundial(prefabId, worldPos, rot),
        floorRects3D = RoomPrefabCatalog.obtenerFloorBoxesMundiales(prefabId, worldPos, rot),
        connectedConnectors = {},
        pluggedConnectors = {},
    }
    table.insert(modules, mod)
    modulesById[id] = mod
    return mod
end

local function determinarLadoSeguridad(modA: PlacedModule, dirA: Direction, modB: PlacedModule, dirB: Direction): ("Izquierda" | "Derecha" | "Norte")?
    if modA.id == "Oficina" then
        if dirA == "Oeste" then return "Izquierda" end
        if dirA == "Este" then return "Derecha" end
        if dirA == "Norte" then return "Norte" end
    elseif modB.id == "Oficina" then
        if dirB == "Oeste" then return "Izquierda" end
        if dirB == "Este" then return "Derecha" end
        if dirB == "Norte" then return "Norte" end
    end
    return nil
end

local function emparejarConectoresReciprocos(
    modules: { PlacedModule },
    toleranceStuds: number
): { MapConnection }
    local connections: { MapConnection } = {}
    local seenPairs: { [string]: boolean } = {}

    for i = 1, #modules do
        local mA = modules[i]
        local consA = RoomPrefabCatalog.obtenerConectoresMundiales(mA.prefabId, mA.worldPos, mA.rot)
        for j = i + 1, #modules do
            local mB = modules[j]
            local consB = RoomPrefabCatalog.obtenerConectoresMundiales(mB.prefabId, mB.worldPos, mB.rot)
            for _, cA in ipairs(consA) do
                for _, cB in ipairs(consB) do
                    if cB.dir == OPPOSITE_DIR[cA.dir] then
                        local dx = math.abs(cA.worldX - cB.worldX)
                        local dz = math.abs(cA.worldZ - cB.worldZ)
                        if dx <= toleranceStuds and dz <= toleranceStuds then
                            local keyA = mA.id .. ":" .. cA.name
                            local keyB = mB.id .. ":" .. cB.name
                            if not seenPairs[keyA] and not seenPairs[keyB] then
                                seenPairs[keyA] = true
                                seenPairs[keyB] = true
                                local lado = determinarLadoSeguridad(mA, cA.dir, mB, cB.dir)
                                table.insert(connections, {
                                    a = mA.id,
                                    b = mB.id,
                                    dirA = cA.dir,
                                    dirB = cB.dir,
                                    conNameA = cA.name,
                                    conNameB = cB.name,
                                    doorPos3D = {
                                        x = (cA.worldX + cB.worldX) * 0.5,
                                        z = (cA.worldZ + cB.worldZ) * 0.5,
                                    },
                                    ladoSeguridad = lado,
                                })
                            end
                        end
                    end
                end
            end
        end
    end

    return connections
end

--==============================================================================
-- 1. CAPA CANÓNICA DE COMPARACIÓN (20 Prefabs ensamblados por Conectores)
--==============================================================================
function ProceduralMapGenerator.generarPizzeriaCanonica(): GeneratedMapLayout
    local modules: { PlacedModule } = {}
    local modulesById: { [string]: PlacedModule } = {}
    local placedByPrefab: { [string]: PlacedModule } = {}

    local function placeByPrefab(prefabId: string, worldPos: { x: number, y: number, z: number }): PlacedModule
        local spec = RoomPrefabCatalog.PREFABS[prefabId]
        local mod = registrarModulo(modules, modulesById, spec.canonicalRoomId, prefabId, worldPos, 0)
        placedByPrefab[prefabId] = mod
        return mod
    end

    local rootMod = placeByPrefab("Oficina_Extraida", OFFICE_ORIGIN)
    local queue: { PlacedModule } = { rootMod }
    local head = 1

    while head <= #queue do
        local cur = queue[head]
        head += 1
        local curCons = RoomPrefabCatalog.obtenerConectoresMundiales(cur.prefabId, cur.worldPos, cur.rot)
        for _, conA in ipairs(curCons) do
            local tgtPrefab = conA.targetModel
            if tgtPrefab and RoomPrefabCatalog.PREFABS[tgtPrefab] and not placedByPrefab[tgtPrefab] then
                local tgtSpec = RoomPrefabCatalog.PREFABS[tgtPrefab]
                local tgtCons = RoomPrefabCatalog.obtenerConectoresMundiales(tgtPrefab, { x = 0, y = tgtSpec.origPPY, z = 0 }, 0)
                local recipCon = nil
                for _, cB in ipairs(tgtCons) do
                    if cB.dir == OPPOSITE_DIR[conA.dir] and cB.targetModel == cur.prefabId then
                        recipCon = cB
                        break
                    end
                end
                if recipCon then
                    local nextWorldPos = {
                        x = conA.worldX - recipCon.relX,
                        y = tgtSpec.origPPY,
                        z = conA.worldZ - recipCon.relZ,
                    }
                    local nxtMod = placeByPrefab(tgtPrefab, nextWorldPos)
                    table.insert(queue, nxtMod)
                end
            end
        end
    end

    local connections = emparejarConectoresReciprocos(modules, 0.5)
    local layout = construirLayoutFinal(0, "CANONICO", modules, modulesById, connections)
    return layout
end

--==============================================================================
-- 2. GENERADOR ESPONTÁNEO TIPO R.E.P.O. EN 3D + 2D
--==============================================================================
type OpenSlot = {
    mod: PlacedModule,
    con: RoomPrefabCatalog.WorldConnector,
}

local function obtenerSlotsLibres(modules: { PlacedModule }, connections: { MapConnection }): { OpenSlot }
    local used: { [string]: boolean } = {}
    for _, c in ipairs(connections) do
        used[c.a .. ":" .. c.conNameA] = true
        used[c.b .. ":" .. c.conNameB] = true
    end

    local slots: { OpenSlot } = {}
    for _, mod in ipairs(modules) do
        local worldCons = RoomPrefabCatalog.obtenerConectoresMundiales(mod.prefabId, mod.worldPos, mod.rot)
        for _, con in ipairs(worldCons) do
            if not used[mod.id .. ":" .. con.name] then
                table.insert(slots, { mod = mod, con = con })
            end
        end
    end
    return slots
end

local function intentarEncajarEnSlot(
    modules: { PlacedModule },
    modulesById: { [string]: PlacedModule },
    connections: { MapConnection },
    slot: OpenSlot,
    roomId: string,
    prefabId: string,
    rng: Random,
    nombreVisibleOverride: string?,
    unconnectedMinGap: number
): PlacedModule?
    local spec = RoomPrefabCatalog.PREFABS[prefabId]
    if not spec then
        return nil
    end

    local rots = { 0, 1, 2, 3 }
    shuffleInPlace(rots, rng)

    local conIndices = {}
    for idx = 1, #spec.connectors do
        table.insert(conIndices, idx)
    end
    shuffleInPlace(conIndices, rng)

    for _, rot in ipairs(rots) do
        for _, idx in ipairs(conIndices) do
            local conSpec = spec.connectors[idx]
            local dirRot = RoomPrefabCatalog.rotarDireccion(conSpec.side, rot)
            if dirRot == OPPOSITE_DIR[slot.con.dir] and conectoresSonCompatibles(slot.con.width, conSpec.width) then
                local rx, rz = RoomPrefabCatalog.rotarVectorXZ(conSpec.relX, conSpec.relZ, rot)
                local candPos = {
                    x = slot.con.worldX - rx,
                    y = spec.origPPY,
                    z = slot.con.worldZ - rz,
                }
                local candBoxes = RoomPrefabCatalog.obtenerFloorBoxesMundiales(prefabId, candPos, rot)
                local partners = { [slot.mod.id] = true }
                if not hayColisionAABB(modules, candBoxes, partners, unconnectedMinGap) then
                    local newMod = registrarModulo(modules, modulesById, roomId, prefabId, candPos, rot, nombreVisibleOverride)
                    local lado = determinarLadoSeguridad(slot.mod, slot.con.dir, newMod, dirRot)
                    table.insert(connections, {
                        a = slot.mod.id,
                        b = newMod.id,
                        dirA = slot.con.dir,
                        dirB = dirRot,
                        conNameA = slot.con.name,
                        conNameB = conSpec.name,
                        doorPos3D = { x = slot.con.worldX, z = slot.con.worldZ },
                        ladoSeguridad = lado,
                    })
                    return newMod
                end
            end
        end
    end

    return nil
end

local function calcularDistanciasLocales(modules: { PlacedModule }, connections: { MapConnection }): { [string]: number }
    local adj: { [string]: { string } } = {}
    for _, m in ipairs(modules) do
        adj[m.id] = {}
    end
    for _, c in ipairs(connections) do
        if adj[c.a] and adj[c.b] then
            table.insert(adj[c.a], c.b)
            table.insert(adj[c.b], c.a)
        end
    end
    local dist: { [string]: number } = {}
    if adj["Oficina"] then
        dist["Oficina"] = 0
        local q = { "Oficina" }
        local head = 1
        while head <= #q do
            local u = q[head]
            head += 1
            for _, v in ipairs(adj[u]) do
                if dist[v] == nil then
                    dist[v] = dist[u] + 1
                    table.insert(q, v)
                end
            end
        end
    end
    return dist
end

local function intentarGenerarRepoUnIntento(seed: number, objetivo: number): GeneratedMapLayout?
    local rng = Random.new(seed)
    local modules: { PlacedModule } = {}
    local modulesById: { [string]: PlacedModule } = {}
    local connections: { MapConnection } = {}

    -- Fase 1: Ancla Oficina en coordenadas base y Loop #1 (PasilloIzquierdo <-> Comedor <-> PasilloDerecho)
    local oficina = registrarModulo(modules, modulesById, "Oficina", "Oficina_Extraida", OFFICE_ORIGIN, 0)
    local pasilloIzq = registrarModulo(modules, modulesById, "PasilloIzquierdo", "PasilloOeste_Extraido", { x = -30.50, y = 9.54, z = 561.75 }, 0)
    local pasilloDer = registrarModulo(modules, modulesById, "PasilloDerecho", "PasilloEste_Extraido", { x = -9.50, y = 9.54, z = 561.75 }, 0)
    local comedor = registrarModulo(modules, modulesById, "Comedor", "Comedor_Extraido", { x = -20.00, y = 9.47, z = 517.50 }, 0)

    local function addExactConn(mA: PlacedModule, conA: string, dirA: Direction, mB: PlacedModule, conB: string, dirB: Direction, px: number, pz: number, lado: ("Izquierda" | "Derecha" | "Norte")?)
        table.insert(connections, {
            a = mA.id,
            b = mB.id,
            dirA = dirA,
            dirB = dirB,
            conNameA = conA,
            conNameB = conB,
            doorPos3D = { x = px, z = pz },
            ladoSeguridad = lado,
        })
    end

    addExactConn(oficina, "Con_Oeste_PasilloOeste", "Oeste", pasilloIzq, "Con_Este_Oficina", "Este", -25.25, 579.50, "Izquierda")
    addExactConn(oficina, "Con_Este_PasilloEste", "Este", pasilloDer, "Con_Oeste_Oficina", "Oeste", -14.75, 579.50, "Derecha")
    addExactConn(pasilloIzq, "Con_Norte_Comedor", "Norte", comedor, "Con_Sur_PasilloOeste", "Sur", -30.50, 540.75, nil)
    addExactConn(pasilloDer, "Con_Norte_Comedor", "Norte", comedor, "Con_Sur_PasilloEste", "Sur", -9.50, 540.75, nil)

    -- Fase 2: Bucle secundario de servicio (Ciclo #2) en esquina NE o ala variable
    local entrada = registrarModulo(modules, modulesById, "EntradaRecepcion", "EntradaRecepcion_Extraida", { x = 3.25, y = 9.54, z = 478.50 }, 0)
    local pasSafe = registrarModulo(modules, modulesById, "PasilloSafeRoom", "PasilloSafeRoom_Extraido", { x = 20.70, y = 9.54, z = 487.40 }, 0)
    local pasBanos = registrarModulo(modules, modulesById, "PasilloBanos", "PasilloBanos_Extraido", { x = 15.88, y = 9.54, z = 515.00 }, 0)

    addExactConn(comedor, "Con_Norte_Entrada", "Norte", entrada, "Con_Sur_Comedor", "Sur", 3.50, 491.25, nil)
    addExactConn(entrada, "Con_Este_PasilloSafeRoom", "Este", pasSafe, "Con_Oeste_Recepcion", "Oeste", 11.25, 485.50, nil)
    addExactConn(pasSafe, "Con_Sur_PasilloBanos", "Sur", pasBanos, "Con_Norte_SafeRoom", "Norte", 15.90, 494.25, nil)
    addExactConn(pasBanos, "Con_Oeste_Comedor", "Oeste", comedor, "Con_Este_Banos", "Este", 10.75, 503.50, nil)

    -- Fase 3: Anclar salas con vano especial ancho (Escenario 24st, CuevaPirata 16st) para evitar bloqueos de vano
    -- Nota: Escenario deja su conector Oeste (Control, w=5) libre para nuevas alas aleatorias
    local wideRooms = {
        { id = "Escenario",   prefabId = "Escenario_Extraido" },
        { id = "CuevaPirata", prefabId = "CuevaPirata_Extraida" },
    }
    shuffleInPlace(wideRooms, rng)
    for _, wr in ipairs(wideRooms) do
        local slots = obtenerSlotsLibres(modules, connections)
        shuffleInPlace(slots, rng)
        local placed = false
        for _, s in ipairs(slots) do
            if s.mod.id ~= "Oficina" and intentarEncajarEnSlot(modules, modulesById, connections, s, wr.id, wr.prefabId, rng, nil, 2.2) then
                placed = true
                break
            end
        end
        if not placed then
            return nil
        end
    end

    -- Fase 4: Expandir pasillos/alas aleatorios (rotados 0..3) estilo R.E.P.O.
    local extraCorridors = {
        { id = "PasilloEntrada", prefabId = "PasilloEntrada_Extraido",  label = "PAS. ENTRADA" },
        { id = "PasilloAla_1",   prefabId = "PasilloSafeRoom_Extraido", label = "PASILLO ALA 1" },
        { id = "PasilloAla_2",   prefabId = "PasilloBanos_Extraido",    label = "PASILLO ALA 2" },
    }
    shuffleInPlace(extraCorridors, rng)
    local corridorCount = rng:NextInteger(2, #extraCorridors)
    for idx = 1, corridorCount do
        local cSpec = extraCorridors[idx]
        local slots = obtenerSlotsLibres(modules, connections)
        shuffleInPlace(slots, rng)
        for _, s in ipairs(slots) do
            if s.mod.id ~= "Oficina" and intentarEncajarEnSlot(modules, modulesById, connections, s, cSpec.id, cSpec.prefabId, rng, cSpec.label, 2.8) then
                break
            end
        end
    end

    -- Fase 5: Colocar salas obligatorias estándar para animatrónicos en conectores y rotaciones aleatorias
    local mandatoryRooms = {
        { id = "Backstage",     prefabId = "Backstage_Extraido" },
        { id = "Banos",         prefabId = "BanoHombres_Extraido",     label = "BAÑOS" },
        { id = "SalaSeguridad", prefabId = "PartsAndService_Extraido" },
        { id = "Cocina",        prefabId = "Cocina_Extraida" },
    }
    shuffleInPlace(mandatoryRooms, rng)

    for _, r in ipairs(mandatoryRooms) do
        local slots = obtenerSlotsLibres(modules, connections)
        shuffleInPlace(slots, rng)
        local placed = false
        for _, s in ipairs(slots) do
            if s.mod.id ~= "Oficina" then
                if intentarEncajarEnSlot(modules, modulesById, connections, s, r.id, r.prefabId, rng, r.label, 2.8) then
                    placed = true
                    break
                end
            end
        end
        if not placed then
            for _, s in ipairs(slots) do
                if s.mod.id ~= "Oficina" then
                    if intentarEncajarEnSlot(modules, modulesById, connections, s, r.id, r.prefabId, rng, r.label, 1.6) then
                        placed = true
                        break
                    end
                end
            end
        end
        if not placed then
            return nil
        end
    end

    -- Fase 6: Colocar FuenteEnergia en un conector lejano (distancia BFS >= 3 desde Oficina)
    do
        local dists = calcularDistanciasLocales(modules, connections)
        local slots = obtenerSlotsLibres(modules, connections)
        shuffleInPlace(slots, rng)
        table.sort(slots, function(a, b)
            local da = dists[a.mod.id] or 0
            local db = dists[b.mod.id] or 0
            if da == db then
                return false
            end
            return da > db
        end)

        local placedEnergy = false
        for _, s in ipairs(slots) do
            local parentDist = dists[s.mod.id] or 0
            if parentDist >= 2 then
                if intentarEncajarEnSlot(modules, modulesById, connections, s, "FuenteEnergia", "SafeRoom_Extraido", rng, "FUENTE ENERGÍA", 2.4) then
                    placedEnergy = true
                    break
                end
            end
        end
        if not placedEnergy then
            return nil
        end
    end

    -- Fase 7: Completar hasta objetivo con salas opcionales aleatorias
    local optionalRooms = {
        { id = "BanoMujeres",    prefabId = "BanoMujeres_Extraido" },
        { id = "Closet",         prefabId = "Closet_Extraido" },
        { id = "OficinaGerente", prefabId = "OficinaGerente_Extraida" },
        { id = "ZonaCarga",      prefabId = "ZonaCarga_Extraida" },
        { id = "ZonaPeluches",   prefabId = "ZonaPeluches_Extraida" },
    }
    shuffleInPlace(optionalRooms, rng)

    for _, opt in ipairs(optionalRooms) do
        if #modules >= objetivo then
            break
        end
        if not modulesById[opt.id] then
            local slots = obtenerSlotsLibres(modules, connections)
            shuffleInPlace(slots, rng)
            for _, s in ipairs(slots) do
                if s.mod.id ~= "Oficina" then
                    if intentarEncajarEnSlot(modules, modulesById, connections, s, opt.id, opt.prefabId, rng, nil, 2.8) then
                        break
                    end
                end
            end
        end
    end

    -- Cierre automático de ciclos extra si conectores de distintas ramas coincidieron cara a cara
    local extraAutoConns = emparejarConectoresReciprocos(modules, 0.5)
    local existingKey: { [string]: boolean } = {}
    for _, c in ipairs(connections) do
        existingKey[c.a .. ":" .. c.conNameA] = true
        existingKey[c.b .. ":" .. c.conNameB] = true
    end
    for _, ec in ipairs(extraAutoConns) do
        if not existingKey[ec.a .. ":" .. ec.conNameA] and not existingKey[ec.b .. ":" .. ec.conNameB] then
            existingKey[ec.a .. ":" .. ec.conNameA] = true
            existingKey[ec.b .. ":" .. ec.conNameB] = true
            table.insert(connections, ec)
        end
    end

    local layout, finalDists = construirLayoutFinal(seed, "REPO_3D", modules, modulesById, connections)
    if (finalDists["FuenteEnergia"] or 0) < 3 or layout.stats.cyclesCount < 2 then
        return nil
    end
    for _, req in ipairs({ "Oficina", "PasilloIzquierdo", "PasilloDerecho", "Comedor", "Escenario", "CuevaPirata", "Backstage", "Banos", "Cocina", "SalaSeguridad", "FuenteEnergia" }) do
        if not finalDists[req] then
            return nil
        end
    end

    return layout
end

function ProceduralMapGenerator.generar(seed: number?, numModulosObjetivo: number?): GeneratedMapLayout
    if seed == 0 then
        return ProceduralMapGenerator.generarPizzeriaCanonica()
    end

    local baseSeed = if seed and seed > 0 then math.floor(seed) else math.floor(os.clock() * 1000) + 1000
    local objetivo = numModulosObjetivo or 16

    for intento = 0, 24 do
        local res = intentarGenerarRepoUnIntento(baseSeed + intento, objetivo)
        if res then
            res.seed = baseSeed
            return res
        end
    end

    local fallback = intentarGenerarRepoUnIntento(202611, objetivo) or ProceduralMapGenerator.generarPizzeriaCanonica()
    fallback.seed = baseSeed
    return fallback
end

return ProceduralMapGenerator
