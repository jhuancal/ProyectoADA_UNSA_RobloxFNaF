--!strict
--[[
    RoomPrefabBuilder.luau
    Ubicación: ServerStorage.RoomPrefabBuilder
    Propósito:
    Verifica y expone ServerStorage.RoomPrefabs con los modelos 3D reales
    extraídos de la pizzería (*_Extraido / *_Extraida) y el modelo
    auxiliar TaponPared como respaldo.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RoomPrefabCatalog = require(Shared:WaitForChild("RoomPrefabCatalog"))

local RoomPrefabBuilder = {}

local function crearPartBase(
    nombre: string,
    size: Vector3,
    cf: CFrame,
    color: Color3,
    transparency: number,
    canCollide: boolean,
    parent: Instance
): Part
    local p = Instance.new("Part")
    p.Name = nombre
    p.Size = size
    p.CFrame = cf
    p.Color = color
    p.Material = Enum.Material.SmoothPlastic
    p.Transparency = transparency
    p.Anchored = true
    p.CanCollide = canCollide
    p.TopSurface = Enum.SurfaceType.Smooth
    p.BottomSurface = Enum.SurfaceType.Smooth
    p.Parent = parent
    return p
end

local function construirTaponPared(): Model
    local spec = RoomPrefabCatalog.TAPON_PARED
    local model = Instance.new("Model")
    model.Name = spec.id
    model:SetAttribute("PrefabId", spec.id)

    local primary = crearPartBase(
        "PrimaryPart",
        Vector3.new(1, 1, 1),
        CFrame.new(0, 0, 0),
        Color3.fromRGB(255, 255, 255),
        1,
        false,
        model
    )
    model.PrimaryPart = primary

    local plug = crearPartBase(
        "PersianaSellada",
        Vector3.new(spec.width, spec.height, spec.thickness),
        CFrame.new(0, 0, 0),
        Color3.fromRGB(64, 70, 82),
        0,
        true,
        model
    )
    plug.Material = Enum.Material.Metal
    return model
end

local function construirModeloPrefabFallback(spec: RoomPrefabCatalog.PrefabSpec): Model?
    local box = spec.localFloorBox
    if not box then
        return nil
    end
    local w = box.maxX - box.minX
    local d = box.maxZ - box.minZ
    local cx = (box.minX + box.maxX) * 0.5
    local cz = (box.minZ + box.maxZ) * 0.5

    local model = Instance.new("Model")
    model.Name = spec.id
    model:SetAttribute("PrefabId", spec.id)
    model:SetAttribute("EsPasillo", spec.esPasillo)

    local primary = crearPartBase(
        spec.id .. "_Floor",
        Vector3.new(w, 1, d),
        CFrame.new(cx, spec.origPPY or 9.5, cz),
        spec.colorPiso,
        0,
        true,
        model
    )
    model.PrimaryPart = primary
    return model
end

function RoomPrefabBuilder.asegurarPrefabsEnServerStorage(): Folder
    local folder = ServerStorage:FindFirstChild("RoomPrefabs") :: Folder?
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = "RoomPrefabs"
        folder.Parent = ServerStorage
    end
    assert(folder, "No se pudo crear ServerStorage.RoomPrefabs")

    if not folder:FindFirstChild(RoomPrefabCatalog.TAPON_PARED.id) then
        local tapon = construirTaponPared()
        tapon.Parent = folder
    end

    if folder:FindFirstChild("Oficina_Extraida") and folder:FindFirstChild("Comedor_Extraido") then
        return folder
    end

    for prefabId, spec in pairs(RoomPrefabCatalog.PREFABS) do
        if not folder:FindFirstChild(prefabId) then
            local fallback = construirModeloPrefabFallback(spec)
            if fallback then
                fallback.Parent = folder
            end
        end
    end

    return folder
end

return RoomPrefabBuilder
