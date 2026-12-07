--!strict
--[[
    Foxy.luau
    Ubicación: ServerScriptService.Modules.Foxy
    Propósito (POO - Clase Hija de Animatronico + Bifurcación del Árbol de Multiversos 5D):
    - Reloj interno: 7 segundos.
    - Mecánica de 3 fases en Cueva Pirata.
    - En Fase 3, ejecuta un sprint rápido por las salas hacia la posición actual del jugador.
    - Si el jugador está en la Oficina y la puerta izquierda está cerrada, queda bloqueado en
      PasilloIzquierdo 5 segundos y regresa a CuevaPirata reiniciando a Fase 1.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimatronicConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AnimatronicConfig"))
local Animatronico = require(script.Parent.Animatronico)

local cfg = AnimatronicConfig.Foxy

local Foxy = {}
Foxy.__index = Foxy
setmetatable(Foxy, { __index = Animatronico })

function Foxy.new(contexto: Animatronico.ContextoMultiverso)
    local self = Animatronico.new(cfg.nombre, cfg.intervalo, cfg.nodoInicial, contexto)
    setmetatable(self, Foxy)

    self.fase = 1
    self.maxLineasCreadas = cfg.maxLineasCreadas
    self.lineasCreadasPorFoxy = 0
    return self
end

function Foxy:volverAOrigen()
    self.fase = 1
    self:registrarMovimientoEnSnapshot(self.lugarDeOrigen)
    print(string.format("  [Foxy | %s] Regresó a la Cueva Pirata (Fase 1/3) | %s", self.lineaActual, self.relojEntidad:toString()))
end

function Foxy:ejecutarAccion()
    if self.esperandoEnPuerta or self.estaActivo then
        return
    end

    if self.fase == 1 then
        self.fase = 2
        print(string.format("  [Foxy | %s] Se asoma tras las cortinas de la Cueva Pirata (Fase 2/3).", self.lineaActual))

    elseif self.fase == 2 then
        self.fase = 3
        print(string.format("  [Foxy | %s] ¡Sale de la cortina listo para correr y rasgar el espacio-tiempo! (Fase 3/3).", self.lineaActual))

    elseif self.fase == 3 then
        self.estaActivo = true
        local salaJugador = self:obtenerSalaYCeldaJugador()

        -- [PROTOTIPO 5D - DESACTIVADO PARA ESTA VERSIÓN]
        -- La bifurcación temporal al pasado de Foxy queda reservada para una futura actualización.
        --[[
        if self.timelineTree and self.snapshotManager and self.lineasCreadasPorFoxy < self.maxLineasCreadas then
            local estadoActual = self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
            local tActual = if estadoActual then estadoActual.tiempo else 0

            if tActual >= cfg.tiempoMinBifurcacion and (estadoActual.puertaIzquierdaCerrada or self.enojo >= 2) then
                local tPasado = math.max(5, tActual - cfg.saltoPasadoSegundos)
                self.lineasCreadasPorFoxy += 1
                local nuevoEscenario = self.timelineTree:bifurcarLinea(
                    self.lineaActual,
                    tPasado,
                    "Sprint Cuántico de Foxy hacia el pasado"
                )
                self:cambiarEscenario(nuevoEscenario.id, "PasilloIzquierdo", nuevoEscenario)
            end
        end
        ]]

        local destinoSprint = if salaJugador == "Oficina" then "PasilloIzquierdo" else salaJugador
        print(string.format(
            "  [Foxy | %s] ¡¡ALERTA!! Foxy corre a máxima velocidad hacia '%s' (vía '%s')!",
            self.lineaActual, salaJugador, destinoSprint
        ))

        self:caminarHaciaSalaPacMan(destinoSprint, cfg.velocidadSprint, function()
            local estado = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
            local puertaCerrada = estado and estado.puertaIzquierdaCerrada == true
            local salaAhora = self:obtenerSalaYCeldaJugador()

            if salaAhora == "Oficina" then
                if puertaCerrada then
                    print(string.format(
                        "  💥 [Foxy | %s] ¡BANG BANG! La puerta izquierda está CERRADA. Foxy golpea la puerta y queda bloqueado.",
                        self.lineaActual
                    ))
                    self:manejarBloqueoDePuerta("PasilloIzquierdo")
                else
                    self:registrarMovimientoEnSnapshot("Oficina")
                    print("foxy alcanzo al jugador en Oficina")
                    self:atraparJugador(cfg.puertaAtaque)
                end
            elseif self.nodoActual == salaAhora then
                self:registrarMovimientoEnSnapshot(salaAhora)
                print("foxy alcanzo al jugador en " .. salaAhora)
                self:atraparJugador("persecución")
            else
                -- El jugador se movió de sala durante el sprint: seguir persiguiendo en el próximo tick
                self.estaActivo = false
            end
        end)
    end
end

return Foxy