--!strict
--[[
    MapGraph.luau
    Ubicación: ReplicatedStorage.Shared.MapGraph
    Propósito (ADA - Teoría de Grafos y Precomputación BFS):
    Construye el grafo espacial dinámico del mapa procedural (con Oficina anclada
    y sus 3 puertas de seguridad: Izquierda, Derecha, Norte).
    - Soporta aristas dinámicas (puertas funcionales): cuando una puerta de seguridad
      está cerrada, la arista correspondiente se elimina temporalmente del grafo.
    - Precomputa la matriz de distancias mínimas con BFS para heurística O(1) en A*.
]]

local RoomSpaceConfig = require(script.Parent:WaitForChild("RoomSpaceConfig"))

local MapGraph = {}
MapGraph.__index = MapGraph

export type LadoSeguridad = "Izquierda" | "Derecha" | "Norte"

export type MapGraphType = {
    nodos: { [string]: { string } },
    distanciasMinimas: { [string]: { [string]: number } },
    distanciasPorDestino: { [string]: { [string]: number } },
    aristasBloqueadas: { [string]: boolean },
    puertasSeguridad: { [string]: LadoSeguridad },
    aplicarLayout: (self: MapGraphType, layout: any?) -> (),
    expandirLayout: (self: MapGraphType, addedModules: { any }, addedConnections: { any }) -> (),
    obtenerVecinos: (self: MapGraphType, nodo: string, estadoEscenario: any?) -> { string },
    obtenerVecinosSinFiltro: (self: MapGraphType, nodo: string) -> { string },
    validarSimetria: (self: MapGraphType) -> (),
    estanConectados: (self: MapGraphType, nodoA: string, nodoB: string, estadoEscenario: any?) -> boolean,
    aristaEstaBloqueada: (self: MapGraphType, nodoA: string, nodoB: string, estadoEscenario: any?) -> boolean,
    bloquearArista: (self: MapGraphType, nodoA: string, nodoB: string) -> (),
    desbloquearArista: (self: MapGraphType, nodoA: string, nodoB: string) -> (),
    obtenerAristasActivas: (self: MapGraphType, estadoEscenario: any?) -> { { origen: string, destino: string } },
    distanciaHacia: (self: MapGraphType, origen: string, destino: string) -> number,
}

local function claveArista(nodoA: string, nodoB: string): string
    return if nodoA < nodoB then (nodoA .. "|" .. nodoB) else (nodoB .. "|" .. nodoA)
end

function MapGraph.new(layout: any?): MapGraphType
    local self = setmetatable({}, MapGraph)
    self.nodos = {}
    self.aristasBloqueadas = {}
    self.distanciasMinimas = {}
    self.distanciasPorDestino = {}
    self.puertasSeguridad = {}

    self:aplicarLayout(layout or RoomSpaceConfig.LAYOUT_ACTUAL)
    return (self :: any) :: MapGraphType
end

function MapGraph:_agregarAristaInterna(a: string, b: string, ladoSeguridad: LadoSeguridad?)
    if not self.nodos[a] then self.nodos[a] = {} end
    if not self.nodos[b] then self.nodos[b] = {} end
    if not table.find(self.nodos[a], b) then
        table.insert(self.nodos[a], b)
    end
    if not table.find(self.nodos[b], a) then
        table.insert(self.nodos[b], a)
    end
    if ladoSeguridad then
        self.puertasSeguridad[claveArista(a, b)] = ladoSeguridad
    end
end

function MapGraph:aplicarLayout(layout: any?)
    self.nodos = {}
    self.aristasBloqueadas = {}
    self.distanciasMinimas = {}
    self.distanciasPorDestino = {}
    self.puertasSeguridad = {}

    if layout and layout.modules and layout.connections then
        for _, mod in ipairs(layout.modules) do
            self.nodos[mod.id] = {}
        end
        for _, conn in ipairs(layout.connections) do
            self:_agregarAristaInterna(conn.a, conn.b, conn.ladoSeguridad)
        end
    else
        for salaId in pairs(RoomSpaceConfig.SALAS) do
            self.nodos[salaId] = {}
        end
        for _, p in ipairs(RoomSpaceConfig.PUERTAS) do
            self:_agregarAristaInterna(p.salaA, p.salaB, p.ladoSeguridad)
        end
    end

    self:validarSimetria()
end

function MapGraph:expandirLayout(addedModules: { any }, addedConnections: { any })
    for _, mod in ipairs(addedModules) do
        if not self.nodos[mod.id] then
            self.nodos[mod.id] = {}
        end
    end
    for _, conn in ipairs(addedConnections) do
        self:_agregarAristaInterna(conn.a, conn.b, conn.ladoSeguridad)
    end
    self.distanciasPorDestino = {}
end

-- Verifica al cargar que toda arista (u -> v) tenga su recíproca (v -> u)
function MapGraph:validarSimetria()
    for u, vecinos in pairs(self.nodos) do
        for _, v in ipairs(vecinos) do
            local rev = self.nodos[v]
            assert(rev ~= nil, string.format("[MapGraph] El nodo destino '%s' (referenciado por '%s') no existe.", v, u))
            local encontrado = false
            for _, w in ipairs(rev) do
                if w == u then
                    encontrado = true
                    break
                end
            end
            assert(encontrado, string.format("[MapGraph] Falta arista recíproca: '%s' -> '%s' existe, pero '%s' -> '%s' no.", u, v, v, u))
        end
    end
end

function MapGraph:_precomputarDistanciasBFS()
    self.distanciasMinimas = {}
    for nodoOrigen in pairs(self.nodos) do
        local dist: { [string]: number } = {}
        local cola: { string } = { nodoOrigen }
        dist[nodoOrigen] = 0

        local head = 1
        while head <= #cola do
            local actual = cola[head]
            head += 1

            local dActual = dist[actual]
            for _, vecino in ipairs(self.nodos[actual] or {}) do
                if dist[vecino] == nil then
                    dist[vecino] = dActual + 1
                    table.insert(cola, vecino)
                end
            end
        end

        self.distanciasMinimas[nodoOrigen] = dist
    end
end

-- Determina si la arista entre nodoA y nodoB está bloqueada (por puerta cerrada en el escenario o bloqueo manual)
function MapGraph:aristaEstaBloqueada(nodoA: string, nodoB: string, estadoEscenario: any?): boolean
    local clave = claveArista(nodoA, nodoB)

    -- 1. Chequeo dinámico por estado de puertas en la línea temporal (multiverso 5D)
    if estadoEscenario then
        local lado = self.puertasSeguridad[clave]
        if lado == "Izquierda" and estadoEscenario.puertaIzquierdaCerrada == true then
            return true
        elseif lado == "Derecha" and estadoEscenario.puertaDerechaCerrada == true then
            return true
        elseif lado == "Norte" and estadoEscenario.puertaNorteCerrada == true then
            return true
        end
    end

    -- 2. Chequeo por bloqueo explícito en la instancia
    return self.aristasBloqueadas[clave] == true
end

function MapGraph:bloquearArista(nodoA: string, nodoB: string)
    self.aristasBloqueadas[claveArista(nodoA, nodoB)] = true
end

function MapGraph:desbloquearArista(nodoA: string, nodoB: string)
    self.aristasBloqueadas[claveArista(nodoA, nodoB)] = nil
end

function MapGraph:obtenerVecinos(nodo: string, estadoEscenario: any?): { string }
    local listaBase = self.nodos[nodo]
    if not listaBase then return {} end

    local hayFiltro = (estadoEscenario ~= nil) or (next(self.aristasBloqueadas) ~= nil)
    if not hayFiltro then
        return listaBase
    end

    local vecinosFiltrados = {}
    for _, vecino in ipairs(listaBase) do
        if not self:aristaEstaBloqueada(nodo, vecino, estadoEscenario) then
            table.insert(vecinosFiltrados, vecino)
        end
    end
    return vecinosFiltrados
end

function MapGraph:obtenerVecinosSinFiltro(nodo: string): { string }
    local listaBase = self.nodos[nodo]
    if not listaBase then return {} end
    return table.clone(listaBase)
end

function MapGraph:estanConectados(nodoA: string, nodoB: string, estadoEscenario: any?): boolean
    if self:aristaEstaBloqueada(nodoA, nodoB, estadoEscenario) then
        return false
    end
    local vecinos = self.nodos[nodoA]
    if not vecinos then return false end
    for _, vecino in ipairs(vecinos) do
        if vecino == nodoB then
            return true
        end
    end
    return false
end

function MapGraph:obtenerAristasActivas(estadoEscenario: any?): { { origen: string, destino: string } }
    local aristas: { { origen: string, destino: string } } = {}
    local vistas: { [string]: boolean } = {}
    for u, vecinos in pairs(self.nodos) do
        for _, v in ipairs(vecinos) do
            if not self:aristaEstaBloqueada(u, v, estadoEscenario) then
                local clave = claveArista(u, v)
                if not vistas[clave] then
                    vistas[clave] = true
                    table.insert(aristas, { origen = u, destino = v })
                end
            end
        end
    end
    return aristas
end

function MapGraph:distanciaHacia(origen: string, destino: string): number
    if origen == destino then
        return 0
    end
    if not self.nodos[origen] or not self.nodos[destino] then
        return 999
    end

    local tablaDestino = self.distanciasPorDestino[destino]
    if not tablaDestino then
        local dist: { [string]: number } = {}
        local cola: { string } = { destino }
        dist[destino] = 0

        local head = 1
        while head <= #cola do
            local actual = cola[head]
            head += 1
            local dActual = dist[actual]
            for _, vecino in ipairs(self.nodos[actual] or {}) do
                if dist[vecino] == nil then
                    dist[vecino] = dActual + 1
                    table.insert(cola, vecino)
                end
            end
        end

        self.distanciasPorDestino[destino] = dist
        tablaDestino = dist
    end

    return tablaDestino[origen] or 999
end

return MapGraph
