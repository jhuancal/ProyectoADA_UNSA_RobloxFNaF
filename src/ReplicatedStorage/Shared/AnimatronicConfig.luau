--!strict
local AnimatronicConfig = {
    ENOJO_INICIAL = 1,
    DADO_MAX = 20,
    TIEMPO_ESPERA_PUERTA = 5,

    Bonnie = {
        nombre = "Bonnie",
        intervalo = 3,
        nodoInicial = "Escenario",
        velocidadPaso = 0.32,
        esperaEnPasillo = 5,
        puertaAtaque = "izquierda",
        candidatos = {
            "Backstage",
            "Comedor",
            "PasilloIzquierdo",
        },
    },

    Chica = {
        nombre = "Chica",
        intervalo = 5,
        nodoInicial = "Escenario",
        demoraMovimiento = 2,
        impactoSabotaje = -8,
        puertaAtaque = "derecha",
        ruta = {
            "Escenario",
            "Comedor",
            "Banos",
            "PasilloDerecho",
            "Oficina",
        },
    },

    Foxy = {
        nombre = "Foxy",
        intervalo = 7,
        nodoInicial = "CuevaPirata",
        velocidadSprint = 0.16,
        maxLineasCreadas = 3,
        tiempoMinBifurcacion = 15,
        saltoPasadoSegundos = 12,
        puertaAtaque = "izquierda",
    },

    Freddy = {
        nombre = "Freddy",
        intervalo = 6,
        nodoInicial = "Escenario",
        velocidadPaso = 0.42,
        esperaEnPasillo = 4,
        puertaAtaque = "derecha",
    },

    -- Golden Freddy: aparición (no camina). Solo se manifiesta si el jugador estuvo mirando
    -- las cámaras y las baja; si no vuelve a subirlas a tiempo, lo atrapa.
    GoldenFreddy = {
        nombre = "GoldenFreddy",
        intervalo = 10,
        nodoInicial = "Escenario", -- Posición lógica en reposo (el modelo permanece oculto)
        duracionAparicion = 7, -- Segundos que tiene el jugador para subir las cámaras
        distanciaAparicion = 8, -- Studs frente al jugador
        enfriamiento = 12, -- Segundos de descanso tras ser ahuyentado
        puertaAtaque = "aparición",
    },
}

return AnimatronicConfig
