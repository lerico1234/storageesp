local RunService = game:GetService("RunService")
local Workspace = game.Workspace
local Camera = Workspace.CurrentCamera

-- Configurações de performance
local UPDATE_INTERVAL = 5  -- Atualizar lista a cada 5 segundos
local MAX_CABINETS = 100   -- Limitar número máximo de cabinets processados
local MAX_PER_FRAME = 30   -- Limitar processamento por frame
local MAX_DISTANCE = 300   -- Distância máxima para mostrar
local lastUpdateTime = 0

-- Cache para cabinets já encontrados
local storageCabinets = {}
local cabinetNameCache = {}

-- Tabela de cores (mantida igual)
local cabinetColors = {
    ["StorageCabinet"] = Color3.fromRGB(0, 150, 255),
    ["StorageCabinet 2"] = Color3.fromRGB(0, 200, 255),
    ["Storage Cabinet"] = Color3.fromRGB(100, 200, 255),
    ["Storage Cabinet 2"] = Color3.fromRGB(150, 220, 255),
}

-- Pré-computar padrões para busca rápida
local searchPatterns = {
    storage = true,
    cabinet = true,
    locker = true
}

-- Função otimizada para verificar nome
local function isCabinetName(name)
    local nameLower = string.lower(name)
    
    -- Verificação rápida: ambos "storage" e "cabinet" presentes
    if string.find(nameLower, "storage") and string.find(nameLower, "cabinet") then
        return true
    end
    
    -- Verificar padrões individuais
    for pattern in pairs(searchPatterns) do
        if string.find(nameLower, pattern) then
            return true
        end
    end
    
    return false
end

-- Função otimizada para encontrar cabinets
local function scanForCabinets()
    -- Limpar cache anterior
    storageCabinets = {}
    cabinetNameCache = {}
    
    local found = 0
    local workspace = Workspace
    
    -- Busca direta em Workspace com limite de profundidade
    local function scanRecursive(parent, depth)
        if depth > 2 or found >= MAX_CABINETS then return end
        
        local children = parent:GetChildren()
        for i = 1, #children do
            if found >= MAX_CABINETS then break end
            
            local child = children[i]
            if child.ClassName == "Model" then
                local name = child.Name
                if isCabinetName(name) then
                    table.insert(storageCabinets, child)
                    cabinetNameCache[child] = name
                    found = found + 1
                end
            elseif child.ClassName == "Folder" or child.ClassName == "Model" then
                scanRecursive(child, depth + 1)
            end
        end
    end
    
    -- Começar busca
    scanRecursive(workspace, 1)
    
    -- Se não encontrou o suficiente, tentar busca mais agressiva
    if found < 20 then
        for _, child in ipairs(workspace:GetChildren()) do
            if child.ClassName == "Model" and isCabinetName(child.Name) then
                table.insert(storageCabinets, child)
                cabinetNameCache[child] = child.Name
                found = found + 1
                if found >= MAX_CABINETS then break end
            end
        end
    end
    
    print("Cabinets encontrados: " .. found)
    return storageCabinets
end

-- Função super otimizada para obter cor (usando cache)
local colorCache = {}
local function getCabinetColor(cabinetName)
    -- Verificar cache primeiro
    local cachedColor = colorCache[cabinetName]
    if cachedColor then
        return cachedColor
    end
    
    local nameLower = string.lower(cabinetName)
    
    -- Busca otimizada na tabela de cores
    for name, color in pairs(cabinetColors) do
        if string.lower(name) == nameLower then
            colorCache[cabinetName] = color
            return color
        end
    end
    
    -- Cor padrão
    local defaultColor = Color3.fromRGB(0, 180, 255)
    colorCache[cabinetName] = defaultColor
    return defaultColor
end

-- Cache inteligente para posições
local screenPosCache = {}
local lastCacheClear = tick()
local cacheHits = 0
local cacheMisses = 0

-- Pré-calcular posição da câmera uma vez por frame
local cameraPosCache = Camera.Position
local cameraUpdateTime = 0

-- ESP principal otimizado
RunService.Render:Connect(function()
    local currentTime = tick()
    
    -- Atualizar posição da câmera (a cada 0.1s para performance)
    if currentTime - cameraUpdateTime > 0.1 then
        cameraPosCache = Camera.Position
        cameraUpdateTime = currentTime
    end
    
    -- Atualizar lista apenas no intervalo configurado
    if #storageCabinets == 0 or (currentTime - lastUpdateTime) > UPDATE_INTERVAL then
        task.spawn(function()
            scanForCabinets()
        end)
        lastUpdateTime = currentTime
    end
    
    -- Limpar cache de posições periodicamente
    if currentTime - lastCacheClear > 2 then
        screenPosCache = {}
        lastCacheClear = currentTime
        -- Opcional: mostrar estatísticas de cache
        -- print(string.format("Cache: %d hits, %d misses", cacheHits, cacheMisses))
        cacheHits = 0
        cacheMisses = 0
    end
    
    -- Processar cabinets visíveis
    local processed = 0
    
    for i = 1, math.min(#storageCabinets, MAX_PER_FRAME * 2) do
        if processed >= MAX_PER_FRAME then break end
        
        local cabinet = storageCabinets[i]
        if not cabinet or not cabinet.Parent then
            -- Remover cabinet inválido da lista
            table.remove(storageCabinets, i)
            cabinetNameCache[cabinet] = nil
            break
        end
        
        -- Buscar a parte de referência com cache
        local referencePart = cabinet._cachedRefPart
        if not referencePart then
            referencePart = cabinet.PrimaryPart or 
                          cabinet:FindFirstChild("Handle") or
                          cabinet:FindFirstChildOfClass("Part") or
                          cabinet:FindFirstChildOfClass("MeshPart")
            cabinet._cachedRefPart = referencePart
        end
        
        if referencePart then
            local position = referencePart.Position
            
            -- Verificar distância antes de calcular projeção (otimização crucial)
            local dx = position.X - cameraPosCache.X
            local dy = position.Y - cameraPosCache.Y
            local dz = position.Z - cameraPosCache.Z
            local distanceSquared = dx*dx + dy*dy + dz*dz
            
            if distanceSquared > (MAX_DISTANCE * MAX_DISTANCE) then
                -- Cabinet muito distante, pular
                processed = processed + 1
                continue
            end
            
            -- Usar cache para posição de tela
            local cacheKey = referencePart
            local cachedData = screenPosCache[cacheKey]
            local screenPos, visible
            
            if cachedData and (currentTime - cachedData.time) < 0.2 then
                -- Cache válido
                screenPos = cachedData.pos
                visible = cachedData.visible
                cacheHits = cacheHits + 1
            else
                -- Calcular nova posição
                screenPos, visible = Camera:WorldToScreenPoint(position)
                screenPosCache[cacheKey] = {
                    pos = screenPos,
                    visible = visible,
                    time = currentTime
                }
                cacheMisses = cacheMisses + 1
            end
            
            if visible then
                local cabinetName = cabinetNameCache[cabinet] or cabinet.Name
                local color = getCabinetColor(cabinetName)
                
                -- Calcular distância real (apenas se visível)
                local distance = math.sqrt(distanceSquared)
                
                -- Desenhar apenas nome
                DrawingImmediate.OutlinedText(
                    Vector2.new(screenPos.X, screenPos.Y),
                    12,
                    color,
                    1,
                    cabinetName,
                    true,
                    "LilitaOne"
                )
                
                -- Mostrar distância (opcional - comentar para mais performance)
                DrawingImmediate.OutlinedText(
                    Vector2.new(screenPos.X, screenPos.Y + 14),
                    10,
                    Color3.fromRGB(255, 255, 255),
                    0.8,
                    math.floor(distance) .. "m",
                    true,
                    "LilitaOne"
                )
                
                processed = processed + 1
            else
                processed = processed + 1
            end
        else
            processed = processed + 1
        end
    end
end)

-- Versão alternativa MUITO leve (para quando o lag persistir)
local function enableUltraLightESP()
    RunService.Render:Connect(function()
        local currentTime = tick()
        
        -- Atualizar lista muito raramente
        if #storageCabinets == 0 or (currentTime - lastUpdateTime) > 10 then
            task.spawn(function()
                scanForCabinets()
            end)
            lastUpdateTime = currentTime
        end
        
        -- Processar apenas 15 cabinets por frame máximo
        local cameraPos = Camera.Position
        
        for i = 1, math.min(#storageCabinets, 15) do
            local cabinet = storageCabinets[i]
            if cabinet and cabinet.Parent then
                local referencePart = cabinet._cachedRefPart
                if not referencePart then
                    referencePart = cabinet.PrimaryPart or cabinet:FindFirstChildOfClass("Part")
                    cabinet._cachedRefPart = referencePart
                end
                
                if referencePart then
                    local position = referencePart.Position
                    
                    -- Verificação de distância muito rápida
                    local dx = position.X - cameraPos.X
                    local dz = position.Z - cameraPos.Z
                    if (dx*dx + dz*dz) > (250 * 250) then
                        continue
                    end
                    
                    local screenPos, visible = Camera:WorldToScreenPoint(position)
                    if visible then
                        -- Texto SIMPLES sem outline (muito mais rápido)
                        DrawingImmediate.Text(
                            Vector2.new(screenPos.X, screenPos.Y),
                            11,
                            getCabinetColor(cabinet.Name),
                            1,
                            cabinet.Name,
                            true,
                            "LilitaOne"
                        )
                    end
                end
            end
        end
    end)
end

-- Inicializar com thread
task.spawn(function()
    scanForCabinets()
    print("ESP para StorageCabinets ativado!")
    print("Cabinets encontrados: " .. #storageCabinets)
    print("Use enableUltraLightESP() se ainda houver lag")
end)

-- Atalho para recarregar
local function reloadESP()
    -- Limpar todos os caches
    storageCabinets = {}
    cabinetNameCache = {}
    colorCache = {}
    screenPosCache = {}
    
    -- Limpar cache dos objetos
    for _, obj in ipairs(Workspace:GetDescendants()) do
        obj._cachedRefPart = nil
    end
    
    task.spawn(function()
        scanForCabinets()
        print("ESP recarregado!")
        print("Cabinets encontrados: " .. #storageCabinets)
    end)
end

-- Controles de performance
local function setPerformanceMode(mode)
    if mode == "high" then
        MAX_PER_FRAME = 50
        MAX_DISTANCE = 500
        UPDATE_INTERVAL = 3
        print("Modo Alto: Máximo de detalhes")
    elseif mode == "medium" then
        MAX_PER_FRAME = 30
        MAX_DISTANCE = 300
        UPDATE_INTERVAL = 5
        print("Modo Médio: Balanceado")
    elseif mode == "low" then
        MAX_PER_FRAME = 15
        MAX_DISTANCE = 200
        UPDATE_INTERVAL = 10
        print("Modo Baixo: Máximo desempenho")
    end
end

-- Exportar funções úteis
return {
    reload = reloadESP,
    getCount = function() return #storageCabinets end,
    setUpdateInterval = function(seconds) 
        UPDATE_INTERVAL = seconds 
        print("Intervalo de atualização: " .. seconds .. "s")
    end,
    setMaxDistance = function(distance)
        MAX_DISTANCE = distance
        print("Distância máxima: " .. distance .. "m")
    end,
    setMaxPerFrame = function(count)
        MAX_PER_FRAME = count
        print("Máximo por frame: " .. count)
    end,
    setPerformanceMode = setPerformanceMode,
    enableUltraLightESP = enableUltraLightESP
}
