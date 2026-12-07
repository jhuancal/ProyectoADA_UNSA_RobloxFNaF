--!strict
--[[
    RoomSpaceConfig.luau
    Ubicación: ReplicatedStorage.Shared.RoomSpaceConfig
    Propósito:
    Administra la grilla aérea 2D sincronizada exactamente con las coordenadas 3D
    del layout generado por ProceduralMapGenerator (tanto en modo CANONICO de
    comparación como en modo REPO_3D espontáneo), usando CELL_STUDS_2D = 3.5 studs.
    Incluye separación automática de muros entre salas distintas, DOOR, DOOR_BUTTON
    junto a las puertas de la Oficina, WALL_PLUG, ItemSpawns, Waypoints y A* 2D.
]]

export type TileTipo = "VOID" | "WALL" | "FLOOR" | "PROP" | "DOOR" | "DOOR_BUTTON" | "WALL_PLUG"

export type LadoSeguridad = "Izquierda" | "Derecha" | "Norte"

export type PuertaInfo = {
    salaA: string,
    salaB: string,
    ladoSeguridad: LadoSeguridad?,
}

export type CeldaMapa = {
    x: number,
    y: number,
    tipo: TileTipo,
    sala: string?,
    propTipo: string?,
    puerta: PuertaInfo?,
    puertaLado: LadoSeguridad?,
    esItemSpawn: boolean?,
    esWaypoint: boolean?,
}

export type RoomConfig = {
    id: string,
    nombreVisible: string,
    anchoMetros: number,
    altoMetros: number,
    rect: { x1: number, y1: number, x2: number, y2: number },
    colorPiso: Color3,
    colorPisoAlt: Color3?,
    spawn: { x: number, y: number },
    labelPos: { x: number, y: number },
    tieneCamara: boolean?,
    esPasillo: boolean?,
}

local GameConfig = require(script.Parent:WaitForChild("GameConfig"))
local GridPathfinder = require(script.Parent:WaitForChild("GridPathfinder"))
local RoomPrefabCatalog = require(script.Parent:WaitForChild("RoomPrefabCatalog"))
local ProceduralMapGenerator = require(script.Parent:WaitForChild("ProceduralMapGenerator"))
local SpatialHash2D = require(script.Parent:WaitForChild("SpatialHash2D"))

local RoomSpaceConfig = {}

RoomSpaceConfig.ANCHOR_WORLD_X = -20.0
RoomSpaceConfig.ANCHOR_WORLD_Z = 577.0
RoomSpaceConfig.CENTER_CELL = 2000
RoomSpaceConfig.MIN_GX = 1970
RoomSpaceConfig.MAX_GX = 2030
RoomSpaceConfig.MIN_GY = 1970
RoomSpaceConfig.MAX_GY = 2030
RoomSpaceConfig.GRID_COLS = 2030
RoomSpaceConfig.GRID_ROWS = 2030
RoomSpaceConfig.STUDS_POR_METRO = 3.57
RoomSpaceConfig.CELL_STUDS = RoomPrefabCatalog.CELL_STUDS_2D
RoomSpaceConfig.METROS_POR_BLOQUE_DEFECTO = RoomSpaceConfig.CELL_STUDS / RoomSpaceConfig.STUDS_POR_METRO
RoomSpaceConfig.MACRO_STRIDE = RoomPrefabCatalog.MACRO_STRIDE_2D

RoomSpaceConfig.SALAS = {} :: { [string]: RoomConfig }
RoomSpaceConfig.PUERTAS = {} :: { { x: number, y: number, salaA: string, salaB: string, ladoSeguridad: LadoSeguridad? } }
RoomSpaceConfig.BOTONES_PUERTA = {} :: { { x: number, y: number, lado: LadoSeguridad } }
RoomSpaceConfig.WALL_PLUGS = {} :: { { x: number, y: number, roomId: string, dir: string } }
RoomSpaceConfig.LAYOUT_ACTUAL = nil :: ProceduralMapGenerator.GeneratedMapLayout?

local grilla: { [number]: { [number]: CeldaMapa } } = {}
local modulosPorId: { [string]: any } = {}
local conexionesPorPar: { [string]: any } = {}
local subRectsPorSala: { [string]: { RoomGridRect } } = {}
local spatialHash = SpatialHash2D.new(40)

local function clavePar(a: string, b: string): string
    return if a < b then (a .. "|" .. b) else (b .. "|" .. a)
end

type RoomGridRect = {
    sala: string?,
    box3D: any?,
    fx0: number,
    fx1: number,
    fy0: number,
    fy1: number,
    gx0: number,
    gx1: number,
    gy0: number,
    gy1: number,
}

local function distanciaACaja3D(wx: number, wz: number, box: any): number
    local dx = 0
    if wx < box.minX then
        dx = box.minX - wx
    elseif wx > box.maxX then
        dx = wx - box.maxX
    end
    local dz = 0
    if wz < box.minZ then
        dz = box.minZ - wz
    elseif wz > box.maxZ then
        dz = wz - box.maxZ
    end
    return dx * dx + dz * dz
end

local function elegirSubRectParaPunto(salaId: string, wx: number, wz: number): RoomGridRect?
    local lista = subRectsPorSala[salaId]
    if not lista or #lista == 0 then
        return nil
    end
    local mejor = lista[1]
    local mejorDist = math.huge
    for _, sr in ipairs(lista) do
        if sr.box3D then
            local d = distanciaACaja3D(wx, wz, sr.box3D)
            if d < mejorDist then
                mejorDist = d
                mejor = sr
            end
        end
    end
    return mejor
end

local function actualizarBoundsDesdeFloor(r: RoomGridRect)
    r.gx0 = r.fx0 - 1
    r.gx1 = r.fx1 + 1
    r.gy0 = r.fy0 - 1
    r.gy1 = r.fy1 + 1
end

local function asegurarSeparacionMuros(subRects: { RoomGridRect })
    -- Garantiza que ningún par de sub-rectángulos de salas distintas comparta celdas FLOOR sin al menos 1 celda WALL entre ellas
    for _pass = 1, 6 do
        local changed = false
        for i = 1, #subRects do
            local rA = subRects[i]
            for j = i + 1, #subRects do
                local rB = subRects[j]
                if rA.sala ~= rB.sala then
                    local ox = math.min(rA.fx1, rB.fx1) - math.max(rA.fx0, rB.fx0)
                    local oy = math.min(rA.fy1, rB.fy1) - math.max(rA.fy0, rB.fy0)
                    local gapX = math.max(rB.fx0 - rA.fx1, rA.fx0 - rB.fx1)
                    local gapY = math.max(rB.fy0 - rA.fy1, rA.fy0 - rB.fy1)

                    if oy >= 0 and gapX <= 1 and gapX >= -1 then
                        -- Están en contacto horizontal sin muro completo
                        if rA.fx1 <= rB.fx0 + 1 and rA.fx0 < rB.fx0 then
                            if rA.fx1 - rA.fx0 >= 2 then
                                rA.fx1 = rB.fx0 - 2
                                changed = true
                            elseif rB.fx1 - rB.fx0 >= 2 then
                                rB.fx0 = rA.fx1 + 2
                                changed = true
                            end
                        elseif rB.fx1 <= rA.fx0 + 1 and rB.fx0 < rA.fx0 then
                            if rB.fx1 - rB.fx0 >= 2 then
                                rB.fx1 = rA.fx0 - 2
                                changed = true
                            elseif rA.fx1 - rA.fx0 >= 2 then
                                rA.fx0 = rB.fx1 + 2
                                changed = true
                            end
                        end
                        actualizarBoundsDesdeFloor(rA)
                        actualizarBoundsDesdeFloor(rB)
                    elseif ox >= 0 and gapY <= 1 and gapY >= -1 then
                        -- Están en contacto vertical sin muro completo
                        if rA.fy1 <= rB.fy0 + 1 and rA.fy0 < rB.fy0 then
                            if rA.fy1 - rA.fy0 >= 2 then
                                rA.fy1 = rB.fy0 - 2
                                changed = true
                            elseif rB.fy1 - rB.fy0 >= 2 then
                                rB.fy0 = rA.fy1 + 2
                                changed = true
                            end
                        elseif rB.fy1 <= rA.fy0 + 1 and rB.fy0 < rA.fy0 then
                            if rB.fy1 - rB.fy0 >= 2 then
                                rB.fy1 = rA.fy0 - 2
                                changed = true
                            elseif rA.fy1 - rA.fy0 >= 2 then
                                rA.fy0 = rB.fy1 + 2
                                changed = true
                            end
                        end
                        actualizarBoundsDesdeFloor(rA)
                        actualizarBoundsDesdeFloor(rB)
                    end
                end
            end
        end
        if not changed then
            break
        end
    end
end

local function asegurarCelda(x: number, y: number): CeldaMapa
    local fila = grilla[y]
    if not fila then
        fila = {}
        grilla[y] = fila
    end
    local cel = fila[x]
    if not cel then
        cel = {
            x = x,
            y = y,
            tipo = "VOID",
            sala = nil,
            propTipo = nil,
            puerta = nil,
            puertaLado = nil,
            esItemSpawn = false,
            esWaypoint = false,
        }
        fila[x] = cel
    end
    return cel
end

local function agregarDoorCell(px: number, py: number, salaOwner: string, puertaInfo: PuertaInfo)
    local cel = asegurarCelda(px, py)
    cel.tipo = "DOOR"
    cel.sala = salaOwner
    cel.propTipo = nil
    cel.puerta = puertaInfo
    cel.puertaLado = puertaInfo.ladoSeguridad
end

local function rectEsLibreParaProp(x: number, y: number, avoidList: { { x: number, y: number } }): boolean
    local cel = grilla[y] and grilla[y][x]
    if not cel or cel.tipo ~= "FLOOR" then
        return false
    end
    for _, pt in ipairs(avoidList) do
        if math.abs(x - pt.x) <= 1 and math.abs(y - pt.y) <= 1 then
            return false
        end
    end
    return true
end

function RoomSpaceConfig.aplicarLayout(layout: ProceduralMapGenerator.GeneratedMapLayout)
    RoomSpaceConfig.LAYOUT_ACTUAL = layout
    modulosPorId = {}
    conexionesPorPar = {}
    subRectsPorSala = {}
    spatialHash:limpiar()
    for _, mod in ipairs(layout.modules) do
        modulosPorId[mod.id] = mod
        spatialHash:insertarModulo(mod.id, mod.floorRects3D or { mod.floorRect3D })
    end
    for _, conn in ipairs(layout.connections) do
        conexionesPorPar[clavePar(conn.a, conn.b)] = conn
    end
    local CELL = RoomSpaceConfig.CELL_STUDS

    local function toGridX(x: number): number
        return math.round((x - RoomSpaceConfig.ANCHOR_WORLD_X) / CELL) + RoomSpaceConfig.CENTER_CELL
    end
    local function toGridY(z: number): number
        return math.round((z - RoomSpaceConfig.ANCHOR_WORLD_Z) / CELL) + RoomSpaceConfig.CENTER_CELL
    end

    local rects: { [string]: RoomGridRect } = {}
    local allSubRects: { RoomGridRect } = {}
    local order: { string } = {}
    local minGridX, maxGridX = math.huge, -math.huge
    local minGridY, maxGridY = math.huge, -math.huge

    for _, mod in ipairs(layout.modules) do
        local subBoxes = mod.floorRects3D or { mod.floorRect3D }
        local listaSub: { RoomGridRect } = {}
        for _, box in ipairs(subBoxes) do
            local gx0 = toGridX(box.minX - 0.75)
            local gx1 = toGridX(box.maxX + 0.75)
            local gy0 = toGridY(box.minZ - 0.75)
            local gy1 = toGridY(box.maxZ + 0.75)

            if gx1 - gx0 < 3 then gx1 = gx0 + 3 end
            if gy1 - gy0 < 3 then gy1 = gy0 + 3 end

            local sr: RoomGridRect = {
                sala = mod.id,
                box3D = box,
                fx0 = gx0 + 1,
                fx1 = gx1 - 1,
                fy0 = gy0 + 1,
                fy1 = gy1 - 1,
                gx0 = gx0,
                gx1 = gx1,
                gy0 = gy0,
                gy1 = gy1,
            }
            table.insert(listaSub, sr)
            table.insert(allSubRects, sr)
        end
        subRectsPorSala[mod.id] = listaSub
        table.insert(order, mod.id)
    end

    asegurarSeparacionMuros(allSubRects)

    for _, id in ipairs(order) do
        local fx0, fx1 = math.huge, -math.huge
        local fy0, fy1 = math.huge, -math.huge
        for _, sr in ipairs(subRectsPorSala[id]) do
            fx0 = math.min(fx0, sr.fx0)
            fx1 = math.max(fx1, sr.fx1)
            fy0 = math.min(fy0, sr.fy0)
            fy1 = math.max(fy1, sr.fy1)
        end
        local uRect: RoomGridRect = {
            sala = id,
            fx0 = fx0,
            fx1 = fx1,
            fy0 = fy0,
            fy1 = fy1,
            gx0 = fx0 - 1,
            gx1 = fx1 + 1,
            gy0 = fy0 - 1,
            gy1 = fy1 + 1,
        }
        rects[id] = uRect
        minGridX = math.min(minGridX, uRect.gx0)
        maxGridX = math.max(maxGridX, uRect.gx1)
        minGridY = math.min(minGridY, uRect.gy0)
        maxGridY = math.max(maxGridY, uRect.gy1)
    end

    if minGridX == math.huge then
        minGridX, maxGridX = RoomSpaceConfig.CENTER_CELL - 10, RoomSpaceConfig.CENTER_CELL + 10
        minGridY, maxGridY = RoomSpaceConfig.CENTER_CELL - 10, RoomSpaceConfig.CENTER_CELL + 10
    end

    RoomSpaceConfig.MIN_GX = minGridX - 1
    RoomSpaceConfig.MAX_GX = maxGridX + 1
    RoomSpaceConfig.MIN_GY = minGridY - 1
    RoomSpaceConfig.MAX_GY = maxGridY + 1
    RoomSpaceConfig.GRID_COLS = RoomSpaceConfig.MAX_GX
    RoomSpaceConfig.GRID_ROWS = RoomSpaceConfig.MAX_GY
    RoomSpaceConfig.SALAS = {}
    RoomSpaceConfig.PUERTAS = {}
    RoomSpaceConfig.BOTONES_PUERTA = {}
    RoomSpaceConfig.WALL_PLUGS = {}

    grilla = {}

    -- 1. Pintar FLOOR de cada habitación (grilla dispersa) y construir RoomSpaceConfig.SALAS
    for _, mod in ipairs(layout.modules) do
        local r = rects[mod.id]
        local subLista = subRectsPorSala[mod.id] or { r }
        local spec = RoomPrefabCatalog.PREFABS[mod.prefabId]
        for _, sr in ipairs(subLista) do
            for y = sr.fy0, sr.fy1 do
                for x = sr.fx0, sr.fx1 do
                    local cel = asegurarCelda(x, y)
                    cel.tipo = "FLOOR"
                    cel.sala = mod.id
                end
            end
        end

        -- Unir sin muro interno los sub-rectángulos adyacentes de una misma sala compuesta (L/T/U)
        for i = 1, #subLista do
            local srA = subLista[i]
            local bA = srA.box3D
            for j = i + 1, #subLista do
                local srB = subLista[j]
                local bB = srB.box3D
                if bA and bB then
                    local oy0, oy1 = math.max(srA.fy0, srB.fy0), math.min(srA.fy1, srB.fy1)
                    if oy0 <= oy1 and (math.abs(bA.maxX - bB.minX) <= 0.5 or math.abs(bB.maxX - bA.minX) <= 0.5) then
                        local ux0 = math.min(srA.fx1, srB.fx1)
                        local ux1 = math.max(srA.fx0, srB.fx0)
                        for y = oy0, oy1 do
                            for x = ux0, ux1 do
                                local cel = asegurarCelda(x, y)
                                cel.tipo = "FLOOR"
                                cel.sala = mod.id
                            end
                        end
                    end
                    local ox0, ox1 = math.max(srA.fx0, srB.fx0), math.min(srA.fx1, srB.fx1)
                    if ox0 <= ox1 and (math.abs(bA.maxZ - bB.minZ) <= 0.5 or math.abs(bB.maxZ - bA.minZ) <= 0.5) then
                        local uy0 = math.min(srA.fy1, srB.fy1)
                        local uy1 = math.max(srA.fy0, srB.fy0)
                        for y = uy0, uy1 do
                            for x = ox0, ox1 do
                                local cel = asegurarCelda(x, y)
                                cel.tipo = "FLOOR"
                                cel.sala = mod.id
                            end
                        end
                    end
                end
            end
        end

        local cx = math.floor((r.fx0 + r.fx1) * 0.5)
        local cy = math.floor((r.fy0 + r.fy1) * 0.5)
        local box = mod.floorRect3D
        RoomSpaceConfig.SALAS[mod.id] = {
            id = mod.id,
            nombreVisible = mod.nombreVisible or (spec and spec.nombreVisible) or mod.id,
            anchoMetros = (box.maxX - box.minX) / RoomSpaceConfig.STUDS_POR_METRO,
            altoMetros = (box.maxZ - box.minZ) / RoomSpaceConfig.STUDS_POR_METRO,
            rect = { x1 = r.fx0, y1 = r.fy0, x2 = r.fx1, y2 = r.fy1 },
            colorPiso = (spec and spec.colorPiso) or Color3.fromRGB(130, 140, 150),
            colorPisoAlt = spec and spec.colorPisoAlt or nil,
            spawn = { x = cx, y = cy },
            labelPos = { x = cx, y = r.fy0 },
            tieneCamara = spec and spec.tieneCamara or false,
            esPasillo = mod.esPasillo,
        }
    end

    -- 2. Rellenar muros (WALL) alrededor de toda celda FLOOR en O(|FLOOR|)
    local dirs8 = {
        { -1, -1 }, { 0, -1 }, { 1, -1 },
        { -1,  0 },            { 1,  0 },
        { -1,  1 }, { 0,  1 }, { 1,  1 },
    }
    local floorCellsSnapshot: { { x: number, y: number, sala: string? } } = {}
    for y, fila in pairs(grilla) do
        for x, cel in pairs(fila) do
            if cel.tipo == "FLOOR" then
                table.insert(floorCellsSnapshot, { x = x, y = y, sala = cel.sala })
            end
        end
    end
    for _, fc in ipairs(floorCellsSnapshot) do
        for _, d in ipairs(dirs8) do
            local nx, ny = fc.x + d[1], fc.y + d[2]
            local adj = grilla[ny] and grilla[ny][nx]
            if not adj or adj.tipo == "VOID" then
                local wallCel = asegurarCelda(nx, ny)
                wallCel.tipo = "WALL"
                wallCel.sala = fc.sala
            end
        end
    end

    -- 3. Colocar PUERTAS y asegurar puente ortogonal entre salas conectadas + botones de Oficina
    local doorCells: { [string]: { { x: number, y: number } } } = {}
    local function addAvoid(sala: string, x: number, y: number)
        doorCells[sala] = doorCells[sala] or {}
        table.insert(doorCells[sala], { x = x, y = y })
    end

    for _, conn in ipairs(layout.connections) do
        local rA = elegirSubRectParaPunto(conn.a, conn.doorPos3D.x, conn.doorPos3D.z) or rects[conn.a]
        local rB = elegirSubRectParaPunto(conn.b, conn.doorPos3D.x, conn.doorPos3D.z) or rects[conn.b]
        if rA and rB then
            local info: PuertaInfo = {
                salaA = conn.a,
                salaB = conn.b,
                ladoSeguridad = conn.ladoSeguridad,
            }
            local px: number
            local py: number
            local v = RoomPrefabCatalog.DIR_VECTORS[conn.dirA]

            if conn.dirA == "Este" or conn.dirA == "Oeste" then
                px = if conn.dirA == "Este" then rA.gx1 else rA.gx0
                local minY = math.max(rA.fy0, rB.fy0)
                local maxY = math.min(rA.fy1, rB.fy1)
                local rawY = toGridY(conn.doorPos3D.z)
                py = if minY <= maxY then math.clamp(rawY, minY, maxY) else math.clamp(rawY, rA.fy0, rA.fy1)
            else
                py = if conn.dirA == "Sur" then rA.gy1 else rA.gy0
                local minX = math.max(rA.fx0, rB.fx0)
                local maxX = math.min(rA.fx1, rB.fx1)
                local rawX = toGridX(conn.doorPos3D.x)
                px = if minX <= maxX then math.clamp(rawX, minX, maxX) else math.clamp(rawX, rA.fx0, rA.fx1)
            end

            agregarDoorCell(px, py, conn.a, info)
            table.insert(RoomSpaceConfig.PUERTAS, {
                x = px,
                y = py,
                salaA = conn.a,
                salaB = conn.b,
                ladoSeguridad = conn.ladoSeguridad,
            })

            -- Si quedó muro o VOID hacia rA/rB por cuantización o salto entre sub-rectángulos, abrir el puente ortogonal
            local backX, backY = px - v.dx, py - v.dz
            local backCel = grilla[backY] and grilla[backY][backX]
            if backCel and backCel.tipo ~= "FLOOR" and backCel.tipo ~= "DOOR" then
                agregarDoorCell(backX, backY, conn.a, info)
            end

            for step = 1, 3 do
                local nx, ny = px + v.dx * step, py + v.dz * step
                local adj = grilla[ny] and grilla[ny][nx]
                if not adj or (adj.tipo == "FLOOR" and adj.sala == conn.b) then
                    break
                end
                if adj.tipo ~= "FLOOR" then
                    agregarDoorCell(nx, ny, conn.b, info)
                end
            end

            addAvoid(conn.a, px - v.dx, py - v.dz)
            addAvoid(conn.b, px + v.dx, py + v.dz)

            if conn.ladoSeguridad then
                local rOfi = rects["Oficina"]
                if rOfi then
                    local bx, by = px, py
                    if conn.ladoSeguridad == "Izquierda" then
                        bx = math.clamp(px + 1, rOfi.fx0, rOfi.fx1)
                        by = if py - 1 >= rOfi.fy0 then py - 1 else math.min(rOfi.fy1, py + 1)
                    elseif conn.ladoSeguridad == "Derecha" then
                        bx = math.clamp(px - 1, rOfi.fx0, rOfi.fx1)
                        by = if py - 1 >= rOfi.fy0 then py - 1 else math.min(rOfi.fy1, py + 1)
                    else
                        bx = math.clamp(px, rOfi.fx0, rOfi.fx1)
                        by = math.clamp(py + 1, rOfi.fy0, rOfi.fy1)
                    end
                    local bCel = grilla[by] and grilla[by][bx]
                    if bCel and bCel.tipo == "FLOOR" then
                        bCel.tipo = "DOOR_BUTTON"
                        bCel.puertaLado = conn.ladoSeguridad
                        table.insert(RoomSpaceConfig.BOTONES_PUERTA, {
                            x = bx,
                            y = by,
                            lado = conn.ladoSeguridad,
                        })
                    end
                end
            end
        end
    end

    -- Spawn amigable para la Oficina (justo detrás de la línea de las puertas)
    if RoomSpaceConfig.SALAS["Oficina"] and rects["Oficina"] then
        local rOfi = rects["Oficina"]
        local spX = rOfi.fx0
        local spY = math.min(rOfi.fy1, math.floor((rOfi.fy0 + rOfi.fy1) * 0.5) + 1)
        if grilla[spY] and grilla[spY][spX] and grilla[spY][spX].tipo == "FLOOR" then
            RoomSpaceConfig.SALAS["Oficina"].spawn = { x = spX, y = spY }
        end
    end

    -- 4. Marcar WALL_PLUGS sobre paredes exteriores de conectores sellados
    for _, plug in ipairs(layout.wallPlugs) do
        local r = elegirSubRectParaPunto(plug.roomId, plug.pos3D.x, plug.pos3D.z) or rects[plug.roomId]
        if r then
            local wx: number
            local wy: number
            if plug.dir == "Oeste" then
                wx = r.gx0
                wy = math.clamp(toGridY(plug.pos3D.z), r.fy0, r.fy1)
            elseif plug.dir == "Este" then
                wx = r.gx1
                wy = math.clamp(toGridY(plug.pos3D.z), r.fy0, r.fy1)
            elseif plug.dir == "Norte" then
                wx = math.clamp(toGridX(plug.pos3D.x), r.fx0, r.fx1)
                wy = r.gy0
            else
                wx = math.clamp(toGridX(plug.pos3D.x), r.fx0, r.fx1)
                wy = r.gy1
            end
            local c = grilla[wy] and grilla[wy][wx]
            if c and c.tipo == "WALL" then
                c.tipo = "WALL_PLUG"
                c.sala = plug.roomId
                table.insert(RoomSpaceConfig.WALL_PLUGS, {
                    x = wx,
                    y = wy,
                    roomId = plug.roomId,
                    dir = plug.dir,
                })
            end
        end
    end

    -- 5. Puntos de Waypoint, ItemSpawns, Props decorativos no bloqueantes y validación de spawn
    for _, mod in ipairs(layout.modules) do
        local r = rects[mod.id]
        local cfg = RoomSpaceConfig.SALAS[mod.id]
        if r and cfg then
            local sx, sy = cfg.spawn.x, cfg.spawn.y
            local cSpawn = grilla[sy] and grilla[sy][sx]
            if not cSpawn or (cSpawn.tipo ~= "FLOOR" and cSpawn.tipo ~= "DOOR_BUTTON") or cSpawn.sala ~= mod.id then
                local mejorX, mejorY, mejorDist = sx, sy, 99999
                for y = r.fy0, r.fy1 do
                    for x = r.fx0, r.fx1 do
                        local cel = grilla[y] and grilla[y][x]
                        if cel and cel.sala == mod.id and cel.tipo == "FLOOR" then
                            local d = math.abs(x - sx) + math.abs(y - sy)
                            if d < mejorDist then
                                mejorDist = d
                                mejorX = x
                                mejorY = y
                            end
                        end
                    end
                end
                cfg.spawn = { x = mejorX, y = mejorY }
                sx, sy = mejorX, mejorY
            end

            local avoid = doorCells[mod.id] or {}

            -- Waypoint en centro validado
            if grilla[sy] and grilla[sy][sx] and grilla[sy][sx].tipo == "FLOOR" then
                grilla[sy][sx].esWaypoint = true
            end
            -- ItemSpawn cerca de una esquina libre
            local subLista = subRectsPorSala[mod.id]
            local srItem = (subLista and subLista[1]) or r
            if grilla[srItem.fy0] and grilla[srItem.fy0][srItem.fx1] and grilla[srItem.fy0][srItem.fx1].tipo == "FLOOR" then
                grilla[srItem.fy0][srItem.fx1].esItemSpawn = true
            end

            -- Props decorativos en salas grandes (sin bloquear puertas ni pasillos)
            local w = r.fx1 - r.fx0 + 1
            local h = r.fy1 - r.fy0 + 1
            if not mod.esPasillo and w >= 5 and h >= 5 then
                local propCoords = {
                    { sx - 2, sy - 2 },
                    { sx + 2, sy - 2 },
                    { sx - 2, sy + 2 },
                    { sx + 2, sy + 2 },
                }
                for _, pc in ipairs(propCoords) do
                    local px, py = pc[1], pc[2]
                    if px >= r.fx0 + 1 and px <= r.fx1 - 1 and py >= r.fy0 + 1 and py <= r.fy1 - 1 then
                        if rectEsLibreParaProp(px, py, avoid) then
                            grilla[py][px].tipo = "PROP"
                            grilla[py][px].propTipo = "Mesa"
                        end
                    end
                end
            end
        end
    end
end

-- Inicializar layout al cargar
RoomSpaceConfig.aplicarLayout(
    ProceduralMapGenerator.generar(GameConfig.SEMILLA_MAPA_INICIAL, GameConfig.MODULOS_MAPA_DEFECTO)
)

function RoomSpaceConfig.obtenerCelda(x: number, y: number): CeldaMapa?
    local fila = grilla[y]
    if not fila then
        return nil
    end
    return fila[x]
end

function RoomSpaceConfig.celdaEsTransitable(x: number, y: number, estadoEscenario: any?): boolean
    local celda = RoomSpaceConfig.obtenerCelda(x, y)
    if not celda then
        return false
    end
    if celda.tipo == "FLOOR" or celda.tipo == "DOOR_BUTTON" then
        return true
    end
    if celda.tipo == "DOOR" then
        if celda.puerta and celda.puerta.ladoSeguridad and estadoEscenario then
            if celda.puerta.ladoSeguridad == "Izquierda" and estadoEscenario.puertaIzquierdaCerrada == true then
                return false
            end
            if celda.puerta.ladoSeguridad == "Derecha" and estadoEscenario.puertaDerechaCerrada == true then
                return false
            end
            if celda.puerta.ladoSeguridad == "Norte" and estadoEscenario.puertaNorteCerrada == true then
                return false
            end
        end
        return true
    end
    return false
end

function RoomSpaceConfig.obtenerSpawnSala(salaId: string): (number, number)
    local cfg = RoomSpaceConfig.SALAS[salaId]
    if cfg then
        return cfg.spawn.x, cfg.spawn.y
    end
    local ofi = RoomSpaceConfig.SALAS["Oficina"]
    if ofi then
        return ofi.spawn.x, ofi.spawn.y
    end
    return RoomSpaceConfig.CENTER_CELL, RoomSpaceConfig.CENTER_CELL
end

function RoomSpaceConfig.metrosAStuds(metros: number): number
    return metros * RoomSpaceConfig.STUDS_POR_METRO
end

function RoomSpaceConfig.celdaANormalizadoEnSala(salaId: string, gx: number, gy: number): (number, number)
    local cfg = RoomSpaceConfig.SALAS[salaId]
    if not cfg then
        return 0.5, 0.5
    end
    local ancho = math.max(1, cfg.rect.x2 - cfg.rect.x1)
    local alto = math.max(1, cfg.rect.y2 - cfg.rect.y1)
    local u = math.clamp((gx - cfg.rect.x1) / ancho, 0, 1)
    local v = math.clamp((gy - cfg.rect.y1) / alto, 0, 1)
    return u, v
end

function RoomSpaceConfig.encontrarCaminoPacMan(
    origenX: number,
    origenY: number,
    destinoX: number,
    destinoY: number,
    estadoEscenario: any?
): { { x: number, y: number, sala: string? } }
    local rutaBase = GridPathfinder.encontrarCamino(
        origenX,
        origenY,
        destinoX,
        destinoY,
        function(nx: number, ny: number): boolean
            return RoomSpaceConfig.celdaEsTransitable(nx, ny, estadoEscenario)
        end
    )

    local camino: { { x: number, y: number, sala: string? } } = {}
    for _, paso in ipairs(rutaBase) do
        local celda = RoomSpaceConfig.obtenerCelda(paso.x, paso.y)
        table.insert(camino, {
            x = paso.x,
            y = paso.y,
            sala = if celda then celda.sala else nil,
        })
    end

    return camino
end

function RoomSpaceConfig.obtenerPuertaEntre(salaA: string, salaB: string): { x: number, y: number, ladoSeguridad: LadoSeguridad? }?
    for _, p in ipairs(RoomSpaceConfig.PUERTAS) do
        if (p.salaA == salaA and p.salaB == salaB) or (p.salaA == salaB and p.salaB == salaA) then
            return { x = p.x, y = p.y, ladoSeguridad = p.ladoSeguridad }
        end
    end
    return nil
end

function RoomSpaceConfig.celdaAWorldPos(gx: number, gy: number, salaHint: string?): Vector3
    local cel = RoomSpaceConfig.obtenerCelda(gx, gy)
    if cel and cel.tipo == "DOOR" and cel.puerta then
        local conn = conexionesPorPar[clavePar(cel.puerta.salaA, cel.puerta.salaB)]
        if conn and conn.doorPos3D then
            local modA = modulosPorId[conn.a]
            local floorY = (if modA and modA.worldPos then modA.worldPos.y else 9.54) + 0.5
            return Vector3.new(conn.doorPos3D.x, floorY, conn.doorPos3D.z)
        end
    end

    local salaId = salaHint or (if cel then cel.sala else nil)
    local mod = if salaId then modulosPorId[salaId] else nil
    local cfg = if salaId then RoomSpaceConfig.SALAS[salaId] else nil

    if mod and cfg then
        local subLista = if salaId then subRectsPorSala[salaId] else nil
        local srElegido: RoomGridRect? = nil
        if subLista and #subLista > 0 then
            local mejorDist = math.huge
            for _, sr in ipairs(subLista) do
                local dx = if gx < sr.fx0 then (sr.fx0 - gx) elseif gx > sr.fx1 then (gx - sr.fx1) else 0
                local dy = if gy < sr.fy0 then (sr.fy0 - gy) elseif gy > sr.fy1 then (gy - sr.fy1) else 0
                local d = dx * dx + dy * dy
                if d < mejorDist then
                    mejorDist = d
                    srElegido = sr
                    if d == 0 then break end
                end
            end
        end

        local box = if srElegido and srElegido.box3D then srElegido.box3D else mod.floorRect3D
        local x1 = if srElegido then srElegido.fx0 else cfg.rect.x1
        local x2 = if srElegido then srElegido.fx1 else cfg.rect.x2
        local y1 = if srElegido then srElegido.fy0 else cfg.rect.y1
        local y2 = if srElegido then srElegido.fy1 else cfg.rect.y2

        if box then
            local spanX = x2 - x1
            local spanY = y2 - y1
            local u = if spanX > 0 then math.clamp((gx - x1) / spanX, 0, 1) else 0.5
            local v = if spanY > 0 then math.clamp((gy - y1) / spanY, 0, 1) else 0.5

            local mx = math.min(2.2, math.max(0, (box.maxX - box.minX) * 0.3))
            local mz = math.min(2.2, math.max(0, (box.maxZ - box.minZ) * 0.3))
            local wx = (box.minX + mx) + u * ((box.maxX - mx) - (box.minX + mx))
            local wz = (box.minZ + mz) + v * ((box.maxZ - mz) - (box.minZ + mz))
            local floorY = (if mod.worldPos then mod.worldPos.y else 9.54) + 0.5
            return Vector3.new(wx, floorY, wz)
        end
    end

    local ofi = modulosPorId["Oficina"]
    if ofi and ofi.worldPos then
        return Vector3.new(ofi.worldPos.x, ofi.worldPos.y + 0.5, ofi.worldPos.z)
    end
    return Vector3.new(-20, 10.04, 577)
end

function RoomSpaceConfig.worldPosACelda(pos3D: Vector3): (string?, number?, number?)
    local layout = RoomSpaceConfig.LAYOUT_ACTUAL
    if not layout or not layout.modules then
        return nil, nil, nil
    end

    local bestMod: any = nil
    local bestSr: RoomGridRect? = nil
    local bestBox: any = nil
    local bestDist = math.huge

    local function buscarSubRects(margen: number)
        local candIds = spatialHash:buscarSalasEnPunto(pos3D.X, pos3D.Z, margen)
        for _, candId in ipairs(candIds) do
            local mod = modulosPorId[candId]
            if mod then
                local subLista = subRectsPorSala[mod.id]
                if subLista and #subLista > 0 then
                    for _, sr in ipairs(subLista) do
                        local box = sr.box3D
                        if box and pos3D.X >= box.minX - margen and pos3D.X <= box.maxX + margen
                            and pos3D.Z >= box.minZ - margen and pos3D.Z <= box.maxZ + margen then
                            local cx = (box.minX + box.maxX) * 0.5
                            local cz = (box.minZ + box.maxZ) * 0.5
                            local d = (pos3D.X - cx) * (pos3D.X - cx) + (pos3D.Z - cz) * (pos3D.Z - cz)
                            if d < bestDist then
                                bestDist = d
                                bestMod = mod
                                bestSr = sr
                                bestBox = box
                            end
                        end
                    end
                else
                    local box = mod.floorRect3D
                    if box and pos3D.X >= box.minX - margen and pos3D.X <= box.maxX + margen
                        and pos3D.Z >= box.minZ - margen and pos3D.Z <= box.maxZ + margen then
                        local cx = (box.minX + box.maxX) * 0.5
                        local cz = (box.minZ + box.maxZ) * 0.5
                        local d = (pos3D.X - cx) * (pos3D.X - cx) + (pos3D.Z - cz) * (pos3D.Z - cz)
                        if d < bestDist then
                            bestDist = d
                            bestMod = mod
                            bestSr = nil
                            bestBox = box
                        end
                    end
                end
            end
        end
    end

    buscarSubRects(0)
    if not bestMod then
        buscarSubRects(2.0)
    end

    if not bestMod then
        return nil, nil, nil
    end

    local cfg = RoomSpaceConfig.SALAS[bestMod.id]
    if not cfg then
        return bestMod.id, nil, nil
    end

    local box = bestBox or bestMod.floorRect3D
    local x1 = if bestSr then bestSr.fx0 else cfg.rect.x1
    local x2 = if bestSr then bestSr.fx1 else cfg.rect.x2
    local y1 = if bestSr then bestSr.fy0 else cfg.rect.y1
    local y2 = if bestSr then bestSr.fy1 else cfg.rect.y2

    local u = math.clamp((pos3D.X - box.minX) / math.max(0.01, box.maxX - box.minX), 0, 1)
    local v = math.clamp((pos3D.Z - box.minZ) / math.max(0.01, box.maxZ - box.minZ), 0, 1)
    local gx = math.round(x1 + u * (x2 - x1))
    local gy = math.round(y1 + v * (y2 - y1))

    if not RoomSpaceConfig.celdaEsTransitable(gx, gy, nil) then
        gx = cfg.spawn.x
        gy = cfg.spawn.y
    end

    return bestMod.id, gx, gy
end

return RoomSpaceConfig
