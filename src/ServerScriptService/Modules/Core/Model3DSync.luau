--!strict
--[[
    Model3DSync.luau
    Ubicación: ServerScriptService.Modules.Core.Model3DSync
    Propósito:
    Gestiona el spawn, posicionamiento 3D por celda/sala, animaciones de caminata
    y jumpscare físico de los modelos en ServerStorage.AnimatronicPrefabs
    dentro de Workspace.ProceduralMap3D.Animatronics.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RoomSpaceConfig = require(Shared:WaitForChild("RoomSpaceConfig"))
local AnimatronicConfig = require(Shared:WaitForChild("AnimatronicConfig"))

local Model3DSync = {}

local ANIM_IDS = {
    Chica = {
        idle = "rbxassetid://507766388",
        walk = "rbxassetid://507777826",
    },
    Foxy = {
        idle = "rbxassetid://507766388",
        walk = "rbxassetid://507767714",
    },
}

local SPAWN_SALAS: { [string]: string } = {
    Bonnie = "Escenario",
    Chica = "Escenario",
    Foxy = "CuevaPirata",
    Freddy = "Escenario",
    GoldenFreddy = "Escenario",
}

local STAGE_OFFSET_X: { [string]: number } = {
    Bonnie = -4.0,
    Chica = 4.0,
    Foxy = 0.0,
    Freddy = 0.0,
    GoldenFreddy = 8.0,
}

type RigAnimState = {
    model: Model,
    primary: BasePart,
    hipOffset: number,
    idleTrack: AnimationTrack?,
    walkTrack: AnimationTrack?,
    activeTween: Tween?,
    moveToken: number,
    motors: {
        leftLeg: { motor: Motor6D, origC0: CFrame }?,
        rightLeg: { motor: Motor6D, origC0: CFrame }?,
        leftArm: { motor: Motor6D, origC0: CFrame }?,
        rightArm: { motor: Motor6D, origC0: CFrame }?,
        neck: { motor: Motor6D, origC0: CFrame }?,
        waist: { motor: Motor6D, origC0: CFrame }?,
    }?,
}

local rigStates: { [string]: RigAnimState } = {}
local floorPartsByRoom: { [string]: { Instance } } = {}
local floorWhitelist: { Instance } = {}
local bonnieHeartbeatConn: RBXScriptConnection? = nil

local function buscarMapaProcedural(): Model?
    local inWs = workspace:FindFirstChild("ProceduralMap3D")
    if inWs and inWs:IsA("Model") then
        return inWs
    end
    local backup = ServerStorage:FindFirstChild("_MapViewBackup")
    local inBk = backup and backup:FindFirstChild("ProceduralMap3D")
    if inBk and inBk:IsA("Model") then
        return inBk
    end
    return nil
end

local function recolectarPisosSala(room: Instance): { Instance }
    local lista: { Instance } = {}
    local est = room:FindFirstChild("Estructura")
    local piso = est and est:FindFirstChild("Piso")
    if piso then
        table.insert(lista, piso)
    end
    local objs = room:FindFirstChild("Objetos")
    if objs then
        local mainStage = objs:FindFirstChild("MainStage")
        if mainStage then
            table.insert(lista, mainStage)
        end
        local pirateStage = objs:FindFirstChild("PiratesCoveStage")
        local stageBase = pirateStage and pirateStage:FindFirstChild("PiratesCoveStageBase")
        if stageBase then
            table.insert(lista, stageBase)
        end
    end
    return lista
end

local function sincronizarListaWhitelist()
    floorWhitelist = {}
    for _, lista in pairs(floorPartsByRoom) do
        for _, inst in ipairs(lista) do
            if inst.Parent then
                table.insert(floorWhitelist, inst)
            end
        end
    end
end

function Model3DSync.actualizarPisosSala(roomId: string, roomModel: Model?)
    if roomModel then
        floorPartsByRoom[roomId] = recolectarPisosSala(roomModel)
    else
        floorPartsByRoom[roomId] = nil
    end
    sincronizarListaWhitelist()
end

local function reconstruirFloorWhitelist(mapa: Model)
    floorPartsByRoom = {}
    local rooms = mapa:FindFirstChild("Rooms")
    if not rooms then
        floorWhitelist = {}
        return
    end
    for _, room in ipairs(rooms:GetChildren()) do
        floorPartsByRoom[room.Name] = recolectarPisosSala(room)
    end
    sincronizarListaWhitelist()
end

local function obtenerAlturaPiso3D(posXZ: Vector3): number
    if #floorWhitelist > 0 then
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Include
        params.FilterDescendantsInstances = floorWhitelist
        local origin = Vector3.new(posXZ.X, posXZ.Y + 12, posXZ.Z)
        local result = workspace:Raycast(origin, Vector3.new(0, -24, 0), params)
        if result then
            return result.Position.Y
        end
    end
    return posXZ.Y
end

local function prepararRigAnimaciones(nombre: string, clon: Model, primary: BasePart): RigAnimState
    local hipOffset = tonumber(clon:GetAttribute("HipOffset")) or 4.0
    local state: RigAnimState = {
        model = clon,
        primary = primary,
        hipOffset = hipOffset,
        idleTrack = nil,
        walkTrack = nil,
        activeTween = nil,
        moveToken = 0,
        motors = nil,
    }

    if nombre == "Bonnie" then
        local motors: any = {}
        for _, d in ipairs(clon:GetDescendants()) do
            if d:IsA("Motor6D") and d.Part0 and d.Part1 then
                local p0 = d.Part0.Name
                local p1 = d.Part1.Name
                if p0 == "Waist" and p1 == "LeftLegPivot1" then
                    motors.leftLeg = { motor = d, origC0 = d.C0 }
                elseif p0 == "Waist" and p1 == "RightLegPivot1" then
                    motors.rightLeg = { motor = d, origC0 = d.C0 }
                elseif p0 == "Chest" and p1 == "LeftShoulderLeft" then
                    motors.leftArm = { motor = d, origC0 = d.C0 }
                elseif p0 == "Chest" and p1 == "RightShoulder" then
                    motors.rightArm = { motor = d, origC0 = d.C0 }
                elseif p0 == "Chest" and p1 == "NeckPivot" then
                    motors.neck = { motor = d, origC0 = d.C0 }
                elseif p0 == "Waist" and p1 == "WaistPivot" then
                    motors.waist = { motor = d, origC0 = d.C0 }
                end
            end
        end
        state.motors = motors
    elseif nombre == "Freddy" then
        -- Freddy: Humanoid R6 con articulaciones estilo R15 -> animación procedural por Motor6D
        local motors: any = {}
        for _, d in ipairs(clon:GetDescendants()) do
            if d:IsA("Motor6D") and d.Part0 and d.Part1 then
                local p0 = d.Part0.Name
                local p1 = d.Part1.Name
                if p0 == "LowerTorso" and p1 == "LeftUpperLeg" then
                    motors.leftLeg = { motor = d, origC0 = d.C0 }
                elseif p0 == "LowerTorso" and p1 == "RightUpperLeg" then
                    motors.rightLeg = { motor = d, origC0 = d.C0 }
                elseif p0 == "UpperTorso" and p1 == "LeftUpperArm" then
                    motors.leftArm = { motor = d, origC0 = d.C0 }
                elseif p0 == "UpperTorso" and p1 == "RightUpperArm" then
                    motors.rightArm = { motor = d, origC0 = d.C0 }
                elseif p0 == "UpperTorso" and p1 == "Neck" then
                    motors.neck = { motor = d, origC0 = d.C0 }
                elseif p0 == "LowerTorso" and p1 == "UpperTorso" then
                    motors.waist = { motor = d, origC0 = d.C0 }
                end
            end
        end
        state.motors = motors
    else
        local hum = clon:FindFirstChildOfClass("Humanoid")
        local animator = hum and hum:FindFirstChildOfClass("Animator")
        if hum and not animator then
            animator = Instance.new("Animator")
            animator.Parent = hum
        end
        local ids = ANIM_IDS[nombre]
        if animator and ids then
            local idleAnim = Instance.new("Animation")
            idleAnim.AnimationId = ids.idle
            local okIdle, idleTrack = pcall(function()
                return (animator :: Animator):LoadAnimation(idleAnim)
            end)
            if okIdle and idleTrack then
                idleTrack.Looped = true
                idleTrack.Priority = Enum.AnimationPriority.Idle
                pcall(function()
                    idleTrack:Play()
                end)
                state.idleTrack = idleTrack
            end

            local walkAnim = Instance.new("Animation")
            walkAnim.AnimationId = ids.walk
            local okWalk, walkTrack = pcall(function()
                return (animator :: Animator):LoadAnimation(walkAnim)
            end)
            if okWalk and walkTrack then
                walkTrack.Looped = true
                walkTrack.Priority = Enum.AnimationPriority.Movement
                state.walkTrack = walkTrack
            end
        end
    end

    return state
end

local function restaurarMotores(motors: any)
    for _, key in ipairs({ "leftLeg", "rightLeg", "leftArm", "rightArm", "waist", "neck" }) do
        local m = motors[key]
        if m then
            m.motor.C0 = m.origC0
        end
    end
end

local function iniciarLoopAnimacionBonnie()
    if bonnieHeartbeatConn then
        bonnieHeartbeatConn:Disconnect()
        bonnieHeartbeatConn = nil
    end

    local fases: { [string]: number } = { Bonnie = 0, Freddy = 0 }
    bonnieHeartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
        -- Bonnie: pivotes propios (giro de brazos en Y)
        local bonnieState = rigStates["Bonnie"]
        if bonnieState and bonnieState.model.Parent and bonnieState.motors then
            local motors = bonnieState.motors
            if bonnieState.model:GetAttribute("IsMoving") == true then
                fases.Bonnie += dt * 10
                local fase = fases.Bonnie
                local legSwing = math.sin(fase) * 0.45
                local armSwing = math.sin(fase) * 0.35
                local bobTilt = math.sin(fase * 2) * 0.04

                if motors.leftLeg then
                    motors.leftLeg.motor.C0 = motors.leftLeg.origC0 * CFrame.Angles(legSwing, 0, 0)
                end
                if motors.rightLeg then
                    motors.rightLeg.motor.C0 = motors.rightLeg.origC0 * CFrame.Angles(-legSwing, 0, 0)
                end
                if motors.leftArm then
                    motors.leftArm.motor.C0 = motors.leftArm.origC0 * CFrame.Angles(0, -armSwing, 0)
                end
                if motors.rightArm then
                    motors.rightArm.motor.C0 = motors.rightArm.origC0 * CFrame.Angles(0, armSwing, 0)
                end
                if motors.waist then
                    motors.waist.motor.C0 = motors.waist.origC0 * CFrame.Angles(bobTilt, 0, 0)
                end
                if motors.neck then
                    motors.neck.motor.C0 = motors.neck.origC0 * CFrame.Angles(0, math.sin(fase * 0.5) * 0.12, 0)
                end
            else
                fases.Bonnie = 0
                restaurarMotores(motors)
            end
        end

        -- Freddy: marcha pesada y lenta, brazos balanceándose en el plano sagital (eje X)
        local freddyState = rigStates["Freddy"]
        if freddyState and freddyState.model.Parent and freddyState.motors then
            local motors = freddyState.motors
            if freddyState.model:GetAttribute("IsMoving") == true then
                fases.Freddy += dt * 7
                local fase = fases.Freddy
                local legSwing = math.sin(fase) * 0.4
                local armSwing = math.sin(fase) * 0.25
                local bob = math.sin(fase * 2) * 0.03

                if motors.leftLeg then
                    motors.leftLeg.motor.C0 = motors.leftLeg.origC0 * CFrame.Angles(legSwing, 0, 0)
                end
                if motors.rightLeg then
                    motors.rightLeg.motor.C0 = motors.rightLeg.origC0 * CFrame.Angles(-legSwing, 0, 0)
                end
                if motors.leftArm then
                    local orig = motors.leftArm.origC0
                    motors.leftArm.motor.C0 = CFrame.new(orig.Position) * CFrame.Angles(-armSwing, 0, 0) * orig.Rotation
                end
                if motors.rightArm then
                    local orig = motors.rightArm.origC0
                    motors.rightArm.motor.C0 = CFrame.new(orig.Position) * CFrame.Angles(armSwing, 0, 0) * orig.Rotation
                end
                if motors.waist then
                    motors.waist.motor.C0 = motors.waist.origC0 * CFrame.Angles(bob, 0, 0)
                end
                if motors.neck then
                    motors.neck.motor.C0 = motors.neck.origC0 * CFrame.Angles(0, math.sin(fase * 0.5) * 0.1, 0)
                end
            else
                fases.Freddy = 0
                restaurarMotores(motors)
            end
        end
    end)
end

-- Muestra u oculta por completo un modelo-aparición (Golden Freddy): partes, decals y luces.
-- Guarda la transparencia original en el atributo "TransOrig" para poder restaurarla.
local function aplicarVisibilidad(modelo: Model, visible: boolean)
    for _, d in ipairs(modelo:GetDescendants()) do
        if d:IsA("BasePart") or d:IsA("Decal") then
            if d:GetAttribute("TransOrig") == nil then
                d:SetAttribute("TransOrig", d.Transparency)
            end
            d.Transparency = if visible then (d:GetAttribute("TransOrig") :: number) else 1
        elseif d:IsA("Light") then
            d.Enabled = visible
        end
    end
end

function Model3DSync.establecerVisible(nombre: string, visible: boolean)
    local state = rigStates[nombre]
    if not state or not state.model.Parent then
        return
    end
    aplicarVisibilidad(state.model, visible)
    state.model:SetAttribute("Visible", visible)
end

-- Coloca al modelo frente al jugador (mirando hacia él) sin tween: para apariciones súbitas.
function Model3DSync.materializarFrenteAlJugador(nombre: string, distancia: number?, jugadorObjetivo: Player?): boolean
    local state = rigStates[nombre]
    if not state or not state.model.Parent then
        return false
    end

    local player = jugadorObjetivo
    if not player then
        for _, p in ipairs(Players:GetPlayers()) do
            if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
                player = p
                break
            end
        end
    end
    local char = player and player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not (hrp and hrp:IsA("BasePart")) then
        return false
    end

    if state.activeTween then
        state.activeTween:Cancel()
        state.activeTween = nil
    end
    state.moveToken += 1
    state.model:SetAttribute("IsMoving", false)

    local distDeseada = distancia or 8
    local lookFlat = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
    local dir = if lookFlat.Magnitude > 0.01 then lookFlat.Unit else hrp.CFrame.LookVector
    local distFinal = distDeseada

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    local excluir: { Instance } = { state.model }
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then
            table.insert(excluir, p.Character)
        end
    end
    rayParams.FilterDescendantsInstances = excluir
    local wallHit = workspace:Raycast(hrp.Position, dir * distDeseada, rayParams)
    if wallHit then
        distFinal = math.clamp(wallHit.Distance - 2.0, 2.5, distDeseada)
    end

    local frontPos = hrp.Position + dir * distFinal
    local groundY = obtenerAlturaPiso3D(frontPos)
    local animPos = Vector3.new(frontPos.X, groundY + state.hipOffset, frontPos.Z)
    state.model:PivotTo(CFrame.lookAt(animPos, Vector3.new(hrp.Position.X, animPos.Y, hrp.Position.Z)))
    state.model:SetAttribute("CurrentNode", "Oficina")
    return true
end

function Model3DSync.spawnearAnimatronicos()
    local mapa = buscarMapaProcedural()
    local prefabs = ServerStorage:FindFirstChild("AnimatronicPrefabs")
    if not mapa or not prefabs then
        return
    end

    for _, state in pairs(rigStates) do
        if state.activeTween then
            state.activeTween:Cancel()
        end
    end
    rigStates = {}
    reconstruirFloorWhitelist(mapa)

    local prevFolder = mapa:FindFirstChild("Animatronics")
    if prevFolder then
        prevFolder:Destroy()
    end

    local animFolder = Instance.new("Folder")
    animFolder.Name = "Animatronics"
    animFolder.Parent = mapa

    local cxComedor, cyComedor = RoomSpaceConfig.obtenerSpawnSala("Comedor")
    local posComedor = RoomSpaceConfig.celdaAWorldPos(cxComedor, cyComedor, "Comedor")

    for _, nombre in ipairs({ "Bonnie", "Chica", "Foxy", "Freddy", "GoldenFreddy" }) do
        local template = prefabs:FindFirstChild(nombre)
        if template and template:IsA("Model") then
            local clon = template:Clone()
            clon.Name = nombre

            local primary = clon.PrimaryPart or clon:FindFirstChild("HumanoidRootPart") :: BasePart?
            if primary and primary:IsA("BasePart") then
                clon.PrimaryPart = primary
                for _, d in ipairs(clon:GetDescendants()) do
                    if d:IsA("BasePart") then
                        d.CanCollide = false
                        d.Anchored = (d == primary)
                        d.Massless = (d ~= primary)
                    elseif d:IsA("Humanoid") then
                        d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
                        d.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
                    end
                end

                local salaInicial = SPAWN_SALAS[nombre] or "Escenario"
                local sx, sy = RoomSpaceConfig.obtenerSpawnSala(salaInicial)
                local basePos = RoomSpaceConfig.celdaAWorldPos(sx, sy, salaInicial)
                local offsetX = STAGE_OFFSET_X[nombre] or 0
                local spawnXZ = Vector3.new(basePos.X + offsetX, basePos.Y, basePos.Z)
                local groundY = obtenerAlturaPiso3D(spawnXZ)
                local hipOffset = tonumber(clon:GetAttribute("HipOffset")) or 4.0
                local finalPos = Vector3.new(spawnXZ.X, groundY + hipOffset, spawnXZ.Z)

                local lookTarget = Vector3.new(posComedor.X, finalPos.Y, posComedor.Z)
                local spawnCF = if (lookTarget - finalPos).Magnitude > 0.5
                    then CFrame.lookAt(finalPos, lookTarget)
                    else CFrame.new(finalPos)

                clon:SetAttribute("CurrentNode", salaInicial)
                clon:SetAttribute("TimelineId", "L0")
                clon:SetAttribute("IsMoving", false)
                local footTemplate = SoundService:FindFirstChild("AnimatronicFootstepSFX")
                if footTemplate and footTemplate:IsA("Sound") then
                    local footSnd = footTemplate:Clone()
                    footSnd.Name = "FootstepSFX"
                    footSnd.Looped = false
                    footSnd.Volume = 0.5
                    footSnd.RollOffMinDistance = 6
                    footSnd.RollOffMaxDistance = 42
                    footSnd.Parent = primary
                end
                clon.Parent = animFolder
                clon:PivotTo(spawnCF)

                rigStates[nombre] = prepararRigAnimaciones(nombre, clon, primary)
                if nombre == "GoldenFreddy" then
                    -- Golden Freddy permanece invisible hasta que se manifieste
                    aplicarVisibilidad(clon, false)
                    clon:SetAttribute("Visible", false)
                end
            else
                clon:Destroy()
            end
        else
            warn("[Model3DSync] Prefab faltante en ServerStorage.AnimatronicPrefabs:", nombre)
        end
    end

    iniciarLoopAnimacionBonnie()
end

function Model3DSync.moverAnimatronicoA(entidadId: string, salaId: string, gx: number?, gy: number?, duracionPaso: number?)
    -- Golden Freddy no camina: se manifiesta con materializarFrenteAlJugador
    if entidadId == "GoldenFreddy" then
        return
    end

    local state = rigStates[entidadId]
    if not state or not state.model.Parent then
        Model3DSync.spawnearAnimatronicos()
        state = rigStates[entidadId]
        if not state or not state.model.Parent then
            return
        end
    end

    local tx, ty = gx, gy
    if not tx or not ty then
        tx, ty = RoomSpaceConfig.obtenerSpawnSala(salaId)
    end

    local posBase = RoomSpaceConfig.celdaAWorldPos(tx :: number, ty :: number, salaId)
    local offsetX = if salaId == "Escenario" then (STAGE_OFFSET_X[entidadId] or 0) else 0
    local targetXZ = Vector3.new(posBase.X + offsetX, posBase.Y, posBase.Z)
    local groundY = obtenerAlturaPiso3D(targetXZ)
    local targetPos = Vector3.new(targetXZ.X, groundY + state.hipOffset, targetXZ.Z)

    local currentPos = state.primary.Position
    local flatCur = Vector3.new(currentPos.X, targetPos.Y, currentPos.Z)
    local deltaVec = targetPos - flatCur
    local targetCF = if deltaVec.Magnitude > 0.08
        then CFrame.lookAt(targetPos, targetPos + deltaVec.Unit)
        else (CFrame.new(targetPos) * (state.primary.CFrame - currentPos))

    state.moveToken += 1
    local myToken = state.moveToken
    state.model:SetAttribute("CurrentNode", salaId)
    state.model:SetAttribute("IsMoving", true)

    if deltaVec.Magnitude > 1.0 then
        local footSnd = state.primary:FindFirstChild("FootstepSFX")
        if footSnd and footSnd:IsA("Sound") and not footSnd.IsPlaying then
            footSnd.PlaybackSpeed = 0.9 + math.random() * 0.2
            footSnd:Play()
        end
    end

    if state.walkTrack and not state.walkTrack.IsPlaying then
        pcall(function()
            (state.walkTrack :: AnimationTrack):Play(0.1)
        end)
    end

    if state.activeTween then
        state.activeTween:Cancel()
        state.activeTween = nil
    end

    local dur = duracionPaso or 0.28
    local tw = TweenService:Create(
        state.primary,
        TweenInfo.new(dur, Enum.EasingStyle.Linear),
        { CFrame = targetCF }
    )
    state.activeTween = tw
    tw:Play()

    task.delay(dur + 0.15, function()
        if state.moveToken == myToken and state.model.Parent then
            state.model:SetAttribute("IsMoving", false)
            if state.walkTrack and state.walkTrack.IsPlaying then
                pcall(function()
                    (state.walkTrack :: AnimationTrack):Stop(0.15)
                end)
            end
        end
    end)
end

function Model3DSync.posicionarParaJumpscare(atacante: string, jugadorObjetivo: Player?)
    local state = rigStates[atacante]
    if not state or not state.model.Parent then
        return
    end

    if state.activeTween then
        state.activeTween:Cancel()
        state.activeTween = nil
    end
    state.moveToken += 1
    state.model:SetAttribute("IsMoving", false)
    if state.walkTrack and state.walkTrack.IsPlaying then
        pcall(function()
            (state.walkTrack :: AnimationTrack):Stop(0.05)
        end)
    end

    local player = jugadorObjetivo or Players:GetPlayers()[1]
    local char = player and player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then
        local frontPos = hrp.Position + hrp.CFrame.LookVector * 4.2
        local groundY = obtenerAlturaPiso3D(frontPos)
        local animPos = Vector3.new(frontPos.X, groundY + state.hipOffset, frontPos.Z)
        local lookAtPlayer = CFrame.lookAt(animPos, Vector3.new(hrp.Position.X, animPos.Y, hrp.Position.Z))
        state.model:PivotTo(lookAtPlayer)
    end
end

function Model3DSync.conectar(snapshotManager: any): RBXScriptConnection?
    if not snapshotManager or not snapshotManager.OnDelta then
        return nil
    end

    return snapshotManager.OnDelta.Event:Connect(function(lineaId: string, delta: any)
        if not delta or delta.tipo ~= "MOVER_ANIMATRONICO" then
            return
        end

        local state = rigStates[delta.entidadId]
        if state and state.model.Parent then
            state.model:SetAttribute("TimelineId", lineaId)
        end

        -- Golden Freddy no camina: al "entrar" a la Oficina se materializa frente al jugador;
        -- al salir (cualquier otro nodo) se vuelve invisible.
        if delta.entidadId == "GoldenFreddy" then
            if delta.valorNuevo == "Oficina" then
                Model3DSync.establecerVisible("GoldenFreddy", true)
                Model3DSync.materializarFrenteAlJugador("GoldenFreddy", AnimatronicConfig.GoldenFreddy.distanciaAparicion)
            else
                Model3DSync.establecerVisible("GoldenFreddy", false)
            end
            return
        end

        local dur = if delta.entidadId == "Foxy" then 0.16 else 0.28
        Model3DSync.moverAnimatronicoA(delta.entidadId, delta.valorNuevo, delta.gx, delta.gy, dur)
    end)
end

function Model3DSync.detener()
    if bonnieHeartbeatConn then
        bonnieHeartbeatConn:Disconnect()
        bonnieHeartbeatConn = nil
    end
    for _, state in pairs(rigStates) do
        if state.activeTween then
            state.activeTween:Cancel()
            state.activeTween = nil
        end
    end
end

return Model3DSync
