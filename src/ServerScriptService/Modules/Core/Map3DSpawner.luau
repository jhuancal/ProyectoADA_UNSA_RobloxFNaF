--!strict
--[[
    Map3DSpawner.luau
    Ubicación: ServerScriptService.Modules.Core.Map3DSpawner
    Propósito:
    Ensamblador 3D modular basado en ServerStorage.RoomPrefabs (los 20 modelos
    extraídos reales) con posicionamiento y rotación exacta por PrimaryPart + CFrame:
    - Activa automáticamente los tapones propios dentro de Conexiones.Con_* cuando
      el conector quedó sin conexión (IsPlugged = true).
    - Expone CameraPoints, MovementPoints, ItemSpawns y Waypoints para los
      controladores 3D y de cámara.
    - Gestiona los 3 modos de visualización para pruebas y comparación:
      "GENERADO" (solo ProceduralMap3D), "COMPARAR" (ambos superpuestos con Highlight),
      y "ORIGINAL" (solo FreddyFazbearPizza).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RoomPrefabCatalog = require(Shared:WaitForChild("RoomPrefabCatalog"))
local RoomPrefabBuilder = require(ServerStorage:WaitForChild("RoomPrefabBuilder"))

export type Vista3DMode = "GENERADO" | "COMPARAR" | "ORIGINAL"
export type LadoPuertaOficina = "Izquierda" | "Derecha"

type PuertaOficina3DState = {
    model: Model,
    door: BasePart,
    button: BasePart?,
    lightPart: BasePart?,
    luzEncendida: boolean,
    openCF: CFrame,
    cerrada: boolean,
    tween: Tween?,
    db: boolean,
}

local Map3DSpawner = {}
Map3DSpawner.modoVistaActual = "GENERADO" :: Vista3DMode
Map3DSpawner.onPuertaOficina3DCambiada = nil :: ((lado: LadoPuertaOficina, cerrada: boolean) -> boolean?)?
Map3DSpawner.puedeUsarEnergia = nil :: (() -> boolean)?
Map3DSpawner.onLuzOficinaCambiada = nil :: ((cantidadActivas: number) -> ())?
Map3DSpawner.onSala3DCambiada = nil :: ((roomId: string, roomModel: Model?) -> ())?

local BACKUP_FOLDER_NAME = "_MapViewBackup"
local puertasOficinaActuales: { [string]: PuertaOficina3DState } = {}
local plugCounter = 0

local function asegurarBackupFolder(): Folder
    local folder = ServerStorage:FindFirstChild(BACKUP_FOLDER_NAME) :: Folder?
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = BACKUP_FOLDER_NAME
        folder.Parent = ServerStorage
    end
    return folder
end

local function buscarMapa(nombre: string): Instance?
    local inWs = workspace:FindFirstChild(nombre)
    if inWs then
        return inWs
    end
    local backup = ServerStorage:FindFirstChild(BACKUP_FOLDER_NAME)
    return if backup then backup:FindFirstChild(nombre) else nil
end

local function quitarHighlightComparacion(modelo: Instance?)
    if not modelo then
        return
    end
    local hl = modelo:FindFirstChild("ComparisonHighlight")
    if hl then
        hl:Destroy()
    end
end

local function aplicarHighlightComparacion(modelo: Instance?)
    if not modelo then
        return
    end
    if modelo:FindFirstChild("ComparisonHighlight") then
        return
    end
    local hl = Instance.new("Highlight")
    hl.Name = "ComparisonHighlight"
    hl.FillColor = Color3.fromRGB(0, 255, 160)
    hl.FillTransparency = 0.78
    hl.OutlineColor = Color3.fromRGB(0, 255, 180)
    hl.OutlineTransparency = 0.15
    hl.DepthMode = Enum.HighlightDepthMode.Occluded
    hl.Adornee = modelo
    hl.Parent = modelo
end

function Map3DSpawner.establecerModoVista3D(modo: Vista3DMode): Vista3DMode
    local valido: Vista3DMode = if modo == "COMPARAR" or modo == "ORIGINAL" then modo else "GENERADO"
    Map3DSpawner.modoVistaActual = valido

    local backup = asegurarBackupFolder()
    local original = buscarMapa("FreddyFazbearPizza")
    local generado = buscarMapa("ProceduralMap3D")

    if valido == "GENERADO" then
        if original then
            original.Parent = backup
        end
        if generado then
            quitarHighlightComparacion(generado)
            generado.Parent = workspace
        end
    elseif valido == "ORIGINAL" then
        if generado then
            quitarHighlightComparacion(generado)
            generado.Parent = backup
        end
        if original then
            original.Parent = workspace
        end
    else -- "COMPARAR"
        if original then
            original.Parent = workspace
        end
        if generado then
            generado.Parent = workspace
            aplicarHighlightComparacion(generado)
        end
    end

    return valido
end

local function aplicarVisualPuertaOficina(info: PuertaOficina3DState, cerrada: boolean, instant: boolean?)
    if info.tween then
        info.tween:Cancel()
        info.tween = nil
    end

    info.cerrada = cerrada
    info.model:SetAttribute("Cerrada", cerrada)

    local targetCF = if cerrada then (info.openCF - Vector3.new(0, 13, 0)) else info.openCF
    if instant then
        info.door.CFrame = targetCF
    else
        local tw = TweenService:Create(
            info.door,
            TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { CFrame = targetCF }
        )
        info.tween = tw
        tw:Play()
    end

    if info.button then
        info.button.Color = if cerrada then Color3.fromRGB(215, 50, 50) else Color3.fromRGB(45, 195, 95)
    end
end

local function configurarPuertasOficina3D(oficinaModel: Model)
    puertasOficinaActuales = {}
    local puertasFolder = oficinaModel:FindFirstChild("Puertas")
    if not puertasFolder then
        return
    end

    local pares: { { nombre: string, lado: LadoPuertaOficina } } = {
        { nombre = "Puerta_Izquierda", lado = "Izquierda" },
        { nombre = "Puerta_Derecha", lado = "Derecha" },
    }

    for _, par in ipairs(pares) do
        local puertaModel = puertasFolder:FindFirstChild(par.nombre)
        if puertaModel and puertaModel:IsA("Model") then
            local legacyMain = puertaModel:FindFirstChild("Main")
            if legacyMain and legacyMain:IsA("BaseScript") then
                legacyMain.Disabled = true
                legacyMain:Destroy()
            end

            local doorPart = puertaModel:FindFirstChild("Door")
            if doorPart and doorPart:IsA("BasePart") then
                doorPart.Anchored = true
                local doorButton = puertaModel:FindFirstChild("DoorButton")
                local lightButton = puertaModel:FindFirstChild("LightButton")
                local lightPart = puertaModel:FindFirstChild("Light")

                local state: PuertaOficina3DState = {
                    model = puertaModel,
                    door = doorPart,
                    button = if doorButton and doorButton:IsA("BasePart") then doorButton else nil,
                    lightPart = if lightPart and lightPart:IsA("BasePart") then lightPart else nil,
                    luzEncendida = false,
                    openCF = doorPart.CFrame,
                    cerrada = false,
                    tween = nil,
                    db = false,
                }
                puertasOficinaActuales[par.lado] = state
                aplicarVisualPuertaOficina(state, false, true)

                if lightButton then
                    local clickLight = lightButton:FindFirstChildOfClass("ClickDetector")
                    if clickLight then
                        clickLight.MouseClick:Connect(function()
                            local pl = lightPart and lightPart:FindFirstChildOfClass("PointLight")
                            local lSnd = lightPart and lightPart:FindFirstChildOfClass("Sound")
                            if not pl then return end

                            local encender = pl.Brightness == 0
                            if encender and Map3DSpawner.puedeUsarEnergia and not Map3DSpawner.puedeUsarEnergia() then
                                return
                            end

                            local btnSnd = lightButton:FindFirstChildOfClass("Sound")
                            if btnSnd then btnSnd:Play() end

                            pl.Brightness = if encender then 1 else 0
                            state.luzEncendida = encender
                            if lSnd then
                                lSnd.Volume = if encender then 1 else 0
                            end

                            if Map3DSpawner.onLuzOficinaCambiada then
                                local activas = 0
                                for _, st in pairs(puertasOficinaActuales) do
                                    if st.luzEncendida then
                                        activas += 1
                                    end
                                end
                                Map3DSpawner.onLuzOficinaCambiada(activas)
                            end
                        end)
                    end
                end

                if doorButton then
                    local clickDoor = doorButton:FindFirstChildOfClass("ClickDetector")
                    if clickDoor then
                        clickDoor.MouseClick:Connect(function()
                            if state.db then
                                return
                            end
                            state.db = true

                            local nuevoEstado = not state.cerrada
                            local permitido = true
                            if Map3DSpawner.onPuertaOficina3DCambiada then
                                local res = Map3DSpawner.onPuertaOficina3DCambiada(par.lado, nuevoEstado)
                                if res == false then
                                    permitido = false
                                end
                            end

                            if permitido then
                                local doorSnd = doorPart:FindFirstChildOfClass("Sound")
                                if doorSnd then doorSnd:Play() end
                                aplicarVisualPuertaOficina(state, nuevoEstado, false)
                            end

                            task.delay(0.35, function()
                                state.db = false
                            end)
                        end)
                    end
                end
            end
        end
    end
end

function Map3DSpawner.establecerEstadoPuertaOficina3D(lado: LadoPuertaOficina, cerrada: boolean, instant: boolean?)
    local state = puertasOficinaActuales[lado]
    if not state or state.cerrada == cerrada then
        return
    end
    if not instant then
        local doorSnd = state.door:FindFirstChildOfClass("Sound")
        if doorSnd then doorSnd:Play() end
    end
    aplicarVisualPuertaOficina(state, cerrada, instant)
end

function Map3DSpawner.establecerApagonOficina(apagon: boolean)
    for _, state in pairs(puertasOficinaActuales) do
        if apagon then
            state.luzEncendida = false
            if state.lightPart then
                local pl = state.lightPart:FindFirstChildOfClass("PointLight")
                if pl then pl.Brightness = 0 end
                local lSnd = state.lightPart:FindFirstChildOfClass("Sound")
                if lSnd then lSnd.Volume = 0 end
            end
        end
    end

    local map = workspace:FindFirstChild("ProceduralMap3D")
    local rooms = map and map:FindFirstChild("Rooms")
    local oficina = rooms and rooms:FindFirstChild("Oficina")
    if oficina then
        for _, desc in ipairs(oficina:GetDescendants()) do
            if desc:IsA("Light") then
                if apagon then
                    if desc:GetAttribute("OrigBrightness") == nil then
                        desc:SetAttribute("OrigBrightness", desc.Brightness)
                    end
                    desc.Brightness = 0
                else
                    local orig = desc:GetAttribute("OrigBrightness")
                    if type(orig) == "number" then
                        desc.Brightness = orig
                    end
                end
            end
        end
    end

    if Map3DSpawner.onLuzOficinaCambiada and apagon then
        Map3DSpawner.onLuzOficinaCambiada(0)
    end
end

local function calcularPivotModulo(clon: Model, worldPos: { x: number, y: number, z: number }, rot: number): CFrame
    local targetPos = Vector3.new(worldPos.x, worldPos.y, worldPos.z)
    local rotCF = CFrame.Angles(0, -(rot or 0) * (math.pi / 2), 0)
    if clon.PrimaryPart then
        local oldPPPos = clon.PrimaryPart.Position
        return CFrame.new(targetPos) * rotCF * (CFrame.new(-oldPPPos) * clon:GetPivot())
    end
    return CFrame.new(targetPos) * rotCF
end

local function configurarStreamingMode(modelo: Instance, modo: Enum.ModelStreamingMode)
    pcall(function()
        if modelo:IsA("Model") then
            modelo.ModelStreamingMode = modo
        end
    end)
end

local function obtenerRaizProcedural(): Model?
    local root = buscarMapa("ProceduralMap3D")
    return if root and root:IsA("Model") then root else nil
end

local function limpiarWallPlugsDeSala(plugsFolder: Instance, roomId: string)
    for _, ch in ipairs(plugsFolder:GetChildren()) do
        if ch:GetAttribute("RoomId") == roomId then
            ch:Destroy()
        end
    end
end

local function actualizarConectoresEnModelo(clon: Model, mod: any, plugsFolder: Instance?)
    local conFolder = clon:FindFirstChild("Conexiones")
    if not conFolder then
        return
    end
    if plugsFolder then
        limpiarWallPlugsDeSala(plugsFolder, mod.id)
    end
    for _, conModel in ipairs(conFolder:GetChildren()) do
        local isConnected = mod.connectedConnectors and mod.connectedConnectors[conModel.Name] ~= nil
        conModel:SetAttribute("IsPlugged", not isConnected)

        for _, part in ipairs(conModel:GetDescendants()) do
            if part:IsA("BasePart") then
                if part.Name == "Conector" then
                    part.Transparency = 1
                    part.CanCollide = false
                elseif isConnected then
                    part.Transparency = 1
                    part.CanCollide = false
                else
                    local pt = part:GetAttribute("PlugTransparency")
                    part.Transparency = if typeof(pt) == "number" then pt else 0
                    part.CanCollide = true
                end
            end
        end

        if not isConnected and plugsFolder then
            plugCounter += 1
            local cp = conModel:FindFirstChild("Conector")
            if cp and cp:IsA("BasePart") then
                local marker = Instance.new("Part")
                marker.Name = string.format("WallPlug_%d_%s_%s", plugCounter, mod.id, conModel.Name)
                marker:SetAttribute("RoomId", mod.id)
                marker.Size = Vector3.new(1, 1, 1)
                marker.Anchored = true
                marker.CanCollide = false
                marker.Transparency = 1
                marker.CFrame = cp.CFrame
                marker.Parent = plugsFolder
            end
        end
    end
end

local function procesarPuertasCompartidas(clon: Model, mod: any, sharedDoorsFolder: Instance)
    local puertasFolder = clon:FindFirstChild("Puertas")
    if not puertasFolder or mod.id == "Oficina" then
        return
    end
    for _, dm in ipairs(puertasFolder:GetChildren()) do
        if dm.Name == "Closet" or dm.Name == "ManagersDoor" then
            dm:Destroy()
        else
            local conName = dm:GetAttribute("ConectorAsociado")
            if typeof(conName) == "string" and conName ~= "" then
                local targetId = mod.connectedConnectors and mod.connectedConnectors[conName]
                if not targetId then
                    dm:Destroy()
                else
                    local edgeKey = if mod.id < targetId then (mod.id .. "|" .. targetId) else (targetId .. "|" .. mod.id)
                    if sharedDoorsFolder:FindFirstChild(edgeKey) then
                        dm:Destroy()
                    else
                        dm.Name = edgeKey
                        dm:SetAttribute("EdgeKey", edgeKey)
                        dm:SetAttribute("RoomA", mod.id)
                        dm:SetAttribute("RoomB", targetId)
                        dm.Parent = sharedDoorsFolder
                    end
                end
            end
        end
    end
end

function Map3DSpawner.registrarMetadatosModulo(mod: any)
    local root = obtenerRaizProcedural()
    if not root then
        return
    end
    local prefabsFolder = RoomPrefabBuilder.asegurarPrefabsEnServerStorage()
    local template = prefabsFolder:FindFirstChild(mod.prefabId)
    local movementPointsFolder = root:FindFirstChild("MovementPoints")
    local cameraPointsFolder = root:FindFirstChild("CameraPoints")

    if movementPointsFolder and not movementPointsFolder:FindFirstChild(mod.id) then
        local mp = Instance.new("Part")
        mp.Name = mod.id
        mp.Size = Vector3.new(2, 0.5, 2)
        mp.Anchored = true
        mp.CanCollide = false
        mp.Transparency = 1
        mp.CFrame = CFrame.new(mod.worldPos.x, mod.worldPos.y + 2, mod.worldPos.z)
        mp.Parent = movementPointsFolder
    end

    if cameraPointsFolder and not cameraPointsFolder:FindFirstChild("Cam_" .. mod.id) and template and template:IsA("Model") then
        local cp = template:FindFirstChild("CameraPoint")
        if cp and cp:IsA("BasePart") then
            local camMarker = cp:Clone()
            camMarker.Name = "Cam_" .. mod.id
            camMarker:SetAttribute("RoomId", mod.id)
            local origPivot = template:GetPivot()
            local targetPivot = calcularPivotModulo(template, mod.worldPos, mod.rot or 0)
            camMarker.CFrame = targetPivot * (origPivot:Inverse() * cp.CFrame)
            camMarker.Parent = cameraPointsFolder
        end
    end
end

function Map3DSpawner.estaSalaInstanciada(roomId: string): boolean
    local root = obtenerRaizProcedural()
    local roomsFolder = root and root:FindFirstChild("Rooms")
    return if roomsFolder and roomsFolder:FindFirstChild(roomId) then true else false
end

function Map3DSpawner.obtenerSalasInstanciadas(): { string }
    local root = obtenerRaizProcedural()
    local roomsFolder = root and root:FindFirstChild("Rooms")
    local lista: { string } = {}
    if roomsFolder then
        for _, ch in ipairs(roomsFolder:GetChildren()) do
            table.insert(lista, ch.Name)
        end
    end
    return lista
end

function Map3DSpawner.instanciarSala3D(mod: any, _layout: any?): Model?
    local root = obtenerRaizProcedural()
    if not root then
        return nil
    end
    local roomsFolder = root:FindFirstChild("Rooms")
    local plugsFolder = root:FindFirstChild("WallPlugs")
    local sharedDoorsFolder = root:FindFirstChild("SharedDoors")
    local itemSpawnsFolder = root:FindFirstChild("ItemSpawns")
    local waypointsFolder = root:FindFirstChild("Waypoints")
    if not roomsFolder then
        return nil
    end

    local existente = roomsFolder:FindFirstChild(mod.id)
    if existente and existente:IsA("Model") then
        return existente
    end

    Map3DSpawner.registrarMetadatosModulo(mod)

    local prefabsFolder = RoomPrefabBuilder.asegurarPrefabsEnServerStorage()
    local template = prefabsFolder:FindFirstChild(mod.prefabId)
    if not template or not template:IsA("Model") then
        warn("[Map3DSpawner] Prefab faltante en ServerStorage.RoomPrefabs:", mod.prefabId)
        return nil
    end

    local clon = template:Clone()
    clon.Name = mod.id
    clon:SetAttribute("RoomId", mod.id)
    clon:SetAttribute("PrefabId", mod.prefabId)
    clon:SetAttribute("RotationQuarters", mod.rot or 0)
    clon:PivotTo(calcularPivotModulo(clon, mod.worldPos, mod.rot or 0))
    configurarStreamingMode(
        clon,
        if mod.id == "Oficina" then Enum.ModelStreamingMode.Persistent else Enum.ModelStreamingMode.Atomic
    )

    actualizarConectoresEnModelo(clon, mod, plugsFolder)
    if sharedDoorsFolder then
        procesarPuertasCompartidas(clon, mod, sharedDoorsFolder)
    end

    clon.Parent = roomsFolder

    if mod.id == "Oficina" then
        configurarPuertasOficina3D(clon)
    end

    if itemSpawnsFolder then
        local itemsF = clon:FindFirstChild("ItemSpawns")
        if itemsF then
            for _, itemPart in ipairs(itemsF:GetChildren()) do
                if itemPart:IsA("BasePart") then
                    local p = itemPart:Clone()
                    p.Name = mod.id .. "_" .. itemPart.Name
                    p:SetAttribute("RoomId", mod.id)
                    p.Parent = itemSpawnsFolder
                end
            end
        end
    end

    if waypointsFolder then
        local wpF = clon:FindFirstChild("Waypoints")
        if wpF then
            for _, wpPart in ipairs(wpF:GetChildren()) do
                if wpPart:IsA("BasePart") then
                    local p = wpPart:Clone()
                    p.Name = mod.id .. "_" .. wpPart.Name
                    p:SetAttribute("RoomId", mod.id)
                    p.Parent = waypointsFolder
                end
            end
        end
    end

    if Map3DSpawner.onSala3DCambiada then
        Map3DSpawner.onSala3DCambiada(mod.id, clon)
    end

    return clon
end

function Map3DSpawner.actualizarConectoresSala3D(mod: any, _layout: any?)
    local root = obtenerRaizProcedural()
    if not root then
        return
    end
    local roomsFolder = root:FindFirstChild("Rooms")
    local plugsFolder = root:FindFirstChild("WallPlugs")
    local sharedDoorsFolder = root:FindFirstChild("SharedDoors")
    local clon = roomsFolder and roomsFolder:FindFirstChild(mod.id)
    if clon and clon:IsA("Model") then
        actualizarConectoresEnModelo(clon, mod, plugsFolder)
        -- Si algún conector recién abierto tenía puerta en el template, restaurarla en SharedDoors
        if sharedDoorsFolder and mod.id ~= "Oficina" then
            local prefabsFolder = RoomPrefabBuilder.asegurarPrefabsEnServerStorage()
            local template = prefabsFolder:FindFirstChild(mod.prefabId)
            local tplPuertas = template and template:FindFirstChild("Puertas")
            if template and template:IsA("Model") and tplPuertas then
                local origPivot = template:GetPivot()
                local targetPivot = clon:GetPivot()
                for _, dm in ipairs(tplPuertas:GetChildren()) do
                    local conName = dm:GetAttribute("ConectorAsociado")
                    if typeof(conName) == "string" and conName ~= "" then
                        local targetId = mod.connectedConnectors and mod.connectedConnectors[conName]
                        if targetId then
                            local edgeKey = if mod.id < targetId then (mod.id .. "|" .. targetId) else (targetId .. "|" .. mod.id)
                            if not sharedDoorsFolder:FindFirstChild(edgeKey) then
                                local dmClone = dm:Clone()
                                dmClone.Name = edgeKey
                                dmClone:SetAttribute("EdgeKey", edgeKey)
                                dmClone:SetAttribute("RoomA", mod.id)
                                dmClone:SetAttribute("RoomB", targetId)
                                if dmClone:IsA("PVInstance") and dm:IsA("PVInstance") then
                                    dmClone:PivotTo(targetPivot * (origPivot:Inverse() * dm:GetPivot()))
                                end
                                dmClone.Parent = sharedDoorsFolder
                            end
                        end
                    end
                end
            end
        end
    end
end

function Map3DSpawner.desinstanciarSala3D(roomId: string)
    if roomId == "Oficina" then
        return
    end
    local root = obtenerRaizProcedural()
    if not root then
        return
    end
    local roomsFolder = root:FindFirstChild("Rooms")
    local plugsFolder = root:FindFirstChild("WallPlugs")
    local sharedDoorsFolder = root:FindFirstChild("SharedDoors")
    local itemSpawnsFolder = root:FindFirstChild("ItemSpawns")
    local waypointsFolder = root:FindFirstChild("Waypoints")

    if roomsFolder then
        local roomModel = roomsFolder:FindFirstChild(roomId)
        if roomModel then
            roomModel:Destroy()
        end
    end
    if plugsFolder then
        limpiarWallPlugsDeSala(plugsFolder, roomId)
    end
    if itemSpawnsFolder then
        for _, ch in ipairs(itemSpawnsFolder:GetChildren()) do
            if ch:GetAttribute("RoomId") == roomId then
                ch:Destroy()
            end
        end
    end
    if waypointsFolder then
        for _, ch in ipairs(waypointsFolder:GetChildren()) do
            if ch:GetAttribute("RoomId") == roomId then
                ch:Destroy()
            end
        end
    end
    if sharedDoorsFolder and roomsFolder then
        for _, doorInst in ipairs(sharedDoorsFolder:GetChildren()) do
            local rA = doorInst:GetAttribute("RoomA")
            local rB = doorInst:GetAttribute("RoomB")
            if rA == roomId or rB == roomId then
                local aliveA = typeof(rA) == "string" and roomsFolder:FindFirstChild(rA) ~= nil
                local aliveB = typeof(rB) == "string" and roomsFolder:FindFirstChild(rB) ~= nil
                if not aliveA and not aliveB then
                    doorInst:Destroy()
                end
            end
        end
    end

    if Map3DSpawner.onSala3DCambiada then
        Map3DSpawner.onSala3DCambiada(roomId, nil)
    end
end

function Map3DSpawner.construirMapa3D(layout: any, activarEnWorkspace: boolean?, initialActiveSet: { [string]: boolean }?): Model?
    local prefabsFolder = RoomPrefabBuilder.asegurarPrefabsEnServerStorage()
    if not activarEnWorkspace or not layout or not layout.modules then
        return nil
    end

    -- Evitar que los jugadores caigan al Baseplate mientras se destruye y reconstruye ProceduralMap3D
    local anchoredHrps: { BasePart } = {}
    for _, player in ipairs(Players:GetPlayers()) do
        local char = player.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") and not hrp.Anchored then
            hrp.Anchored = true
            hrp.AssemblyLinearVelocity = Vector3.zero
            table.insert(anchoredHrps, hrp)
        end
    end

    local backup = ServerStorage:FindFirstChild(BACKUP_FOLDER_NAME)
    local prevWs = workspace:FindFirstChild("ProceduralMap3D")
    if prevWs then
        prevWs:Destroy()
    end
    if backup then
        local prevBk = backup:FindFirstChild("ProceduralMap3D")
        if prevBk then
            prevBk:Destroy()
        end
    end

    plugCounter = 0
    local rootModel = Instance.new("Model")
    rootModel.Name = "ProceduralMap3D"
    rootModel:SetAttribute("Seed", layout.seed or 0)
    rootModel:SetAttribute("Modo", layout.modo or "REPO_3D")

    local roomsFolder = Instance.new("Folder")
    roomsFolder.Name = "Rooms"
    roomsFolder.Parent = rootModel

    local sharedDoorsFolder = Instance.new("Folder")
    sharedDoorsFolder.Name = "SharedDoors"
    sharedDoorsFolder.Parent = rootModel

    local plugsFolder = Instance.new("Folder")
    plugsFolder.Name = "WallPlugs"
    plugsFolder.Parent = rootModel

    local cameraPointsFolder = Instance.new("Model")
    cameraPointsFolder.Name = "CameraPoints"
    configurarStreamingMode(cameraPointsFolder, Enum.ModelStreamingMode.Persistent)
    cameraPointsFolder.Parent = rootModel

    local movementPointsFolder = Instance.new("Folder")
    movementPointsFolder.Name = "MovementPoints"
    movementPointsFolder.Parent = rootModel

    local itemSpawnsFolder = Instance.new("Folder")
    itemSpawnsFolder.Name = "ItemSpawns"
    itemSpawnsFolder.Parent = rootModel

    local waypointsFolder = Instance.new("Folder")
    waypointsFolder.Name = "Waypoints"
    waypointsFolder.Parent = rootModel

    rootModel.Parent = workspace

    for _, mod in ipairs(layout.modules) do
        Map3DSpawner.registrarMetadatosModulo(mod)
        if not initialActiveSet or mod.id == "Oficina" or initialActiveSet[mod.id] then
            Map3DSpawner.instanciarSala3D(mod, layout)
        end
    end

    Map3DSpawner.establecerModoVista3D(Map3DSpawner.modoVistaActual)
    if Map3DSpawner.modoVistaActual ~= "ORIGINAL" then
        Map3DSpawner.teletransportarJugadoresAOficina()
    end
    if #anchoredHrps > 0 then
        task.delay(0.35, function()
            for _, hrp in ipairs(anchoredHrps) do
                if hrp.Parent then
                    hrp.AssemblyLinearVelocity = Vector3.zero
                    hrp.Anchored = false
                end
            end
        end)
    end
    return rootModel
end

function Map3DSpawner.obtenerSpawnOficina(): SpawnLocation?
    local pm = buscarMapa("ProceduralMap3D")
    if not pm or pm.Parent ~= workspace then
        return nil
    end
    local rooms = pm:FindFirstChild("Rooms")
    local ofi = rooms and rooms:FindFirstChild("Oficina")
    local sp = ofi and ofi:FindFirstChild("OfficeSpawnLocation")
    if sp and sp:IsA("SpawnLocation") then
        return sp
    end
    return nil
end

function Map3DSpawner.teletransportarJugadoresAOficina()
    local sp = Map3DSpawner.obtenerSpawnOficina()
    if not sp then
        return
    end
    local targetCF = sp.CFrame + Vector3.new(0, 3.3, 0)
    for _, player in ipairs(Players:GetPlayers()) do
        player.RespawnLocation = sp
        local char = player.Character
        if char then
            local hrp = char:FindFirstChild("HumanoidRootPart")
            if hrp and hrp:IsA("BasePart") then
                hrp.AssemblyLinearVelocity = Vector3.zero
            end
            char:PivotTo(targetCF)
        end
    end
end

local CANONICAL_ORIG_PP: { [string]: Vector3 } = {
    Oficina_Extraida          = Vector3.new(-20.00, 9.54, 577.00),
    PasilloOeste_Extraido     = Vector3.new(-30.50, 9.54, 561.75),
    PasilloEste_Extraido      = Vector3.new( -9.50, 9.54, 561.75),
    Comedor_Extraido          = Vector3.new(-20.00, 9.47, 517.50),
    Closet_Extraido           = Vector3.new(-40.75, 9.47, 554.75),
    OficinaGerente_Extraida   = Vector3.new(-44.50, 9.54, 575.50),
    ZonaPeluches_Extraida     = Vector3.new(-41.50, 9.47, 543.75),
    Cocina_Extraida           = Vector3.new(  7.75, 9.54, 552.00),
    ZonaCarga_Extraida        = Vector3.new( 38.62, 9.54, 551.25),
    CuevaPirata_Extraida      = Vector3.new(-55.00, 9.54, 529.00),
    PartsAndService_Extraido  = Vector3.new(-58.00, 9.54, 503.50),
    Escenario_Extraido        = Vector3.new(-20.00, 9.54, 486.00),
    PasilloBanos_Extraido     = Vector3.new( 15.88, 9.54, 515.00),
    BanoHombres_Extraido      = Vector3.new( 42.62, 9.54, 506.13),
    BanoMujeres_Extraido      = Vector3.new( 42.62, 9.54, 521.88),
    EntradaRecepcion_Extraida = Vector3.new(  3.25, 9.54, 478.50),
    PasilloEntrada_Extraido   = Vector3.new(-11.00, 9.54, 472.50),
    Backstage_Extraido        = Vector3.new(-28.50, 9.54, 473.50),
    PasilloSafeRoom_Extraido  = Vector3.new( 20.70, 9.54, 487.40),
    SafeRoom_Extraido         = Vector3.new( 38.70, 9.54, 487.40),
}

function Map3DSpawner.compararConOriginal(): {
    originalParts: number,
    generatedParts: number,
    generatedRooms: number,
    maxSnapDeltaStuds: number,
    details: { string },
}
    local original = buscarMapa("FreddyFazbearPizza")
    local generado = buscarMapa("ProceduralMap3D")

    local function countParts(inst: Instance?): number
        if not inst then
            return 0
        end
        local c = 0
        for _, d in ipairs(inst:GetDescendants()) do
            if d:IsA("BasePart") then
                c += 1
            end
        end
        return c
    end

    local origParts = countParts(original)
    local genParts = countParts(generado)
    local roomsFolder = generado and generado:FindFirstChild("Rooms")
    local genRooms = if roomsFolder then #roomsFolder:GetChildren() else 0

    local maxDelta = 0
    local details: { string } = {}
    if roomsFolder then
        for _, r in ipairs(roomsFolder:GetChildren()) do
            if r:IsA("Model") and r.PrimaryPart then
                local pp = r.PrimaryPart
                local prefabId = tostring(r:GetAttribute("PrefabId") or r.Name)
                local targetPP = CANONICAL_ORIG_PP[prefabId]
                local delta = if targetPP then (pp.Position - targetPP).Magnitude else -1
                if delta > maxDelta then
                    maxDelta = delta
                end
                table.insert(details, string.format("%s (%s): delta=%.3f studs", r.Name, prefabId, delta))
            end
        end
    end
    table.sort(details)

    return {
        originalParts = origParts,
        generatedParts = genParts,
        generatedRooms = genRooms,
        maxSnapDeltaStuds = maxDelta,
        details = details,
    }
end

return Map3DSpawner
