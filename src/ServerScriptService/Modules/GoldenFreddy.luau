--!strict
--[[
    GoldenFreddy.luau
    Ubicación: ServerScriptService.Modules.GoldenFreddy
    Propósito (POO - Clase Hija de Animatronico):
    - Reloj interno: 10 segundos. Empieza dormido (enojo 0) y lo despierta GameConfig.ESCALADO_ENOJO.
    - No camina ni usa A*: es una APARICIÓN, como en FNaF 1.
    - Solo actúa si el jugador está mirando las cámaras cuando la tirada del dado sale bien.
      En ese caso espera a que el jugador BAJE las cámaras y entonces se manifiesta frente a él.
    - Si el jugador vuelve a subir las cámaras dentro de 'duracionAparicion' segundos, desaparece
      y entra en enfriamiento. Si no lo hace a tiempo, lo atrapa (jumpscare).
    - La visibilidad/posición del modelo la gestiona Model3DSync al recibir el movimiento
      "Oficina" (aparece) o cualquier otro nodo (se oculta) vía SnapshotManager.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimatronicConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AnimatronicConfig"))
local Animatronico = require(script.Parent.Animatronico)
local SimClock = require(script.Parent.Core:WaitForChild("SimClock"))

local cfg = AnimatronicConfig.GoldenFreddy
local PASO_SONDEO = 0.25 -- Frecuencia con la que revisa si el jugador usa las cámaras

local GoldenFreddy = {}
GoldenFreddy.__index = GoldenFreddy
setmetatable(GoldenFreddy, { __index = Animatronico })

function GoldenFreddy.new(contexto: Animatronico.ContextoMultiverso)
    local self: any = Animatronico.new(cfg.nombre, cfg.intervalo, cfg.nodoInicial, contexto)
    setmetatable(self, GoldenFreddy)
    self.enojo = 0 -- Dormido hasta que GameConfig.ESCALADO_ENOJO lo despierte
    self.visible = false
    self.capturoJugador = false
    self.hiloAparicion = nil :: thread?
    return self
end

function GoldenFreddy:_camaraActiva(): boolean
    if self.obtenerCamaraActiva then
        return self.obtenerCamaraActiva() == true
    end
    return false
end

-- Se hace visible frente al jugador (Model3DSync reacciona al movimiento hacia "Oficina")
function GoldenFreddy:_manifestar()
    self.visible = true
    self:registrarMovimientoEnSnapshot("Oficina")
    print(string.format(
        "  👁️ [GoldenFreddy | %s] ¡IT'S ME! Se manifestó en la Oficina. El jugador tiene %ds para subir las cámaras.",
        self.lineaActual, cfg.duracionAparicion
    ))
end

-- Desaparece (el jugador subió las cámaras a tiempo) y entra en enfriamiento
function GoldenFreddy:_ahuyentar()
    self.visible = false
    self:registrarMovimientoEnSnapshot(self.lugarDeOrigen)
    print(string.format(
        "  ✨ [GoldenFreddy | %s] El jugador subió las cámaras. Se desvaneció (enfriamiento de %ds).",
        self.lineaActual, cfg.enfriamiento
    ))
    SimClock.esperar(cfg.enfriamiento)
    self.estaActivo = false
end

function GoldenFreddy:_cicloAparicion()
    -- Fase 1: esperar a que el jugador baje las cámaras
    while self.enEjecucion and self:_camaraActiva() do
        SimClock.esperar(PASO_SONDEO)
    end
    if not self.enEjecucion then
        self.estaActivo = false
        return
    end

    -- Fase 2: manifestarse
    self:_manifestar()

    -- Fase 3: ventana de reacción
    local restante = cfg.duracionAparicion
    while restante > 0 and self.enEjecucion do
        SimClock.esperar(PASO_SONDEO)
        restante -= PASO_SONDEO
        if self:_camaraActiva() then
            self:_ahuyentar()
            return
        end
    end
    if not self.enEjecucion then
        self.estaActivo = false
        return
    end

    -- Tiempo agotado: lo atrapa
    print(string.format("  💀 [GoldenFreddy | %s] El jugador no reaccionó a tiempo.", self.lineaActual))
    self.capturoJugador = true
    self:atraparJugador(cfg.puertaAtaque)
end

function GoldenFreddy:ejecutarAccion()
    if self.estaActivo or self.visible then
        return
    end

    -- Como en FNaF 1, solo se manifiesta ante quien está usando las cámaras
    if not self:_camaraActiva() then
        print(string.format("  [GoldenFreddy | %s] El jugador no está mirando las cámaras. Sigue dormido.", self.lineaActual))
        return
    end

    self.estaActivo = true
    self.hiloAparicion = task.spawn(function()
        self:_cicloAparicion()
    end)
end

function GoldenFreddy:volverAOrigen()
    self.visible = false
    self:registrarMovimientoEnSnapshot(self.lugarDeOrigen)
end

function GoldenFreddy:manejarBloqueoDePuerta(_pasillo: string)
    -- Es una aparición: las puertas no lo afectan
end

function GoldenFreddy:detenerReloj()
    if self.hiloAparicion and self.hiloAparicion ~= coroutine.running() then
        task.cancel(self.hiloAparicion)
    end
    self.hiloAparicion = nil
    local estabaVisible = self.visible
    Animatronico.detenerReloj(self)
    -- Si la noche termina sin que haya atrapado al jugador, se desvanece
    if estabaVisible and not self.capturoJugador then
        self:volverAOrigen()
    end
end

return GoldenFreddy
