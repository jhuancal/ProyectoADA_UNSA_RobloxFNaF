--!strict
--[[
    RoomPrefabCatalog.luau
    Ubicación: ReplicatedStorage.Shared.RoomPrefabCatalog
    Propósito:
    Catálogo maestro de los 20 modelos 3D reales extraídos en ServerStorage.RoomPrefabs
    (*_Extraido / *_Extraida), incluyendo:
    - Dimensiones exactas de piso relativo al PrimaryPart (localFloorBox)
    - Conectores físicos exactos (Con_*) con orientación, ancho y enlace canónico
    - Conversión de coordenadas 3D <-> 2D (CELL_STUDS_2D = 3.5 studs)
    - Rotación de vectores y bounding boxes para generación espontánea tipo R.E.P.O.
]]

export type Direction = "Norte" | "Sur" | "Este" | "Oeste"

export type FloorBox = {
    minX: number,
    maxX: number,
    minZ: number,
    maxZ: number,
}

export type ConnectorSpec = {
    name: string,
    side: Direction,
    width: number,
    relX: number,
    relY: number,
    relZ: number,
    targetModel: string?,
}

export type WorldConnector = {
    name: string,
    dir: Direction,
    width: number,
    worldX: number,
    worldY: number,
    worldZ: number,
    relX: number,
    relZ: number,
    targetModel: string?,
}

export type PrefabSpec = {
    id: string,
    canonicalRoomId: string,
    nombreVisible: string,
    esPasillo: boolean,
    colorPiso: Color3,
    colorPisoAlt: Color3?,
    tieneCamara: boolean,
    origPPY: number,
    localFloorBox: FloorBox,
    localFloorBoxes: { FloorBox }?,
    connectors: { ConnectorSpec },
    -- Alias opcionales para compatibilidad
    roleTag: string?,
}

local RoomPrefabCatalog = {}

RoomPrefabCatalog.CELL_STUDS_2D = 3.5
RoomPrefabCatalog.TILE_SIZE_STUDS = 24
RoomPrefabCatalog.WALL_HEIGHT_STUDS = 14
RoomPrefabCatalog.WALL_THICKNESS_STUDS = 1.5
RoomPrefabCatalog.DOOR_WIDTH_STUDS = 5
RoomPrefabCatalog.DOOR_HEIGHT_STUDS = 9
RoomPrefabCatalog.MACRO_STRIDE_2D = 6

RoomPrefabCatalog.DIRECTIONS = { "Norte", "Este", "Sur", "Oeste" } :: { Direction }

RoomPrefabCatalog.DIR_VECTORS = {
    Norte = { dx = 0,  dz = -1 },
    Este  = { dx = 1,  dz = 0 },
    Sur   = { dx = 0,  dz = 1 },
    Oeste = { dx = -1, dz = 0 },
} :: { [Direction]: { dx: number, dz: number } }

RoomPrefabCatalog.OPPOSITE_DIR = {
    Norte = "Sur",
    Sur   = "Norte",
    Este  = "Oeste",
    Oeste = "Este",
} :: { [Direction]: Direction }

local DIR_INDEX: { [Direction]: number } = {
    Norte = 0,
    Este  = 1,
    Sur   = 2,
    Oeste = 3,
}

-- Rota una celda o vector local (lx, lz) en cuartos de vuelta horarios (rot = 0..3) vistos desde +Y
function RoomPrefabCatalog.rotarCelda(lx: number, lz: number, rot: number): (number, number)
    local r = rot % 4
    if r == 0 then
        return lx, lz
    elseif r == 1 then
        return -lz, lx
    elseif r == 2 then
        return -lx, -lz
    else
        return lz, -lx
    end
end

function RoomPrefabCatalog.rotarVectorXZ(x: number, z: number, rot: number): (number, number)
    return RoomPrefabCatalog.rotarCelda(x, z, rot)
end

-- Rota una dirección cardinal en cuartos de vuelta horarios (rot = 0..3)
function RoomPrefabCatalog.rotarDireccion(dir: Direction, rot: number): Direction
    local idx = (DIR_INDEX[dir] + (rot % 4)) % 4
    return RoomPrefabCatalog.DIRECTIONS[idx + 1]
end

RoomPrefabCatalog.TAPON_PARED = {
    id = "TaponPared",
    width = RoomPrefabCatalog.DOOR_WIDTH_STUDS,
    height = RoomPrefabCatalog.DOOR_HEIGHT_STUDS,
    thickness = 1.5,
}

RoomPrefabCatalog.PREFABS = {
    Oficina_Extraida = {
        id = "Oficina_Extraida",
        canonicalRoomId = "Oficina",
        nombreVisible = "OFICINA",
        esPasillo = false,
        colorPiso = Color3.fromRGB(106, 134, 114),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -4.50, maxX = 4.50, minZ = -9.00, maxZ = 9.00 },
        connectors = {
            { name = "Con_Oeste_PasilloOeste", side = "Oeste", width = 5, relX = -5.25, relY = 0.66, relZ = 2.50, targetModel = "PasilloOeste_Extraido" },
            { name = "Con_Este_PasilloEste",   side = "Este",  width = 5, relX = 5.25,  relY = 0.66, relZ = 2.50, targetModel = "PasilloEste_Extraido" },
        },
        roleTag = "anchor",
    },

    PasilloOeste_Extraido = {
        id = "PasilloOeste_Extraido",
        canonicalRoomId = "PasilloIzquierdo",
        nombreVisible = "PASILLO OESTE",
        esPasillo = true,
        colorPiso = Color3.fromRGB(115, 130, 152),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -4.50, maxX = 4.50, minZ = -20.25, maxZ = 24.75 },
        connectors = {
            { name = "Con_Norte_Comedor",        side = "Norte", width = 9, relX = 0.00,  relY = 0.66, relZ = -21.00, targetModel = "Comedor_Extraido" },
            { name = "Con_Oeste_Closet",         side = "Oeste", width = 5, relX = -5.25, relY = 0.66, relZ = -6.75,  targetModel = "Closet_Extraido" },
            { name = "Con_Oeste_OficinaGerente", side = "Oeste", width = 5, relX = -5.25, relY = 0.66, relZ = 16.75,  targetModel = "OficinaGerente_Extraida" },
            { name = "Con_Este_Oficina",         side = "Este",  width = 5, relX = 5.25,  relY = 0.66, relZ = 17.75,  targetModel = "Oficina_Extraida" },
        },
        roleTag = "corridor",
    },

    PasilloEste_Extraido = {
        id = "PasilloEste_Extraido",
        canonicalRoomId = "PasilloDerecho",
        nombreVisible = "PASILLO ESTE",
        esPasillo = true,
        colorPiso = Color3.fromRGB(115, 130, 152),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -4.50, maxX = 4.50, minZ = -20.25, maxZ = 24.75 },
        connectors = {
            { name = "Con_Norte_Comedor", side = "Norte", width = 9, relX = 0.00,  relY = 0.66, relZ = -21.00, targetModel = "Comedor_Extraido" },
            { name = "Con_Oeste_Oficina", side = "Oeste", width = 5, relX = -5.25, relY = 0.66, relZ = 17.75,  targetModel = "Oficina_Extraida" },
        },
        roleTag = "corridor",
    },

    Comedor_Extraido = {
        id = "Comedor_Extraido",
        canonicalRoomId = "Comedor",
        nombreVisible = "COMEDOR",
        esPasillo = false,
        colorPiso = Color3.fromRGB(235, 228, 198),
        colorPisoAlt = Color3.fromRGB(218, 210, 178),
        tieneCamara = true,
        origPPY = 9.47,
        localFloorBox = { minX = -30.00, maxX = 30.00, minZ = -25.50, maxZ = 22.50 },
        connectors = {
            { name = "Con_Norte_Escenario",       side = "Norte", width = 24, relX = 0.00,   relY = 0.73, relZ = -26.25, targetModel = "Escenario_Extraido" },
            { name = "Con_Norte_Entrada",         side = "Norte", width = 7,  relX = 23.50,  relY = 0.73, relZ = -26.25, targetModel = "EntradaRecepcion_Extraida" },
            { name = "Con_Oeste_PartsAndService", side = "Oeste", width = 5,  relX = -30.75, relY = 0.73, relZ = -16.00, targetModel = "PartsAndService_Extraido" },
            { name = "Con_Oeste_PirateCove",      side = "Oeste", width = 16, relX = -30.75, relY = 0.73, relZ = 11.50,  targetModel = "CuevaPirata_Extraida" },
            { name = "Con_Este_Banos",            side = "Este",  width = 7,  relX = 30.75,  relY = 0.73, relZ = -14.00, targetModel = "PasilloBanos_Extraido" },
            { name = "Con_Sur_ZonaPremios",       side = "Sur",   width = 12, relX = -22.50, relY = 0.73, relZ = 23.25,  targetModel = "ZonaPeluches_Extraida" },
            { name = "Con_Sur_PasilloOeste",      side = "Sur",   width = 9,  relX = -10.50, relY = 0.73, relZ = 23.25,  targetModel = "PasilloOeste_Extraido" },
            { name = "Con_Sur_PasilloEste",       side = "Sur",   width = 9,  relX = 10.50,  relY = 0.73, relZ = 23.25,  targetModel = "PasilloEste_Extraido" },
            { name = "Con_Sur_Cocina",            side = "Sur",   width = 5,  relX = 23.50,  relY = 0.73, relZ = 23.25,  targetModel = "Cocina_Extraida" },
        },
        roleTag = "hub",
    },

    Closet_Extraido = {
        id = "Closet_Extraido",
        canonicalRoomId = "Closet",
        nombreVisible = "CLOSET",
        esPasillo = false,
        colorPiso = Color3.fromRGB(110, 126, 120),
        tieneCamara = true,
        origPPY = 9.47,
        localFloorBox = { minX = -5.75, maxX = 4.25, minZ = -5.25, maxZ = 5.25 },
        connectors = {
            { name = "Con_Este_PasilloOeste", side = "Este", width = 5, relX = 5.00, relY = 0.73, relZ = 0.25, targetModel = "PasilloOeste_Extraido" },
        },
        roleTag = "leaf",
    },

    OficinaGerente_Extraida = {
        id = "OficinaGerente_Extraida",
        canonicalRoomId = "OficinaGerente",
        nombreVisible = "GERENCIA",
        esPasillo = false,
        colorPiso = Color3.fromRGB(124, 138, 126),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -8.00, maxX = 8.00, minZ = -7.50, maxZ = 7.50 },
        connectors = {
            { name = "Con_Este_PasilloOeste", side = "Este", width = 5, relX = 8.75, relY = 0.66, relZ = 3.00, targetModel = "PasilloOeste_Extraido" },
        },
        roleTag = "leaf",
    },

    ZonaPeluches_Extraida = {
        id = "ZonaPeluches_Extraida",
        canonicalRoomId = "ZonaPeluches",
        nombreVisible = "PELUCHES",
        esPasillo = false,
        colorPiso = Color3.fromRGB(168, 132, 178),
        tieneCamara = false,
        origPPY = 9.47,
        localFloorBox = { minX = -5.50, maxX = 5.50, minZ = -2.25, maxZ = 3.75 },
        connectors = {
            { name = "Con_Norte_Comedor", side = "Norte", width = 12, relX = -1.00, relY = 0.73, relZ = -3.00, targetModel = "Comedor_Extraido" },
        },
        roleTag = "leaf",
    },

    Cocina_Extraida = {
        id = "Cocina_Extraida",
        canonicalRoomId = "Cocina",
        nombreVisible = "COCINA",
        esPasillo = false,
        colorPiso = Color3.fromRGB(205, 185, 132),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -11.25, maxX = 11.25, minZ = -10.50, maxZ = 10.50 },
        connectors = {
            { name = "Con_Norte_Comedor",  side = "Norte", width = 5, relX = -4.25, relY = 0.66, relZ = -11.25, targetModel = "Comedor_Extraido" },
            { name = "Con_Este_ZonaCarga", side = "Este",  width = 5, relX = 12.00, relY = 0.66, relZ = -6.00,  targetModel = "ZonaCarga_Extraida" },
            { name = "Con_Sur_Exterior",   side = "Sur",   width = 5, relX = 4.25,  relY = 0.66, relZ = 11.25,  targetModel = nil },
        },
        roleTag = "room",
    },

    ZonaCarga_Extraida = {
        id = "ZonaCarga_Extraida",
        canonicalRoomId = "ZonaCarga",
        nombreVisible = "ZONA CARGA",
        esPasillo = false,
        colorPiso = Color3.fromRGB(154, 146, 126),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -18.12, maxX = 18.13, minZ = -11.25, maxZ = 11.25 },
        connectors = {
            { name = "Con_Oeste_Cocina", side = "Oeste", width = 5,  relX = -18.88, relY = 0.66, relZ = -5.25, targetModel = "Cocina_Extraida" },
            { name = "Con_Sur_Carga1",   side = "Sur",   width = 10, relX = -11.62, relY = 0.66, relZ = 12.00, targetModel = nil },
            { name = "Con_Sur_Carga2",   side = "Sur",   width = 10, relX = 8.88,   relY = 0.66, relZ = 12.00, targetModel = nil },
        },
        roleTag = "leaf",
    },

    CuevaPirata_Extraida = {
        id = "CuevaPirata_Extraida",
        canonicalRoomId = "CuevaPirata",
        nombreVisible = "CUEVA PIRATA",
        esPasillo = false,
        colorPiso = Color3.fromRGB(142, 118, 152),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -5.00, maxX = 3.50, minZ = -8.00, maxZ = 8.00 },
        connectors = {
            { name = "Con_Este_Comedor", side = "Este", width = 16, relX = 4.25, relY = 0.66, relZ = 0.00, targetModel = "Comedor_Extraido" },
        },
        roleTag = "leaf",
    },

    PartsAndService_Extraido = {
        id = "PartsAndService_Extraido",
        canonicalRoomId = "SalaSeguridad",
        nombreVisible = "PARTS & SERV.",
        esPasillo = false,
        colorPiso = Color3.fromRGB(110, 128, 138),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -6.50, maxX = 6.50, minZ = -8.50, maxZ = 8.50 },
        connectors = {
            { name = "Con_Este_Comedor", side = "Este", width = 5, relX = 7.25, relY = 0.66, relZ = -2.00, targetModel = "Comedor_Extraido" },
        },
        roleTag = "leaf",
    },

    Escenario_Extraido = {
        id = "Escenario_Extraido",
        canonicalRoomId = "Escenario",
        nombreVisible = "ESCENARIO",
        esPasillo = false,
        colorPiso = Color3.fromRGB(148, 118, 146),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -12.00, maxX = 12.00, minZ = -6.00, maxZ = 4.50 },
        connectors = {
            { name = "Con_Sur_Comedor",   side = "Sur",   width = 24, relX = 0.00,   relY = 0.66, relZ = 5.25,  targetModel = "Comedor_Extraido" },
            { name = "Con_Oeste_Control", side = "Oeste", width = 5,  relX = -12.75, relY = 0.66, relZ = -1.00, targetModel = "Backstage_Extraido" },
        },
        roleTag = "leaf",
    },

    PasilloBanos_Extraido = {
        id = "PasilloBanos_Extraido",
        canonicalRoomId = "PasilloBanos",
        nombreVisible = "PASILLO BAÑOS",
        esPasillo = true,
        colorPiso = Color3.fromRGB(115, 130, 152),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -4.38, maxX = 4.37, minZ = -20.00, maxZ = 20.00 },
        connectors = {
            { name = "Con_Norte_SafeRoom",    side = "Norte", width = 4.8, relX = 0.03,  relY = 0.66, relZ = -20.75, targetModel = "PasilloSafeRoom_Extraido" },
            { name = "Con_Oeste_Comedor",     side = "Oeste", width = 7,   relX = -5.12, relY = 0.66, relZ = -11.50, targetModel = "Comedor_Extraido" },
            { name = "Con_Este_BanoHombres",  side = "Este",  width = 4.5, relX = 5.12,  relY = 0.66, relZ = -8.75,  targetModel = "BanoHombres_Extraido" },
            { name = "Con_Este_BanoMujeres",  side = "Este",  width = 4.5, relX = 5.12,  relY = 0.66, relZ = 6.75,   targetModel = "BanoMujeres_Extraido" },
        },
        roleTag = "corridor",
    },

    BanoHombres_Extraido = {
        id = "BanoHombres_Extraido",
        canonicalRoomId = "Banos",
        nombreVisible = "BAÑO HOMBRES",
        esPasillo = false,
        colorPiso = Color3.fromRGB(118, 152, 138),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -20.87, maxX = 14.00, minZ = -6.13, maxZ = 6.12 },
        connectors = {
            { name = "Con_Oeste_PasilloBanos", side = "Oeste", width = 4.5, relX = -21.62, relY = 0.66, relZ = 0.12, targetModel = "PasilloBanos_Extraido" },
        },
        roleTag = "leaf",
    },

    BanoMujeres_Extraido = {
        id = "BanoMujeres_Extraido",
        canonicalRoomId = "BanoMujeres",
        nombreVisible = "BAÑO MUJERES",
        esPasillo = false,
        colorPiso = Color3.fromRGB(130, 148, 162),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -20.87, maxX = 14.00, minZ = -6.13, maxZ = 6.12 },
        connectors = {
            { name = "Con_Oeste_PasilloBanos", side = "Oeste", width = 4.5, relX = -21.62, relY = 0.66, relZ = -0.13, targetModel = "PasilloBanos_Extraido" },
        },
        roleTag = "leaf",
    },

    EntradaRecepcion_Extraida = {
        id = "EntradaRecepcion_Extraida",
        canonicalRoomId = "EntradaRecepcion",
        nombreVisible = "RECEPCIÓN",
        esPasillo = false,
        colorPiso = Color3.fromRGB(152, 168, 138),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -6.25, maxX = 6.75, minZ = -12.00, maxZ = 12.00 },
        connectors = {
            { name = "Con_Oeste_PasilloEntrada",  side = "Oeste", width = 10.5, relX = -7.00, relY = 0.66, relZ = -6.25, targetModel = "PasilloEntrada_Extraido" },
            { name = "Con_Sur_Comedor",           side = "Sur",   width = 7,    relX = 0.25,  relY = 0.66, relZ = 12.75, targetModel = "Comedor_Extraido" },
            { name = "Con_Este_PasilloSafeRoom",  side = "Este",  width = 6,    relX = 8.00,  relY = 0.66, relZ = 7.00,  targetModel = "PasilloSafeRoom_Extraido" },
        },
        roleTag = "hub",
    },

    PasilloEntrada_Extraido = {
        id = "PasilloEntrada_Extraido",
        canonicalRoomId = "PasilloEntrada",
        nombreVisible = "PAS. ENTRADA",
        esPasillo = true,
        colorPiso = Color3.fromRGB(115, 130, 152),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -7.00, maxX = 6.50, minZ = -6.00, maxZ = 6.00 },
        connectors = {
            { name = "Con_Norte_Exterior",   side = "Norte", width = 7,    relX = 1.00,  relY = 0.66, relZ = -7.25, targetModel = nil },
            { name = "Con_Este_Recepcion",   side = "Este",  width = 10.5, relX = 7.25,  relY = 0.66, relZ = -0.25, targetModel = "EntradaRecepcion_Extraida" },
        },
        roleTag = "corridor",
    },

    Backstage_Extraido = {
        id = "Backstage_Extraido",
        canonicalRoomId = "Backstage",
        nombreVisible = "BACKSTAGE",
        esPasillo = false,
        colorPiso = Color3.fromRGB(122, 146, 128),
        tieneCamara = true,
        origPPY = 9.54,
        localFloorBox = { minX = -19.00, maxX = 8.00, minZ = -5.00, maxZ = 17.00 },
        localFloorBoxes = {
            { minX = -8.00,  maxX = 8.00,  minZ = -5.00, maxZ = 5.00 },
            { minX = -19.00, maxX = -8.00, minZ = -5.00, maxZ = 17.00 },
        },
        connectors = {
            { name = "Con_Este_Cola", side = "Este", width = 5, relX = -7.25, relY = 0.66, relZ = 11.50, targetModel = "Escenario_Extraido" },
        },
        roleTag = "leaf",
    },

    PasilloSafeRoom_Extraido = {
        id = "PasilloSafeRoom_Extraido",
        canonicalRoomId = "PasilloSafeRoom",
        nombreVisible = "PAS. SEGURIDAD",
        esPasillo = true,
        colorPiso = Color3.fromRGB(115, 130, 152),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -8.70, maxX = 8.80, minZ = -6.00, maxZ = 6.00 },
        connectors = {
            { name = "Con_Oeste_Recepcion",    side = "Oeste", width = 6,   relX = -9.45, relY = 0.66, relZ = -1.90, targetModel = "EntradaRecepcion_Extraida" },
            { name = "Con_Sur_PasilloBanos",   side = "Sur",   width = 4.8, relX = -4.80, relY = 0.66, relZ = 6.85,  targetModel = "PasilloBanos_Extraido" },
            { name = "Con_Este_SafeRoom",      side = "Este",  width = 6.5, relX = 9.55,  relY = 0.66, relZ = -0.15, targetModel = "SafeRoom_Extraido" },
        },
        roleTag = "corridor",
    },

    SafeRoom_Extraido = {
        id = "SafeRoom_Extraido",
        canonicalRoomId = "FuenteEnergia",
        nombreVisible = "FUENTE ENERGÍA",
        esPasillo = false,
        colorPiso = Color3.fromRGB(98, 158, 128),
        tieneCamara = false,
        origPPY = 9.54,
        localFloorBox = { minX = -7.70, maxX = 9.00, minZ = -10.50, maxZ = 10.50 },
        connectors = {
            { name = "Con_Oeste_PasilloSafeRoom", side = "Oeste", width = 6.5, relX = -8.45, relY = 0.66, relZ = -0.15, targetModel = "PasilloSafeRoom_Extraido" },
        },
        roleTag = "energy",
    },
} :: { [string]: PrefabSpec }

local function rotarFloorBox(
    lb: FloorBox,
    worldPos: { x: number, y: number, z: number },
    rot: number
): FloorBox
    local cornersX = { lb.minX, lb.maxX }
    local cornersZ = { lb.minZ, lb.maxZ }
    local minX, maxX = math.huge, -math.huge
    local minZ, maxZ = math.huge, -math.huge
    for _, cx in ipairs(cornersX) do
        for _, cz in ipairs(cornersZ) do
            local rx, rz = RoomPrefabCatalog.rotarVectorXZ(cx, cz, rot)
            local wx = worldPos.x + rx
            local wz = worldPos.z + rz
            if wx < minX then minX = wx end
            if wx > maxX then maxX = wx end
            if wz < minZ then minZ = wz end
            if wz > maxZ then maxZ = wz end
        end
    end
    return {
        minX = minX,
        maxX = maxX,
        minZ = minZ,
        maxZ = maxZ,
    }
end

function RoomPrefabCatalog.obtenerCajasLocales(prefabId: string): { FloorBox }
    local spec = RoomPrefabCatalog.PREFABS[prefabId]
    assert(spec, "Prefab desconocido: " .. tostring(prefabId))
    if spec.localFloorBoxes and #spec.localFloorBoxes > 0 then
        return spec.localFloorBoxes
    end
    return { spec.localFloorBox }
end

function RoomPrefabCatalog.obtenerFloorBoxMundial(
    prefabId: string,
    worldPos: { x: number, y: number, z: number },
    rot: number
): FloorBox
    local spec = RoomPrefabCatalog.PREFABS[prefabId]
    assert(spec, "Prefab desconocido: " .. tostring(prefabId))
    return rotarFloorBox(spec.localFloorBox, worldPos, rot)
end

function RoomPrefabCatalog.obtenerFloorBoxesMundiales(
    prefabId: string,
    worldPos: { x: number, y: number, z: number },
    rot: number
): { FloorBox }
    local localBoxes = RoomPrefabCatalog.obtenerCajasLocales(prefabId)
    local result: { FloorBox } = {}
    for _, lb in ipairs(localBoxes) do
        table.insert(result, rotarFloorBox(lb, worldPos, rot))
    end
    return result
end

function RoomPrefabCatalog.obtenerConectoresMundiales(
    prefabId: string,
    worldPos: { x: number, y: number, z: number },
    rot: number
): { WorldConnector }
    local spec = RoomPrefabCatalog.PREFABS[prefabId]
    assert(spec, "Prefab desconocido: " .. tostring(prefabId))
    local list: { WorldConnector } = {}
    for _, con in ipairs(spec.connectors) do
        local rx, rz = RoomPrefabCatalog.rotarVectorXZ(con.relX, con.relZ, rot)
        table.insert(list, {
            name = con.name,
            dir = RoomPrefabCatalog.rotarDireccion(con.side, rot),
            width = con.width,
            worldX = worldPos.x + rx,
            worldY = worldPos.y + con.relY,
            worldZ = worldPos.z + rz,
            relX = rx,
            relZ = rz,
            targetModel = con.targetModel,
        })
    end
    return list
end

return RoomPrefabCatalog
