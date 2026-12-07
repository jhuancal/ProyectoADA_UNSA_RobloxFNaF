--!strict
--[[
    SpatialHash2D.luau
    Ubicación: ReplicatedStorage.Shared.SpatialHash2D
    Propósito:
    Índice espacial 2D (XZ) por celdas fijas para validar colisiones AABB
    y buscar salas por coordenada mundial en O(1) amortizado cuando el mapa crece.
]]

local RoomPrefabCatalog = require(script.Parent:WaitForChild("RoomPrefabCatalog"))

export type FloorBox = RoomPrefabCatalog.FloorBox

type SpatialEntry = {
    id: string,
    boxes: { FloorBox },
    bucketKeys: { string },
}

export type SpatialHash2DType = {
    cellSize: number,
    entriesById: { [string]: SpatialEntry },
    buckets: { [string]: { [string]: boolean } },
    limpiar: (self: SpatialHash2DType) -> (),
    insertarModulo: (self: SpatialHash2DType, id: string, boxes: { FloorBox }) -> (),
    removerModulo: (self: SpatialHash2DType, id: string) -> (),
    obtenerCandidatos: (self: SpatialHash2DType, boxes: { FloorBox }, margin: number) -> { [string]: boolean },
    hayColisionAABB: (
        self: SpatialHash2DType,
        candBoxes: { FloorBox },
        connectedPartnerIds: { [string]: boolean },
        unconnectedMinGap: number
    ) -> boolean,
    buscarSalasEnPunto: (self: SpatialHash2DType, x: number, z: number, margin: number) -> { string },
}

local SpatialHash2D = {}
SpatialHash2D.__index = SpatialHash2D

local function aabbGap2D(a: FloorBox, b: FloorBox): (number, number)
    local ox = math.min(a.maxX, b.maxX) - math.max(a.minX, b.minX)
    local oz = math.min(a.maxZ, b.maxZ) - math.max(a.minZ, b.minZ)
    return ox, oz
end

local function bucketKey(cx: number, cz: number): string
    return string.format("%d:%d", cx, cz)
end

function SpatialHash2D.new(cellSize: number?): SpatialHash2DType
    local self = setmetatable({}, SpatialHash2D)
    self.cellSize = math.max(8, cellSize or 40)
    self.entriesById = {}
    self.buckets = {}
    return (self :: any) :: SpatialHash2DType
end

function SpatialHash2D:limpiar()
    self.entriesById = {}
    self.buckets = {}
end

function SpatialHash2D:removerModulo(id: string)
    local entry = self.entriesById[id]
    if not entry then
        return
    end
    for _, bk in ipairs(entry.bucketKeys) do
        local bucket = self.buckets[bk]
        if bucket then
            bucket[id] = nil
            if next(bucket) == nil then
                self.buckets[bk] = nil
            end
        end
    end
    self.entriesById[id] = nil
end

function SpatialHash2D:insertarModulo(id: string, boxes: { FloorBox })
    if self.entriesById[id] then
        self:removerModulo(id)
    end

    local cs = self.cellSize
    local keysMap: { [string]: boolean } = {}
    local bucketKeys: { string } = {}

    for _, box in ipairs(boxes) do
        local cMinX = math.floor(box.minX / cs)
        local cMaxX = math.floor(box.maxX / cs)
        local cMinZ = math.floor(box.minZ / cs)
        local cMaxZ = math.floor(box.maxZ / cs)
        for cx = cMinX, cMaxX do
            for cz = cMinZ, cMaxZ do
                local bk = bucketKey(cx, cz)
                if not keysMap[bk] then
                    keysMap[bk] = true
                    table.insert(bucketKeys, bk)
                    local bucket = self.buckets[bk]
                    if not bucket then
                        bucket = {}
                        self.buckets[bk] = bucket
                    end
                    bucket[id] = true
                end
            end
        end
    end

    self.entriesById[id] = {
        id = id,
        boxes = boxes,
        bucketKeys = bucketKeys,
    }
end

function SpatialHash2D:obtenerCandidatos(boxes: { FloorBox }, margin: number): { [string]: boolean }
    local cs = self.cellSize
    local pad = math.max(0, margin)
    local candidatos: { [string]: boolean } = {}

    for _, box in ipairs(boxes) do
        local cMinX = math.floor((box.minX - pad) / cs)
        local cMaxX = math.floor((box.maxX + pad) / cs)
        local cMinZ = math.floor((box.minZ - pad) / cs)
        local cMaxZ = math.floor((box.maxZ + pad) / cs)
        for cx = cMinX, cMaxX do
            for cz = cMinZ, cMaxZ do
                local bucket = self.buckets[bucketKey(cx, cz)]
                if bucket then
                    for id in pairs(bucket) do
                        candidatos[id] = true
                    end
                end
            end
        end
    end

    return candidatos
end

function SpatialHash2D:hayColisionAABB(
    candBoxes: { FloorBox },
    connectedPartnerIds: { [string]: boolean },
    unconnectedMinGap: number
): boolean
    local margin = math.max(2.0, unconnectedMinGap + 0.5)
    local candidatos = self:obtenerCandidatos(candBoxes, margin)

    for candId in pairs(candidatos) do
        local entry = self.entriesById[candId]
        if entry then
            local minGap = if connectedPartnerIds[candId] then 1.35 else unconnectedMinGap
            for _, cBox in ipairs(candBoxes) do
                for _, mBox in ipairs(entry.boxes) do
                    local ox, oz = aabbGap2D(cBox, mBox)
                    if ox > -minGap and oz > -minGap then
                        return true
                    end
                end
            end
        end
    end

    return false
end

function SpatialHash2D:buscarSalasEnPunto(x: number, z: number, margin: number): { string }
    local cs = self.cellSize
    local pad = math.max(0, margin)
    local cMinX = math.floor((x - pad) / cs)
    local cMaxX = math.floor((x + pad) / cs)
    local cMinZ = math.floor((z - pad) / cs)
    local cMaxZ = math.floor((z + pad) / cs)

    local vistas: { [string]: boolean } = {}
    local resultado: { string } = {}
    for cx = cMinX, cMaxX do
        for cz = cMinZ, cMaxZ do
            local bucket = self.buckets[bucketKey(cx, cz)]
            if bucket then
                for id in pairs(bucket) do
                    if not vistas[id] then
                        vistas[id] = true
                        table.insert(resultado, id)
                    end
                end
            end
        end
    end

    return resultado
end

return SpatialHash2D
