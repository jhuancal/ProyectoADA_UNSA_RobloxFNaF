--!strict
--[[
    GameController.server.luau
    Ubicación: ServerScriptService.GameController
    Propósito (Controlador de Lobby y Ciclo de Sesión):
    Encapsula el juego en modo LOBBY al arrancar el servidor.
    Espera a que cualquier jugador presione el botón "Iniciar" en su GUI
    (vía RemoteEvent 'StartGame') para disparar GameSession:iniciar().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))

local Modules = ServerScriptService:WaitForChild("Modules")
local Core = Modules:WaitForChild("Core")
local GameSession = require(Core:WaitForChild("GameSession"))
local Map3DSpawner = require(Core:WaitForChild("Map3DSpawner"))
local MatchmakingService = require(Core:WaitForChild("MatchmakingService"))
local PlayerActionHandler = require(Core:WaitForChild("PlayerActionHandler"))

-- 1. Inicializar los RemoteEvents, Sesión y Matchmaking (Lobby 40 / ReserveServer / Privados)
local remotos = NetworkProtocol.obtenerRemotos()
local sesionActual = GameSession.new()
MatchmakingService.inicializar(sesionActual)

remotos.GetMatchBootstrap.OnServerInvoke = function(player: Player)
    sesionActual:_asegurarEstadoJugador(player)
    return MatchmakingService.obtenerEstadoBootstrap(player)
end

print("================================================================================")
print("  [LOBBY] Servidor Multiverso 5D listo. Modo:", MatchmakingService.obtenerModoServidor())
print("  Soporta Lobby 40 (grupos 1/2/4/6/8), ReserveServer y Servidores Privados.")
print("================================================================================")

local function posicionarPersonajeEnOficina(character: Model)
    local officeSpawn = Map3DSpawner.obtenerSpawnOficina()
    if not officeSpawn then
        return
    end
    local hrp = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
    if hrp and (hrp.Position - officeSpawn.Position).Magnitude > 10 then
        task.wait()
        if character.Parent then
            character:PivotTo(officeSpawn.CFrame + Vector3.new(0, 3.2, 0))
        end
    end
end

-- 2. Sincronizar el estado actual y forzar el spawn dentro de la Oficina generada
local function sincronizarJugador(player: Player)
    sesionActual:_asegurarEstadoJugador(player)
    local officeSpawn = Map3DSpawner.obtenerSpawnOficina()
    if officeSpawn then
        player.RespawnLocation = officeSpawn
    end
    player.CharacterAdded:Connect(posicionarPersonajeEnOficina)
    if player.Character then
        task.defer(posicionarPersonajeEnOficina, player.Character)
    end
    MatchmakingService.alEntrarJugador(player)
    remotos.OnGameStateChanged:FireClient(player, sesionActual:obtenerEstado())
    remotos.OnLobbyStateUpdated:FireClient(player, MatchmakingService.obtenerEstadoLobbyParaJugador(player))
end

Players.PlayerAdded:Connect(sincronizarJugador)
Players.PlayerRemoving:Connect(function(player: Player)
    MatchmakingService.alSalirJugador(player)
    sesionActual:removerJugador(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
    task.defer(sincronizarJugador, player)
end

-- 3. Escuchar la petición de inicio directo (Servidores Privados, Reservados o Solo directo)
remotos.StartGame.OnServerEvent:Connect(function(player: Player)
    if sesionActual:obtenerEstado() == "PLAYING" then
        warn(string.format("[LOBBY] %s intentó iniciar, pero la noche ya está en curso.", player.Name))
        return
    end

    local modo = MatchmakingService.obtenerModoServidor()
    if modo == "PUBLIC_LOBBY" and sesionActual:obtenerEstado() == "LOBBY" then
        -- Si hace clic en el botón rápido de inicio en Lobby público, crea/lanza partida Solo (1) o reserva
        MatchmakingService.crearSalaParaJugador(player, 1)
        return
    end

    print(string.format("[LOBBY] ¡%s presionó INICIAR! Lanzando simulación de la noche...", player.Name))
    sesionActual:iniciar()
end)

-- 4. Escuchar acciones del jugador en el grafo 2D (movimiento y tácticas de puertas)
remotos.RequestPlayerAction.OnServerEvent:Connect(function(player: Player, accion: any)
    PlayerActionHandler.procesar(player, sesionActual, accion)
end)
