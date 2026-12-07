--!strict
--[[
    GameConfig.luau
    Ubicación: ReplicatedStorage.Shared.GameConfig
    Propósito:
    Centraliza todas las constantes globales de reglas de juego, duración,
    energía, drenaje por puertas, penalizaciones de A* y escalado por hora.
    Solo contiene datos declarativos (sin funciones).
]]

local GameConfig = {
    DURACION_NOCHE = 140,
    INTERVALO_HORA = 20,
    ENERGIA_INICIAL = 100,
    TASA_DRENAJE_INICIAL = 1,

    -- Cada cuántos segundos de SimClock se drena energía según nivel de carga (puertas + cámaras + luces)
    INTERVALO_DRENAJE_POR_PUERTAS = {
        [0] = 5,
        [1] = 2.5,
        [2] = 1.5,
        [3] = 1,
        [4] = 0.7,
        [5] = 0.5,
    },

    -- Configuración de generación procedural del mapa (prefabs reales 3D/2D)
    SEMILLA_MAPA_INICIAL = 202611,
    MODULOS_MAPA_DEFECTO = 16,
    SPAWN_3D_PROCEDURAL = true, -- Genera Workspace.ProceduralMap3D desde ServerStorage.RoomPrefabs

    -- Lobby / Matchmaking / ReserveServer
    MAX_JUGADORES_PARTIDA = 8,
    MAX_JUGADORES_LOBBY = 40,
    TAMANOS_GRUPO_PERMITIDOS = { 1, 2, 4, 6, 8 },

    -- Expansión Perezosa de Frontera (Lazy Frontier) y Streaming 3D por Radio Activo
    FRONTERA_RADIO_BFS = 2,
    FRONTERA_MAX_NUEVOS_POR_PASO = 6,
    STREAM_RADIO_CARGA_JUGADOR = 3,
    STREAM_RADIO_MANTENER_JUGADOR = 5,
    STREAM_COOLDOWN_DESPAWN = 3.0,
    DISTANCIA_CAPTURA_3D_STUDS = 7.5,

    -- Pesos heurísticos de SpaceTimeAStar
    PENALIZACION_PUERTA_CERRADA_ASTAR = 50,
    BONO_SENUELO_ASTAR = 0.2,

    -- Evento guionizado de bifurcación y señuelo de Guardia_Beta
    EVENTO_GUARDIA_BETA = {
        segundo = 40,
        lineaOrigen = "L0",
        tiempoSalto = 15,
        objeto = "SenueloSonoro",
        sala = "Comedor",
        bonoEnergia = 15,
        motivo = "Salto táctico de Guardia_Beta al pasado",
    },

    -- Incremento de enojo por cada marca horaria (segundos transcurridos)
    ESCALADO_ENOJO = {
        [20] = { Bonnie = 1 },
        [40] = { Bonnie = 1, Chica = 1 },
        [60] = { Bonnie = 1, Chica = 1, Foxy = 1, Freddy = 1 },
        [80] = { Bonnie = 2, Freddy = 1, GoldenFreddy = 2 },
        [100] = { Bonnie = 2, Chica = 2, Freddy = 1, GoldenFreddy = 2 },
        [120] = { Bonnie = 2, Chica = 2, Foxy = 2, Freddy = 2, GoldenFreddy = 3 },
    },
}

return GameConfig
