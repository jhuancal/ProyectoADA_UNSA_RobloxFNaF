--!strict
--[[
    Map3DCameraController.client.luau
    Ubicación: StarterPlayer.StarterPlayerScripts.Map3DCameraController
    Propósito:
    Controla el sistema de cámaras de seguridad 3D en ProceduralMap3D.CameraPoints
    mediante la tecla [C] y flechas ←/→, y ejecuta la secuencia audiovisual de
    Jumpscare cuando un animatrónico atrapa al jugador (OnDefeat).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UIS = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local remotos = NetworkProtocol.obtenerRemotos()

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local points: { BasePart } = {}

local function refrescarPuntosCamara()
    local encontrados: { BasePart } = {}
    local map = workspace:FindFirstChild("ProceduralMap3D")
    local folder = map and map:FindFirstChild("CameraPoints")
    if folder then
        for _, item in ipairs(folder:GetChildren()) do
            if item:IsA("BasePart") then
                table.insert(encontrados, item)
            end
        end
    end
    table.sort(encontrados, function(a, b)
        return a.Name < b.Name
    end)
    points = encontrados
end

local function conectarListenersMapa(mapInst: Instance)
    local folder = mapInst:FindFirstChild("CameraPoints") or mapInst:WaitForChild("CameraPoints", 5)
    if folder then
        folder.ChildAdded:Connect(function()
            task.defer(function()
                refrescarPuntosCamara()
                if active then
                    reconstruirBotonesCamaras()
                end
            end)
        end)
        folder.ChildRemoved:Connect(function()
            task.defer(function()
                refrescarPuntosCamara()
                if active then
                    reconstruirBotonesCamaras()
                end
            end)
        end)
    end
end

refrescarPuntosCamara()
local existingMap = workspace:FindFirstChild("ProceduralMap3D")
if existingMap then
    conectarListenersMapa(existingMap)
end
workspace.ChildAdded:Connect(function(child)
    if child.Name == "ProceduralMap3D" then
        conectarListenersMapa(child)
        task.defer(refrescarPuntosCamara)
    end
end)

task.spawn(function()
    local intentos = 0
    while #points == 0 and intentos < 30 do
        intentos += 1
        task.wait(0.5)
        refrescarPuntosCamara()
    end
end)

local active = false
local index = 1
local estadoJuego: NetworkProtocol.GameStateType = "LOBBY"
local enApagon = false
local camButtons: { TextButton } = {}
local pg = player:WaitForChild("PlayerGui")
local old = pg:FindFirstChild("SecurityCameraHUD")
if old then
    old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "SecurityCameraHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
gui.Parent = pg

local function round(o: GuiObject, r: number)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = o
end

local function stroke(o: GuiObject, col: Color3)
    local s = Instance.new("UIStroke")
    s.Color = col
    s.Thickness = 2
    s.Parent = o
end

-- Overlay de Monitor de Seguridad (estática comunitaria + marco CRT + REC + selector de cámaras)
local monitorOverlay = Instance.new("Frame")
monitorOverlay.Name = "CameraMonitorOverlay"
monitorOverlay.Size = UDim2.fromScale(1, 1)
monitorOverlay.BackgroundTransparency = 1
monitorOverlay.Visible = false
monitorOverlay.Parent = gui

local staticDecalObj = ReplicatedStorage:FindFirstChild("CameraStaticDecal")
local staticTexture = if staticDecalObj and staticDecalObj:IsA("Decal") and staticDecalObj.Texture ~= ""
    then staticDecalObj.Texture
    else "rbxassetid://115738261087535"

local staticImage = Instance.new("ImageLabel")
staticImage.Name = "StaticOverlay"
staticImage.Size = UDim2.fromScale(1, 1)
staticImage.BackgroundTransparency = 1
staticImage.Image = staticTexture
staticImage.ImageTransparency = 0.84
staticImage.ScaleType = Enum.ScaleType.Tile
staticImage.TileSize = UDim2.fromOffset(320, 320)
staticImage.ZIndex = 2
staticImage.Parent = monitorOverlay

local crtFrame = Instance.new("Frame")
crtFrame.Name = "CRTBorder"
crtFrame.Position = UDim2.fromOffset(18, 18)
crtFrame.Size = UDim2.new(1, -36, 1, -36)
crtFrame.BackgroundTransparency = 1
crtFrame.ZIndex = 3
crtFrame.Parent = monitorOverlay
stroke(crtFrame, Color3.fromRGB(170, 210, 230))

local recDot = Instance.new("Frame")
recDot.Name = "RecDot"
recDot.Position = UDim2.fromOffset(38, 36)
recDot.Size = UDim2.fromOffset(16, 16)
recDot.BackgroundColor3 = Color3.fromRGB(235, 35, 35)
recDot.BorderSizePixel = 0
recDot.ZIndex = 4
recDot.Parent = monitorOverlay
round(recDot, 8)

local recLabel = Instance.new("TextLabel")
recLabel.Position = UDim2.fromOffset(62, 30)
recLabel.Size = UDim2.fromOffset(380, 28)
recLabel.BackgroundTransparency = 1
recLabel.Font = Enum.Font.Code
recLabel.TextSize = 22
recLabel.TextXAlignment = Enum.TextXAlignment.Left
recLabel.TextColor3 = Color3.fromRGB(240, 245, 255)
recLabel.Text = "REC  |  CAM_01"
recLabel.ZIndex = 4
recLabel.Parent = monitorOverlay

local camListPanel = Instance.new("ScrollingFrame")
camListPanel.Name = "CameraSelectorPanel"
camListPanel.AnchorPoint = Vector2.new(1, 1)
camListPanel.Position = UDim2.new(1, -30, 1, -90)
camListPanel.Size = UDim2.fromOffset(230, 270)
camListPanel.BackgroundColor3 = Color3.fromRGB(8, 12, 18)
camListPanel.BackgroundTransparency = 0.22
camListPanel.BorderSizePixel = 0
camListPanel.ScrollBarThickness = 5
camListPanel.AutomaticCanvasSize = Enum.AutomaticSize.Y
camListPanel.CanvasSize = UDim2.fromOffset(0, 0)
camListPanel.ZIndex = 5
camListPanel.Parent = monitorOverlay
round(camListPanel, 8)
stroke(camListPanel, Color3.fromRGB(70, 150, 185))

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 4)
listLayout.Parent = camListPanel

local listPad = Instance.new("UIPadding")
listPad.PaddingTop = UDim.new(0, 6)
listPad.PaddingBottom = UDim.new(0, 6)
listPad.PaddingLeft = UDim.new(0, 6)
listPad.PaddingRight = UDim.new(0, 6)
listPad.Parent = camListPanel

local label = Instance.new("TextLabel")
label.AnchorPoint = Vector2.new(0.5, 1)
label.Position = UDim2.new(0.5, 0, 1, -22)
label.Size = UDim2.fromOffset(480, 42)
label.BackgroundColor3 = Color3.fromRGB(8, 13, 20)
label.BackgroundTransparency = 0.14
label.TextColor3 = Color3.fromRGB(120, 240, 255)
label.Font = Enum.Font.GothamBold
label.TextSize = 15
label.Text = "[C] CÁMARAS 3D  |  [M] MAPA"
label.Visible = false
label.ZIndex = 6
label.Parent = gui
round(label, 10)
stroke(label, Color3.fromRGB(40, 150, 180))

local function reproducirBlipCamara()
    local blip = SoundService:FindFirstChild("CameraBlipSFX")
    if blip and blip:IsA("Sound") then
        blip.Volume = 0.45
        blip:Play()
    end
end

local function actualizarAudioEstatica(activo: boolean)
    local snd = SoundService:FindFirstChild("CameraStaticSFX")
    if snd and snd:IsA("Sound") then
        if activo then
            snd.Looped = true
            snd.Volume = 0.18
            if not snd.IsPlaying then
                snd:Play()
            end
        else
            if snd.IsPlaying then
                snd:Stop()
            end
        end
    end
end

local function notificarCamaraServidor(activa: boolean, salaId: string?)
    if remotos.RequestPlayerAction then
        remotos.RequestPlayerAction:FireServer({
            tipo = "ESTABLECER_CAMARA",
            activa = activa,
            salaId = salaId,
        })
    end
end

local show: () -> ()

local function reconstruirBotonesCamaras()
    for _, b in ipairs(camButtons) do
        if b.Parent then
            b:Destroy()
        end
    end
    camButtons = {}

    for i, p in ipairs(points) do
        local btn = Instance.new("TextButton")
        btn.Name = "Btn_" .. p.Name
        btn.Size = UDim2.new(1, 0, 0, 28)
        btn.BackgroundColor3 = Color3.fromRGB(18, 28, 42)
        btn.Font = Enum.Font.Code
        btn.TextSize = 13
        btn.TextColor3 = Color3.fromRGB(185, 225, 245)
        btn.TextXAlignment = Enum.TextXAlignment.Left
        btn.Text = string.format(" %02d. %s", i, p.Name:gsub("^Cam_", ""))
        btn.ZIndex = 6
        btn.Parent = camListPanel
        round(btn, 5)
        btn.MouseButton1Click:Connect(function()
            if active then
                index = i
                reproducirBlipCamara()
                show()
            end
        end)
        table.insert(camButtons, btn)
    end
end

show = function()
    if not active then
        monitorOverlay.Visible = false
        actualizarAudioEstatica(false)
        notificarCamaraServidor(false)
        if camera then
            camera.CameraType = Enum.CameraType.Custom
        end
        label.Text = "[C] CÁMARAS 3D  |  [M] MAPA"
        return
    end

    if #points == 0 then
        refrescarPuntosCamara()
    end
    if #camButtons ~= #points then
        reconstruirBotonesCamaras()
    end

    local p = points[index]
    if not p then
        active = false
        monitorOverlay.Visible = false
        actualizarAudioEstatica(false)
        notificarCamaraServidor(false)
        if camera then
            camera.CameraType = Enum.CameraType.Custom
        end
        label.Text = "[C] CÁMARAS 3D (SIN PUNTOS 3D)"
        return
    end

    if camera then
        camera.CameraType = Enum.CameraType.Scriptable
        camera.CFrame = p.CFrame
    end
    monitorOverlay.Visible = true
    actualizarAudioEstatica(true)
    local roomAttr = p:GetAttribute("RoomId")
    local salaId = if typeof(roomAttr) == "string" then roomAttr else p.Name:gsub("^Cam_", "")
    notificarCamaraServidor(true, salaId)

    local nombreLimpio = p.Name:gsub("^Cam_", "")
    recLabel.Text = string.format("REC  |  CAM %02d — %s", index, string.upper(nombreLimpio))
    label.Text = nombreLimpio .. "  |  ←/→: CAMBIAR  |  C: SALIR"

    for i, btn in ipairs(camButtons) do
        if i == index then
            btn.BackgroundColor3 = Color3.fromRGB(35, 130, 95)
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        else
            btn.BackgroundColor3 = Color3.fromRGB(18, 28, 42)
            btn.TextColor3 = Color3.fromRGB(185, 225, 245)
        end
    end

    staticImage.ImageTransparency = 0.45
    task.delay(0.12, function()
        if active then
            staticImage.ImageTransparency = 0.84
        end
    end)
end

task.spawn(function()
    local blink = false
    while true do
        task.wait(0.45)
        if active and monitorOverlay.Visible then
            blink = not blink
            recDot.Visible = blink
            staticImage.Position = UDim2.fromOffset(math.random(-14, 14), math.random(-14, 14))
        end
    end
end)

UIS.InputBegan:Connect(function(input: InputObject, processed: boolean)
    if processed then
        return
    end
    if input.KeyCode == Enum.KeyCode.C then
        if estadoJuego ~= "PLAYING" or enApagon then
            if active then
                active = false
                show()
            end
            return
        end
        active = not active
        reproducirBlipCamara()
        show()
    elseif active and #points > 0 and input.KeyCode == Enum.KeyCode.Right then
        index = index % #points + 1
        reproducirBlipCamara()
        show()
    elseif active and #points > 0 and input.KeyCode == Enum.KeyCode.Left then
        index = (index - 2) % #points + 1
        reproducirBlipCamara()
        show()
    end
end)

if remotos.OnGameStateChanged then
    remotos.OnGameStateChanged.OnClientEvent:Connect(function(nuevoEstado: NetworkProtocol.GameStateType)
        estadoJuego = nuevoEstado
        if nuevoEstado == "PLAYING" then
            enApagon = false
            label.Visible = true
            active = false
            show()
        else
            active = false
            show()
            label.Visible = false
        end
    end)
end

if remotos.OnPowerOutage then
    remotos.OnPowerOutage.OnClientEvent:Connect(function(payload: NetworkProtocol.PowerOutagePayload)
        local fase = payload and payload.fase or "FIN"
        enApagon = (fase == "APAGON" or fase == "MUSICA")
        if enApagon and active then
            active = false
            show()
        end
    end)
end

local function encontrarCabezaAnimatronico(nombre: string): BasePart?
    local map = workspace:FindFirstChild("ProceduralMap3D")
    local anims = map and map:FindFirstChild("Animatronics")
    local modelo = anims and anims:FindFirstChild(nombre)
    if not modelo or not modelo:IsA("Model") then
        return nil
    end

    -- Freddy no tiene una parte llamada "Head": su cabeza es "FreddyHead"
    local freddyHead = modelo:FindFirstChild("FreddyHead", true)
    if freddyHead and freddyHead:IsA("BasePart") then
        return freddyHead
    end

    local head = modelo:FindFirstChild("Head", true)
    if head and head:IsA("BasePart") then
        return head
    end
    local eyes = modelo:FindFirstChild("Eyes", true)
    if eyes and eyes:IsA("BasePart") then
        return eyes
    end
    local mask = modelo:FindFirstChild("Mask", true)
    if mask and mask:IsA("BasePart") then
        return mask
    end
    return modelo.PrimaryPart
end

local function reproducirJumpscare(atacante: string)
    active = false
    monitorOverlay.Visible = false
    actualizarAudioEstatica(false)
    label.Visible = false
    if camera then
        camera.CameraType = Enum.CameraType.Custom
    end

    local debugGui = pg:FindFirstChild("MultiverseDebug") :: ScreenGui?
    local debugPrevEnabled = if debugGui then debugGui.Enabled else false
    if debugGui then
        debugGui.Enabled = false
    end

    local template = ReplicatedStorage:FindFirstChild("JumpscareTemplate")
    local jsGui: ScreenGui? = nil
    if template and template:IsA("ScreenGui") then
        jsGui = template:Clone()
        if jsGui then
            jsGui.Name = "ActiveJumpscare"
            jsGui.DisplayOrder = 250
            jsGui.Enabled = true
            jsGui.Parent = pg
        end
    end

    if atacante == "Foxy" and jsGui then
        local snd = jsGui:FindFirstChild("Sound") :: Sound?
        if snd then
            snd.TimePosition = 0.3
            snd:Play()
        end

        local tieneFrames = jsGui:FindFirstChild("Frame1") ~= nil
        if tieneFrames then
            for _ciclo = 1, 2 do
                for i = 1, 12 do
                    local f = jsGui:FindFirstChild("Frame" .. i) :: GuiObject?
                    if f then
                        f.Visible = true
                        task.wait(0.035)
                        f.Visible = false
                    end
                end
            end
        else
            local sprite = jsGui:FindFirstChild("WitheredFoxySpritesheet") :: ImageLabel?
            if sprite then
                local WIDTH, HEIGHT, X, Y, FRAMES = 341, 204, 3, 5, 13
                local X_INC = 1024 / (WIDTH * X)
                local Y_INC = 1024 / (HEIGHT * Y) - 0.005
                sprite.Size = UDim2.new(1024 / WIDTH, 0, 1024 / HEIGHT, 0)
                sprite.Visible = true
                local ended = false
                for i = 0, Y - 1 do
                    for j = 0, X - 1 do
                        sprite.Position = UDim2.new(-j * X_INC, 0, -i * Y_INC, 0)
                        task.wait(0.04)
                        if i * X + j >= FRAMES then
                            ended = true
                            break
                        end
                    end
                    if ended then break end
                end
                sprite.Visible = false
            else
                task.wait(0.8)
            end
        end
    else
        -- Jumpscare 3D con cámara sacudida hacia la cabeza del animatrónico + sonido + destello rojo/estático
        local screamSnd: Sound? = nil
        if jsGui then
            local alt = jsGui:FindFirstChild("ScreamSoundAlt") :: Sound?
            local mainSnd = jsGui:FindFirstChild("Sound") :: Sound?
            screamSnd = alt or mainSnd
            if screamSnd then
                screamSnd:Play()
            end
        end

        local flashGui = jsGui or Instance.new("ScreenGui")
        if not jsGui then
            flashGui.Name = "ActiveJumpscareFallback"
            flashGui.IgnoreGuiInset = true
            flashGui.DisplayOrder = 250
            flashGui.Parent = pg
        end

        local flash = Instance.new("Frame")
        flash.Name = "StaticFlash"
        flash.Size = UDim2.fromScale(1, 1)
        flash.BackgroundColor3 = Color3.fromRGB(160, 10, 15)
        flash.BackgroundTransparency = 0.72
        flash.BorderSizePixel = 0
        flash.ZIndex = 10
        flash.Parent = flashGui

        local targetPart = encontrarCabezaAnimatronico(atacante)
        if camera and targetPart then
            camera.CameraType = Enum.CameraType.Scriptable
            local t0 = os.clock()
            local dur = 1.15
            local conn: RBXScriptConnection
            conn = RunService.RenderStepped:Connect(function()
                local elapsed = os.clock() - t0
                if elapsed >= dur or not targetPart.Parent then
                    conn:Disconnect()
                    return
                end
                local headPos = targetPart.Position
                local forward = targetPart.CFrame.LookVector
                local camBase = headPos + forward * 2.4 + Vector3.new(0, 0.15, 0)
                local shake = Vector3.new(
                    (math.random() - 0.5) * 0.45,
                    (math.random() - 0.5) * 0.45,
                    (math.random() - 0.5) * 0.45
                )
                camera.CFrame = CFrame.lookAt(camBase + shake, headPos)
                flash.BackgroundTransparency = if math.floor(elapsed * 24) % 2 == 0 then 0.55 else 0.85
            end)
            task.wait(dur)
        else
            task.wait(1.0)
        end

        if not jsGui and flashGui.Parent then
            flashGui:Destroy()
        end
    end

    if camera then
        camera.CameraType = Enum.CameraType.Custom
    end
    if jsGui and jsGui.Parent then
        jsGui:Destroy()
    end
    if debugGui then
        debugGui.Enabled = debugPrevEnabled
    end
end

if remotos.OnDefeat then
    remotos.OnDefeat.OnClientEvent:Connect(function(datos: any)
        local atacante = tostring(datos and datos.atacante or "Foxy")
        task.spawn(reproducirJumpscare, atacante)
    end)
end

if remotos.OnPlayerEliminated then
    remotos.OnPlayerEliminated.OnClientEvent:Connect(function(datos: any)
        if type(datos) ~= "table" then
            return
        end
        if datos.userId == player.UserId then
            local atacante = tostring(datos.atacante or "Foxy")
            task.spawn(reproducirJumpscare, atacante)
        else
            label.Visible = true
            label.Text = string.format("⚠ %s FUE ATRAPADO POR %s", tostring(datos.playerName or "ALIADO"), string.upper(tostring(datos.atacante or "")))
        end
    end)
end
