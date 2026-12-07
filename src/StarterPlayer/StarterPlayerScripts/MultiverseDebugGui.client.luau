--!strict
--[[
    MultiverseDebugGui.client.luau
    Ubicación: StarterPlayer.StarterPlayerScripts.MultiverseDebugGui
    Simulación 2D interactiva del mapa procedural (R.E.P.O.), multiverso 5D,
    botones de puerta en grilla (DOOR_BUTTON) y botón "Aleatorizar Mapa".
]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
-- Debug UI desactivado visualmente para la versión jugable (v0.2/v0.3 legacy)
local DEBUG_UI_ENABLED = false
if not DEBUG_UI_ENABLED or not RunService:IsStudio() then return end

local Shared = RS:WaitForChild("Shared")
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local RSC = require(Shared:WaitForChild("RoomSpaceConfig"))
local remotos = NetworkProtocol.obtenerRemotos()
local debugEvento = remotos.DebugEvento :: RemoteEvent
local debugControl = remotos.DebugControl :: RemoteEvent
local debugGetEstado = remotos.DebugGetEstado :: RemoteFunction
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local rgb, u2, u2o, u2n, v2 = Color3.fromRGB, UDim2.fromScale, UDim2.fromOffset, UDim2.new, Vector2.new
local FB, FM, FC, FK = Enum.Font.GothamBold, Enum.Font.GothamMedium, Enum.Font.Code, Enum.Font.GothamBlack
local COL_ANIM: { [string]: Color3 } = { Bonnie = rgb(136,85,216), Chica = rgb(242,202,65), Foxy = rgb(200,66,54), Freddy = rgb(145,92,54), GoldenFreddy = rgb(255,205,60) }
local COL_PROP: { [string]: Color3 } = { Generator = rgb(58,72,92), WallProp = rgb(22,26,34), Stage = rgb(122,82,54) }
local ALIAS: { [string]: string } = {
  bg="BackgroundColor3", bgt="BackgroundTransparency", fg="TextColor3",
  pos="Position", sz="Size", ap="AnchorPoint", bsp="BorderSizePixel",
  bc="BorderColor3", z="ZIndex", txt="Text", ts="TextSize", f="Font",
  tx="TextXAlignment", tw="TextWrapped", tsc="TextScaled",
}
local MAX_LOGS, TWEEN_MOV = 150, TweenInfo.new(0.14, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)

local function mk(cls: string, props: { [string]: any }, parent: Instance?): any
  local inst = Instance.new(cls)
  for k, v in pairs(props) do (inst :: any)[ALIAS[k] or k] = v end
  if parent then inst.Parent = parent end
  return inst
end
local function corner(p: Instance, r: number) mk("UICorner", { CornerRadius = UDim.new(0, r) }, p) end
local function stroke(p: Instance, col: Color3, thick: number, tr: number?): UIStroke
  return mk("UIStroke", { Color = col, Thickness = thick, Transparency = tr or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, p)
end

local screenGui: ScreenGui = mk("ScreenGui", { Name="MultiverseDebug", ResetOnSpawn=false, IgnoreGuiInset=true, DisplayOrder=100 }, playerGui)
local toggleBtn: TextButton = mk("TextButton", { Name="ToggleDebugButton", sz=u2o(145,30), pos=u2n(1,-16,0,10), ap=v2(1,0), bg=rgb(30,34,46), fg=rgb(235,240,250), f=FB, ts=12, txt="Ocultar Debug", z=20 }, screenGui)
corner(toggleBtn, 6); stroke(toggleBtn, rgb(80,140,220), 1.5)

local root: Frame = mk("Frame", { Name="Root", sz=u2(0.92,0.85), pos=u2(0.5,0.53), ap=v2(0.5,0.5), bg=rgb(16,18,24), bgt=0.06 }, screenGui)
corner(root, 10); stroke(root, rgb(52,60,78), 1.5)
screenGui:SetAttribute("PanelVisible", root.Visible)

local topBar: Frame = mk("Frame", { Name="TopBar", sz=u2n(1,-16,0,44), pos=u2o(8,8), bg=rgb(24,27,36) }, root)
corner(topBar, 8); stroke(topBar, rgb(45,52,68), 1)

local timelinesScroll: ScrollingFrame = mk("ScrollingFrame", { Name="TimelinesScroll", sz=u2n(0.24,-8,1,-8), pos=u2o(6,4), bgt=1, ScrollBarThickness=3, ScrollingDirection=Enum.ScrollingDirection.X, AutomaticCanvasSize=Enum.AutomaticSize.X, CanvasSize=u2n(0,0,0,0) }, topBar)
mk("UIListLayout", { FillDirection=Enum.FillDirection.Horizontal, VerticalAlignment=Enum.VerticalAlignment.Center, Padding=UDim.new(0,6) }, timelinesScroll)

local ctrlFrame: Frame = mk("Frame", { Name="Controles", sz=u2n(0.76,-8,1,-8), pos=u2n(0.24,4,0,4), bgt=1 }, topBar)
local function mkTopBtn(name: string, x: number, w: number, bg: Color3, fg: Color3, txt: string, active: boolean): TextButton
  local b: TextButton = mk("TextButton", { Name=name, sz=u2o(w,30), pos=u2n(0,x,0.5,0), ap=v2(0,0.5), bg=bg, fg=fg, f=FB, ts=11, txt=txt, Active=active }, ctrlFrame)
  corner(b, 6); return b
end
local btnIniciar = mkTopBtn("BtnIniciarNoche", 0, 118, rgb(36,155,88), rgb(255,255,255), "▶ Iniciar Noche", true)
local btnPausa = mkTopBtn("BtnPausa", 122, 68, rgb(40,44,56), rgb(130,138,155), "|| Pausa", false)
local btnPaso = mkTopBtn("BtnPaso", 194, 68, rgb(40,44,56), rgb(130,138,155), ">> +1s", false)
local btnAleatorizar = mkTopBtn("BtnAleatorizarMapa", 266, 122, rgb(115,70,195), rgb(255,255,255), "🎲 Aleatorizar", true)
stroke(btnAleatorizar, rgb(175,140,255), 1.2)
local btnPizzeriaBase = mkTopBtn("BtnPizzeriaBase", 392, 108, rgb(185,112,42), rgb(255,255,255), "🍕 Pizzería Base", true)
stroke(btnPizzeriaBase, rgb(245,175,90), 1.2)
local btnVista3D = mkTopBtn("BtnVista3D", 504, 112, rgb(42,120,165), rgb(255,255,255), "👁️ Vista: 3D Gen", true)
stroke(btnVista3D, rgb(95,195,245), 1.2)
local statusLabel = mk("TextLabel", { Name="StatusLabel", sz=u2n(1,-622,1,0), pos=u2o(620,0), bgt=1, fg=rgb(195,215,240), f=FC, ts=11, tx=Enum.TextXAlignment.Right, TextTruncate=Enum.TextTruncate.AtEnd, txt="[LOBBY] Conectando..." }, ctrlFrame)

local body: Frame = mk("Frame", { Name="Body", sz=u2n(1,-16,1,-66), pos=u2o(8,58), bgt=1 }, root)
local mapPanel: Frame = mk("Frame", { Name="MapPanel", sz=u2n(0.68,-6,1,0), bg=rgb(24,28,36), ClipsDescendants=true }, body)
corner(mapPanel, 8); stroke(mapPanel, rgb(45,52,68), 1)

local mapCanvas: Frame = mk("Frame", { Name="MapCanvas", sz=u2(0.97,0.85), pos=u2(0.5,0.45), ap=v2(0.5,0.5), bg=rgb(28,33,42), bsp=0 }, mapPanel)
corner(mapCanvas, 6); stroke(mapCanvas, rgb(55,64,82), 1.5)
local aspect: UIAspectRatioConstraint = mk("UIAspectRatioConstraint", { AspectRatio=RSC.GRID_COLS/RSC.GRID_ROWS, AspectType=Enum.AspectType.FitWithinMaxSize, DominantAxis=Enum.DominantAxis.Width }, mapCanvas)

local tilesLayer: Frame = mk("Frame", { Name="TilesLayer", sz=u2(1,1), bgt=1, z=1 }, mapCanvas)
local labelsLayer: Frame = mk("Frame", { Name="LabelsLayer", sz=u2(1,1), bgt=1, z=4 }, mapCanvas)
local tokensLayer: Frame = mk("Frame", { Name="TokensLayer", sz=u2(1,1), bgt=1, z=6 }, mapCanvas)
local doorsLayer: Frame = mk("Frame", { Name="DoorsLayer", sz=u2(1,1), bgt=1, z=12 }, mapPanel)

local function mkDoorBtn(name: string, txt: string, pos: UDim2, ap: Vector2): TextButton
  local b: TextButton = mk("TextButton", { Name=name, sz=u2o(115,30), pos=pos, ap=ap, bg=rgb(26,48,38), f=FB, ts=10, fg=rgb(130,235,175), txt=txt, z=14 }, doorsLayer)
  corner(b, 6); stroke(b, rgb(45,160,100), 1.5); return b
end
local btnPuertaIzq = mkDoorBtn("BtnPuertaIzquierda", "🚪 Izquierda: ABIERTA", u2n(0,10,1,-68), v2(0,0))
local btnPuertaNorte = mkDoorBtn("BtnPuertaNorte", "🚪 Norte: ABIERTA", u2n(0.5,0,1,-68), v2(0.5,0))
local btnPuertaDer = mkDoorBtn("BtnPuertaDerecha", "🚪 Derecha: ABIERTA", u2n(1,-10,1,-68), v2(1,0))

local navBadge: Frame = mk("Frame", { Name="NavBadge", sz=u2n(1,-20,0,26), pos=u2n(0,10,1,-32), bg=rgb(15,18,26), bgt=0.2, z=25 }, mapPanel)
corner(navBadge, 6); stroke(navBadge, rgb(0,195,230), 1)
local navLabel: TextLabel = mk("TextLabel", { Name="NavLabel", sz=u2(1,1), bgt=1, f=FM, ts=11, fg=rgb(180,235,255), txt="🎮 [Flechas/WASD o Clic] Mover | Botón 🔘 junto a puerta: Abrir/Cerrar | Sala: Oficina", z=26 }, navBadge)

local sidePanel: Frame = mk("Frame", { Name="SidePanel", sz=u2(0.32,1), pos=u2(0.68,0), bgt=1 }, body)
local function mkSideBox(name: string, hScale: number, yPos: UDim2, title: string): ScrollingFrame
  local box: Frame = mk("Frame", { Name=name, sz=u2n(1,0,hScale,-3), pos=yPos, bg=rgb(22,25,34) }, sidePanel)
  corner(box, 8); stroke(box, rgb(45,52,68), 1)
  mk("TextLabel", { sz=u2n(1,-12,0,24), pos=u2o(8,4), bgt=1, txt=title, f=FB, ts=11, fg=rgb(130,185,255), tx=Enum.TextXAlignment.Left }, box)
  local sc: ScrollingFrame = mk("ScrollingFrame", { sz=u2n(1,-10,1,-30), pos=u2o(5,26), bgt=1, ScrollBarThickness=4, AutomaticCanvasSize=Enum.AutomaticSize.Y, CanvasSize=u2n(0,0,0,0) }, box)
  mk("UIListLayout", { Padding=UDim.new(0,3) }, sc)
  return sc
end
local estadoScroll = mkSideBox("EstadoBox", 0.36, u2n(0,0,0,0), "ESTADO ANIMATRONICOS")
local logsScroll = mkSideBox("LogsBox", 0.64, u2n(0,0,0.36,2), "HISTORIAL Y GENERACIÓN")

local estadoActual: any = nil
local lineaSel = "L0"
local pausadoLocal = false
local semillaRender: number? = nil
local mapaOk = false
local doorTileFrames: { [string]: Frame } = {}
local doorBtnFrames: { [string]: Frame } = {}
local alertBadges: { [string]: Frame } = {}
local timelineBtns: { [string]: TextButton } = {}

type PasoCola = { sala: string, gx: number, gy: number }
type TokenInfo = { frame: Frame, stroke: UIStroke, nodoActual: string, gx: number, gy: number, cola: { PasoCola }, animando: boolean }
local tokens: { [string]: TokenInfo } = {}
local estadoRows: { [string]: TextLabel } = {}
local logItems: { TextLabel } = {}

local nodoJug = "Oficina"
local gxJug, gyJug = RSC.obtenerSpawnSala("Oficina")
local tokenJug: Frame? = nil
local tokenJugSt: UIStroke? = nil
local animJug = false
local pathJugId = 0

local moverACelda: (number, number) -> ()
local getTokenJug: () -> Frame
local syncPuertasMapa: () -> ()
local checkPeligro: () -> ()
local syncBtnPuertas: () -> ()
local syncPanelEstado: (any) -> ()
local alternarPuerta: (lado: "Izquierda" | "Derecha" | "Norte") -> ()

local flagsPuertas: { [string]: { Izquierda: boolean, Derecha: boolean, Norte: boolean } } = {}
local function getFlags(lid: string)
  local f = flagsPuertas[lid]
  if not f then f = { Izquierda=false, Derecha=false, Norte=false }; flagsPuertas[lid] = f end
  return f
end

local function colorAnim(nom: string): Color3
  if COL_ANIM[nom] then return COL_ANIM[nom] end
  local h = 0
  for i = 1, #nom do h = (h * 31 + string.byte(nom, i)) % 360 end
  return Color3.fromHSV(h/360, 0.68, 0.92)
end

local function addLog(txt: string, col: Color3?)
  local lbl: TextLabel = mk("TextLabel", { sz=u2n(1,-4,0,0), AutomaticSize=Enum.AutomaticSize.Y, bgt=1, f=FC, ts=11, fg=col or rgb(215,222,235), tw=true, tx=Enum.TextXAlignment.Left, txt=txt }, logsScroll)
  table.insert(logItems, lbl)
  if #logItems > MAX_LOGS then local old = table.remove(logItems, 1); if old then old:Destroy() end end
  task.defer(function() logsScroll.CanvasPosition = v2(0, math.max(0, logsScroll.AbsoluteCanvasSize.Y - logsScroll.AbsoluteWindowSize.Y)) end)
end

local function getLinea(lid: string): any?
  if not estadoActual or not estadoActual.lineas then return nil end
  for _, l in ipairs(estadoActual.lineas) do if l.id == lid then return l end end
  return nil
end

local function cellUDim(gx: number, gy: number): UDim2
  return u2((gx - 0.5) / RSC.GRID_COLS, (gy - 0.5) / RSC.GRID_ROWS)
end
local function pinSize(): UDim2
  return u2(1 / RSC.GRID_COLS * 0.96, 1 / RSC.GRID_ROWS * 0.96)
end

local function mkPin(nom: string, col: Color3, parent: Instance, z: number): (Frame, UIStroke)
  local pin: Frame = mk("Frame", { Name="Pin_"..nom, ap=v2(0.5,0.5), sz=pinSize(), bg=col, z=z }, parent)
  corner(pin, 999)
  local st = stroke(pin, rgb(20,22,28), 2)
  mk("Frame", { Name="Punta", sz=u2(0.36,0.36), pos=u2(0.5,0.92), ap=v2(0.5,0.5), Rotation=45, bg=col, bsp=0, z=z-1 }, pin)
  if nom == "TÚ" then
    corner(mk("Frame", { sz=u2(0.46,0.22), pos=u2(0.5,0.30), ap=v2(0.5,0.5), bg=rgb(16,24,30), bsp=0, z=z+1 }, pin), 3)
    corner(mk("Frame", { sz=u2(0.54,0.34), pos=u2(0.5,0.66), ap=v2(0.5,0.5), bg=rgb(16,24,30), bsp=0, z=z+1 }, pin), 6)
  else
    if nom == "Bonnie" or nom == "Foxy" then
      for _, sx in ipairs({0.32, 0.68}) do
        local ear = mk("Frame", { sz=u2(0.20, if nom=="Bonnie" then 0.34 else 0.24), pos=u2(sx,0.10), ap=v2(0.5,0.5), bg=col, bsp=0, z=z+1 }, pin)
        corner(ear, 3); stroke(ear, rgb(20,22,28), 1.5)
      end
    end
    for idx, ex in ipairs({0.35, 0.65}) do
      corner(mk("Frame", { sz=u2(0.18,0.18), pos=u2(ex,0.44), ap=v2(0.5,0.5), bg=if (nom=="Foxy" and idx==2) then rgb(20,22,28) else rgb(245,248,255), bsp=0, z=z+2 }, pin), 999)
    end
    corner(mk("Frame", { sz=u2(0.38,0.18), pos=u2(0.5,0.68), ap=v2(0.5,0.5), bg=if nom=="Chica" then rgb(235,130,35) else rgb(28,30,38), bsp=0, z=z+2 }, pin), 4)
  end
  corner(mk("TextLabel", { sz=u2o(66,12), pos=u2n(0.5,0,1,2), ap=v2(0.5,0), bg=rgb(14,16,22), bgt=0.25, f=FB, ts=8, fg=col, txt=if nom=="TÚ" then "TÚ" else nom:upper(), z=z+3 }, pin), 3)
  return pin, st
end

local function isDoorClosed(linea: any?, flags: any, lado: string): boolean
  if lado == "Izquierda" then return if linea and linea.puertaIzquierdaCerrada ~= nil then linea.puertaIzquierdaCerrada==true else flags.Izquierda==true
  elseif lado == "Derecha" then return if linea and linea.puertaDerechaCerrada ~= nil then linea.puertaDerechaCerrada==true else flags.Derecha==true end
  return if linea and linea.puertaNorteCerrada ~= nil then linea.puertaNorteCerrada==true else flags.Norte==true
end

syncPuertasMapa = function()
  local linea, flags = getLinea(lineaSel), getFlags(lineaSel)
  for lado, frame in pairs(doorTileFrames) do
    local c = isDoorClosed(linea, flags, lado)
    local lbl = frame:FindFirstChild("DoorIcon") :: TextLabel?
    local st = frame:FindFirstChildOfClass("UIStroke")
    frame.BackgroundColor3 = if c then rgb(210,42,52) else rgb(52,168,108)
    if st then st.Color = if c then rgb(255,130,130) else rgb(130,240,175) end
    if lbl then lbl.Text = if c then "🔒" else "🚪" end
  end
  for lado, bFrame in pairs(doorBtnFrames) do
    local c = isDoorClosed(linea, flags, lado)
    local st = bFrame:FindFirstChildOfClass("UIStroke")
    bFrame.BackgroundColor3 = if c then rgb(205,55,65) else rgb(40,140,180)
    if st then st.Color = if c then rgb(255,165,165) else rgb(115,230,255) end
  end
end

local function setTileCol(t: Frame, bg: Color3, bc: Color3)
  t.BackgroundColor3, t.BorderColor3 = bg, bc
end

local function construirMapaAereo()
  if mapaOk then return end
  mapaOk = true
  for _, ch in ipairs(tilesLayer:GetChildren()) do ch:Destroy() end
  for _, ch in ipairs(labelsLayer:GetChildren()) do ch:Destroy() end
  doorTileFrames, doorBtnFrames, alertBadges = {}, {}, {}

  local cols, rows = RSC.GRID_COLS, RSC.GRID_ROWS
  aspect.AspectRatio = cols / rows
  local tw, th = 1 / cols, 1 / rows

  for y = 1, rows do
    for x = 1, cols do
      local c = RSC.obtenerCelda(x, y)
      if c then
        local tile: Frame = mk("Frame", { Name=string.format("Tile_%d_%d", x, y), pos=u2((x-1)*tw, (y-1)*th), sz=u2(tw, th), bsp=1, bc=rgb(36,42,52), z=1 }, tilesLayer)
        if c.tipo == "VOID" then
          setTileCol(tile, rgb(38,44,54), rgb(46,54,66))
        elseif c.tipo == "WALL" then
          setTileCol(tile, rgb(16,19,25), rgb(10,12,16))
        elseif c.tipo == "WALL_PLUG" then
          setTileCol(tile, rgb(135,72,46), rgb(210,130,75))
          mk("TextLabel", { sz=u2(1,1), bgt=1, txt="▬", fg=rgb(255,200,140), tsc=true, z=2 }, tile)
        elseif c.tipo == "FLOOR" then
          local cfg = if c.sala then RSC.SALAS[c.sala] else nil
          local col = if cfg then cfg.colorPiso else rgb(100,115,130)
          if (x+y)%2 == 0 then col = col:Lerp(Color3.new(0,0,0), 0.06) end
          setTileCol(tile, col, rgb(44,52,62))
          if c.esWaypoint or c.esItemSpawn then
            corner(mk("Frame", { sz=u2(0.32,0.32), pos=u2(0.5,0.5), ap=v2(0.5,0.5), bg=if c.esItemSpawn then rgb(255,215,85) else rgb(165,125,255), bgt=0.25, bsp=0, z=2 }, tile), 999)
          end
          local cx, cy = x, y
          mk("TextButton", { sz=u2(1,1), bgt=1, txt="", z=2 }, tile).MouseButton1Click:Connect(function() moverACelda(cx, cy) end)
        elseif c.tipo == "PROP" then
          setTileCol(tile, COL_PROP[c.propTipo or ""] or rgb(130,92,60), rgb(25,28,35))
        elseif c.tipo == "DOOR_BUTTON" and c.puertaLado then
          tile.ZIndex, tile.BackgroundColor3 = 4, rgb(40,140,180)
          stroke(tile, rgb(115,230,255), 1.5)
          mk("TextLabel", { sz=u2(1,1), bgt=1, txt="🔘", tsc=true, z=5 }, tile)
          doorBtnFrames[c.puertaLado] = tile
          local ladoBtn = c.puertaLado
          mk("TextButton", { sz=u2(1,1), bgt=1, txt="", z=6 }, tile).MouseButton1Click:Connect(function() alternarPuerta(ladoBtn :: any) end)
        elseif c.tipo == "DOOR" then
          tile.ZIndex = 3
          if c.puerta and c.puerta.ladoSeguridad then
            tile.BackgroundColor3 = rgb(52,168,108)
            stroke(tile, rgb(130,240,175), 1.5)
            mk("TextLabel", { Name="DoorIcon", sz=u2(1,1), bgt=1, txt="🚪", tsc=true, z=4 }, tile)
            doorTileFrames[c.puerta.ladoSeguridad] = tile
          else
            setTileCol(tile, rgb(138,108,78), rgb(60,46,34))
          end
          local cx, cy = x, y
          mk("TextButton", { sz=u2(1,1), bgt=1, txt="", z=5 }, tile).MouseButton1Click:Connect(function() moverACelda(cx, cy) end)
        end
      end
    end
  end

  for salaId, cfg in pairs(RSC.SALAS) do
    corner(mk("TextLabel", { Name="Label_"..salaId, ap=v2(0.5,0.5), pos=cellUDim(cfg.labelPos.x, cfg.labelPos.y), AutomaticSize=Enum.AutomaticSize.XY, sz=u2o(0,13), bg=rgb(12,15,20), bgt=0.25, f=FB, ts=8, fg=rgb(240,245,255), txt=" "..cfg.nombreVisible.." ", z=5 }, labelsLayer), 3)
    if salaId == "FuenteEnergia" then
      local bolt = mk("TextLabel", { sz=u2(tw*0.9, th*0.9), pos=cellUDim(cfg.rect.x1+0.6, cfg.rect.y1+0.6), ap=v2(0.5,0.5), bg=rgb(28,38,62), txt="⚡", tsc=true, z=5 }, labelsLayer)
      corner(bolt, 4); stroke(bolt, rgb(90,130,210), 1)
    elseif cfg.tieneCamara then
      corner(mk("TextLabel", { sz=u2o(14,14), pos=cellUDim(cfg.rect.x2-0.3, cfg.rect.y1+0.3), ap=v2(0.5,0.5), bg=rgb(26,30,38), bgt=0.2, txt="📷", ts=9, z=5 }, labelsLayer), 4)
    end
  end

  for _, p in ipairs(RSC.PUERTAS) do
    if p.ladoSeguridad then
      local ax, ay = p.x, p.y
      if p.ladoSeguridad == "Izquierda" then ax -= 0.8 elseif p.ladoSeguridad == "Derecha" then ax += 0.8 else ay -= 0.8 end
      local alerta: Frame = mk("Frame", { Name="Alert_"..p.ladoSeguridad, sz=u2o(18,18), pos=cellUDim(ax, ay), ap=v2(0.5,0.5), bg=rgb(220,42,42), Visible=false, z=11 }, labelsLayer)
      corner(alerta, 999); stroke(alerta, rgb(255,220,220), 1.5)
      mk("TextLabel", { sz=u2(1,1), bgt=1, f=FB, ts=12, fg=rgb(255,255,255), txt="!", z=12 }, alerta)
      alertBadges[p.ladoSeguridad] = alerta
    end
  end
  syncPuertasMapa()
end

local function getToken(nom: string): TokenInfo
  if tokens[nom] then tokens[nom].frame.Size = pinSize(); return tokens[nom] end
  local frame, st = mkPin(nom, colorAnim(nom), tokensLayer, 8)
  local sx, sy = RSC.obtenerSpawnSala(if nom=="Foxy" then "CuevaPirata" else "Escenario")
  frame.Position = cellUDim(sx, sy)
  local info: TokenInfo = { frame=frame, stroke=st, nodoActual=if nom=="Foxy" then "CuevaPirata" else "Escenario", gx=sx, gy=sy, cola={}, animando=false }
  tokens[nom] = info
  return info
end

local function syncEcos()
  if not estadoActual then return end
  local pres: { [string]: boolean } = {}
  for _, anim in ipairs(estadoActual.animatronicos or {}) do if anim.lineaActual == lineaSel then pres[anim.nombre] = true end end
  for nom, info in pairs(tokens) do
    local ok = pres[nom] == true
    info.frame.BackgroundTransparency = if ok then 0 else 0.6
    info.stroke.Transparency = if ok then 0 else 0.55
  end
end

local function reposicionarLinea(lid: string)
  local linea = getLinea(lid)
  if not linea or not linea.posiciones then return end
  local esp = linea.posicionesEspaciales or {}
  for nom, nodo in pairs(linea.posiciones) do
    local info = getToken(nom)
    info.cola, info.animando, info.nodoActual = {}, false, nodo
    local pe = esp[nom]
    if pe and pe.gx and pe.gy then info.gx, info.gy = pe.gx, pe.gy else info.gx, info.gy = RSC.obtenerSpawnSala(nodo) end
    info.frame.Size, info.frame.Position = pinSize(), cellUDim(info.gx, info.gy)
  end
  syncEcos()
end

local function procesarCola(nom: string)
  local info = tokens[nom]
  if not info or info.animando then return end
  local paso = table.remove(info.cola, 1)
  if not paso then return end
  info.animando, info.nodoActual, info.gx, info.gy = true, paso.sala, paso.gx, paso.gy
  local tw = TweenService:Create(info.frame, TWEEN_MOV, { Position = cellUDim(paso.gx, paso.gy) })
  tw:Play()
  tw.Completed:Connect(function() info.animando = false; procesarCola(nom) end)
end

local function reconstruirMapa2D(layout: any)
  if not layout then return end
  semillaRender = layout.seed
  RSC.aplicarLayout(layout)
  mapaOk = false
  construirMapaAereo()

  pathJugId += 1
  animJug, nodoJug = false, "Oficina"
  gxJug, gyJug = RSC.obtenerSpawnSala("Oficina")
  local tJug = getTokenJug()
  tJug.Size, tJug.Position = pinSize(), cellUDim(gxJug, gyJug)

  if estadoActual and estadoActual.lineas then
    for _, l in ipairs(estadoActual.lineas) do
      if l.posiciones then
        l.posicionesEspaciales = l.posicionesEspaciales or {}
        for nom, sala in pairs(l.posiciones) do
          local sx, sy = RSC.obtenerSpawnSala(sala)
          l.posicionesEspaciales[nom] = { sala=sala, gx=sx, gy=sy }
        end
      end
    end
  end

  reposicionarLinea(lineaSel); syncPuertasMapa(); syncBtnPuertas(); checkPeligro()
  if estadoActual then syncPanelEstado(estadoActual) end
  if layout.stats then
    addLog(string.format("[MAPA %s #seed:%d] %d módulos | %d ciclos | Fuente dist=%d | WallPlugs=%d", tostring(layout.modo or "REPO_3D"), tonumber(layout.seed) or 0, layout.stats.totalModules or 0, layout.stats.cyclesCount or 0, layout.stats.fuenteDistancia or 0, layout.stats.totalWallPlugs or 0), rgb(185,145,255))
  end
end

local TECLAS_DIR: { [Enum.KeyCode]: Vector2 } = {
  [Enum.KeyCode.Up]=v2(0,-1), [Enum.KeyCode.W]=v2(0,-1),
  [Enum.KeyCode.Down]=v2(0,1), [Enum.KeyCode.S]=v2(0,1),
  [Enum.KeyCode.Left]=v2(-1,0), [Enum.KeyCode.A]=v2(-1,0),
  [Enum.KeyCode.Right]=v2(1,0), [Enum.KeyCode.D]=v2(1,0),
}

getTokenJug = function(): Frame
  if tokenJug and tokenJug.Parent then tokenJug.Size = pinSize(); return tokenJug end
  local frame, st = mkPin("TÚ", rgb(43,168,156), tokensLayer, 10)
  tokenJug, tokenJugSt = frame, st
  frame.Position = cellUDim(gxJug, gyJug)
  return frame
end

checkPeligro = function()
  if not estadoActual or not estadoActual.animatronicos then return end
  local linea = getLinea(lineaSel)
  local enSala, enIzq, enDer, enNorte = {}, {}, {}, {}
  for _, anim in ipairs(estadoActual.animatronicos) do
    if anim.lineaActual == lineaSel then
      if anim.nodoActual == nodoJug then table.insert(enSala, anim.nombre) end
      if anim.nodoActual == "PasilloIzquierdo" then table.insert(enIzq, anim.nombre)
      elseif anim.nodoActual == "PasilloDerecho" then table.insert(enDer, anim.nombre)
      elseif anim.nodoActual == "PasilloNorte" then table.insert(enNorte, anim.nombre) end
    end
  end
  if alertBadges["Izquierda"] then alertBadges["Izquierda"].Visible = #enIzq > 0 end
  if alertBadges["Derecha"] then alertBadges["Derecha"].Visible = #enDer > 0 end
  if alertBadges["Norte"] then alertBadges["Norte"].Visible = #enNorte > 0 end

  if #enSala > 0 then
    navLabel.Text, navLabel.TextColor3 = string.format("⚠️ ¡ALERTA! %s en tu sala (%s)!", table.concat(enSala, ", "), nodoJug), rgb(255,90,90)
  elseif nodoJug == "Oficina" and #enIzq > 0 and not (linea and linea.puertaIzquierdaCerrada) then
    navLabel.Text, navLabel.TextColor3 = string.format("🚨 ¡PELIGRO! %s en Pasillo Izq (¡Clic en 🔘 Izq!)", table.concat(enIzq, ", ")), rgb(255,115,80)
  elseif nodoJug == "Oficina" and #enDer > 0 and not (linea and linea.puertaDerechaCerrada) then
    navLabel.Text, navLabel.TextColor3 = string.format("🚨 ¡PELIGRO! %s en Pasillo Der (¡Clic en 🔘 Der!)", table.concat(enDer, ", ")), rgb(255,115,80)
  elseif nodoJug == "Oficina" and #enNorte > 0 and not (linea and linea.puertaNorteCerrada) then
    navLabel.Text, navLabel.TextColor3 = string.format("🚨 ¡PELIGRO! %s en Pasillo Norte (¡Clic en 🔘 Norte!)", table.concat(enNorte, ", ")), rgb(255,115,80)
  else
    navLabel.Text, navLabel.TextColor3 = string.format("🎮 [Flechas/WASD o Clic] Mover | [🔘 junto a puerta] Puertas | Sala: %s (%d,%d)", nodoJug, gxJug, gyJug), rgb(180,235,255)
  end
end

local function estiloBtnPuerta(btn: TextButton, lado: string, cerrada: boolean, e: number)
  local st = btn:FindFirstChildOfClass("UIStroke")
  if e <= 0 then
    btn.Text, btn.BackgroundColor3, btn.TextColor3 = "⚠️ "..lado..": SIN ENERGÍA", rgb(55,55,55), rgb(160,160,160)
    if st then st.Color = rgb(90,90,90) end
  elseif cerrada then
    btn.Text, btn.BackgroundColor3, btn.TextColor3 = "🔒 "..lado..": CERRADA", rgb(85,25,30), rgb(255,130,130)
    if st then st.Color = rgb(240,65,75) end
  else
    btn.Text, btn.BackgroundColor3, btn.TextColor3 = "🚪 "..lado..": ABIERTA", rgb(26,48,38), rgb(130,235,175)
    if st then st.Color = rgb(45,160,100) end
  end
end

syncBtnPuertas = function()
  local linea, flags = getLinea(lineaSel), getFlags(lineaSel)
  local e = if linea then (linea.energia or 0) else 100
  local hasNorte = false
  for _, b in ipairs(RSC.BOTONES_PUERTA) do if b.lado == "Norte" then hasNorte = true end end
  btnPuertaNorte.Visible = hasNorte
  estiloBtnPuerta(btnPuertaIzq, "Izquierda", isDoorClosed(linea, flags, "Izquierda"), e)
  if hasNorte then estiloBtnPuerta(btnPuertaNorte, "Norte", isDoorClosed(linea, flags, "Norte"), e) end
  estiloBtnPuerta(btnPuertaDer, "Derecha", isDoorClosed(linea, flags, "Derecha"), e)
end

alternarPuerta = function(lado: "Izquierda" | "Derecha" | "Norte")
  if not remotos.RequestPlayerAction then return end
  local linea, flags = getLinea(lineaSel), getFlags(lineaSel)
  local nuevo = not isDoorClosed(linea, flags, lado)
  if linea and linea.energia <= 0 and nuevo then
    addLog(string.format("⚠️ [PUERTA] Sin energía en %s para cerrar puerta %s.", lineaSel, lado), rgb(255,120,120))
    return
  end
  flags[lado] = nuevo
  if linea then
    if lado == "Izquierda" then linea.puertaIzquierdaCerrada = nuevo
    elseif lado == "Derecha" then linea.puertaDerechaCerrada = nuevo
    else linea.puertaNorteCerrada = nuevo end
  end
  syncBtnPuertas(); syncPuertasMapa()
  if estadoActual then syncPanelEstado(estadoActual) end
  checkPeligro()
  remotos.RequestPlayerAction:FireServer({ tipo="ALTERNAR_PUERTA", lado=lado, cerrada=nuevo, lineaId=lineaSel })
end

btnPuertaIzq.MouseButton1Click:Connect(function() alternarPuerta("Izquierda") end)
btnPuertaNorte.MouseButton1Click:Connect(function() alternarPuerta("Norte") end)
btnPuertaDer.MouseButton1Click:Connect(function() alternarPuerta("Derecha") end)

local function darPasoA(nx: number, ny: number, auto: boolean?): boolean
  if not RSC.celdaEsTransitable(nx, ny, getLinea(lineaSel)) then
    local c = RSC.obtenerCelda(nx, ny)
    navLabel.Text = if c and c.puerta and c.puerta.ladoSeguridad
      then string.format("🔒 [Puerta %s Cerrada] Ábrela en el botón 🔘 al costado", c.puerta.ladoSeguridad)
      else "⚠️ [Pared] No puedes atravesar este bloque"
    navLabel.TextColor3 = rgb(255,110,110)
    return false
  end
  local cDest = RSC.obtenerCelda(nx, ny)
  local salaNueva = if cDest and (cDest.tipo=="FLOOR" or cDest.tipo=="DOOR_BUTTON") and cDest.sala then cDest.sala else nodoJug
  local cambio = (salaNueva ~= nodoJug)
  gxJug, gyJug, nodoJug = nx, ny, salaNueva
  getTokenJug()
  if cambio then addLog(string.format("[JUGADOR] Entró a %s (%d,%d)", salaNueva, nx, ny), rgb(80,230,255)) end
  if remotos.RequestPlayerAction then remotos.RequestPlayerAction:FireServer({ tipo="MOVER_JUGADOR", nodo=nodoJug, gx=gxJug, gy=gyJug }) end
  local tok = tokenJug
  if tok then
    animJug = true
    local tw = TweenService:Create(tok, TweenInfo.new(if auto then 0.11 else 0.10, Enum.EasingStyle.Linear), { Position = cellUDim(gxJug, gyJug) })
    tw:Play(); tw.Completed:Wait()
    animJug = false
  end
  checkPeligro()
  return true
end

moverACelda = function(tx: number, ty: number)
  pathJugId += 1
  local miId = pathJugId
  local camino = RSC.encontrarCaminoPacMan(gxJug, gyJug, tx, ty, getLinea(lineaSel))
  if #camino == 0 then navLabel.Text, navLabel.TextColor3 = "🔒 [Bloqueado] No hay camino libre hacia esa casilla", rgb(255,110,110); return end
  task.spawn(function()
    for _, paso in ipairs(camino) do
      if miId ~= pathJugId then return end
      while animJug do task.wait(0.02); if miId ~= pathJugId then return end end
      if not darPasoA(paso.x, paso.y, true) then return end
    end
  end)
end

local function moverVec(vDir: Vector2)
  if animJug then return end
  pathJugId += 1
  local nx, ny = gxJug + vDir.X, gyJug + vDir.Y
  task.spawn(function()
    if not darPasoA(nx, ny, false) and tokenJug and tokenJugSt then
      tokenJugSt.Color = rgb(255,80,80)
      local base = cellUDim(gxJug, gyJug)
      local tw = TweenService:Create(tokenJug, TweenInfo.new(0.07), { Position = u2n(base.X.Scale, vDir.X*6, base.Y.Scale, vDir.Y*6) })
      tw:Play(); tw.Completed:Wait()
      if tokenJug then TweenService:Create(tokenJug, TweenInfo.new(0.07), { Position = base }):Play() end
      if tokenJugSt then tokenJugSt.Color = rgb(20,22,28) end
    end
  end)
end

local function syncBtnLineas(lineas: { any })
  for _, l in ipairs(lineas or {}) do
    local btn = timelineBtns[l.id]
    if not btn then
      btn = mk("TextButton", { Name="Timeline_"..l.id, sz=u2o(54,28), f=FB, ts=11, txt=l.id }, timelinesScroll)
      corner(btn, 6); timelineBtns[l.id] = btn
      local idCap = l.id
      btn.MouseButton1Click:Connect(function()
        if lineaSel ~= idCap then
          lineaSel = idCap
          if estadoActual then syncBtnLineas(estadoActual.lineas) end
          reposicionarLinea(lineaSel); syncPuertasMapa(); syncBtnPuertas()
          if estadoActual then syncPanelEstado(estadoActual) end
          checkPeligro()
        end
      end)
    end
    local act = (l.id == lineaSel)
    btn.BackgroundColor3 = if act then rgb(48,130,215) else rgb(36,42,56)
    btn.TextColor3 = if act then rgb(255,255,255) else rgb(185,195,215)
  end
end

local function syncControlesReloj(pausado: boolean)
  pausadoLocal = pausado
  local modo = if estadoActual and estadoActual.estadoJuego then estadoActual.estadoJuego else "LOBBY"
  if modo == "LOBBY" or modo == "ENDED" then
    btnIniciar.Active, btnIniciar.BackgroundColor3, btnIniciar.TextColor3, btnIniciar.Text = true, if modo=="ENDED" then rgb(205,115,42) else rgb(36,155,88), rgb(255,255,255), if modo=="ENDED" then "↻ Reiniciar Noche" else "▶ Iniciar Noche 5D"
    btnPausa.Active, btnPausa.Text, btnPausa.BackgroundColor3, btnPausa.TextColor3 = false, "|| Pausar", rgb(40,44,56), rgb(120,128,145)
    btnPaso.Active, btnPaso.BackgroundColor3, btnPaso.TextColor3 = false, rgb(40,44,56), rgb(120,128,145)
  else
    btnIniciar.Active, btnIniciar.BackgroundColor3, btnIniciar.TextColor3, btnIniciar.Text = false, rgb(28,68,52), rgb(130,235,175), "● Noche Activa"
    btnPausa.Active = true
    if pausado then
      btnPausa.Text, btnPausa.BackgroundColor3, btnPausa.TextColor3 = "> Reanudar", rgb(46,150,92), rgb(255,255,255)
      btnPaso.Active, btnPaso.BackgroundColor3, btnPaso.TextColor3 = true, rgb(58,110,185), rgb(255,255,255)
    else
      btnPausa.Text, btnPausa.BackgroundColor3, btnPausa.TextColor3 = "|| Pausar", rgb(42,95,165), rgb(255,255,255)
      btnPaso.Active, btnPaso.BackgroundColor3, btnPaso.TextColor3 = false, rgb(44,48,60), rgb(130,138,155)
    end
  end
end

syncPanelEstado = function(estado: any)
  for _, anim in ipairs(estado.animatronicos or {}) do
    local row = estadoRows[anim.nombre]
    if not row then
      row = mk("TextLabel", { Name="Estado_"..anim.nombre, sz=u2n(1,-4,0,36), bg=rgb(30,34,46), f=FC, ts=11, fg=colorAnim(anim.nombre), tw=true, tx=Enum.TextXAlignment.Left }, estadoScroll)
      corner(row, 5); estadoRows[anim.nombre] = row
    end
    local faseTxt = if anim.fase then string.format(" | Fase:%d", anim.fase) else ""
    local actTxt = if anim.esperandoEnPuerta then " [🚪 ESPERANDO 5s]" elseif anim.estaActivo then " [MOV]" else ""
    row.BackgroundColor3 = if anim.esperandoEnPuerta then rgb(56,38,22) else rgb(30,34,46)
    row.Text = string.format(" %s (%s) @ %s\n   Enojo:%d%s%s", anim.nombre, anim.lineaActual, anim.nodoActual, anim.enojo, faseTxt, actTxt)
  end
  local modo = estado.estadoJuego or "PLAYING"
  syncControlesReloj(pausadoLocal)
  local linea = getLinea(lineaSel)
  if linea then
    local ic = if linea.energia <= 0 then "💀" elseif linea.energia <= 20 then "🔴" elseif linea.energia <= 50 then "🟡" else "🔋"
    local seedTxt = if semillaRender then string.format("Seed:%d | ", semillaRender) else ""
    statusLabel.Text = string.format("%s[%s] %s t=%ds | %s E:%d%%", seedTxt, modo, linea.id, linea.tiempo, ic, linea.energia)
  end
  syncBtnPuertas()
end

local function aplicarEstado(estado: any)
  if not estado then return end
  estadoActual = estado
  if estado.lineas then
    for _, l in ipairs(estado.lineas) do
      local f = getFlags(l.id)
      f.Izquierda, f.Derecha, f.Norte = l.puertaIzquierdaCerrada==true, l.puertaDerechaCerrada==true, l.puertaNorteCerrada==true
    end
  end
  if estado.layout and (not mapaOk or semillaRender ~= estado.layout.seed) then
    reconstruirMapa2D(estado.layout)
  else
    construirMapaAereo()
  end
  getTokenJug()
  if estado.lineas then syncBtnLineas(estado.lineas) end
  if estado.reloj then syncControlesReloj(estado.reloj.pausado == true) end
  reposicionarLinea(lineaSel); syncPuertasMapa(); syncBtnPuertas(); syncPanelEstado(estado); syncEcos(); checkPeligro()
end

local function refrescarServidor()
  task.spawn(function()
    local ok, est = pcall(function() return debugGetEstado:InvokeServer() end)
    if ok and est then aplicarEstado(est) end
  end)
end

toggleBtn.MouseButton1Click:Connect(function()
  root.Visible = not root.Visible
  screenGui:SetAttribute("PanelVisible", root.Visible)
  toggleBtn.Text = if root.Visible then "Ocultar Debug" else "Mostrar Debug"
  if root.Visible then task.defer(function() syncPuertasMapa(); if estadoActual then reposicionarLinea(lineaSel) end end) end
end)

btnIniciar.MouseButton1Click:Connect(function()
  if estadoActual and estadoActual.estadoJuego == "PLAYING" then return end
  btnIniciar.Active, btnIniciar.Text = false, "Iniciando..."
  if remotos.StartGame then remotos.StartGame:FireServer() end
end)
btnPausa.MouseButton1Click:Connect(function() if estadoActual and estadoActual.estadoJuego == "PLAYING" then debugControl:FireServer(if pausadoLocal then "Reanudar" else "Pausar") end end)
btnPaso.MouseButton1Click:Connect(function() if estadoActual and estadoActual.estadoJuego == "PLAYING" and pausadoLocal then debugControl:FireServer("Paso", 1) end end)
btnAleatorizar.MouseButton1Click:Connect(function()
  btnAleatorizar.Text = "🎲 Generando..."
  debugControl:FireServer("AleatorizarMapa")
  task.delay(0.35, function() if btnAleatorizar.Parent then btnAleatorizar.Text = "🎲 Aleatorizar" end end)
end)
btnPizzeriaBase.MouseButton1Click:Connect(function()
  btnPizzeriaBase.Text = "🍕 Cargando..."
  debugControl:FireServer("GenerarPizzeriaCanonica")
  task.delay(0.35, function() if btnPizzeriaBase.Parent then btnPizzeriaBase.Text = "🍕 Pizzería Base" end end)
end)
local VISTA_MODOS = { "GENERADO", "COMPARAR", "ORIGINAL" }
local VISTA_LABELS = { GENERADO = "👁️ Vista: 3D Gen", COMPARAR = "👁️ Comparar 3D", ORIGINAL = "👁️ Original 3D" }
local vistaIdx = 1
btnVista3D.MouseButton1Click:Connect(function()
  vistaIdx = vistaIdx % #VISTA_MODOS + 1
  local modo = VISTA_MODOS[vistaIdx]
  btnVista3D.Text = VISTA_LABELS[modo] or modo
  debugControl:FireServer("CambiarVista3D", modo)
end)

mapPanel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
  syncPuertasMapa()
  if estadoActual then reposicionarLinea(lineaSel) end
  if tokenJug then tokenJug.Position = cellUDim(gxJug, gyJug) end
end)

if debugEvento then
  debugEvento.OnClientEvent:Connect(function(ev: any)
    if type(ev) ~= "table" then return end
    if ev.tipo == "MAPA_CAMBIADO" and ev.layout then
      reconstruirMapa2D(ev.layout)
    elseif ev.tipo == "MOVER" then
      if ev.de ~= ev.a then addLog(string.format("[%s @ t=%ds] %s: %s -> %s", tostring(ev.linea), tonumber(ev.t) or 0, tostring(ev.entidad), tostring(ev.de), tostring(ev.a)), colorAnim(tostring(ev.entidad))) end
      local gxP, gyP = tonumber(ev.gx), tonumber(ev.gy)
      if not gxP or not gyP then gxP, gyP = RSC.obtenerSpawnSala(ev.a) end
      if estadoActual then
        local linea = getLinea(ev.linea)
        if linea and linea.posiciones then linea.posiciones[ev.entidad] = ev.a end
        if linea then linea.posicionesEspaciales = linea.posicionesEspaciales or {}; linea.posicionesEspaciales[ev.entidad] = { sala=ev.a, gx=gxP, gy=gyP } end
      end
      if ev.linea == lineaSel then
        local info = getToken(ev.entidad)
        table.insert(info.cola, { sala=ev.a, gx=gxP :: number, gy=gyP :: number })
        procesarCola(ev.entidad)
      end
      checkPeligro()
    elseif ev.tipo == "BRANCH" then
      addLog(string.format("[BRANCH] +%s desde %s@t=%ds (%s)", tostring(ev.linea), tostring(ev.origen), tonumber(ev.t) or 0, tostring(ev.motivo)), rgb(115,225,195))
      refrescarServidor()
    elseif ev.tipo == "PUERTA" then
      getFlags(ev.linea)[ev.lado] = ev.cerrada == true
      local linea = getLinea(ev.linea)
      if linea then
        if ev.lado == "Izquierda" then linea.puertaIzquierdaCerrada = ev.cerrada
        elseif ev.lado == "Derecha" then linea.puertaDerechaCerrada = ev.cerrada
        elseif ev.lado == "Norte" then linea.puertaNorteCerrada = ev.cerrada end
      end
      addLog(string.format("[%s @ t=%ds] 🚪 Puerta %s -> %s", tostring(ev.linea), tonumber(ev.t) or 0, tostring(ev.lado), if ev.cerrada then "CERRADA" else "ABIERTA"), if ev.cerrada then rgb(255,95,95) else rgb(100,230,140))
      syncBtnPuertas(); syncPuertasMapa()
      if estadoActual then syncPanelEstado(estadoActual) end
      checkPeligro()
    elseif ev.tipo == "ENERGIA" then
      local linea = getLinea(ev.linea)
      if linea then linea.energia = ev.energia end
      syncBtnPuertas(); if estadoActual then syncPanelEstado(estadoActual) end
    elseif ev.tipo == "BLOQUEO" then
      addLog(string.format("🚪🚫 [%s @ t=%ds] %s bloqueado en %s (5s)", tostring(ev.linea), tonumber(ev.t) or 0, tostring(ev.entidad), tostring(ev.pasillo)), rgb(255,180,50))
      if estadoActual and estadoActual.animatronicos then
        for _, a in ipairs(estadoActual.animatronicos) do if a.nombre == ev.entidad and a.lineaActual == ev.linea then a.esperandoEnPuerta = true end end
        syncPanelEstado(estadoActual)
      end
      checkPeligro()
    elseif ev.tipo == "RELOJ" then
      syncControlesReloj(ev.pausado == true)
    elseif ev.tipo == "RESET" then
      addLog("[SISTEMA] Sesión reiniciada.", rgb(120,220,160)); refrescarServidor()
    end
  end)
end

if remotos.OnDefeat then
  remotos.OnDefeat.OnClientEvent:Connect(function(datos: any)
    addLog(string.format("💀 [DERROTA] %s atrapó al jugador (%s).", tostring(datos and datos.atacante or "Animatrónico"), tostring(datos and datos.puerta or "")), rgb(255,80,80))
  end)
end

if remotos.OnGameStateChanged then
  remotos.OnGameStateChanged.OnClientEvent:Connect(function(nuevoEstado: NetworkProtocol.GameStateType)
    local prevOv = screenGui:FindFirstChild("GameOverOverlay")
    if prevOv then prevOv:Destroy() end
    if estadoActual then estadoActual.estadoJuego = nuevoEstado; syncControlesReloj(pausadoLocal) end
    refrescarServidor()
  end)
end

UIS.InputBegan:Connect(function(input: InputObject, gp: boolean)
  if gp or not root.Visible then return end
  local vDir = TECLAS_DIR[input.KeyCode]
  if vDir then moverVec(vDir) end
end)

task.spawn(function()
  while not estadoActual do
    local ok, data = pcall(function() return debugGetEstado:InvokeServer() end)
    if ok and data then
      aplicarEstado(data)
      addLog(string.format("[DEBUG] Conectado al motor 5D (%s)", tostring(data.estadoJuego or "OK")), rgb(130,185,255))
      break
    end
    task.wait(0.5)
  end
  while screenGui.Parent do
    task.wait(1)
    local ok, est = pcall(function() return debugGetEstado:InvokeServer() end)
    if ok and est then aplicarEstado(est) end
  end
end)

