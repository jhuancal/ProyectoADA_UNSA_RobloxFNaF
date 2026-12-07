--!strict
--[[
    SimClock.luau
    Ubicación: ServerScriptService.Modules.Core.SimClock
    Propósito:
    Reloj simulado compartido para el servidor. Permite pausar, reanudar y avanzar
    paso a paso (1 tick = 1 segundo simulado) todas las subrutinas de la simulación
    sin modificar la lógica de negocio.
]]

local RunService = game:GetService("RunService")

type Waiter = {
    thread: thread,
    objetivo: number,
    inicio: number,
}

local SimClock = {}

local tiempoSim = 0
local pausado = false
local heap: { Waiter } = {}

local onStateChanged = Instance.new("BindableEvent")
SimClock.OnStateChanged = onStateChanged

-- Min-Heap Binario de temporizadores ordenado por 'objetivo' ascendente:
-- Inserción O(log W), consulta del próximo vencimiento O(1), despacho de k vencidos O(k log W).
local function heapPush(item: Waiter)
    table.insert(heap, item)
    local idx = #heap
    while idx > 1 do
        local parent = math.floor(idx / 2)
        if heap[idx].objetivo < heap[parent].objetivo then
            heap[idx], heap[parent] = heap[parent], heap[idx]
            idx = parent
        else
            break
        end
    end
end

local function heapPop(): Waiter?
    local n = #heap
    if n == 0 then
        return nil
    end
    local top = heap[1]
    local last = table.remove(heap) :: Waiter
    n -= 1
    if n > 0 then
        heap[1] = last
        local idx = 1
        while true do
            local left = 2 * idx
            local right = left + 1
            local smallest = idx
            if left <= n and heap[left].objetivo < heap[smallest].objetivo then
                smallest = left
            end
            if right <= n and heap[right].objetivo < heap[smallest].objetivo then
                smallest = right
            end
            if smallest ~= idx then
                heap[idx], heap[smallest] = heap[smallest], heap[idx]
                idx = smallest
            else
                break
            end
        end
    end
    return top
end

local function despacharVencidos()
    while #heap > 0 do
        local top = heap[1]
        local estadoHilo = coroutine.status(top.thread)
        if estadoHilo == "dead" then
            heapPop()
        elseif tiempoSim >= top.objetivo then
            heapPop()
            if estadoHilo == "suspended" then
                local transcurrido = tiempoSim - top.inicio
                task.spawn(top.thread, transcurrido)
            end
        else
            break
        end
    end
end

RunService.Heartbeat:Connect(function(dt: number)
    if pausado then
        return
    end
    tiempoSim += dt
    if #heap > 0 then
        despacharVencidos()
    end
end)

function SimClock.esperar(segundos: number?): number
    local duracion = math.max(0, segundos or 0)
    local hilo = coroutine.running()
    local inicio = tiempoSim
    heapPush({
        thread = hilo,
        objetivo = inicio + duracion,
        inicio = inicio,
    })
    return coroutine.yield()
end

function SimClock.pausar()
    if pausado then
        return
    end
    pausado = true
    onStateChanged:Fire(pausado, tiempoSim)
end

function SimClock.reanudar()
    if not pausado then
        return
    end
    pausado = false
    onStateChanged:Fire(pausado, tiempoSim)
end

function SimClock.avanzar(segundos: number?)
    local paso = math.max(0.05, segundos or 1)
    tiempoSim += paso
    despacharVencidos()
    onStateChanged:Fire(pausado, tiempoSim)
end

function SimClock.reiniciar()
    tiempoSim = 0
    pausado = false
    table.clear(heap)
    onStateChanged:Fire(pausado, tiempoSim)
end

function SimClock.estaPausado(): boolean
    return pausado
end

function SimClock.obtenerTiempo(): number
    return tiempoSim
end

return SimClock
