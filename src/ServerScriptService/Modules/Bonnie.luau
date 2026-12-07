--!strict
--[[
    Bonnie.luau
    Ubicación: ServerScriptService.Modules.Bonnie
    Propósito (POO - Clase Hija de Animatronico + Búsqueda Heurística A*):
    - Reloj interno: 3 segundos.
    - Busca activamente al jugador usando SpaceTimeAStar:
      - Si el jugador está en la Oficina, avanza habitación por habitación hacia 'PasilloIzquierdo'.
      - Si el jugador salió de la Oficina, lo persigue directamente hacia su sala actual.
    - Lógica en PasilloIzquierdo (cuando el jugador está en Oficina):
      Al llegar a PasilloIzquierdo, Bonnie espera frente a la puerta izquierda:
      - Si la puerta izquierda está ABIERTA: entra a Oficina y atrapa al jugador.
      - Si la puerta izquierda está CERRADA: regresa al 'Escenario'.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimatronicConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AnimatronicConfig"))
local Animatronico = require(script.Parent.Animatronico)
local SimClock = require(script.Parent.Core:WaitForChild("SimClock"))

local cfg = AnimatronicConfig.Bonnie

local Bonnie = {}
Bonnie.__index = Bonnie
setmetatable(Bonnie, { __index = Animatronico })

function Bonnie.new(contexto: Animatronico.ContextoMultiverso)
    local self = Animatronico.new(cfg.nombre, cfg.intervalo, cfg.nodoInicial, contexto)
    setmetatable(self, Bonnie)

    self.nodosDisponibles = {} :: { string }
    self:reiniciarNodos()
    return self
end

function Bonnie:reiniciarNodos()
    self.nodosDisponibles = table.clone(cfg.candidatos)
end

function Bonnie:volverAOrigen()
    self:reiniciarNodos()
    self:registrarMovimientoEnSnapshot(self.lugarDeOrigen)
    self.esperandoEnPuerta = false
    self.estaActivo = false
    print(string.format("  [Bonnie | %s] Regresó al Escenario y reinició búsqueda.", self.lineaActual))
end

function Bonnie:manejarBloqueoDePuerta(pasillo: string)
    if pasillo == "PasilloIzquierdo" then
        return
    end
    Animatronico.manejarBloqueoDePuerta(self, pasillo)
end

function Bonnie:_verificarPuertaOficina()
    self.estaActivo = true
    self.esperandoEnPuerta = true

    print(string.format(
        "  👀 [Bonnie | %s] Llegó a 'PasilloIzquierdo'. Esperando %d segundos frente a la puerta...",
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
    local puertaCerrada = estPresente and estPresente.puertaIzquierdaCerrada == true

    if not puertaCerrada then
        self:registrarMovimientoEnSnapshot("Oficina")
        print("bonnie esta en la oficina")
        self:atraparJugador(cfg.puertaAtaque)
    else
        print("intento ingresar por el lado izquierdo y no pudo")
        self:volverAOrigen()
    end
end

function Bonnie:ejecutarAccion()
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

    if salaJugador == "Oficina" and self.nodoActual == "PasilloIzquierdo" then
        task.spawn(function()
            self:_verificarPuertaOficina()
        end)
        return
    end

    local salaObjetivo = if salaJugador == "Oficina" then "PasilloIzquierdo" else salaJugador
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
            "  [Bonnie | A* en %s] Persiguiendo a '%s' (meta '%s'): [%s] -> paso '%s' (f=%.1f)",
            self.lineaActual, salaJugador, salaObjetivo, table.concat(caminoOptimo, " -> "), siguienteNodo, costoAStar
        ))
    end

    if siguienteNodo == "PasilloIzquierdo" and salaJugador == "Oficina" then
        self:caminarHaciaSalaPacMan("PasilloIzquierdo", cfg.velocidadPaso, function()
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

return Bonnie