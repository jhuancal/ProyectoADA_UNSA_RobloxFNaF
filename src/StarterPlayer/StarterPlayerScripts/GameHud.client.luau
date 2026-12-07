--!strict
--[[
    GameHud.client.luau
    Ubicación: StarterPlayer.StarterPlayerScripts.GameHud
    Propósito:
    HUD de producción del jugador (funciona tanto en Studio como en juego publicado):
    - Reloj de noche (12 AM - 6 AM), número de noche e indicador de línea temporal 5D.
    - Medidor de batería (%) y barras de consumo eléctrico (1-5).
    - Secuencia audiovisual de apagón eléctrico (0% energía) con audios de comunidad en SoundService.
    - Pantallas de Victoria (6:00 AM) y Game Over con reinicio limpio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local remotos = NetworkProtocol.obtenerRemotos()

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local prev = playerGui:FindFirstChild("FnafGameHud")
if prev then
    prev:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "FnafGameHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 120
gui:SetAttribute("EndScreenVisible", false)
gui.Parent = playerGui

local estadoActual: NetworkProtocol.GameStateType = "LOBBY"
local enApagon = false

local function addCorner(obj: GuiObject, radius: number)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = obj
end

local function addStroke(obj: GuiObject, color: Color3, thickness: number)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    s.Parent = obj
end

local function obtenerSonido(nombre: string): Sound?
    local snd = SoundService:FindFirstChild(nombre)
    if snd and snd:IsA("Sound") then
        return snd
    end
    return nil
end

-- ============================================================================
-- 1. CONTENEDOR HUD EN PARTIDA
-- ============================================================================
local hudFrame = Instance.new("Frame")
hudFrame.Name = "GameplayHud"
hudFrame.Size = UDim2.fromScale(1, 1)
hudFrame.BackgroundTransparency = 1
hudFrame.Visible = false
hudFrame.Parent = gui

-- Panel Superior Derecho: Reloj + Noche
local clockPanel = Instance.new("Frame")
clockPanel.Name = "ClockPanel"
clockPanel.AnchorPoint = Vector2.new(1, 0)
clockPanel.Position = UDim2.new(1, -24, 0, 20)
clockPanel.Size = UDim2.fromOffset(200, 82)
clockPanel.BackgroundColor3 = Color3.fromRGB(10, 12, 18)
clockPanel.BackgroundTransparency = 0.28
clockPanel.Parent = hudFrame
addCorner(clockPanel, 10)
addStroke(clockPanel, Color3.fromRGB(70, 90, 120), 1.5)

local clockLabel = Instance.new("TextLabel")
clockLabel.Name = "ClockLabel"
clockLabel.Position = UDim2.fromOffset(12, 6)
clockLabel.Size = UDim2.new(1, -24, 0, 42)
clockLabel.BackgroundTransparency = 1
clockLabel.Font = Enum.Font.Code
clockLabel.TextSize = 36
clockLabel.TextXAlignment = Enum.TextXAlignment.Right
clockLabel.TextColor3 = Color3.fromRGB(240, 245, 255)
clockLabel.Text = "12 AM"
clockLabel.Parent = clockPanel

local nightLabel = Instance.new("TextLabel")
nightLabel.Name = "NightLabel"
nightLabel.Position = UDim2.fromOffset(12, 48)
nightLabel.Size = UDim2.new(1, -24, 0, 24)
nightLabel.BackgroundTransparency = 1
nightLabel.Font = Enum.Font.GothamBold
nightLabel.TextSize = 16
nightLabel.TextXAlignment = Enum.TextXAlignment.Right
nightLabel.TextColor3 = Color3.fromRGB(185, 195, 215)
nightLabel.Text = "NOCHE 1"
nightLabel.Parent = clockPanel

-- [PROTOTIPO 5D - OCULTO EN ESTA VERSIÓN]
local timelineBadge = Instance.new("TextLabel")
timelineBadge.Name = "TimelineBadge"
timelineBadge.Visible = false
timelineBadge.Position = UDim2.fromOffset(12, 76)
timelineBadge.Size = UDim2.new(1, -24, 0, 22)
timelineBadge.BackgroundColor3 = Color3.fromRGB(22, 36, 56)
timelineBadge.BackgroundTransparency = 0.2
timelineBadge.Font = Enum.Font.Code
timelineBadge.TextSize = 13
timelineBadge.TextColor3 = Color3.fromRGB(115, 225, 255)
timelineBadge.Text = "LÍNEA L0  |  1 RAMA"
timelineBadge.Parent = clockPanel
addCorner(timelineBadge, 6)

-- Panel Inferior Izquierdo: Energía + Consumo
local powerPanel = Instance.new("Frame")
powerPanel.Name = "PowerPanel"
powerPanel.AnchorPoint = Vector2.new(0, 1)
powerPanel.Position = UDim2.new(0, 24, 1, -24)
powerPanel.Size = UDim2.fromOffset(250, 84)
powerPanel.BackgroundColor3 = Color3.fromRGB(10, 12, 18)
powerPanel.BackgroundTransparency = 0.25
powerPanel.Parent = hudFrame
addCorner(powerPanel, 10)
addStroke(powerPanel, Color3.fromRGB(70, 90, 120), 1.5)

local powerLabel = Instance.new("TextLabel")
powerLabel.Name = "PowerLabel"
powerLabel.Position = UDim2.fromOffset(14, 10)
powerLabel.Size = UDim2.new(1, -28, 0, 30)
powerLabel.BackgroundTransparency = 1
powerLabel.Font = Enum.Font.Code
powerLabel.TextSize = 24
powerLabel.TextXAlignment = Enum.TextXAlignment.Left
powerLabel.TextColor3 = Color3.fromRGB(240, 248, 255)
powerLabel.Text = "ENERGÍA: 100%"
powerLabel.Parent = powerPanel

local usageText = Instance.new("TextLabel")
usageText.Name = "UsageText"
usageText.Position = UDim2.fromOffset(14, 46)
usageText.Size = UDim2.fromOffset(82, 24)
usageText.BackgroundTransparency = 1
usageText.Font = Enum.Font.GothamBold
usageText.TextSize = 14
usageText.TextXAlignment = Enum.TextXAlignment.Left
usageText.TextColor3 = Color3.fromRGB(190, 200, 215)
usageText.Text = "CONSUMO:"
usageText.Parent = powerPanel

local usageBars: { Frame } = {}
local barColors = {
    Color3.fromRGB(70, 220, 110),
    Color3.fromRGB(145, 225, 70),
    Color3.fromRGB(240, 205, 50),
    Color3.fromRGB(245, 130, 45),
    Color3.fromRGB(235, 55, 55),
}
for i = 1, 5 do
    local bar = Instance.new("Frame")
    bar.Name = "Bar" .. i
    bar.Position = UDim2.fromOffset(98 + (i - 1) * 26, 46)
    bar.Size = UDim2.fromOffset(20, 22)
    bar.BackgroundColor3 = barColors[i]
    bar.BackgroundTransparency = if i == 1 then 0 else 0.78
    bar.BorderSizePixel = 0
    bar.Parent = powerPanel
    addCorner(bar, 4)
    table.insert(usageBars, bar)
end

-- ============================================================================
-- 2. OVERLAY DE APAGÓN ELÉCTRICO (0% ENERGÍA)
-- ============================================================================
local blackoutOverlay = Instance.new("Frame")
blackoutOverlay.Name = "BlackoutOverlay"
blackoutOverlay.Size = UDim2.fromScale(1, 1)
blackoutOverlay.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
blackoutOverlay.BackgroundTransparency = 1
blackoutOverlay.BorderSizePixel = 0
blackoutOverlay.Visible = false
blackoutOverlay.ZIndex = 20
blackoutOverlay.Parent = gui

local blackoutLabel = Instance.new("TextLabel")
blackoutLabel.AnchorPoint = Vector2.new(0.5, 0)
blackoutLabel.Position = UDim2.new(0.5, 0, 0, 34)
blackoutLabel.Size = UDim2.fromOffset(420, 36)
blackoutLabel.BackgroundTransparency = 1
blackoutLabel.Font = Enum.Font.Code
blackoutLabel.TextSize = 20
blackoutLabel.TextColor3 = Color3.fromRGB(235, 70, 70)
blackoutLabel.Text = "⚡ SIN ENERGÍA — SISTEMAS DESACTIVADOS"
blackoutLabel.ZIndex = 21
blackoutLabel.Parent = blackoutOverlay

-- ============================================================================
-- 3. PANTALLAS DE FIN DE NOCHE (VICTORIA 6:00 AM / GAME OVER)
-- ============================================================================
local endOverlay = Instance.new("Frame")
endOverlay.Name = "EndScreenOverlay"
endOverlay.Size = UDim2.fromScale(1, 1)
endOverlay.BackgroundColor3 = Color3.fromRGB(4, 5, 9)
endOverlay.BackgroundTransparency = 0.08
endOverlay.BorderSizePixel = 0
endOverlay.Visible = false
endOverlay.ZIndex = 50
endOverlay.Parent = gui

local endTitle = Instance.new("TextLabel")
endTitle.Name = "EndTitle"
endTitle.AnchorPoint = Vector2.new(0.5, 0.5)
endTitle.Position = UDim2.new(0.5, 0, 0.36, 0)
endTitle.Size = UDim2.fromOffset(640, 110)
endTitle.BackgroundTransparency = 1
endTitle.Font = Enum.Font.Code
endTitle.TextScaled = true
endTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
endTitle.Text = "6:00 AM"
endTitle.ZIndex = 51
endTitle.Parent = endOverlay

local endSubtitle = Instance.new("TextLabel")
endSubtitle.Name = "EndSubtitle"
endSubtitle.AnchorPoint = Vector2.new(0.5, 0.5)
endSubtitle.Position = UDim2.new(0.5, 0, 0.52, 0)
endSubtitle.Size = UDim2.fromOffset(620, 44)
endSubtitle.BackgroundTransparency = 1
endSubtitle.Font = Enum.Font.GothamMedium
endSubtitle.TextSize = 22
endSubtitle.TextColor3 = Color3.fromRGB(190, 205, 225)
endSubtitle.Text = ""
endSubtitle.ZIndex = 51
endSubtitle.Parent = endOverlay

local retryBtn = Instance.new("TextButton")
retryBtn.Name = "RetryButton"
retryBtn.AnchorPoint = Vector2.new(0.5, 0.5)
retryBtn.Position = UDim2.new(0.5, 0, 0.68, 0)
retryBtn.Size = UDim2.fromOffset(280, 56)
retryBtn.BackgroundColor3 = Color3.fromRGB(30, 110, 190)
retryBtn.Font = Enum.Font.GothamBold
retryBtn.TextSize = 20
retryBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
retryBtn.Text = "REINTENTAR NOCHE"
retryBtn.ZIndex = 52
retryBtn.Parent = endOverlay
addCorner(retryBtn, 10)
addStroke(retryBtn, Color3.fromRGB(115, 200, 255), 2)

local function ocultarPantallaFin()
    endOverlay.Visible = false
    gui:SetAttribute("EndScreenVisible", false)
end

local function detenerMusicaApagon()
    local musicBox = obtenerSonido("MusicBoxOutageSFX")
    if musicBox and musicBox.IsPlaying then
        musicBox:Stop()
    end
end

local function actualizarAmbienteOficina(activo: boolean)
    local amb = obtenerSonido("OfficeAmbienceSFX")
    if amb then
        if activo then
            amb.Looped = true
            amb.Volume = 0.22
            if not amb.IsPlaying then amb:Play() end
        elseif amb.IsPlaying then
            amb:Stop()
        end
    end
    local fan = obtenerSonido("OfficeFanSFX")
    if fan then
        if activo then
            fan.Looped = true
            fan.Volume = 0.14
            if not fan.IsPlaying then fan:Play() end
        elseif fan.IsPlaying then
            fan:Stop()
        end
    end
end

retryBtn.MouseButton1Click:Connect(function()
    retryBtn.Active = false
    retryBtn.Text = "INICIANDO..."
    detenerMusicaApagon()
    ocultarPantallaFin()
    if remotos.StartGame then
        remotos.StartGame:FireServer()
    end
end)

local function mostrarVictoria(datos: NetworkProtocol.VictoryPayload)
    detenerMusicaApagon()
    blackoutOverlay.Visible = false
    hudFrame.Visible = false

    endOverlay.BackgroundColor3 = Color3.fromRGB(5, 8, 16)
    endTitle.TextColor3 = Color3.fromRGB(255, 235, 130)
    endTitle.Text = "5:59 AM"
    endSubtitle.Text = string.format(
        "SOBREVIVISTE A LA NOCHE %d  |  ENERGÍA RESTANTE: %d%%",
        tonumber(datos and datos.noche) or 1,
        tonumber(datos and datos.energiaRestante) or 0
    )
    retryBtn.BackgroundColor3 = Color3.fromRGB(30, 135, 85)
    retryBtn.Text = "SIGUIENTE NOCHE"
    retryBtn.Active = true
    retryBtn.Visible = false
    endOverlay.Visible = true
    gui:SetAttribute("EndScreenVisible", true)

    local chime = obtenerSonido("SixAMChimeSFX")
    if chime then
        chime.Volume = 0.85
        chime:Play()
    end

    task.spawn(function()
        task.wait(1.1)
        if endOverlay.Visible then
            endTitle.Text = "6:00 AM"
        end
        task.wait(1.0)
        if endOverlay.Visible then
            retryBtn.Visible = true
        end
    end)
end

local function mostrarGameOver(datos: any)
    detenerMusicaApagon()
    blackoutOverlay.Visible = false
    hudFrame.Visible = false

    local atacante = string.upper(tostring(datos and datos.atacante or "ANIMATRÓNICO"))
    local puerta = tostring(datos and datos.puerta or "oficina")

    -- Esperar a que termine la animación de jumpscare (~1.35s)
    task.wait(1.35)
    if estadoActual == "PLAYING" then
        return
    end

    endOverlay.BackgroundColor3 = Color3.fromRGB(16, 4, 6)
    endTitle.TextColor3 = Color3.fromRGB(235, 55, 65)
    endTitle.Text = "GAME OVER"
    endSubtitle.Text = string.format("ATRAPADO POR %s (%s)", atacante, puerta)
    retryBtn.BackgroundColor3 = Color3.fromRGB(175, 35, 45)
    retryBtn.Text = "REINTENTAR NOCHE"
    retryBtn.Active = true
    retryBtn.Visible = true
    endOverlay.Visible = true
    gui:SetAttribute("EndScreenVisible", true)
end

-- ============================================================================
-- 4. ACTUALIZACIÓN DEL HUD
-- ============================================================================
if remotos.OnHudUpdate then
    remotos.OnHudUpdate.OnClientEvent:Connect(function(payload: NetworkProtocol.HudPayload)
        if type(payload) ~= "table" then return end
        estadoActual = payload.estado
        enApagon = payload.apagon == true

        hudFrame.Visible = (estadoActual == "PLAYING")
        clockLabel.Text = payload.horaTexto or "12 AM"
        nightLabel.Text = string.format("NOCHE %d", payload.noche or 1)
        local ramas = payload.totalLineas or 1
        timelineBadge.Text = string.format(
            "LÍNEA %s  |  %d %s",
            payload.lineaActual or "L0",
            ramas,
            if ramas == 1 then "RAMA" else "RAMAS"
        )

        local energia = math.clamp(payload.energia or 0, 0, 100)
        powerLabel.Text = string.format("ENERGÍA: %d%%", energia)
        if energia <= 15 then
            powerLabel.TextColor3 = Color3.fromRGB(255, 75, 75)
        elseif energia <= 35 then
            powerLabel.TextColor3 = Color3.fromRGB(255, 200, 75)
        else
            powerLabel.TextColor3 = Color3.fromRGB(240, 248, 255)
        end

        local consumo = math.clamp(payload.consumo or 0, 0, 5)
        for i, bar in ipairs(usageBars) do
            bar.BackgroundTransparency = if i <= consumo then 0 else 0.8
        end
    end)
end

if remotos.OnPowerOutage then
    remotos.OnPowerOutage.OnClientEvent:Connect(function(payload: NetworkProtocol.PowerOutagePayload)
        local fase = payload and payload.fase or "FIN"
        if fase == "APAGON" then
            enApagon = true
            actualizarAmbienteOficina(false)
            blackoutOverlay.Visible = true
            blackoutOverlay.BackgroundTransparency = 1
            TweenService:Create(blackoutOverlay, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                BackgroundTransparency = 0.25,
            }):Play()

            local pd = obtenerSonido("PowerDownSFX")
            if pd then
                pd.Volume = 0.9
                pd:Play()
            end
        elseif fase == "MUSICA" then
            local musicBox = obtenerSonido("MusicBoxOutageSFX")
            if musicBox then
                musicBox.Looped = true
                musicBox.Volume = 0.65
                musicBox:Play()
            end
        else
            enApagon = false
            detenerMusicaApagon()
            blackoutOverlay.Visible = false
        end
    end)
end

if remotos.OnGameStateChanged then
    remotos.OnGameStateChanged.OnClientEvent:Connect(function(nuevoEstado: NetworkProtocol.GameStateType)
        estadoActual = nuevoEstado
        if nuevoEstado == "PLAYING" then
            enApagon = false
            detenerMusicaApagon()
            actualizarAmbienteOficina(true)
            blackoutOverlay.Visible = false
            ocultarPantallaFin()
            hudFrame.Visible = true
        elseif nuevoEstado == "LOBBY" then
            enApagon = false
            detenerMusicaApagon()
            actualizarAmbienteOficina(false)
            blackoutOverlay.Visible = false
            ocultarPantallaFin()
            hudFrame.Visible = false
        else
            actualizarAmbienteOficina(false)
            hudFrame.Visible = false
        end
    end)
end

if remotos.OnVictory then
    remotos.OnVictory.OnClientEvent:Connect(function(datos: NetworkProtocol.VictoryPayload)
        mostrarVictoria(datos)
    end)
end

if remotos.OnDefeat then
    remotos.OnDefeat.OnClientEvent:Connect(function(datos: any)
        task.spawn(mostrarGameOver, datos)
    end)
end
