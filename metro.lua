-- Metro Tycoon automation, inspected against the client's current work functions.
-- Uses normal game actions and the client's guide animation/collection lifecycle.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local player = Players.LocalPlayer
assert(player, "Запусти скрипт внутри Roblox.")
local pg = player:WaitForChild("PlayerGui", 10)
assert(pg, "PlayerGui недоступен.")
local env = type(getgenv) == "function" and getgenv() or _G
if env.JaxMetroAuto and type(env.JaxMetroAuto.close) == "function" then env.JaxMetroAuto.close() end

local app = {
    running = false, paused = false, armed = false, closed = false, busy = false,
    features = { build = true, stations = true, fill = true, trains = true, guide = true, words = true, windows = true },
    due = {}, rowStatus = {}, log = {}, operations = 0, trips = 0, checks = 0,
    title = "ГОТОВ К ЗАПУСКУ", message = "Выбери функции и нажми «Запустить».",
    color = Color3.fromRGB(89, 157, 255), generation = 0, popups = 0, idlePulses = 0,
}
env.JaxMetroAuto = app
local logName = "metro-autofarm-" .. tostring(os.time()) .. ".txt"
local connections = {}
local context, plan, lastGuideStart, infoDue = nil, nil, -math.huge, 0
local currentGuide, countedTrip
local rpcBusy = false
local C = {
    bg = Color3.fromRGB(17, 22, 33), card = Color3.fromRGB(27, 35, 49),
    line = Color3.fromRGB(46, 57, 76), text = Color3.fromRGB(235, 241, 252),
    muted = Color3.fromRGB(151, 167, 193), blue = Color3.fromRGB(89, 157, 255),
    green = Color3.fromRGB(74, 218, 163), amber = Color3.fromRGB(255, 195, 91),
    red = Color3.fromRGB(255, 104, 119),
}
local function make(class, parent, props)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do o[k] = v end
    o.Parent = parent
    return o
end
local function rounded(o, radius) make("UICorner", o, { CornerRadius = UDim.new(0, radius) }) end
local function label(parent, text, x, y, w, h, size, color, bold)
    return make("TextLabel", parent, {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
        BackgroundTransparency = 1, Text = text, TextSize = size or 13,
        TextColor3 = color or C.text, Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    })
end
local function button(parent, text, x, y, w, h, color)
    local o = make("TextButton", parent, {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
        BackgroundColor3 = color or C.card, BorderSizePixel = 0,
        Text = text, TextSize = 14, TextColor3 = C.text, Font = Enum.Font.GothamBold,
    })
    rounded(o, 9)
    return o
end
local function connect(signal, fn)
    local connection = signal:Connect(fn)
    table.insert(connections, connection)
    return connection
end
local function note(message)
    message = tostring(message)
    table.insert(app.log, 1, os.date("%H:%M:%S") .. "  " .. message)
    if #app.log > 80 then table.remove(app.log) end
    app.logDirty = true
    print("[MetroAuto] " .. message)
end
local function status(title, message, color)
    app.title, app.message, app.color = title, message, color or C.blue
end
local function fail(message)
    app.paused = true
    app.armed = false
    app.generation = app.generation + 1
    local detail = tostring(message):match("^.-:%d+:%s*(.*)$") or tostring(message)
    status("ПАУЗА · ОШИБКА", detail, C.red)
    note(message)
end

local gui = make("ScreenGui", pg, {
    Name = "JaxMetroAuto", ResetOnSpawn = false, IgnoreGuiInset = true,
    DisplayOrder = 10003, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
local W, H, HEAD = 560, 696, 64
local root = make("Frame", gui, {
    Position = UDim2.fromOffset(35, 110), Size = UDim2.fromOffset(W, H),
    BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true, ClipsDescendants = true,
})
rounded(root, 15)
make("UIStroke", root, { Color = C.line, Thickness = 1 })
local uiScale = make("UIScale", root, { Scale = 1 })
local handle = make("TextButton", root, {
    Size = UDim2.fromOffset(455, HEAD), BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
})
label(handle, "METRO  /  АВТОФАРМ", 18, 9, 425, 25, 18, C.text, true)
local compactStatus = label(handle, "НЕ ЗАПУЩЕН · перетаскивается за заголовок", 18, 36, 425, 18, 11, C.muted)
local mini = button(root, "−", 470, 15, 32, 32)
local closeButton = button(root, "×", 510, 15, 32, 32)
local body = make("Frame", root, {
    Position = UDim2.fromOffset(0, HEAD), Size = UDim2.fromOffset(W, H - HEAD), BackgroundTransparency = 1,
})
local cityLabel = label(body, "Город: определяется при запуске", 16, 5, 528, 20, 12, C.muted)
local stateCard = make("Frame", body, {
    Position = UDim2.fromOffset(16, 32), Size = UDim2.fromOffset(528, 65), BackgroundColor3 = C.card, BorderSizePixel = 0,
})
rounded(stateCard, 10)
local stateTitle = label(stateCard, app.title, 14, 9, 500, 24, 17, C.blue, true)
local stateMessage = label(stateCard, app.message, 14, 36, 500, 20, 12, C.muted)
local rows = {}
local settings = {
    { key = "build", title = "Строительство", desc = "Соединить всё · половина кошелька", action = "buildBulk", args = table.pack(nil, 0.5) },
    { key = "stations", title = "Улучшение станций", desc = "Все станции +1", action = "stationBulk", args = table.pack("one", nil) },
    { key = "fill", title = "Покупка поездов", desc = "Заполнить все свободные места", action = "fleetBulk", args = table.pack("fill", nil) },
    { key = "trains", title = "Прокачка поездов", desc = "Все линии до MAX", action = "fleetBulk", args = table.pack("max", nil) },
    { key = "guide", title = "Работа проводника", desc = "Маршрут → поездка → обычная выплата" },
    { key = "words", title = "Автопроверка", desc = "Три слова → подтверждение → продолжение" },
    { key = "windows", title = "Закрывать уведомления", desc = "Завершение линии и звёзды · кнопка «Закрыть»" },
}
for i, setting in ipairs(settings) do
    local row = make("Frame", body, {
        Position = UDim2.fromOffset(16, 109 + (i - 1) * 51), Size = UDim2.fromOffset(528, 46),
        BackgroundColor3 = C.card, BorderSizePixel = 0,
    })
    rounded(row, 8)
    label(row, setting.title, 12, 4, 385, 20, 13, C.text, true)
    local detail = label(row, setting.desc, 12, 25, 385, 16, 10, C.muted)
    local toggle = button(row, "ВКЛ", 432, 7, 84, 32, Color3.fromRGB(35, 107, 81))
    rows[setting.key] = { toggle = toggle, detail = detail, setting = setting }
    connect(toggle.Activated, function()
        app.features[setting.key] = not app.features[setting.key]
        if setting.key == "guide" then plan = nil end
        note(setting.title .. ": " .. (app.features[setting.key] and "включено" or "выключено"))
    end)
end
local stats = label(body, "", 16, 468, 528, 20, 12, C.muted)
local logLabel = label(body, "", 16, 493, 528, 45, 11, C.muted)
logLabel.TextYAlignment = Enum.TextYAlignment.Top
local startButton = button(body, "Запустить", 16, 546, 174, 42, C.blue)
local stopButton = button(body, "Стоп", 198, 546, 126, 42, Color3.fromRGB(111, 53, 65))
local copyButton = button(body, "Скопировать журнал", 332, 546, 212, 42)
label(body, "Проверка подтверждается автоматически · при ошибке автофарм остаётся на паузе.", 16, 592, 528, 16, 10, C.muted)
local idleLabel = label(body, "", 16, 612, 528, 16, 10, C.muted)

local function refresh()
    if app.closed then return end
    stateTitle.Text, stateMessage.Text, stateTitle.TextColor3 = app.title, app.message, app.color
    compactStatus.Text = app.title .. " · поездок: " .. app.trips
    compactStatus.TextColor3 = app.color
    cityLabel.Text = context and ("Город: " .. context.city.CITY .. " · изменения применяются к текущему городу")
        or "Город: определяется при запуске"
    for key, row in pairs(rows) do
        local on = app.features[key]
        row.toggle.Text = on and "ВКЛ" or "ВЫКЛ"
        row.toggle.BackgroundColor3 = on and Color3.fromRGB(35, 107, 81) or C.line
        row.detail.Text = app.rowStatus[key] or row.setting.desc
    end
    stats.Text = "Успешных операций: " .. app.operations .. " · Начато поездок: " .. app.trips
        .. " · Проверок пройдено: " .. app.checks
    logLabel.Text = table.concat({ app.log[1] or "", app.log[2] or "", app.log[3] or "" }, "\n")
    startButton.Text = not app.running and "Запустить" or (app.paused and "Продолжить" or "Пауза")
    idleLabel.TextColor3 = app.idleError and C.red or C.muted
    idleLabel.Text = not app.running and "Защита от простоя: включается вместе с автофармом"
        or (app.paused and "Защита от простоя: пауза"
        or (app.idleError and "Защита от простоя: недоступна · подробности в журнале"
        or ("Защита от простоя: включена · сигналов активности: " .. app.idlePulses)))
end
local function saveLog()
    if not app.logDirty or type(writefile) ~= "function" then return end
    local ok, err = pcall(writefile, logName, table.concat(app.log, "\n"))
    if ok then app.logDirty = false else print("[MetroAuto] Log save failed: " .. tostring(err)) end
end

local function upvalues(fn)
    local getter = type(getupvalues) == "function" and getupvalues
        or (type(debug) == "table" and debug.getupvalues)
    assert(type(getter) == "function", "supQ не предоставил getupvalues / debug.getupvalues.")
    local result = getter(fn)
    assert(type(result) == "table", "Не удалось прочитать контекст функций проводника.")
    return result
end
local function validWork(t)
    return type(t) == "table" and type(rawget(t, "start")) == "function"
        and type(rawget(t, "extend")) == "function" and type(rawget(t, "guideBegin")) == "function"
        and type(rawget(t, "targets")) == "function" and type(rawget(t, "refreshInfo")) == "function"
end
local function findRoot()
    assert(type(getgc) == "function", "supQ не предоставил getgc для доступа к клиенту.")
    local hud = pg:FindFirstChild("MetroHUD")
    local generation = app.generation
    local objects = getgc(true)
    assert(type(objects) == "table", "getgc вернул неожиданный результат.")
    local found, ambiguous, fallback, fallbackCount = nil, false, nil, 0
    for i, object in ipairs(objects) do
        if i % 20000 == 0 then
            task.wait()
            if app.closed or app.generation ~= generation then return nil, "Поиск клиента отменён." end
        end
        if type(object) == "table" and validWork(rawget(object, "WK")) and not rawget(object, "spec") then
            local registry = rawget(object, "clickFns")
            local live = false
            if hud and type(registry) == "table" then
                for control in pairs(registry) do
                    if typeof(control) == "Instance" and control:IsDescendantOf(hud) then live = true; break end
                end
            elseif registry == nil then
                -- Compatibility with clients that do not expose their button registry.
                fallback, fallbackCount = object, fallbackCount + 1
            end
            if live then
                if found and rawget(found, "WK") ~= rawget(object, "WK") then ambiguous = true end
                found = object
            end
        end
    end
    if app.closed or app.generation ~= generation then return nil, "Поиск клиента отменён." end
    if hud ~= pg:FindFirstChild("MetroHUD") then return nil, "Ожидаю завершение переключения карты." end
    if not ambiguous and found then return found end
    if not found and fallbackCount == 1 then return fallback end
    return nil, "Ожидаю активный клиент новой карты."
end
local function getContext(client)
    local work = rawget(client, "WK")
    assert(validWork(work), "Интерфейс клиента изменился: функции проводника недоступны.")
    local city, profile
    for _, value in pairs(upvalues(work.targets)) do
        if type(value) == "table" then
            if type(rawget(value, "Stations")) == "table" and type(rawget(value, "Segments")) == "table"
                and type(rawget(value, "CITY")) == "string" then city = value end
            if type(rawget(value, "built")) == "table" then profile = value end
        end
    end
    assert(city and profile, "Не найдены карта города или список построенных перегонов.")
    assert(#city.Stations <= 6000 and #city.Segments <= 18000, "Карта превышает поддерживаемый размер.")
    return { client = client, work = work, city = city, profile = profile, hud = pg:FindFirstChild("MetroHUD") }
end

local nextRootScan = 0
local function resolveContext()
    local hud = pg:FindFirstChild("MetroHUD")
    if context and context.hud == hud and validWork(rawget(context.client, "WK")) then
        return getContext(context.client)
    end
    if not hud and context and context.hud then return nil, "Ожидаю интерфейс новой карты." end
    local now = os.clock()
    if now < nextRootScan then return nil, "Ожидаю загрузку активной карты." end
    nextRootScan = now + 1
    local client, reason = findRoot()
    nextRootScan = os.clock() + 1
    if not client then return nil, reason end
    return getContext(client)
end
local function adoptContext(refreshed)
    if not context or refreshed.city.CITY ~= context.city.CITY or refreshed.work ~= context.work
        or refreshed.hud ~= context.hud or refreshed.client ~= context.client or refreshed.profile ~= context.profile then
        plan, infoDue, currentGuide = nil, 0, nil
        lastGuideStart, countedTrip = -math.huge, nil
        note("Активная карта: " .. refreshed.city.CITY)
        app.due = {}
        for _, setting in ipairs(settings) do
            if setting.action or setting.key == "guide" then app.rowStatus[setting.key] = nil end
        end
    end
    context = refreshed
end

local function routeFor(ctx, guide)
    local city, built = ctx.city, ctx.profile.built
    local start = guide.route[#guide.route]
    assert(city.Stations[start] and city.Stations[guide.b], "Некорректные станции задания.")
    local graph = {}
    local function edge(a, b)
        if not city.Stations[a] or not city.Stations[b] then return end
        graph[a] = graph[a] or {}; graph[b] = graph[b] or {}
        graph[a][b], graph[b][a] = true, true
    end
    for i, segment in ipairs(city.Segments) do if built[i] then edge(segment.a, segment.b) end end
    if type(city.OSIOf) == "table" and type(ctx.client.osiBetween) == "function" then
        for a, links in pairs(city.OSIOf) do
            for _, link in ipairs(links) do
                local b = link[1]
                if ctx.client.osiBetween(a, b) then edge(a, b) end
            end
        end
    end
    local queue, previous, head = { start }, { [start] = false }, 1
    while head <= #queue and head <= #city.Stations do
        local a = queue[head]; head = head + 1
        if a == guide.b then break end
        for b in pairs(graph[a] or {}) do
            if previous[b] == nil and not (guide.seen and guide.seen[b] and b ~= start) then
                previous[b] = a; table.insert(queue, b)
            end
        end
    end
    if previous[guide.b] == nil then return nil end
    local path, cursor = {}, guide.b
    for _ = 1, #city.Stations + 1 do
        table.insert(path, 1, cursor)
        if cursor == start then return path end
        cursor = previous[cursor]
        if cursor == nil or cursor == false then break end
    end
    error("Ошибка восстановления маршрута.")
end

local function manualCheck()
    if not app.paused then
        app.paused = true
        app.generation = app.generation + 1
        status("ПАУЗА · ПРОВЕРКА", app.features.words and "Ожидаю слова проверки для автоподтверждения."
            or "Введи слова в игре вручную, затем нажми «Продолжить».", C.amber)
        note("Проверка игрока: автоматизация приостановлена.")
    end
end

local filledBox, fillWarning, pendingCheck
local expiredModal, retrySeenAt, retrySent
local function buttonFor(object, boundary)
    local cursor = object
    for _ = 1, 8 do
        if not cursor or cursor == boundary then return nil end
        if cursor:IsA("GuiButton") then return cursor end
        cursor = cursor.Parent
    end
end
local function clickNative(button)
    assert(context, "Контекст клиента недоступен.")
    local registry = context.client.clickFns
    local callbacks = type(registry) == "table" and registry[button] or nil
    local called = false
    if type(callbacks) == "table" and #callbacks > 0 then
        for _, fn in ipairs(callbacks) do if type(fn) == "function" then fn(); called = true end end
    elseif type(getconnections) == "function" then
        for _, connection in ipairs(getconnections(button.MouseButton1Click)) do
            if connection.Enabled ~= false and type(connection.Function) == "function" then
                connection.Function(); called = true
            end
        end
    end
    assert(called, "Обработчик кнопки не найден.")
end
local function visible(object)
    local cursor = object
    for _ = 1, 50 do
        if cursor == pg then return true end
        if not cursor then return false end
        if cursor:IsA("GuiObject") and not cursor.Visible then return false end
        if cursor:IsA("ScreenGui") and not cursor.Enabled then return false end
        cursor = cursor.Parent
    end
    return false
end
local function fillVisibleWords()
    if not context or context.hud ~= pg:FindFirstChild("MetroHUD") then return end
    if pendingCheck then
        local check = pendingCheck
        if not app.armed or not app.features.words or app.generation ~= check.generation then
            pendingCheck = nil
            return
        end
        if not check.modal.Parent and not check.submitted then
            pendingCheck = nil
            app.armed = false
            app.rowStatus.words = "Проверка закрыта до отправки · пауза"
            status("ПАУЗА · ПРОВЕРКА", "Окно проверки закрыто до подтверждения ответа.", C.amber)
            return
        end
        if check.submitted and not check.modal.Parent and context and not context.client.mcBusy then
            pendingCheck = nil
            app.checks = app.checks + 1
            app.running, app.paused = true, false
            app.generation = app.generation + 1
            app.rowStatus.words = "Проверка пройдена · автофарм продолжен"
            status("АВТОФАРМ РАБОТАЕТ", "Проверка завершена. Продолжаю выбранные действия.", C.green)
            note("Проверка завершена после отправки ответа. Автофарм продолжен.")
        elseif os.clock() >= check.deadline then
            pendingCheck = nil
            app.armed = false
            app.paused = true
            app.generation = app.generation + 1
            app.rowStatus.words = "Нет подтверждения · проверь окно игры"
            status("ПАУЗА · ПРОВЕРКА", "За 15 с не получено подтверждение. Проверь окно игры.", C.red)
            note("Проверка не подтвердилась за 15 с. Повторный ответ не отправляется.")
        elseif not check.submitted and check.box:IsFocused() then
            check.submitted = true
            check.box:ReleaseFocus(true)
            note("Ответ проверки отправлен. Ожидаю подтверждение клиента.")
        end
        return
    end
    if not app.armed or not app.features.words then return end
    local modal = pg:FindFirstChild("MacroCheck", true)
    if not modal or not visible(modal) then return end
    manualCheck()
    local descendants = modal:GetDescendants()
    assert(#descendants <= 1500, "Окно проверки превышает ожидаемый размер.")
    local words, boxes = {}, {}
    local timedOut, retryButton = false, nil
    for _, object in ipairs(descendants) do
        -- The dialog's outer Frame and input are both named Box.
        if object:IsA("TextBox") and object.Name == "Box" and visible(object) and object.AbsoluteSize.X > 1 then
            table.insert(boxes, object)
        end
        if object:IsA("TextLabel") and visible(object) and object.AbsoluteSize.X > 1 then
            local text = object.Text
            local lower = string.lower(text)
            if string.find(lower, "time is up", 1, true) or string.find(lower, "time's up", 1, true)
                or string.find(text, "Время вышло", 1, true) or string.find(text, "Время истекло", 1, true) then
                timedOut = true
            end
            if string.find(lower, "try again", 1, true) or string.find(text, "Повторить", 1, true)
                or string.find(text, "Попробовать снова", 1, true) then
                retryButton = buttonFor(object, modal)
            end
            if #text <= 64 and string.match(text, "^[a-z]+$") then
                table.insert(words, { text = text, x = object.AbsolutePosition.X })
            end
        end
    end
    if timedOut then
        if expiredModal ~= modal then
            expiredModal, retrySeenAt, retrySent = modal, os.clock(), false
            note("Обнаружена истёкшая проверка. Ожидаю доступность «Try again».")
        end
        app.rowStatus.words = "Время истекло · запрашиваю новую проверку"
        -- The native retry handler has a 3.2-second cooldown.
        if retryButton and not retrySent and os.clock() - retrySeenAt >= 3.4 then
            retrySent = true
            clickNative(retryButton)
            note("Нажато «Try again». Ожидаю новое окно проверки.")
        elseif os.clock() - retrySeenAt > 12 then
            app.armed = false
            app.rowStatus.words = "Не удалось обновить проверку · проверь окно игры"
            status("ПАУЗА · ПРОВЕРКА", "Новое окно проверки не появилось. Проверь «Try again» в игре.", C.red)
        end
        return
    end
    if #boxes ~= 1 then
        app.rowStatus.words = "Ожидаю поле ввода · найдено TextBox: " .. #boxes
        return
    end
    local box = boxes[1]
    if filledBox == box then return end
    if #words ~= 3 then
        app.rowStatus.words = "Ожидаю три видимых слова · при необходимости введи вручную"
        return
    end
    table.sort(words, function(a, b) return a.x < b.x end)
    if words[1].x >= words[2].x or words[2].x >= words[3].x then return end
    local answer = table.concat({ words[1].text, words[2].text, words[3].text }, " ")
    assert(#answer <= 60, "Ответ превышает размер поля проверки клиента.")
    filledBox = box
    pendingCheck = { modal = modal, box = box, generation = app.generation, deadline = os.clock() + 15 }
    app.rowStatus.words = "Ответ отправляется · ожидаю подтверждение"
    status("ПОДТВЕРЖДАЮ ПРОВЕРКУ", "Ввожу слова и отправляю через штатное поле игры.", C.amber)
    -- This client's Enter handler calls the same submit function as its OK button.
    -- Focus first: CaptureFocus can clear text when ClearTextOnFocus is enabled.
    box:CaptureFocus()
    box.Text = answer
    note("Слова вписаны. Подтверждение будет отправлено после получения фокуса полем.")
end

local popupButton, popupSeenAt
local attemptedPopups = setmetatable({}, { __mode = "k" })
local function closeCompletionPopup()
    if not app.armed or app.paused or not app.features.windows or not context then return end
    if context.hud ~= pg:FindFirstChild("MetroHUD") then return end
    if pg:FindFirstChild("MacroCheck", true) then return end
    local hud = pg:FindFirstChild("MetroHUD")
    if not hud then return end
    local descendants = hud:GetDescendants()
    if #descendants > 12000 then return end
    local target
    for _, title in ipairs(descendants) do
        if title:IsA("TextLabel") and visible(title) then
            local text = string.lower(title.Text)
            local completed = string.find(text, "— готово!", 1, true)
                or string.find(text, "— complete!", 1, true)
                or string.find(text, "— completed!", 1, true)
            local starTitle = text:gsub("—", "-")
            local stars = string.match(starTitle, "line%s+%d+") and (
                string.match(starTitle, ":%s*звёзд%s*%-%s*%d+!%s*$")
                or string.match(starTitle, ":%s*звезд%s*%-%s*%d+!%s*$")
                or string.match(starTitle, ":%s*stars%s*%-%s*%d+!%s*$"))
            if completed or stars then
                local ancestor = title.Parent
                for _ = 1, 7 do
                    if not ancestor or ancestor == hud then break end
                    local children = ancestor:GetDescendants()
                    if #children > 600 then break end
                    local buttons, seen, textInput = {}, {}, false
                    for _, child in ipairs(children) do
                        if child:IsA("TextBox") then textInput = true end
                        if (child:IsA("TextLabel") or child:IsA("TextButton")) and visible(child) then
                            local caption = string.lower(child.Text):match("^%s*(.-)%s*$")
                            if caption == "Закрыть" or caption == "закрыть" or caption == "close" then
                                local b = child
                                for _ = 1, 6 do
                                    if not b or b == ancestor then break end
                                    if b:IsA("GuiButton") then
                                        if not seen[b] then seen[b] = true; table.insert(buttons, b) end
                                        break
                                    end
                                    b = b.Parent
                                end
                            end
                        end
                    end
                    if not textInput and #buttons == 1 then target = buttons[1]; break end
                    ancestor = ancestor.Parent
                end
            end
        end
        if target then break end
    end
    if not target then popupButton = nil; return end
    if attemptedPopups[target] then return end
    if popupButton ~= target then popupButton, popupSeenAt = target, os.clock(); return end
    if os.clock() - popupSeenAt < 0.6 then return end
    attemptedPopups[target] = true
    -- The client's onClick helper stores the same wrappers used by MouseButton1Click.
    clickNative(target)
    app.popups = app.popups + 1
    app.rowStatus.windows = "Нажата «Закрыть» · окон: " .. app.popups
    note("Закрыто уведомление о завершении линии или её звёздах.")
end
local function bulkResponseStatus(setting, code)
    if code == "err_build_bulk_none" then
        local allBuilt = context and #context.city.Segments > 0
        if allBuilt then
            for i in ipairs(context.city.Segments) do
                if not context.profile.built[i] then allBuilt = false; break end
            end
        end
        return allBuilt and "Все перегоны построены" or "Сейчас нет доступных перегонов для постройки"
    elseif code == "err_funds" then
        return "Недостаточно денег · жду доход"
    elseif code == "err_train_max" then
        return "Все поезда улучшены до MAX"
    elseif code == "err_bulk_none" then
        if setting.key == "fill" then return "Свободных мест для поездов нет" end
        if setting.key == "trains" then return "Нет доступных улучшений поездов" end
        if setting.key == "stations" then return "Нет доступных улучшений станций" end
        return "Нет доступных действий"
    elseif code == "err_mc" then
        return "Ожидание проверки игрока"
    end
    return "Ожидание · " .. code
end
local function invoke(setting)
    local remotes = RS:FindFirstChild("MetroRemotes")
    local request = remotes and remotes:FindFirstChild("Request")
    assert(request and request:IsA("RemoteFunction"), "MetroRemotes.Request недоступен.")
    assert(not rpcBusy, "Предыдущий запрос ещё выполняется.")
    rpcBusy = true
    local result = table.pack(pcall(request.InvokeServer, request, setting.action,
        table.unpack(setting.args, 1, setting.args.n)))
    rpcBusy = false
    if not result[1] then error("Ошибка запроса: " .. tostring(result[2])) end
    local ok, response = result[2], result[3]
    if ok == true then
        app.operations = app.operations + 1
        app.rowStatus[setting.key] = "Выполнено · следующий запуск через 20 с"
        note(setting.title .. ": команда выполнена.")
    else
        local code = type(response) == "table" and response[1] or response
        code = tostring(code or "нет результата")
        app.rowStatus[setting.key] = bulkResponseStatus(setting, code)
        note(setting.title .. ": " .. app.rowStatus[setting.key] .. " [" .. code .. "]")
        if code == "err_mc" then
            manualCheck()
            if type(context.client.mcOpen) == "function" then
                context.client.mcOpen(function() note("Клиент подтвердил прохождение проверки.") end)
            end
        end
    end
end

local function guideStep(now, generation)
    local work, city = context.work, context.city
    local guide = work.guide
    if work.active and work.active ~= "guide" then
        app.rowStatus.guide = "Ожидание завершения другой работы"
        return false
    end
    if work.active == "guide" and guide then
        if guide ~= currentGuide then currentGuide, plan, countedTrip = guide, nil, false end
        if guide.busy then
            if not countedTrip then app.trips = app.trips + 1; countedTrip = true; note("Пассажир отправился по маршруту.") end
            app.rowStatus.guide = "Пассажир едет · выплата собирается самой игрой"
            return false
        end
        local tail = guide.route[#guide.route]
        if not plan or plan.guide ~= guide or plan.path[plan.index - 1] ~= tail then
            local path = routeFor(context, guide)
            if not path then
                app.features.guide = false
                app.rowStatus.guide = "Нет пути по построенным перегонам"
                note("Проводник выключен: доступный маршрут не найден.")
                return false
            end
            plan = { guide = guide, path = path, index = 2 }
            note("Маршрут найден: " .. (#path - 1) .. " перегонов.")
        end
        local nextStation = plan.path[plan.index]
        if not nextStation then
            app.rowStatus.guide = "Ожидание отправления пассажира"
            return false
        end
        local before = #guide.route
        work.extend(nextStation)
        if not app.running or app.paused or app.generation ~= generation then return true end
        assert(#guide.route > before or guide.busy, "Клиент не принял следующий участок маршрута.")
        plan.index = plan.index + 1
        local name = city.Stations[nextStation]
        name = name.fr or name.en or name.ko or tostring(nextStation)
        app.rowStatus.guide = "Маршрут: " .. (plan.index - 2) .. "/" .. (#plan.path - 1) .. " · " .. name
        status("СТРОЮ МАРШРУТ", app.rowStatus.guide, C.blue)
        return true
    end
    currentGuide, plan = nil, nil
    if now < infoDue or now - lastGuideStart < 10 then
        app.rowStatus.guide = "Ожидание следующего задания"
        return false
    end
    infoDue = now + 10
    local info = work.refreshInfo()
    if not app.running or app.paused or app.generation ~= generation then return false end
    if type(info) ~= "table" then app.rowStatus.guide = "Ожидание данных задания"; return false end
    if info.guideOk == false then app.rowStatus.guide = "Работа пока не открыта в этом городе"; return false end
    if type(info.guideWait) == "number" and info.guideWait > 0 then
        infoDue = now + math.max(1, info.guideWait)
        app.rowStatus.guide = "Следующее задание через " .. math.ceil(info.guideWait) .. " с"
        return false
    end
    lastGuideStart = now
    work.start("guide")
    if not app.running or app.paused or app.generation ~= generation then return true end
    app.rowStatus.guide = work.active == "guide" and "Задание получено · ищу путь" or "Ожидание начала задания"
    if context.client.mcBusy then manualCheck() end
    return true
end

local function step()
    local generation = app.generation
    local refreshed, reason = resolveContext()
    if not app.running or app.paused or app.generation ~= generation then return end
    if not refreshed then status("ЗАГРУЗКА КАРТЫ", reason, C.amber); return end
    adoptContext(refreshed)
    if context.client.spec then fail("Вернись на свою карту и нажми «Продолжить»."); return end
    if context.client.mcBusy then manualCheck(); return end
    local now = os.clock()
    if app.features.guide and guideStep(now, generation) then return end
    if not app.running or app.paused or app.generation ~= generation then return end
    for _, setting in ipairs(settings) do
        if setting.action and app.features[setting.key] and now >= (app.due[setting.key] or 0) then
            app.due[setting.key] = now + 20
            status("АВТОФАРМ РАБОТАЕТ", setting.title .. " · жду ответ сервера", C.green)
            invoke(setting)
            return
        end
    end
    status("АВТОФАРМ РАБОТАЕТ", app.features.guide and (app.rowStatus.guide or "Ожидание следующего цикла")
        or "Ожидание следующего цикла покупок", C.green)
end

local function stop()
    app.running, app.paused, app.armed = false, false, false
    app.generation = app.generation + 1
    plan = nil
    status("ОСТАНОВЛЕНО", "Новые действия выключены. Уже начатая поездка завершится в игре.", C.muted)
    note("Автофарм остановлен.")
    saveLog()
end
app.close = function()
    if app.closed then return end
    stop()
    app.closed = true
    for _, connection in ipairs(connections) do connection:Disconnect() end
    gui:Destroy()
end
connect(startButton.Activated, function()
    if app.running and not app.paused then
        app.paused = true
        app.armed = false
        app.generation = app.generation + 1
        status("ПАУЗА", "Новые действия не выполняются. Нажми «Продолжить».", C.amber)
        note("Пауза.")
    else
        if app.busy or app.connecting then status("ОЖИДАНИЕ", "Предыдущий вызов клиента ещё выполняется.", C.amber); refresh(); return end
        app.connecting = true
        local generation = app.generation
        status("ПОДКЛЮЧЕНИЕ", "Читаю данные активной карты.", C.blue)
        refresh()
        nextRootScan = 0
        local ok, value, reason = pcall(resolveContext)
        app.connecting = false
        if app.closed or app.generation ~= generation then return end
        if not ok then fail(value); refresh(); return end
        if value then adoptContext(value) end
        app.armed = true
        if value and context.client.mcBusy then manualCheck(); refresh(); return end
        app.running, app.paused = true, false
        app.generation = app.generation + 1
        if value then
            status("АВТОФАРМ РАБОТАЕТ", "Подключён к текущему городу. Выполняю выбранные действия.", C.green)
            note("Автофарм запущен: " .. context.city.CITY)
        else
            status("ЗАГРУЗКА КАРТЫ", reason, C.amber)
            note("Автофарм ожидает активную карту.")
        end
    end
    refresh()
end)
connect(stopButton.Activated, function() stop(); refresh() end)
connect(closeButton.Activated, app.close)
connect(copyButton.Activated, function()
    if type(setclipboard) == "function" then
        local ok, err = pcall(setclipboard, table.concat(app.log, "\n"))
        note(ok and "Журнал скопирован." or ("Ошибка копирования: " .. tostring(err)))
    else note("Журнал сохранён в " .. logName) end
    saveLog(); refresh()
end)

local viewport
local function place(x, y)
    local camera = workspace.CurrentCamera
    if not camera then return end
    local v, s = camera.ViewportSize, uiScale.Scale
    root.Position = UDim2.fromOffset(math.clamp(x, 8, math.max(8, v.X - W * s - 8)),
        math.clamp(y, 48, math.max(48, v.Y - (app.collapsed and HEAD or H) * s - 8)))
end
local function fit()
    local camera = workspace.CurrentCamera
    if not camera or viewport == camera.ViewportSize then return end
    viewport = camera.ViewportSize
    uiScale.Scale = math.max(0.25, math.min(1, (viewport.X - 16) / W, (viewport.Y - 64) / H))
    place(root.AbsolutePosition.X, root.AbsolutePosition.Y)
end
local dragging, pointer, anchor, panelAnchor
connect(handle.InputBegan, function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
    dragging, pointer = true, input
    anchor, panelAnchor = Vector2.new(input.Position.X, input.Position.Y), root.AbsolutePosition
end)
connect(UIS.InputChanged, function(input)
    if not dragging then return end
    if input == pointer or (pointer.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement) then
        local delta = Vector2.new(input.Position.X, input.Position.Y) - anchor
        place(panelAnchor.X + delta.X, panelAnchor.Y + delta.Y)
    end
end)
connect(UIS.InputEnded, function(input)
    if input == pointer or input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
end)
connect(UIS.WindowFocusReleased, function() dragging = false end)
connect(mini.Activated, function()
    app.collapsed = not app.collapsed
    body.Visible = not app.collapsed
    root.Size = UDim2.fromOffset(W, app.collapsed and HEAD or H)
    mini.Text = app.collapsed and "+" or "−"
    place(root.AbsolutePosition.X, root.AbsolutePosition.Y)
end)

-- Game RPCs do not count as player input for Roblox's idle timeout.
-- Send a complete right-click only on the idle event, away from game controls.
-- Permissions depend on the executor; expose failures instead of claiming success.
local lastIdleAttempt = -math.huge
connect(player.Idled, function()
    if app.closed or not app.running or app.paused or (context and context.client.mcBusy) then return end
    if not context or context.hud ~= pg:FindFirstChild("MetroHUD") then return end
    local now = os.clock()
    if now - lastIdleAttempt < 30 then return end
    lastIdleAttempt = now
    local ok, err = pcall(function()
        local virtualUser = game:GetService("VirtualUser")
        virtualUser:CaptureController()
        virtualUser:ClickButton2(Vector2.new(0, 0))
    end)
    if ok then
        app.idleError = nil
        app.idlePulses = app.idlePulses + 1
        note("Защита от простоя: отправлен сигнал активности (" .. app.idlePulses .. ").")
    else
        local message = tostring(err)
        if app.idleError ~= message then note("Защита от простоя недоступна в supQ: " .. message) end
        app.idleError = message
    end
    refresh()
end)

local nextTick, nextSave = 0, 0
connect(RunService.Heartbeat, function()
    if app.closed then return end
    local now = os.clock()
    if now < nextTick then return end
    nextTick = now + 0.25
    fit()
    local wordsOk, wordsError = pcall(fillVisibleWords)
    if not wordsOk and fillWarning ~= tostring(wordsError) then
        fillWarning = tostring(wordsError)
        app.rowStatus.words = "Ошибка автоввода · введи слова вручную"
        note("Автоввод: " .. fillWarning)
    end
    local popupOk, popupError = pcall(closeCompletionPopup)
    if not popupOk then
        app.rowStatus.windows = "Не удалось закрыть окно · подробности в журнале"
        note("Закрытие уведомления: " .. tostring(popupError))
    end
    refresh()
    if now >= nextSave then nextSave = now + 3; saveLog() end
    if not app.running or app.paused or app.busy then return end
    app.busy = true
    task.spawn(function()
        local ok, err = pcall(step)
        app.busy = false
        if not app.closed then
            if not ok then fail(err) end
            refresh()
        end
    end)
end)
note("Панель готова. Выбранные функции включаются кнопкой «Запустить».")
fit(); refresh()
