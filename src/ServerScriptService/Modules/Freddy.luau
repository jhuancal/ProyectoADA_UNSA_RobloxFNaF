--!strict
--[[
    Freddy.luau
    Ubicación: ServerScriptService.Modules.Freddy
    Propósito (POO - Clase Hija de Animatronico):
    - Reloj interno: 6 segundos (más metódico y sigiloso que Bonnie y Chica).
    - Despierta en la segunda mitad de la noche (a partir de t=60s) y avanza usando
      SpaceTimeAStar hacia 'PasilloDerecho' para presionar la puerta derecha.
    - También protagoniza la secuencia de apagón eléctrico (0% de energía) gestionada
      por GameSession.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimatronicConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AnimatronicConfig"))
local Animatronico = require(script.Parent.Animatronico)
local SimClock = require(script.Parent.Core:WaitForChild("SimClock"))

local cfg = AnimatronicConfig.Freddy

local Freddy = {}
Freddy.__index = Freddy
setmetatable(Freddy, { __index = Animatronico })

function Freddy.new(contexto: Animatronico.ContextoMultiverso)
    local self = Animatronico.new(cfg.nombre, cfg.intervalo, cfg.nodoInicial, contexto)
    setmetatable(self, Freddy)
    self.enojo = 0 -- Empieza dormido en el Escenario hasta que GameConfig.ESCALADO_ENOJO lo despierte
    return self
end

function Freddy:volverAOrigen()
    self:registrarMovimientoEnSnapshot("Comedor")
    self.esperandoEnPuerta = false
    self.estaActivo = false
    print(string.format("  [Freddy | %s] Puerta derecha cerrada; retrocedió al Comedor.", self.lineaActual))
end

function Freddy:manejarBloqueoDePuerta(pasillo: string)
    if pasillo == "PasilloDerecho" then
        return
    end
    Animatronico.manejarBloqueoDePuerta(self, pasillo)
end

function Freddy:_verificarPuertaOficina()
    self.estaActivo = true
    self.esperandoEnPuerta = true

    print(string.format(
        "  🐻 [Freddy | %s] Acechando en 'PasilloDerecho'. Esperando %d segundos frente a la puerta derecha...",
        self.lineaActual, cfg.esperaEnPasillo
    ))

    SimClock.esperar(cfg.esperaEnPasillo)
    if not self.enEjecucion then
        self.esperandoEnPuerta = false
        self.estaActivo = false
        return
    end

    local salaJugActual = self:obtenerSalaYCeldaJugador()
    if salaJugActual ~= "Oficina" then
        self.esperandoEnPuerta = false
        self.estaActivo = false
        return
    end

    local estPresente = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
    local puertaCerrada = estPresente and estPresente.puertaDerechaCerrada == true

    if not puertaCerrada then
        self:registrarMovimientoEnSnapshot("Oficina")
        print("freddy entro a la oficina")
        self:atraparJugador(cfg.puertaAtaque)
    else
        self:volverAOrigen()
    end
end

function Freddy:ejecutarAccion()
    if self.esperandoEnPuerta or self.estaActivo then
        return
    end

    local estadoEscenario = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
    local tActual = if estadoEscenario then estadoEscenario.tiempo else 0
    local salaJugador = self:obtenerSalaYCeldaJugador()

    if salaJugador ~= "Oficina" and self.nodoActual == salaJugador then
        self:atraparJugador("persecución")
        return
    end

    if salaJugador == "Oficina" and self.nodoActual == "PasilloDerecho" then
        task.spawn(function()
            self:_verificarPuertaOficina()
        end)
        return
    end

    local salaObjetivo = if salaJugador == "Oficina" then "PasilloDerecho" else salaJugador
    local siguienteNodo = salaObjetivo

    if self.astar then
        local caminoOptimo, costoAStar = self.astar:calcularRutaOptima(
            self.nodoActual,
            salaObjetivo,
            self.lineaActual,
            tActual
        )
        if #caminoOptimo >= 2 then
            siguienteNodo = caminoOptimo[2]
        end
        print(string.format(
            "  [Freddy | A* en %s] Avanzando hacia '%s' (meta '%s'): [%s] -> paso '%s' (f=%.1f)",
            self.lineaActual, salaJugador, salaObjetivo, table.concat(caminoOptimo, " -> "), siguienteNodo, costoAStar
        ))
    end

    if siguienteNodo == "PasilloDerecho" and salaJugador == "Oficina" then
        self:caminarHaciaSalaPacMan("PasilloDerecho", cfg.velocidadPaso, function()
            local salaAhora = self:obtenerSalaYCeldaJugador()
            if salaAhora == "Oficina" then
                self:_verificarPuertaOficina()
            else
                self.estaActivo = false
            end
        end)
    else
        self:caminarHaciaSalaPacMan(siguienteNodo, cfg.velocidadPaso, function()
            local salaAhora = self:obtenerSalaYCeldaJugador()
            if salaAhora ~= "Oficina" and self.nodoActual == salaAhora then
                self:atraparJugador("persecución")
            else
                self.estaActivo = false
            end
        end)
    end
end

return Freddy
