--!strict
--[[
    GameSession.luau
    Ubicación: ServerScriptService.Modules.Core.GameSession
    Propósito (Encapsulación POO de la Sesión de Juego):
    Encapsula todo el motor 5D Multiverse FNAF (Mapa, Snapshots, TimelineTree,
    CausalGraph, SpaceTimeAStar, Animatrónicos y Reloj Global de 140s).
    Permite mantener el juego en espera ("LOBBY") y arrancarlo bajo demanda
    mediante session:iniciar().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local LazyFrontierEngine = require(Shared:WaitForChild("LazyFrontierEngine"))
local MapGraph = require(Shared:WaitForChild("MapGraph"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local ProceduralMapGenerator = require(Shared:WaitForChild("ProceduralMapGenerator"))
local RoomSpaceConfig = require(Shared:WaitForChild("RoomSpaceConfig"))

local Modules = ServerScriptService:WaitForChild("Modules")
local Core = Modules:WaitForChild("Core")
local Entities = Modules:WaitForChild("Entities")

local ActiveRadiusStreamer = require(Core:WaitForChild("ActiveRadiusStreamer"))
local SnapshotManager = require(Core:WaitForChild("SnapshotManager"))
local TimelineTree = require(Core:WaitForChild("TimelineTree"))
local CausalGraph = require(Core:WaitForChild("CausalGraph"))
local SpaceTimeAStar = require(Core:WaitForChild("SpaceTimeAStar"))
local Model3DSync = require(Core:WaitForChild("Model3DSync"))
local Map3DSpawner = require(Core:WaitForChild("Map3DSpawner"))

local Bonnie = require(Modules:WaitForChild("Bonnie"))
local Chica = require(Modules:WaitForChild("Chica"))
local Foxy = require(Modules:WaitForChild("Foxy"))
local Freddy = require(Modules:WaitForChild("Freddy"))
local GoldenFreddy = require(Modules:WaitForChild("GoldenFreddy"))
local MultiversePlayer = require(Entities:WaitForChild("MultiversePlayer"))

local SimClock = require(Core:WaitForChild("SimClock"))
local DebugBridge = require(Modules:WaitForChild("Debug"):WaitForChild("DebugBridge"))

local GameSession = {}
GameSession.__index = GameSession

function GameSession.new()
    local self = setmetatable({}, GameSession)

    self.estado = "LOBBY" :: NetworkProtocol.GameStateType
    self.remotos = NetworkProtocol.obtenerRemotos()
    self.hiloPrincipal = nil :: thread?
    self.hiloRastreoJugador = nil :: thread?
    self.hiloHud = nil :: thread?
    self.hiloApagon = nil :: thread?
    self.conModel3D = nil :: RBXScriptConnection?
    self.conPuertas3D = nil :: RBXScriptConnection?
    self.semillaActual = GameConfig.SEMILLA_MAPA_INICIAL
    self.activarMapa3D = true
    self.layoutActual = nil :: any
    self.nocheActual = 1
    self.tiempoNocheActual = 0
    self.camaraActiva = false
    self.lucesOficinaActivas = 0
    self.enApagon = false
    self.jugadoresEstado = {} :: { [number]: { player: Player, roomId: string, gx: number, gy: number, cameraRoomId: string?, vivo: boolean } }
    self.frontierEngine = nil :: LazyFrontierEngine.LazyFrontierEngineType?
    self.streamer = ActiveRadiusStreamer.new()

    -- Inicializar estructuras del motor 5D en estado de espera
    self:_prepararMotor()
    return self
end

function GameSession:_asegurarEstadoJugador(player: Player)
    local st = self.jugadoresEstado[player.UserId]
    if not st then
        local sx, sy = RoomSpaceConfig.obtenerSpawnSala("Oficina")
        st = {
            player = player,
            roomId = "Oficina",
            gx = sx,
            gy = sy,
            cameraRoomId = nil,
            vivo = true,
        }
        self.jugadoresEstado[player.UserId] = st
    end
    return st
end

function GameSession:removerJugador(player: Player)
    self.jugadoresEstado[player.UserId] = nil
    local hayCam = false
    for _, st in pairs(self.jugadoresEstado) do
        if st.vivo and st.cameraRoomId then
            hayCam = true
            break
        end
    end
    self.camaraActiva = hayCam
end

function GameSession:_prepararMotor()
    if self.conModel3D then
        self.conModel3D:Disconnect()
        self.conModel3D = nil
    end
    if self.conPuertas3D then
        self.conPuertas3D:Disconnect()
        self.conPuertas3D = nil
    end

    self.layoutActual = ProceduralMapGenerator.generar(self.semillaActual or GameConfig.SEMILLA_MAPA_INICIAL, GameConfig.MODULOS_MAPA_DEFECTO)
    RoomSpaceConfig.aplicarLayout(self.layoutActual)
    self.mapa = MapGraph.new(self.layoutActual)
    self.frontierEngine = LazyFrontierEngine.new(self.layoutActual)
    self.streamer:reiniciar()

    Map3DSpawner.onSala3DCambiada = function(roomId: string, roomModel: Model?)
        Model3DSync.actualizarPisosSala(roomId, roomModel)
    end

    local initialLoadSet = self.streamer:calcularConjuntos(self.mapa, { "Oficina" }, {}, { "Escenario", "CuevaPirata" })
    Map3DSpawner.construirMapa3D(self.layoutActual, self.activarMapa3D or GameConfig.SPAWN_3D_PROCEDURAL == true, initialLoadSet)
    Model3DSync.spawnearAnimatronicos()

    self.snapshotManager = SnapshotManager.new()
    self.conModel3D = Model3DSync.conectar(self.snapshotManager)
    self.conPuertas3D = self.snapshotManager.OnDelta.Event:Connect(function(lineaId: string, delta: any)
        local targetLinea = if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0"
        if lineaId ~= targetLinea or not delta then
            return
        end
        if delta.tipo == "ALTERNAR_PUERTA" and (delta.entidadId == "Izquierda" or delta.entidadId == "Derecha") then
            Map3DSpawner.establecerEstadoPuertaOficina3D(delta.entidadId, delta.valorNuevo == true, false)
            self:_emitirHud()
        elseif delta.tipo == "CAMBIAR_ENERGIA" then
            if (tonumber(delta.valorNuevo) or 0) <= 0 then
                Map3DSpawner.establecerEstadoPuertaOficina3D("Izquierda", false, false)
                Map3DSpawner.establecerEstadoPuertaOficina3D("Derecha", false, false)
                self:_activarSecuenciaApagon(targetLinea)
            end
            self:_emitirHud()
        end
    end)

    Map3DSpawner.onPuertaOficina3DCambiada = function(lado: Map3DSpawner.LadoPuertaOficina, cerrada: boolean): boolean?
        if self.estado ~= "PLAYING" or self.enApagon then
            return false
        end
        return self:alternarPuerta(lado, cerrada, nil)
    end

    Map3DSpawner.puedeUsarEnergia = function(): boolean
        if self.estado ~= "PLAYING" or self.enApagon then
            return false
        end
        local targetLinea = if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0"
        local est = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(targetLinea)
        return est ~= nil and est.energia > 0
    end

    Map3DSpawner.onLuzOficinaCambiada = function(cantidad: number)
        self.lucesOficinaActivas = cantidad
        self:_emitirHud()
    end

    self.timelineTree = TimelineTree.new(self.snapshotManager)
    self.timelineTree.obtenerCargaExtra = function(lineaId: string): number
        local targetLinea = if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0"
        if lineaId ~= targetLinea then
            return 0
        end
        return (if self.camaraActiva then 1 else 0) + (self.lucesOficinaActivas or 0)
    end
    self.causalGraph = CausalGraph.new(self.timelineTree, self.snapshotManager)
    self.astar = SpaceTimeAStar.new(self.mapa, self.snapshotManager)

    local contexto = {
        mapa = self.mapa,
        timelineTree = self.timelineTree,
        snapshotManager = self.snapshotManager,
        causalGraph = self.causalGraph,
        astar = self.astar,
        obtenerPosicionJugador = function(desdeNodo: string?, desdeGx: number?, desdeGy: number?): (string, number, number)
            return self:obtenerPosicionJugadorMasCercano(desdeNodo, desdeGx, desdeGy)
        end,
        verificarCapturaServidor = function(atacante: string, nodoAnim: string, gxAnim: number, gyAnim: number): boolean
            return self:verificarCapturaServidor(atacante, nodoAnim, gxAnim, gyAnim)
        end,
        onAtraparJugador = function(atacante: string, linea: string, puerta: string)
            self:derrota(atacante, linea, puerta)
        end,
        obtenerCamaraActiva = function(): boolean
            return self.camaraActiva == true
        end,
    }

    self.bonnie = Bonnie.new(contexto)
    self.chica = Chica.new(contexto)
    self.foxy = Foxy.new(contexto)
    self.freddy = Freddy.new(contexto)
    self.goldenFreddy = GoldenFreddy.new(contexto)
    self.animatronicos = { self.bonnie, self.chica, self.foxy, self.freddy, self.goldenFreddy }

    self.guardiaAlfa = MultiversePlayer.new("Guardia_Alfa", contexto)
    self.guardiaBeta = MultiversePlayer.new("Guardia_Beta", contexto)

    -- Conectar el puente de depuración para visualización en tiempo real desde el Lobby
    DebugBridge.conectarSesion(self)
end

function GameSession:obtenerEstado(): NetworkProtocol.GameStateType
    return self.estado
end

function GameSession:_imprimirMatrizMultiverso()
    print("\n  ┌───────────────────────── MATRIZ DEL MULTIVERSO 5D ─────────────────────────┐")
    for _, nodoLinea in ipairs(self.timelineTree:obtenerLineasActivas()) do
        local est = self.snapshotManager:obtenerEstadoPresente(nodoLinea.id)
        if est then
            local origenInfo = if nodoLinea.padreId
                then string.format("rama de %s@t=%ds", nodoLinea.padreId, nodoLinea.tiempoOrigen)
                else "RAÍZ"
            print(string.format(
                "  │ [%s (%s) | RelojEscenario: t=%ds | %s]",
                nodoLinea.id, origenInfo, est.tiempo, nodoLinea.relojVectorial:toString()
            ))
            print(string.format(
                "  │   Energía: %d%% (Drenaje: %d/tick) | PuertaIzq: %s | PuertaDer: %s",
                est.energia,
                est.tasaDrenajeEnergia,
                if est.puertaIzquierdaCerrada then "CERRADA" else "ABIERTA",
                if est.puertaDerechaCerrada then "CERRADA" else "ABIERTA"
            ))
            print(string.format(
                "  │   Posiciones -> Bonnie: %s | Chica: %s | Foxy: %s | Freddy: %s | GoldenFreddy: %s",
                tostring(est.posicionesAnimatronicos["Bonnie"]),
                tostring(est.posicionesAnimatronicos["Chica"]),
                tostring(est.posicionesAnimatronicos["Foxy"]),
                tostring(est.posicionesAnimatronicos["Freddy"]),
                tostring(est.posicionesAnimatronicos["GoldenFreddy"])
            ))
        end
    end
    print("  └────────────────────────────────────────────────────────────────────────────┘\n")
end

function GameSession:_calcularHoraTexto(segundos: number): string
    local dur = math.max(1, GameConfig.DURACION_NOCHE)
    local fraccion = math.clamp(segundos / dur, 0, 1)
    local horaIdx = math.floor(fraccion * 6)
    if horaIdx <= 0 then
        return "12 AM"
    elseif horaIdx >= 6 then
        return "6 AM"
    else
        return string.format("%d AM", horaIdx)
    end
end

function GameSession:_emitirHud()
    if not self.remotos or not self.remotos.OnHudUpdate then
        return
    end
    local targetLinea = if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0"
    local est = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(targetLinea)
    local energia = if est then math.floor(est.energia + 0.5) else GameConfig.ENERGIA_INICIAL
    local pIzq = if est then est.puertaIzquierdaCerrada == true else false
    local pDer = if est then est.puertaDerechaCerrada == true else false

    local consumo = 1
    if pIzq then consumo += 1 end
    if pDer then consumo += 1 end
    if self.camaraActiva then consumo += 1 end
    consumo += (self.lucesOficinaActivas or 0)
    if est and est.tasaDrenajeEnergia > 1 then consumo += 1 end
    consumo = math.clamp(consumo, 1, 5)
    if self.enApagon then consumo = 0 end

    local totalLineas = if self.timelineTree then #self.timelineTree:obtenerLineasActivas() else 1
    local tSim = math.min(GameConfig.DURACION_NOCHE, math.floor(SimClock.obtenerTiempo()))

    local payload: NetworkProtocol.HudPayload = {
        estado = self.estado,
        energia = energia,
        consumo = consumo,
        tiempo = tSim,
        duracion = GameConfig.DURACION_NOCHE,
        horaTexto = self:_calcularHoraTexto(tSim),
        noche = self.nocheActual,
        lineaActual = targetLinea,
        totalLineas = totalLineas,
        puertaIzq = pIzq,
        puertaDer = pDer,
        apagon = self.enApagon,
        camaraActiva = self.camaraActiva,
    }
    self.remotos.OnHudUpdate:FireAllClients(payload)
end

function GameSession:obtenerPosicionJugadorMasCercano(desdeNodo: string?, desdeGx: number?, desdeGy: number?): (string, number, number)
    local mejorSt = nil
    local mejorScore = math.huge

    for _, player in ipairs(Players:GetPlayers()) do
        local st = self.jugadoresEstado[player.UserId]
        if st and st.vivo and st.roomId then
            local distGrafo = if desdeNodo and self.mapa then self.mapa:distanciaHacia(desdeNodo, st.roomId) else 0
            local distMan = if desdeGx and desdeGy then (math.abs(desdeGx - st.gx) + math.abs(desdeGy - st.gy)) else 0
            local score = distGrafo * 100 + distMan
            if score < mejorScore then
                mejorScore = score
                mejorSt = st
            end
        end
    end

    if mejorSt then
        return mejorSt.roomId, mejorSt.gx, mejorSt.gy
    end

    local g = self.guardiaAlfa
    if g then
        return g.nodoActual, g.gx, g.gy
    end
    local sx, sy = RoomSpaceConfig.obtenerSpawnSala("Oficina")
    return "Oficina", sx, sy
end

function GameSession:verificarCapturaServidor(atacante: string, nodoAnim: string, gxAnim: number, gyAnim: number): boolean
    if self.estado ~= "PLAYING" then
        return false
    end

    local playersList = Players:GetPlayers()
    if #playersList == 0 then
        local g = self.guardiaAlfa
        if g and g.nodoActual ~= "Oficina" and (math.abs(gxAnim - g.gx) + math.abs(gyAnim - g.gy)) <= 1 then
            self:derrota(atacante, g.lineaActual, "persecución")
            return true
        end
        return false
    end

    local animWorld = RoomSpaceConfig.celdaAWorldPos(gxAnim, gyAnim, nodoAnim)
    local rango = GameConfig.DISTANCIA_CAPTURA_3D_STUDS or 7.5
    local losParams = RaycastParams.new()
    losParams.FilterType = Enum.RaycastFilterType.Include
    local pm = workspace:FindFirstChild("ProceduralMap3D")
    local roomsF = pm and pm:FindFirstChild("Rooms")
    if roomsF then
        losParams.FilterDescendantsInstances = { roomsF }
    end

    for _, player in ipairs(playersList) do
        local st = self.jugadoresEstado[player.UserId]
        if st and st.vivo and st.roomId ~= "Oficina" then
            local char = player.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            if hrp and hrp:IsA("BasePart") then
                local deltaVec = hrp.Position - animWorld
                local horizDist = Vector2.new(deltaVec.X, deltaVec.Z).Magnitude
                if horizDist <= rango and math.abs(deltaVec.Y) <= 10 then
                    local bloqueado = false
                    if roomsF and horizDist > 1.5 then
                        local pOrigin = Vector3.new(animWorld.X, hrp.Position.Y + 1.0, animWorld.Z)
                        local pDir = Vector3.new(hrp.Position.X - animWorld.X, 0, hrp.Position.Z - animWorld.Z)
                        local hit = workspace:Raycast(pOrigin, pDir, losParams)
                        if hit and hit.Instance and hit.Instance.CanCollide and not hit.Instance:IsDescendantOf(char) then
                            if math.abs(hit.Normal.Y) < 0.5 then
                                bloqueado = true
                            end
                        end
                    end
                    if not bloqueado then
                        self:eliminarJugadorPorAnimatronico(player, atacante, "persecución")
                        return true
                    end
                end
            elseif st.roomId == nodoAnim and (math.abs(gxAnim - st.gx) + math.abs(gyAnim - st.gy)) <= 1 then
                self:eliminarJugadorPorAnimatronico(player, atacante, "persecución")
                return true
            end
        end
    end

    return false
end

function GameSession:eliminarJugadorPorAnimatronico(player: Player?, atacante: string, motivo: string)
    if self.estado ~= "PLAYING" then
        return
    end
    local targetLinea = if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0"
    if not player then
        self:derrota(atacante, targetLinea, motivo)
        return
    end

    local st = self.jugadoresEstado[player.UserId]
    if st then
        st.vivo = false
        st.cameraRoomId = nil
    end

    local vivosRestantes = 0
    for _, p in ipairs(Players:GetPlayers()) do
        local pst = self.jugadoresEstado[p.UserId]
        if pst and pst.vivo then
            vivosRestantes += 1
        end
    end

    if vivosRestantes <= 0 then
        self:derrota(atacante, targetLinea, motivo, player)
        return
    end

    Model3DSync.posicionarParaJumpscare(atacante, player)
    if self.remotos.OnPlayerEliminated then
        self.remotos.OnPlayerEliminated:FireAllClients({
            userId = player.UserId,
            playerName = player.Name,
            atacante = atacante,
            motivo = motivo,
        })
    end
    Map3DSpawner.teletransportarJugadoresAOficina()
end

function GameSession:establecerCamaraJugador(player: Player, activa: boolean, salaId: string?)
    local st = self:_asegurarEstadoJugador(player)
    if self.estado ~= "PLAYING" or self.enApagon or not activa then
        st.cameraRoomId = nil
    elseif salaId and self.layoutActual and self.layoutActual.modulesById and self.layoutActual.modulesById[salaId] then
        st.cameraRoomId = salaId
        if not Map3DSpawner.estaSalaInstanciada(salaId) then
            Map3DSpawner.instanciarSala3D(self.layoutActual.modulesById[salaId], self.layoutActual)
        end
    else
        st.cameraRoomId = nil
    end

    local hayCam = false
    for _, p in ipairs(Players:GetPlayers()) do
        local pst = self.jugadoresEstado[p.UserId]
        if pst and pst.vivo and pst.cameraRoomId ~= nil then
            hayCam = true
            break
        end
    end
    self.camaraActiva = hayCam
    self:_emitirHud()
end

function GameSession:establecerCamaraActiva(activa: boolean)
    if self.estado ~= "PLAYING" or self.enApagon then
        self.camaraActiva = false
    else
        self.camaraActiva = activa
    end
    self:_emitirHud()
end

function GameSession:_activarSecuenciaApagon(lineaId: string)
    if self.enApagon or self.estado ~= "PLAYING" then
        return
    end
    self.enApagon = true
    self.camaraActiva = false
    self.lucesOficinaActivas = 0

    print("\n  ⚡ [APAGÓN] ¡Energía al 0%! Puertas, luces y cámaras desactivadas. Freddy se acerca...")
    Map3DSpawner.establecerApagonOficina(true)

    for _, anim in ipairs(self.animatronicos) do
        anim:detenerReloj()
    end

    if self.remotos.OnPowerOutage then
        self.remotos.OnPowerOutage:FireAllClients({ fase = "APAGON" })
    end
    self:_emitirHud()

    if self.hiloApagon then
        task.cancel(self.hiloApagon)
    end
    self.hiloApagon = task.spawn(function()
        SimClock.esperar(2.5)
        if self.estado ~= "PLAYING" then return end

        if self.remotos.OnPowerOutage then
            self.remotos.OnPowerOutage:FireAllClients({ fase = "MUSICA" })
        end

        local esperaFreddy = math.random(6, 10)
        SimClock.esperar(esperaFreddy)
        if self.estado ~= "PLAYING" then return end

        self:derrota("Freddy", lineaId, "apagón eléctrico")
    end)
end

-- Inicia la partida cuando un jugador presiona el botón "Iniciar" en el Lobby GUI
function GameSession:iniciar(): boolean
    if self.estado == "PLAYING" then
        warn("[GameSession] La partida ya se encuentra en curso.")
        return false
    end

    -- Si ya concluyó una partida anterior, reiniciamos el motor limpio
    if self.estado == "ENDED" then
        self:_prepararMotor()
    end

    self.estado = "PLAYING"
    self.enApagon = false
    self.camaraActiva = false
    self.lucesOficinaActivas = 0
    self.tiempoNocheActual = 0

    Map3DSpawner.establecerApagonOficina(false)
    Map3DSpawner.establecerEstadoPuertaOficina3D("Izquierda", false, true)
    Map3DSpawner.establecerEstadoPuertaOficina3D("Derecha", false, true)
    self.remotos.OnGameStateChanged:FireAllClients("PLAYING")
    if self.remotos.OnPowerOutage then
        self.remotos.OnPowerOutage:FireAllClients({ fase = "FIN" })
    end

    print("\n================================================================================")
    print("  INICIANDO MOTOR 5D MULTIVERSE FNAF - PROYECTO ADA (140 SEGUNDOS)")
    print("================================================================================")

    SimClock.reiniciar()
    self.timelineTree:iniciarRelojesDeEscenarios()
    for _, animatronico in ipairs(self.animatronicos) do
        animatronico:iniciarReloj()
    end

    for _, player in ipairs(Players:GetPlayers()) do
        local st = self:_asegurarEstadoJugador(player)
        local sx, sy = RoomSpaceConfig.obtenerSpawnSala("Oficina")
        st.roomId = "Oficina"
        st.gx = sx
        st.gy = sy
        st.cameraRoomId = nil
        st.vivo = true
    end

    if self.hiloRastreoJugador then
        task.cancel(self.hiloRastreoJugador)
        self.hiloRastreoJugador = nil
    end
    self.hiloRastreoJugador = task.spawn(function()
        while self.estado == "PLAYING" do
            self:_pasoRastreoYStreaming(0.25)
            task.wait(0.25)
        end
    end)

    if self.hiloHud then
        task.cancel(self.hiloHud)
        self.hiloHud = nil
    end
    self:_emitirHud()
    self.hiloHud = task.spawn(function()
        while self.estado == "PLAYING" do
            task.wait(0.5)
            if self.estado ~= "PLAYING" then break end
            self:_emitirHud()
        end
    end)

    local DURACION_TOTAL = GameConfig.DURACION_NOCHE
    local INTERVALO_HORA = GameConfig.INTERVALO_HORA
    local tiempoTranscurrido = 0

    self.hiloPrincipal = task.spawn(function()
        while tiempoTranscurrido < DURACION_TOTAL and self.estado == "PLAYING" do
            SimClock.esperar(INTERVALO_HORA)
            if self.estado ~= "PLAYING" then break end

            tiempoTranscurrido += INTERVALO_HORA
            print(string.format("\n================ [ RELOJ GLOBAL: %d / %d SEGUNDOS ] ================", tiempoTranscurrido, DURACION_TOTAL))

            local incrementos = GameConfig.ESCALADO_ENOJO[tiempoTranscurrido]
            if incrementos then
                if incrementos.Bonnie then
                    self.bonnie:aumentarEnojo(incrementos.Bonnie)
                end
                if incrementos.Chica then
                    self.chica:aumentarEnojo(incrementos.Chica)
                end
                if incrementos.Foxy then
                    self.foxy:aumentarEnojo(incrementos.Foxy)
                end
                if incrementos.Freddy then
                    self.freddy:aumentarEnojo(incrementos.Freddy)
                end
                if incrementos.GoldenFreddy then
                    self.goldenFreddy:aumentarEnojo(incrementos.GoldenFreddy)
                end
            end

            -- [PROTOTIPO 5D - RESERVADO PARA FUTURA VERSIÓN]
            --[[
            local evBeta = GameConfig.EVENTO_GUARDIA_BETA
            if tiempoTranscurrido == evBeta.segundo then
                local escenarioPasado = self.timelineTree:bifurcarLinea(evBeta.lineaOrigen, evBeta.tiempoSalto, evBeta.motivo)
                self.guardiaBeta:viajarAEscenario(escenarioPasado.id)
                self.guardiaBeta:colocarObjetoEnPasadoParaAlterarFuturo(evBeta.objeto, evBeta.sala, evBeta.bonoEnergia)
            end
            ]]

            self:_imprimirMatrizMultiverso()
        end

        if self.estado == "PLAYING" then
            self:victoria()
        end
    end)

    return true
end

function GameSession:_pasoRastreoYStreaming(dt: number)
    local playerRooms: { string } = {}
    local cameraRooms: { string } = {}
    local animatronicRooms: { string } = {}
    local vistosPlayer: { [string]: boolean } = {}
    local vistosCam: { [string]: boolean } = {}
    local vistosAnim: { [string]: boolean } = {}

    local firstAliveRoom: string? = nil
    local firstAliveGx: number? = nil
    local firstAliveGy: number? = nil

    for _, player in ipairs(Players:GetPlayers()) do
        local st = self:_asegurarEstadoJugador(player)
        if st.vivo then
            local char = player.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            if hrp and hrp:IsA("BasePart") then
                local sala3D, gx3D, gy3D = RoomSpaceConfig.worldPosACelda(hrp.Position)
                if sala3D and self.mapa and self.mapa.nodos and self.mapa.nodos[sala3D] then
                    st.roomId = sala3D
                    if gx3D and gy3D then
                        st.gx = gx3D
                        st.gy = gy3D
                    end
                end
            end
            if not vistosPlayer[st.roomId] then
                vistosPlayer[st.roomId] = true
                table.insert(playerRooms, st.roomId)
            end
            if not firstAliveRoom then
                firstAliveRoom = st.roomId
                firstAliveGx = st.gx
                firstAliveGy = st.gy
            end
            if st.cameraRoomId and not vistosCam[st.cameraRoomId] then
                vistosCam[st.cameraRoomId] = true
                table.insert(cameraRooms, st.cameraRoomId)
            end
        end
    end

    if self.guardiaAlfa and firstAliveRoom then
        self.guardiaAlfa.nodoActual = firstAliveRoom
        if firstAliveGx and firstAliveGy then
            self.guardiaAlfa.gx = firstAliveGx
            self.guardiaAlfa.gy = firstAliveGy
        end
    end

    for _, anim in ipairs(self.animatronicos or {}) do
        if anim.nodoActual and not vistosAnim[anim.nodoActual] then
            vistosAnim[anim.nodoActual] = true
            table.insert(animatronicRooms, anim.nodoActual)
        end
    end

    if self.estado == "PLAYING" and self.frontierEngine and #playerRooms > 0 then
        local delta = self.frontierEngine:expandirAlrededorDeSalas(
            playerRooms,
            GameConfig.FRONTERA_RADIO_BFS,
            GameConfig.FRONTERA_MAX_NUEVOS_POR_PASO
        )
        if delta then
            RoomSpaceConfig.aplicarLayout(self.layoutActual)
            if self.mapa then
                self.mapa:expandirLayout(delta.addedModules, delta.addedConnections)
            end
            for _, mod in ipairs(delta.addedModules) do
                Map3DSpawner.registrarMetadatosModulo(mod)
            end
            for _, uId in ipairs(delta.updatedRoomIds) do
                local mod = self.layoutActual.modulesById[uId]
                if mod then
                    Map3DSpawner.actualizarConectoresSala3D(mod, self.layoutActual)
                end
            end
            if self.remotos and self.remotos.OnFrontierExpanded then
                self.remotos.OnFrontierExpanded:FireAllClients(delta)
            end
        end
    end

    if self.streamer and self.mapa then
        self.streamer:sincronizar(self.layoutActual, self.mapa, playerRooms, cameraRooms, animatronicRooms, dt)
    end
end

function GameSession:_aplicarNuevoLayout(layout: any): any
    self.layoutActual = layout
    RoomSpaceConfig.aplicarLayout(self.layoutActual)
    if self.mapa then
        self.mapa:aplicarLayout(self.layoutActual)
    end
    if self.frontierEngine then
        self.frontierEngine:reconstruirIndices(self.layoutActual)
    end
    if self.streamer then
        self.streamer:reiniciar()
    end

    local initialLoadSet = if self.streamer and self.mapa
        then self.streamer:calcularConjuntos(self.mapa, { "Oficina" }, {}, { "Escenario", "CuevaPirata" })
        else nil
    Map3DSpawner.construirMapa3D(self.layoutActual, self.activarMapa3D or GameConfig.SPAWN_3D_PROCEDURAL == true, initialLoadSet)
    Model3DSync.spawnearAnimatronicos()

    if self.snapshotManager then
        self.snapshotManager:reiniciarPosicionesSegunMapa()
    end

    for _, anim in ipairs(self.animatronicos or {}) do
        local sx, sy = RoomSpaceConfig.obtenerSpawnSala(anim.nodoActual)
        anim.gx = sx
        anim.gy = sy
    end
    if self.guardiaAlfa then
        local sx, sy = RoomSpaceConfig.obtenerSpawnSala(self.guardiaAlfa.nodoActual)
        self.guardiaAlfa.gx = sx
        self.guardiaAlfa.gy = sy
    end
    if self.guardiaBeta then
        local sx, sy = RoomSpaceConfig.obtenerSpawnSala(self.guardiaBeta.nodoActual)
        self.guardiaBeta.gx = sx
        self.guardiaBeta.gy = sy
    end

    if self.remotos and self.remotos.OnLayoutReplaced then
        self.remotos.OnLayoutReplaced:FireAllClients(self.layoutActual)
    end
    DebugBridge.notificarMapaCambiado(self.layoutActual)
    return self.layoutActual
end

function GameSession:aplicarSemillaPartida(semilla: number): any
    if self.estado == "PLAYING" then
        return self.layoutActual
    end
    self.semillaActual = math.floor(semilla)
    local layout = ProceduralMapGenerator.generar(self.semillaActual, GameConfig.MODULOS_MAPA_DEFECTO)
    return self:_aplicarNuevoLayout(layout)
end

function GameSession:aleatorizarMapa(nuevaSemilla: number?): any
    local semilla = if nuevaSemilla and nuevaSemilla > 0
        then math.floor(nuevaSemilla)
        else math.random(100000, 999999)

    self.semillaActual = semilla
    local layout = ProceduralMapGenerator.generar(semilla, GameConfig.MODULOS_MAPA_DEFECTO)
    self:_aplicarNuevoLayout(layout)

    print(string.format(
        "[GameSession] Mapa R.E.P.O. 3D/2D regenerado (seed=%d | módulos=%d | ciclos=%d | FuenteDist=%d | WallPlugs=%d)",
        semilla,
        self.layoutActual.stats.totalModules,
        self.layoutActual.stats.cyclesCount,
        self.layoutActual.stats.fuenteDistancia,
        self.layoutActual.stats.totalWallPlugs
    ))
    return self.layoutActual
end

function GameSession:generarPizzeriaCanonica(): any
    self.semillaActual = 0
    local layout = ProceduralMapGenerator.generarPizzeriaCanonica()
    self:_aplicarNuevoLayout(layout)

    local comp = Map3DSpawner.compararConOriginal()
    print(string.format(
        "[GameSession] Pizzería Canónica generada (%d salas, maxDelta=%.3f studs, %d/%d parts, ciclos=%d, plugs=%d)",
        comp.generatedRooms,
        comp.maxSnapDeltaStuds,
        comp.generatedParts,
        comp.originalParts,
        self.layoutActual.stats.cyclesCount,
        self.layoutActual.stats.totalWallPlugs
    ))
    return self.layoutActual
end

function GameSession:cambiarModoVista3D(modo: string?): string
    local nuevo = Map3DSpawner.establecerModoVista3D((modo :: any) or "COMPARAR")
    local comp = Map3DSpawner.compararConOriginal()
    print(string.format(
        "[GameSession] Vista 3D -> %s (salas=%d, maxDelta=%.3f studs, genParts=%d, origParts=%d)",
        nuevo,
        comp.generatedRooms,
        comp.maxSnapDeltaStuds,
        comp.generatedParts,
        comp.originalParts
    ))
    return nuevo
end

function GameSession:alternarPuerta(lado: "Izquierda" | "Derecha" | "Norte", cerrada: boolean?, lineaId: string?): boolean
    local targetLinea = lineaId or (if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0")
    local estado = self.snapshotManager:obtenerEstadoPresente(targetLinea)
    if not estado then return false end

    local estadoActualPuerta = if lado == "Izquierda"
        then estado.puertaIzquierdaCerrada
        elseif lado == "Derecha" then estado.puertaDerechaCerrada
        else estado.puertaNorteCerrada
    local nuevoValor = if cerrada ~= nil then cerrada else not estadoActualPuerta

    if nuevoValor and estado.energia <= 0 then
        warn(string.format("[GameSession] Imposible cerrar puerta %s en %s: ¡Energía agotada!", lado, targetLinea))
        return false
    end

    if self.guardiaAlfa and self.guardiaAlfa.lineaActual == targetLinea then
        self.guardiaAlfa:alternarPuerta(lado, nuevoValor)
    else
        local nodoTimeline = self.timelineTree.nodos[targetLinea]
        local relojStr = if nodoTimeline then nodoTimeline.relojVectorial:toString() else ""
        self.snapshotManager:registrarDelta(targetLinea, {
            tiempo = estado.tiempo,
            tipo = "ALTERNAR_PUERTA",
            entidadId = lado,
            valorAnterior = estadoActualPuerta,
            valorNuevo = nuevoValor,
            relojVectorialStr = relojStr,
        })
    end
    return true
end

function GameSession:derrota(atacante: string, linea: string, puerta: string, jugadorObjetivo: Player?)
    if self.estado ~= "PLAYING" then return end
    print(string.format("[DERROTA] %s atrapó al jugador en %s (puerta %s).", atacante, linea, puerta))
    Model3DSync.posicionarParaJumpscare(atacante, jugadorObjetivo)
    if self.remotos.OnPowerOutage then
        self.remotos.OnPowerOutage:FireAllClients({ fase = "FIN" })
    end
    self.remotos.OnDefeat:FireAllClients({
        atacante = atacante,
        linea = linea,
        puerta = puerta,
    })
    self:detener()
end

function GameSession:victoria()
    if self.estado ~= "PLAYING" then return end
    print("\n================================================================================")
    print("concluyo la noche.")
    print("================================================================================")
    local targetLinea = if self.guardiaAlfa then self.guardiaAlfa.lineaActual else "L0"
    local est = self.snapshotManager and self.snapshotManager:obtenerEstadoPresente(targetLinea)
    local energiaRestante = if est then math.floor(est.energia + 0.5) else 0

    if self.remotos.OnPowerOutage then
        self.remotos.OnPowerOutage:FireAllClients({ fase = "FIN" })
    end
    if self.remotos.OnVictory then
        self.remotos.OnVictory:FireAllClients({
            noche = self.nocheActual,
            energiaRestante = energiaRestante,
            tiempoTotal = GameConfig.DURACION_NOCHE,
        })
    end
    self.nocheActual += 1
    self:detener()
end

function GameSession:detener()
    if self.estado == "ENDED" then return end
    self.estado = "ENDED"
    self.enApagon = false
    self.camaraActiva = false

    if self.hiloPrincipal then
        task.cancel(self.hiloPrincipal)
        self.hiloPrincipal = nil
    end

    if self.hiloRastreoJugador then
        task.cancel(self.hiloRastreoJugador)
        self.hiloRastreoJugador = nil
    end

    if self.hiloHud then
        task.cancel(self.hiloHud)
        self.hiloHud = nil
    end

    if self.hiloApagon then
        task.cancel(self.hiloApagon)
        self.hiloApagon = nil
    end

    if self.conModel3D then
        self.conModel3D:Disconnect()
        self.conModel3D = nil
    end

    if self.conPuertas3D then
        self.conPuertas3D:Disconnect()
        self.conPuertas3D = nil
    end

    for _, animatronico in ipairs(self.animatronicos) do
        animatronico:detenerReloj()
    end
    -- La noche terminó sin que Golden Freddy atrapara a nadie: que no quede visible
    if self.goldenFreddy and not self.goldenFreddy.capturoJugador then
        Model3DSync.establecerVisible("GoldenFreddy", false)
    end
    Model3DSync.detener()
    self.timelineTree:detenerTodosLosEscenarios()
    self.remotos.OnGameStateChanged:FireAllClients("ENDED")
end

return GameSession
