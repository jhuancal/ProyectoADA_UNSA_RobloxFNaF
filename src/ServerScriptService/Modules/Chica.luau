--!strict
--[[
    Chica.luau
    Ubicación: ServerScriptService.Modules.Chica
    Propósito (POO - Clase Hija de Animatronico + Sabotaje Causal + A*):
    - Reloj interno: 5 segundos.
    - Busca al jugador usando SpaceTimeAStar:
      - Si el jugador está en la Oficina, pasa por Baños (detonando sabotaje causal)
        y avanza por el ala derecha hacia 'PasilloDerecho' -> 'Oficina'.
      - Si el jugador salió de la Oficina, lo persigue directamente hacia su sala actual.
    - Si la puerta derecha está cerrada en PasilloDerecho, queda bloqueada 5s y vuelve al Escenario.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimatronicConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AnimatronicConfig"))
local Animatronico = require(script.Parent.Animatronico)

local cfg = AnimatronicConfig.Chica

local Chica = {}
Chica.__index = Chica
setmetatable(Chica, { __index = Animatronico })

function Chica.new(contexto: Animatronico.ContextoMultiverso)
    local self = Animatronico.new(cfg.nombre, cfg.intervalo, cfg.nodoInicial, contexto)
    setmetatable(self, Chica)

    self.ruta = table.clone(cfg.ruta)
    self.indiceRuta = 1
    self.saboteoEsteCiclo = false
    return self
end

function Chica:volverAOrigen()
    self.indiceRuta = 1
    self.saboteoEsteCiclo = false
    Animatronico.volverAOrigen(self)
end

function Chica:_ejecutarSabotajeSiEnBanos()
    if self.nodoActual == "Banos" and not self.saboteoEsteCiclo and self.causalGraph and self.snapshotManager then
        self.saboteoEsteCiclo = true
        local estado = self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
        local tEvento = if estado then estado.tiempo else 0
        self.causalGraph:propagarEfectoMariposa({
            idEvento = "SABOTAJE_CHICA_" .. tostring(tEvento),
            lineaOrigen = self.lineaActual,
            tiempoEvento = math.max(0, tEvento - 5),
            tipoEfecto = "SABOTAJE_GENERADOR",
            impactoEnergia = cfg.impactoSabotaje,
            objetoAfectado = "BateriaReserva",
            nuevoEstadoObjeto = { nodo = "Banos", activo = false, integridad = 30 },
            descripcion = string.format("Chica saboteó BateríaReserva en Baños (%d%% energía causal)", cfg.impactoSabotaje),
        })
    end
end

function Chica:ejecutarAccion()
    if self.esperandoEnPuerta or self.estaActivo then
        return
    end
    self.estaActivo = true

    local estadoEscenario = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
    local tActual = if estadoEscenario then estadoEscenario.tiempo else 0
    local salaJugador = self:obtenerSalaYCeldaJugador()

    if salaJugador ~= "Oficina" and self.nodoActual == salaJugador then
        self:atraparJugador("persecución")
        return
    end

    -- Determinar meta según posición del jugador y si Chica ya visitó Baños en este ciclo
    local salaMeta: string
    if salaJugador ~= "Oficina" then
        salaMeta = salaJugador
    elseif self.nodoActual == "PasilloDerecho" then
        salaMeta = "Oficina"
    elseif not self.saboteoEsteCiclo and self.mapa and self.mapa.nodos and self.mapa.nodos["Banos"] then
        salaMeta = "Banos"
    else
        salaMeta = "PasilloDerecho"
    end

    if salaMeta == "Oficina" and self.nodoActual == "PasilloDerecho" then
        if estadoEscenario and estadoEscenario.puertaDerechaCerrada == true then
            print(string.format("[Chica | %s] Intentó entrar, pero la puerta derecha estaba cerrada.", self.lineaActual))
            self:manejarBloqueoDePuerta("PasilloDerecho")
            return
        end

        self:caminarHaciaSalaPacMan("Oficina", 0.36, function()
            local estFinal = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(self.lineaActual)
            if estFinal and estFinal.puertaDerechaCerrada == true and self.nodoActual ~= "Oficina" then
                self:manejarBloqueoDePuerta("PasilloDerecho")
            else
                self:registrarMovimientoEnSnapshot("Oficina")
                print("chica esta en la oficina")
                self:atraparJugador(cfg.puertaAtaque)
            end
        end)
        return
    end

    local siguienteNodo = salaMeta
    if self.astar then
        local caminoOptimo, costoAStar = self.astar:calcularRutaOptima(
            self.nodoActual,
            salaMeta,
            self.lineaActual,
            tActual
        )
        if #caminoOptimo >= 2 then
            siguienteNodo = caminoOptimo[2]
        end
        print(string.format(
            "  [Chica | A* en %s] Buscando a '%s' (meta '%s'): [%s] -> paso '%s' (f=%.1f)",
            self.lineaActual, salaJugador, salaMeta, table.concat(caminoOptimo, " -> "), siguienteNodo, costoAStar
        ))
    end

    self:caminarHaciaSalaPacMan(siguienteNodo, 0.36, function()
        self:_ejecutarSabotajeSiEnBanos()

        local salaAhora = self:obtenerSalaYCeldaJugador()
        if salaAhora ~= "Oficina" and self.nodoActual == salaAhora then
            self:atraparJugador("persecución")
            return
        end

        print(string.format(
            "  [Chica | %s] Llegó a '%s'. Flag desactivado (estaActivo=false) | %s",
            self.lineaActual, self.nodoActual, self.relojEntidad:toString()
        ))
        self.estaActivo = false
    end)
end

return Chica