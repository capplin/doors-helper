-- DOORS helper (client-side). Top bar opens the menu (M also works).
-- V speed, T next door, G ESP, J dump names, End unload.

-- Names under "game" are UNVERIFIED: they come from background knowledge of
-- DOORS, not from a dump of your build. Press J and compare.
local CONFIG = {
    LoaderUrl = "https://raw.githubusercontent.com/capplin/doors-helper/main/doors.lua",
    SaveFile = "doors_helper.json",
    -- game
    RoomsFolder = "CurrentRooms",
    LatestRoomPath = { "GameData", "LatestRoom" },
    MainDoor = "Door",                       -- model in a room, and the part inside it
    DupeNames = { "DoorFake", "FakeDoor" },  -- the door itself or any ancestor
    Items = {
        Gold = { "GoldPile" },
        Locker = { "Wardrobe", "Locker_Large", "Rooms_Locker" },
    },
    Entities = {
        RushMoving = "Rush", AmbushMoving = "Ambush", Eyes = "Eyes",
        SeekMoving = "Seek", A60 = "A-60", A120 = "A-120",
    },
    -- limits
    MinSpeed = 16,
    MaxSpeed = 200,  -- the game is likely to pull you back well before this
    ScanSeconds = 1,
}

local BLUE = Color3.fromRGB(70, 160, 255)
local RED = Color3.fromRGB(255, 70, 70)
local GOLD = Color3.fromRGB(255, 205, 40)
local GREEN = Color3.fromRGB(80, 230, 140)
local BG = Color3.fromRGB(18, 18, 24)
local CARD = Color3.fromRGB(32, 32, 42)
local WHITE = Color3.fromRGB(240, 240, 245)

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local env = (getgenv and getgenv()) or _G
if env.DoorsHelperUnload then env.DoorsHelperUnload() end

-- saved options -------------------------------------------------------------
local settings = {
    speedOn = false, speed = 21, esp = true, doors = true,
    gold = true, lockers = true, entities = true, warnings = true,
}
local canSave = writefile ~= nil and readfile ~= nil and isfile ~= nil

local function loadSettings()
    if not canSave then return end
    local ok, data = pcall(function()
        if isfile(CONFIG.SaveFile) then
            return HttpService:JSONDecode(readfile(CONFIG.SaveFile))
        end
    end)
    if not ok or type(data) ~= "table" then return end
    for key, default in pairs(settings) do
        if type(data[key]) == type(default) then settings[key] = data[key] end
    end
    local speed = settings.speed
    if speed ~= speed then speed = 21 end
    settings.speed = math.clamp(speed, CONFIG.MinSpeed, CONFIG.MaxSpeed)
end

local function save()
    if not canSave then return end
    local ok, err = pcall(function()
        writefile(CONFIG.SaveFile, HttpService:JSONEncode(settings))
    end)
    if not ok then warn("[doors] save failed: " .. tostring(err)) end
end
loadSettings()

-- state ---------------------------------------------------------------------
local alive = true
local connections, adornments, entities = {}, {}, {}
local speedHumanoid, originalSpeed
local gui

local function connect(signal, fn)
    local c = signal:Connect(fn)
    table.insert(connections, c)
    return c
end

local function create(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do inst[k] = v end
    inst.Parent = parent
    return inst
end

local function round(inst, radius)
    create("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, inst)
end

gui = create("ScreenGui", { Name = "DoorsHelper", ResetOnSpawn = false, DisplayOrder = 100 })
gui.Parent = (gethui and gethui()) or player:WaitForChild("PlayerGui")

-- middle-of-screen alert ----------------------------------------------------
local banner = create("TextLabel", {
    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.36),
    Size = UDim2.fromOffset(420, 64), BackgroundColor3 = BG, BackgroundTransparency = 0.1,
    Font = Enum.Font.GothamBlack, TextSize = 26, TextColor3 = WHITE, Visible = false, ZIndex = 10,
}, gui)
round(banner, 12)
local bannerStroke = create("UIStroke", { Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, banner)
local bannerId = 0

local function alert(text, color, seconds)
    bannerId = bannerId + 1
    local id = bannerId
    banner.Text, bannerStroke.Color, banner.Visible = text, color or BLUE, true
    banner.Size = UDim2.fromOffset(340, 52)
    TweenService:Create(banner, TweenInfo.new(0.2, Enum.EasingStyle.Back), {
        Size = UDim2.fromOffset(420, 64),
    }):Play()
    task.delay(seconds or 3, function()
        if id == bannerId then banner.Visible = false end
    end)
end

-- highlighting --------------------------------------------------------------
local function removeAdornment(part)
    local a = adornments[part]
    if a then
        a.box:Destroy()
        a.tag:Destroy()
        adornments[part] = nil
    end
end

local function clearAdornments()
    for part in pairs(adornments) do removeAdornment(part) end
end

local function adorn(part, label, color)
    local a = adornments[part]
    if a then
        a.box.Color3, a.text.Text, a.text.TextColor3 = color, label, color
        return
    end
    local box = create("BoxHandleAdornment", {
        Adornee = part, Size = part.Size, Color3 = color,
        AlwaysOnTop = true, ZIndex = 5, Transparency = 0.65,
    }, part)
    local tag = create("BillboardGui", {
        Adornee = part, AlwaysOnTop = true, Size = UDim2.fromOffset(120, 22),
    }, part)
    local text = create("TextLabel", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold, TextSize = 14,
        Text = label, TextColor3 = color, TextStrokeTransparency = 0,
    }, tag)
    adornments[part] = { box = box, tag = tag, text = text }
end

local function basePartOf(inst)
    if inst:IsA("BasePart") then return inst end
    if inst:IsA("Model") and inst.PrimaryPart then return inst.PrimaryPart end
    return inst:FindFirstChildWhichIsA("BasePart", true)
end

local function contains(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end

local function isDupe(inst, room)
    local node = inst
    while node and node ~= room do
        if contains(CONFIG.DupeNames, node.Name) then return true end
        node = node.Parent
    end
    return false
end

-- A door model is the room's main door, a dupe, or any other model with "Door"
-- in its name that holds a part called "Door" (treated as a side door).
local function classifyDoor(model, room)
    local part = model:FindFirstChild(CONFIG.MainDoor)
    if isDupe(model, room) then
        return part or basePartOf(model), "DUPE DOOR", RED
    end
    if not part or not part:IsA("BasePart") then return nil end
    if model.Name == CONFIG.MainDoor and model.Parent == room then
        return part, "MAIN DOOR", BLUE
    end
    if string.find(model.Name, "Door") then
        return part, "SIDE DOOR", BLUE
    end
    return nil
end

local function scan()
    for part in pairs(adornments) do
        if not part:IsDescendantOf(workspace) then removeAdornment(part) end
    end
    if not settings.esp then return end

    if settings.entities then
        for model, label in pairs(entities) do
            if not model:IsDescendantOf(workspace) then
                entities[model] = nil
            else
                local part = basePartOf(model)
                if part then adorn(part, string.upper(label), RED) end
            end
        end
    end

    local rooms = workspace:FindFirstChild(CONFIG.RoomsFolder)
    if not rooms then return end
    for _, room in ipairs(rooms:GetChildren()) do
        for _, inst in ipairs(room:GetDescendants()) do
            if inst:IsA("Model") and settings.doors then
                local part, label, color = classifyDoor(inst, room)
                if part and part:IsA("BasePart") then adorn(part, label, color) end
            end
            if inst:IsA("Model") or inst:IsA("BasePart") then
                if settings.gold and contains(CONFIG.Items.Gold, inst.Name) then
                    local part = basePartOf(inst)
                    if part then adorn(part, "Gold", GOLD) end
                elseif settings.lockers and contains(CONFIG.Items.Locker, inst.Name) then
                    local part = basePartOf(inst)
                    if part then adorn(part, "Locker", GREEN) end
                end
            end
        end
    end
end

local function rebuild()
    clearAdornments()
    scan()
end

-- movement ------------------------------------------------------------------
local function restoreSpeed()
    if speedHumanoid and originalSpeed then speedHumanoid.WalkSpeed = originalSpeed end
    speedHumanoid, originalSpeed = nil, nil
end

connect(RunService.Heartbeat, function()
    if not settings.speedOn then return end
    local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end
    if humanoid ~= speedHumanoid then
        speedHumanoid, originalSpeed = humanoid, humanoid.WalkSpeed
    end
    humanoid.WalkSpeed = settings.speed
end)

local function nextDoorPart()
    local node = ReplicatedStorage
    for _, name in ipairs(CONFIG.LatestRoomPath) do
        node = node and node:FindFirstChild(name)
    end
    local rooms = workspace:FindFirstChild(CONFIG.RoomsFolder)
    if not node or not rooms then return nil end
    local room = rooms:FindFirstChild(tostring(node.Value))
    local door = room and room:FindFirstChild(CONFIG.MainDoor)
    local part = door and door:FindFirstChild(CONFIG.MainDoor)
    if part and part:IsA("BasePart") then return part end
end

-- Lands on the side of the door you are coming from, so you are not placed
-- behind a closed door. The server can still refuse a long jump.
local function teleport()
    local part = nextDoorPart()
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not part or not root then
        alert("Next door not found", RED, 2)
        return
    end
    local look = part.CFrame.LookVector
    local side = (root.Position - part.Position):Dot(look) >= 0 and 1 or -1
    local spot = part.Position + look * (3 * side)
    spot = Vector3.new(spot.X, part.Position.Y - part.Size.Y / 2 + 3, spot.Z)
    root.AssemblyLinearVelocity = Vector3.zero
    character:PivotTo(CFrame.lookAt(spot, Vector3.new(part.Position.X, spot.Y, part.Position.Z)))
end

-- entity spawns ---------------------------------------------------------------
connect(workspace.DescendantAdded, function(inst)
    local label = CONFIG.Entities[inst.Name]
    if not label or not inst:IsA("Model") or entities[inst] then return end
    entities[inst] = label
    if settings.warnings then alert(string.upper(label) .. " SPAWNED!", RED, 4) end
    task.defer(function()
        if alive then scan() end
    end)
end)

local function dump()
    local rooms = workspace:FindFirstChild(CONFIG.RoomsFolder)
    if not rooms then
        alert("Rooms folder not found", RED)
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
    alert(#lines .. " names printed (F9)", BLUE)
end

local function listCosmetics()
    local words = { "skin", "cosmetic", "buddy", "buddies", "customiz", "wardrobeitem" }
    local lines = {}

    local function matches(name)
        name = string.lower(name)
        for _, w in ipairs(words) do
            if string.find(name, w, 1, true) then return true end
        end
        return false
    end

    local function walk(inst, path, inside, depth)
        for _, child in ipairs(inst:GetChildren()) do
            local childPath = path .. "/" .. child.Name
            local hit = inside or matches(child.Name)
            if hit and #lines < 1500 then
                table.insert(lines, childPath .. "  [" .. child.ClassName .. "]")
            end
            if depth < 6 then walk(child, childPath, hit, depth + 1) end
        end
    end

    walk(ReplicatedStorage, "ReplicatedStorage", false, 1)
    walk(player, "Player", false, 1)

    table.insert(lines, "--- held tools ---")
    for _, holder in ipairs({ player.Character, player:FindFirstChild("Backpack") }) do
        for _, tool in ipairs(holder:GetChildren()) do
            if tool:IsA("Tool") then
                table.insert(lines, tool.Name)
                for _, part in ipairs(tool:GetDescendants()) do
                    table.insert(lines, "  " .. part.Name .. "  [" .. part.ClassName .. "]")
                end
            end
        end
    end

    local out = table.concat(lines, "\n")
    if writefile then writefile("doors_cosmetics.txt", out) end
    if setclipboard then setclipboard(out) end
    print(out)
    alert(#lines .. " cosmetic lines listed", BLUE)
end

local function unload()
    alive = false
    for _, c in ipairs(connections) do c:Disconnect() end
    restoreSpeed()
    clearAdornments()
    gui:Destroy()
    env.DoorsHelperUnload = nil
end
env.DoorsHelperUnload = unload

-- menu ------------------------------------------------------------------------
local pill = create("TextButton", {
    AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8),
    Size = UDim2.fromOffset(200, 30), BackgroundColor3 = BG, AutoButtonColor = false,
    Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = WHITE, Text = "DOORS helper  [M]",
}, gui)
round(pill, 15)
create("UIStroke", { Color = BLUE, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, pill)

local panel = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 44),
    Size = UDim2.fromOffset(380, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundColor3 = BG, BackgroundTransparency = 0.05, BorderSizePixel = 0, Visible = false,
}, gui)
round(panel, 12)
create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, panel)
create("UIPadding", {
    PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10),
    PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
}, panel)

local grid = create("Frame", {
    LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
}, panel)
create("UIGridLayout", {
    CellSize = UDim2.new(0.5, -4, 0, 34), CellPadding = UDim2.fromOffset(8, 8),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, grid)

local refreshers = {}
local function refresh()
    for _, fn in ipairs(refreshers) do fn() end
end

local function button(parent, order, text, fn)
    local b = create("TextButton", {
        LayoutOrder = order, Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = CARD,
        BorderSizePixel = 0, Font = Enum.Font.GothamMedium, TextSize = 13,
        TextColor3 = WHITE, Text = text,
    }, parent)
    round(b)
    connect(b.Activated, fn)
    return b
end

local function toggle(order, name, key)
    local b = button(grid, order, name, function()
        settings[key] = not settings[key]
        if key == "speedOn" and not settings.speedOn then restoreSpeed() end
        save()
        rebuild()
        refresh()
    end)
    table.insert(refreshers, function()
        local on = settings[key]
        b.Text = name .. (on and "  ●" or "  ○")
        b.BackgroundColor3 = on and Color3.fromRGB(40, 90, 150) or CARD
    end)
end

toggle(1, "Speed", "speedOn")
toggle(2, "ESP (all)", "esp")
toggle(3, "Door labels", "doors")
toggle(4, "Gold", "gold")
toggle(5, "Lockers", "lockers")
toggle(6, "Entity ESP", "entities")
toggle(7, "Spawn alerts", "warnings")
button(grid, 8, "Next door (T)", teleport)

local slider = create("TextButton", {
    LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = CARD,
    BorderSizePixel = 0, AutoButtonColor = false, Text = "",
}, panel)
round(slider)
local fill = create("Frame", { BackgroundColor3 = BLUE, BackgroundTransparency = 0.5, BorderSizePixel = 0 }, slider)
round(fill)
local sliderText = create("TextLabel", {
    Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = WHITE,
}, slider)
table.insert(refreshers, function()
    local span = CONFIG.MaxSpeed - CONFIG.MinSpeed
    fill.Size = UDim2.fromScale((settings.speed - CONFIG.MinSpeed) / span, 1)
    sliderText.Text = "Walk speed: " .. settings.speed
end)

local sliding = false
local function slideTo(x)
    if slider.AbsoluteSize.X <= 0 then return end
    local alpha = math.clamp((x - slider.AbsolutePosition.X) / slider.AbsoluteSize.X, 0, 1)
    settings.speed = math.floor(CONFIG.MinSpeed + alpha * (CONFIG.MaxSpeed - CONFIG.MinSpeed) + 0.5)
    refresh()
end

connect(slider.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        sliding = true
        slideTo(input.Position.X)
    end
end)
connect(UserInputService.InputChanged, function(input)
    if sliding and input.UserInputType == Enum.UserInputType.MouseMovement then
        slideTo(input.Position.X)
    end
end)
connect(UserInputService.InputEnded, function(input)
    if sliding and input.UserInputType == Enum.UserInputType.MouseButton1 then
        sliding = false
        save()
    end
end)

button(panel, 3, "Print model names (J)", dump)
button(panel, 4, "List cosmetics", listCosmetics)
button(panel, 5, "Unload (End)", unload)

-- A visible Modal button frees the mouse while the game keeps it locked.
local mouseFree = create("TextButton", {
    Modal = true, Visible = false, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 0),
}, gui)

local function toggleMenu()
    panel.Visible = not panel.Visible
    mouseFree.Visible = panel.Visible
end
connect(pill.Activated, toggleMenu)

connect(UserInputService.InputBegan, function(input, processed)
    if processed then return end
    local key = input.KeyCode
    if key == Enum.KeyCode.M then
        toggleMenu()
    elseif key == Enum.KeyCode.V then
        settings.speedOn = not settings.speedOn
        if not settings.speedOn then restoreSpeed() end
        save()
        refresh()
    elseif key == Enum.KeyCode.G then
        settings.esp = not settings.esp
        save()
        rebuild()
        refresh()
    elseif key == Enum.KeyCode.T then
        teleport()
    elseif key == Enum.KeyCode.J then
        dump()
    elseif key == Enum.KeyCode.End then
        unload()
    end
end)

-- reload after moving from the lobby into a run ------------------------------
local queue = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport)
if queue then
    local queued = false
    connect(player.OnTeleport, function()
        if queued then return end
        queued = true
        save()
        queue('loadstring(game:HttpGet("' .. CONFIG.LoaderUrl .. '"))()')
    end)
end

task.spawn(function()
    while alive do
        local ok, err = pcall(scan)
        if not ok then warn("[doors] scan failed: " .. tostring(err)) end
        task.wait(CONFIG.ScanSeconds)
    end
end)

refresh()
if not canSave then
    alert("Loaded, but options cannot be saved here", RED, 5)
elseif not queue then
    alert("Loaded, but auto-reload is not supported", RED, 5)
else
    alert("DOORS helper loaded", BLUE, 2)
end
