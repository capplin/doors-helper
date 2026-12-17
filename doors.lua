-- DOORS helper (client-side). RightShift menu, V speed, T next door, G ESP, J dump names, End unload.

-- Every name below is UNVERIFIED: it comes from background knowledge of DOORS,
-- not from a dump of your current game. Press J and compare before trusting it.
local CONFIG = {
    RoomsFolder = "CurrentRooms",                 -- child of workspace
    LatestRoomPath = { "GameData", "LatestRoom" },-- under ReplicatedStorage
    DoorModel = "Door",                           -- child of a room
    DoorPart = "Door",                            -- child of DoorModel
    Targets = {
        { label = "Door",   color = Color3.fromRGB(80, 200, 255), names = { "Door" } },
        { label = "Gold",   color = Color3.fromRGB(255, 205, 40), names = { "GoldPile" } },
        { label = "Locker", color = Color3.fromRGB(90, 255, 120), names = { "Wardrobe", "Locker_Large", "Rooms_Locker" } },
    },
    Entities = {
        RushMoving = "Rush", AmbushMoving = "Ambush", Eyes = "Eyes",
        SeekMoving = "Seek", A60 = "A-60", A120 = "A-120",
    },
    Speed = 21,       -- not tuned; lower it if the game pulls you back
    MinSpeed = 16,
    MaxSpeed = 30,    -- menu limit only, not a known safe value
    ScanSeconds = 1,
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.DoorsHelperUnload then env.DoorsHelperUnload() end

local connections, adornments = {}, {}
local espOn, speedOn, alive = true, false, true
local warnOn = true
local show = { Door = true, Gold = true, Locker = true }
local menu, refreshMenu
local originalSpeed, speedHumanoid

local function notify(text)
    print("[doors] " .. text)
    pcall(function()
        StarterGui:SetCore("SendNotification", { Title = "DOORS helper", Text = text, Duration = 4 })
    end)
end

local function connect(signal, fn)
    table.insert(connections, signal:Connect(fn))
end

local function basePartOf(inst)
    if inst:IsA("BasePart") then return inst end
    if inst:IsA("Model") and inst.PrimaryPart then return inst.PrimaryPart end
    return inst:FindFirstChildWhichIsA("BasePart", true)
end

local function removeAdornment(key)
    local a = adornments[key]
    if a then
        a.box:Destroy()
        a.gui:Destroy()
        adornments[key] = nil
    end
end

local function addAdornment(part, label, color)
    if adornments[part] then return end
    local box = Instance.new("BoxHandleAdornment")
    box.Adornee, box.Size, box.Color3 = part, part.Size, color
    box.AlwaysOnTop, box.ZIndex, box.Transparency = true, 5, 0.6
    box.Parent = part

    local gui = Instance.new("BillboardGui")
    gui.Adornee, gui.AlwaysOnTop = part, true
    gui.Size = UDim2.fromOffset(100, 20)
    local text = Instance.new("TextLabel")
    text.Size = UDim2.fromScale(1, 1)
    text.BackgroundTransparency = 1
    text.Text, text.TextColor3, text.TextStrokeTransparency = label, color, 0
    text.Parent = gui
    gui.Parent = part

    adornments[part] = { box = box, gui = gui }
end

local function targetFor(name)
    for _, t in ipairs(CONFIG.Targets) do
        for _, n in ipairs(t.names) do
            if n == name then return t end
        end
    end
end

local function scan()
    for part in pairs(adornments) do
        if not espOn or not part:IsDescendantOf(workspace) then removeAdornment(part) end
    end
    local rooms = workspace:FindFirstChild(CONFIG.RoomsFolder)
    if not espOn or not rooms then return end
    for _, inst in ipairs(rooms:GetDescendants()) do
        local t = targetFor(inst.Name)
        if t and show[t.label] and (inst:IsA("Model") or inst:IsA("BasePart")) then
            local part
            if inst.Name == CONFIG.DoorModel and inst:IsA("Model") then
                part = inst:FindFirstChild(CONFIG.DoorPart)
                if part and not part:IsA("BasePart") then part = nil end
            else
                part = basePartOf(inst)
            end
            if part then addAdornment(part, t.label, t.color) end
        end
    end
end

local function nextDoorPart()
    local node = ReplicatedStorage
    for _, name in ipairs(CONFIG.LatestRoomPath) do
        node = node and node:FindFirstChild(name)
    end
    local rooms = workspace:FindFirstChild(CONFIG.RoomsFolder)
    if not node or not rooms then return nil end
    local room = rooms:FindFirstChild(tostring(node.Value))
    local door = room and room:FindFirstChild(CONFIG.DoorModel)
    local part = door and door:FindFirstChild(CONFIG.DoorPart)
    if part and part:IsA("BasePart") then return part end
end

local function teleport()
    local part = nextDoorPart()
    local character = player.Character
    if not part or not character then
        notify("Next door not found. Press J and check the names.")
        return
    end
    character:PivotTo(part.CFrame * CFrame.new(0, 0, 3))
end

local function restoreSpeed()
    if speedHumanoid and originalSpeed then speedHumanoid.WalkSpeed = originalSpeed end
    speedHumanoid, originalSpeed = nil, nil
end

local function dump()
    local rooms = workspace:FindFirstChild(CONFIG.RoomsFolder)
    if not rooms then
        notify("Rooms folder not found: " .. CONFIG.RoomsFolder)
        return
    end
    local seen, lines = {}, {}
    for _, inst in ipairs(rooms:GetDescendants()) do
        if inst:IsA("Model") and not seen[inst.Name] then
            seen[inst.Name] = true
            table.insert(lines, inst.Name)
        end
    end
    table.sort(lines)
    local out = table.concat(lines, "\n")
    print(out)
    if setclipboard then setclipboard(out) end
    notify(#lines .. " model names printed to the console (F9)")
end

local warned = setmetatable({}, { __mode = "k" })
connect(workspace.DescendantAdded, function(inst)
    local label = CONFIG.Entities[inst.Name]
    if label and warnOn and not warned[inst] then
        warned[inst] = true
        notify(label .. " spawned!")
    end
end)

connect(RunService.Heartbeat, function()
    if not speedOn then return end
    local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end
    if humanoid ~= speedHumanoid then
        speedHumanoid, originalSpeed = humanoid, humanoid.WalkSpeed
    end
    humanoid.WalkSpeed = CONFIG.Speed
end)

local function unload()
    alive, espOn, speedOn = false, false, false
    for _, c in ipairs(connections) do c:Disconnect() end
    restoreSpeed()
    scan()
    if menu then menu:Destroy() end
    env.DoorsHelperUnload = nil
end
env.DoorsHelperUnload = unload

local function toggleSpeed()
    speedOn = not speedOn
    if not speedOn then restoreSpeed() end
    refreshMenu()
end

local function rebuildEsp()
    for part in pairs(adornments) do removeAdornment(part) end
    scan()
end

local function toggleEsp()
    espOn = not espOn
    rebuildEsp()
    refreshMenu()
end

local function create(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do inst[k] = v end
    inst.Parent = parent
    return inst
end

menu = create("ScreenGui", { Name = "DoorsHelper", ResetOnSpawn = false, DisplayOrder = 100 })
menu.Parent = (gethui and gethui()) or player:WaitForChild("PlayerGui")

local frame = create("Frame", {
    Position = UDim2.fromOffset(40, 120), Size = UDim2.fromOffset(220, 0),
    AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0,
    BackgroundColor3 = Color3.fromRGB(22, 22, 28),
}, menu)
create("UICorner", { CornerRadius = UDim.new(0, 8) }, frame)
create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, frame)
create("UIPadding", {
    PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6),
    PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6),
}, frame)

local order, refreshers = 0, {}
local function row(class, text)
    order = order + 1
    local r = create(class, {
        LayoutOrder = order, Size = UDim2.new(1, 0, 0, 28), BorderSizePixel = 0,
        BackgroundColor3 = Color3.fromRGB(40, 40, 50), TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamMedium, TextSize = 14, Text = text,
    }, frame)
    create("UICorner", { CornerRadius = UDim.new(0, 6) }, r)
    return r
end

local function button(text, fn)
    local b = row("TextButton", text)
    connect(b.Activated, fn)
    return b
end

local function toggle(name, get, fn)
    local b = button(name, fn)
    table.insert(refreshers, function()
        b.Text = name .. ": " .. (get() and "ON" or "OFF")
        b.BackgroundColor3 = get() and Color3.fromRGB(45, 110, 70) or Color3.fromRGB(40, 40, 50)
    end)
end

local title = row("TextLabel", "DOORS helper (RightShift)")
title.Active = true

toggle("Speed (V)", function() return speedOn end, toggleSpeed)
local speedLabel = row("TextLabel", "")
table.insert(refreshers, function() speedLabel.Text = "Speed value: " .. CONFIG.Speed end)
local function changeSpeed(delta)
    CONFIG.Speed = math.clamp(CONFIG.Speed + delta, CONFIG.MinSpeed, CONFIG.MaxSpeed)
    refreshMenu()
end
button("Speed +1", function() changeSpeed(1) end)
button("Speed -1", function() changeSpeed(-1) end)

toggle("All ESP (G)", function() return espOn end, toggleEsp)
for _, t in ipairs(CONFIG.Targets) do
    toggle(t.label .. " ESP", function() return show[t.label] end, function()
        show[t.label] = not show[t.label]
        rebuildEsp()
        refreshMenu()
    end)
end
toggle("Entity warnings", function() return warnOn end, function()
    warnOn = not warnOn
    refreshMenu()
end)
button("Next door (T)", teleport)
button("Print model names (J)", dump)
button("Unload (End)", unload)

-- A visible Modal button frees the mouse while DOORS keeps it locked in first person.
local mouseFree = create("TextButton", {
    Modal = true, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 0),
}, menu)

refreshMenu = function()
    for _, fn in ipairs(refreshers) do fn() end
end
refreshMenu()

local dragStart, frameStart
connect(title.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragStart, frameStart = input.Position, frame.Position
    end
end)
connect(UserInputService.InputChanged, function(input)
    if dragStart and input.UserInputType == Enum.UserInputType.MouseMovement then
        local d = input.Position - dragStart
        frame.Position = frameStart + UDim2.fromOffset(d.X, d.Y)
    end
end)
connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then dragStart = nil end
end)

connect(UserInputService.InputBegan, function(input, processed)
    local key = input.KeyCode
    if key == Enum.KeyCode.RightShift then
        frame.Visible = not frame.Visible
        mouseFree.Visible = frame.Visible
    elseif processed then
        return
    elseif key == Enum.KeyCode.V then
        toggleSpeed()
    elseif key == Enum.KeyCode.T then
        teleport()
    elseif key == Enum.KeyCode.G then
        toggleEsp()
    elseif key == Enum.KeyCode.J then
        dump()
    elseif key == Enum.KeyCode.End then
        unload()
        notify("Unloaded")
    end
end)

task.spawn(function()
    while alive do
        local ok, err = pcall(scan)
        if not ok then warn("[doors] scan failed: " .. tostring(err)) end
        task.wait(CONFIG.ScanSeconds)
    end
end)

notify("Loaded. RightShift shows or hides the menu.")
