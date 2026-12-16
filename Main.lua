local loadModule = ...
--[[
    ──◦ rwque ◦──
]]



--// Services //--
local Players = game:GetService("Players");
local RunService = game:GetService("RunService");
local UserInputService = game:GetService("UserInputService");
local ReplicatedStorage = game:GetService("ReplicatedStorage");
local VirtualInputManager = game:GetService("VirtualInputManager");

--// Constants //--
local Player = Players.LocalPlayer;
local Camera = workspace.CurrentCamera;
local IsMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled;

--// Liquidation Setup (replicado do Main.lua original) //--
_G.Liquidation = {
    Player = Player,
    Camera = Camera,
    IS_MOBILE = IsMobile,
    IS_DESKTOP = not IsMobile,
    Services = {
        Players = Players,
        RunService = RunService,
        UserInputService = UserInputService,
        ReplicatedStorage = ReplicatedStorage,
        VirtualInputManager = VirtualInputManager,
        Workspace = workspace,
        Lighting = game:GetService("Lighting"),
        TweenService = game:GetService("TweenService"),
    },
    States = {
        NoSlowdownEnabled = false,
        AutoParryEnabled = false,
        AutoParryV2Enabled = false,
        NoFallEnabled = false,
        NoHitboxEnabled = false,
        CrosshairEnabled = false,
        RainbowCrosshairEnabled = false,
        TwistSilentAimEnabled = false,
        FastVaultEnabled = false,
        GateToolEnabled = false,
        FakeParryEnabled = false,
        AutoVictoryEnabled = false,
        AutoVictoryV2Enabled = false,
        InstantHealRunning = false,
        SilentHealRunning = false,
        autoHealEnabled = false,
        SelfRecoveryEnabled = false,
        autoSkillEnabled = false,
        instantSkillEnabled = false,
        SpeedVaultEnabled = false,
        SpeedHackAttrEnabled = false,
        VaultDistanceEnabled = false,
        HealBoostEnabled = false,
        RepairBoostEnabled = false,
        BleedBoostEnabled = false,
        ParryCircleEnabled = false,
    },
    Connections = {},
    Modules = {},
};

_G.Liquidation.getCharacter = function()
    return Player.Character;
end;

_G.Liquidation.getHumanoid = function()
    local Char = Player.Character;
    return Char and Char:FindFirstChildOfClass("Humanoid");
end;

_G.Liquidation.getRootPart = function()
    local Char = Player.Character;
    return Char and Char:FindFirstChild("HumanoidRootPart");
end;

_G.Liquidation.SafeCallback = function(Callback, ...)
    if type(Callback) == "function" then
        local Ok, Err = pcall(Callback, ...);
        if not Ok then warn("[Liquidation] Callback error:", Err) end;
        return Ok;
    end;
    return false;
end;

_G.Liquidation.safeDisconnect = function(Conn)
    if Conn and typeof(Conn) == "RBXScriptConnection" then
        pcall(function() Conn:Disconnect() end);
    elseif type(Conn) == "thread" then
        pcall(function() task.cancel(Conn) end);
    end;
end;

local Liquidation = _G.Liquidation;

--// Action Keybinds //--
local ActionKeybinds = {};

Liquidation.Connections.ActionKeybinds = UserInputService.InputBegan:Connect(function(Input, GameProcessed)
    if GameProcessed then return end;
    if Input.UserInputType ~= Enum.UserInputType.Keyboard then return end;
    for _, Entry in ipairs(ActionKeybinds) do
        if Entry.Key and Input.KeyCode == Entry.Key then
            Entry.Action();
        end;
    end;
end);

local function RegisterActionKeybind(Action)
    local Entry = {Key = nil, Action = Action};
    table.insert(ActionKeybinds, Entry);
    return function(Key) Entry.Key = Key; end;
end;

--// LiquidationLib //--
local LiquidationLib = loadModule("UI");

local Window = LiquidationLib:CreateWindow({
    Title = `Liquidation`,
    Subtitle = `Survivor`,
    KeyBind = Enum.KeyCode.RightControl,
});

--// Survivor Module //--
LiquidationLib:RegisterUnloadCallback(function()
    for _, module in pairs(Liquidation.Modules) do
        if type(module.Cleanup) == "function" then pcall(module.Cleanup) end
    end
    for _, connection in pairs(Liquidation.Connections) do Liquidation.safeDisconnect(connection) end
end)
Liquidation.Connections.Camera = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    Liquidation.Camera = workspace.CurrentCamera
end)

local restores = {}
local function fixNetMotion()
    local folder = ReplicatedStorage:FindFirstChild("Modules")
    local object = folder and folder:FindFirstChild("NetMotion")
    if not object or type(getfenv) ~= "function" or type(setfenv) ~= "function" then return end
    local ok, module = pcall(require, object)
    if not ok or type(module) ~= "table" or type(module.push) ~= "function" then return end
    local push = module.push
    local success, original = pcall(getfenv, push)
    if not success or type(original) ~= "table" then return end
    local nativeMath = original.math or math
    local scopedMath = setmetatable({clamp = function(value, low, high)
        if type(low) == "number" and type(high) == "number" and high < low then high = low end
        return nativeMath.clamp(value, low, high)
    end}, {__index = nativeMath})
    local scope = setmetatable({math = scopedMath}, {__index = original})
    if pcall(setfenv, push, scope) then
        restores[#restores + 1] = function()
            if getfenv(push) == scope then setfenv(push, original) end
        end
    end
end
fixNetMotion()
LiquidationLib:RegisterUnloadCallback(function()
    for index = #restores, 1, -1 do pcall(restores[index]) end
end)
local Motion = {Requests = {}, PauseUntil = 0, Fly = false, NextAttack = 0}
Liquidation.Motion = Motion
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < math.huge end
function Motion:IsBlocked(character)
    if not character then return true end
    for _, name in ipairs({"Immobile", "IsStunned", "IsCarried", "IsCarrying", "IsHooked", "IsTrapped"}) do
        if character:GetAttribute(name) == true then return true end
    end
    local action = character:FindFirstChild("CheckInterractable")
    return action and action:GetAttribute("action") == true or false
end
function Motion:Bind()
    local character = Player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if self.Character ~= character or self.Humanoid ~= humanoid then
        self.Character, self.Humanoid = character, humanoid
        self.Baseline = humanoid and humanoid.WalkSpeed or 16
        self.LastApplied, self.CorrectionCap, self.Goal = nil, nil, nil
    end
    return character, humanoid
end
function Motion:BaseSpeed(character, humanoid)
    local speed = character and character:GetAttribute("Speed")
    local boost = character and character:GetAttribute("speedboost")
    if not finite(speed) or speed <= 0 then speed = self.Baseline or 16 end
    if not finite(boost) or boost <= 0 then boost = 1 end
    return math.max(1, speed * boost)
end
function Motion:SafeSpeed(requested, character)
    local allowed = character and character:GetAttribute("AC_AllowedSpeed")
    if finite(allowed) and allowed >= 0 then requested = math.min(requested, allowed) end
    if finite(self.CorrectionCap) then requested = math.min(requested, self.CorrectionCap) end
    return math.clamp(requested, 0, 250)
end
function Motion:Set(name, request) self.Requests[name] = request end
function Motion:Remove(name) self.Requests[name] = nil end
function Motion:Restore()
    local humanoid = self.Humanoid
    if humanoid and humanoid.Parent and self.LastApplied and math.abs(humanoid.WalkSpeed - self.LastApplied) < 0.05 then
        humanoid.WalkSpeed = self.Baseline or 16
    end
    self.LastApplied = nil
end
Liquidation.Connections.Motion = RunService.Heartbeat:Connect(function(dt)
    local character, humanoid = Motion:Bind()
    if not character or not humanoid or humanoid.Health <= 0 then return end
    local role = Player.Team and Player.Team.Name:lower() or ""
    local base, goal, active = Motion:BaseSpeed(character, humanoid), 0, false
    for _, request in pairs(Motion.Requests) do
        if not request.Role or role:find(request.Role, 1, true) then
            active = true
            goal = math.max(goal, request.Speed or base * (request.Multiplier or 1), request.Floor or 0)
        end
    end
    if not active then Motion:Restore(); return end
    if Motion.Fly or os.clock() < Motion.PauseUntil or Motion:IsBlocked(character) then Motion.LastApplied = nil; return end
    goal = Motion:SafeSpeed(goal, character)
    Motion.Goal, Motion.LastMovedAt = goal, os.clock()
    local value = humanoid.WalkSpeed + (goal - humanoid.WalkSpeed) * (1 - math.exp(-12 * math.min(dt, 0.1)))
    if math.abs(value - goal) < 0.05 then value = goal end
    humanoid.WalkSpeed, Motion.LastApplied = value, value
end)
local TeleportGuard = {Enabled = true, Character = Player.Character, Born = os.clock(), Hooked = {}, Records = {}, NextScan = 0}
Liquidation.TeleportGuard = TeleportGuard
function TeleportGuard:ShouldBlock(frame, character)
    if not self.Enabled or character ~= Player.Character or typeof(frame) ~= "CFrame" then return false end
    if self.Character ~= character then self.Character, self.Born = character, os.clock(); return false end
    if not character or os.clock() - self.Born < 2 or Motion:IsBlocked(character) then return false end
    local role = Player.Team and Player.Team.Name:lower() or ""
    if role:find("spectator", 1, true) or role == "" then return false end
    local active = Motion.Fly
    for _, request in pairs(Motion.Requests) do
        if not request.Role or role:find(request.Role, 1, true) then active = true; break end
    end
    if not active then return false end
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then return false end
    local distance = (root.Position - frame.Position).Magnitude
    return finite(distance) and distance > 0.05 and distance <= 128
end
local teleport = ReplicatedStorage:FindFirstChild("Remotes") and ReplicatedStorage.Remotes:FindFirstChild("Teleport")
if teleport and teleport:IsA("RemoteEvent") then
    Liquidation.Connections.MotionCorrection = teleport.OnClientEvent:Connect(function(frame, character)
        if TeleportGuard:ShouldBlock(frame, character) then return end
        if character ~= Player.Character or typeof(frame) ~= "CFrame" then return end
        local root = character:FindFirstChild("HumanoidRootPart")
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not root or not humanoid then return end
        local distance = (root.Position - frame.Position).Magnitude
        if distance > 2 and distance < 32 and (Motion.Fly or Motion.LastMovedAt and os.clock() - Motion.LastMovedAt < 0.5) then
            local baseline = Motion:BaseSpeed(character, humanoid)
            Motion.CorrectionCap = math.max(baseline, (Motion.Goal or humanoid.WalkSpeed) * 0.75)
            Motion.FlyScale = math.max(0.15, (Motion.FlyScale or 1) * 0.65)
        end
        Motion.PauseUntil = os.clock() + 0.75
        Motion.LastApplied = nil
    end)
end
if teleport and teleport:IsA("RemoteEvent") then
    local signal = teleport.OnClientEvent
    local wrapClosure = newcclosure or function(callback) return callback end
    local function filtered(callback)
        return function(...)
            if TeleportGuard:ShouldBlock(...) then return end
            return callback(...)
        end
    end
    local proxy = {}
    function proxy:Connect(callback) return signal:Connect(filtered(callback)) end
    function proxy:ConnectParallel(callback) return signal:ConnectParallel(filtered(callback)) end
    function proxy:Once(callback) return signal:Once(filtered(callback)) end
    function proxy:Wait()
        while true do
            local args = table.pack(signal:Wait())
            if not TeleportGuard:ShouldBlock(table.unpack(args, 1, args.n)) then return table.unpack(args, 1, args.n) end
        end
    end
    if type(hookmetamethod) == "function" then
        local originalIndex
        local wrappedIndex = wrapClosure(function(object, key)
            if object == teleport and key == "OnClientEvent" then return proxy end
            return originalIndex(object, key)
        end)
        local ok, original = pcall(hookmetamethod, game, "__index", wrappedIndex)
        if ok and type(original) == "function" then
            originalIndex = original
            restores[#restores + 1] = function()
                if type(getrawmetatable) == "function" then
                    local mt = getrawmetatable(game)
                    if mt and mt.__index == wrappedIndex then hookmetamethod(game, "__index", originalIndex) end
                end
            end
        end
    end
    function TeleportGuard:Scan()
        if type(getconnections) ~= "function" or type(hookfunction) ~= "function" then return end
        local ok, connections = pcall(getconnections, signal)
        if not ok or type(connections) ~= "table" then return end
        for _, connection in ipairs(connections) do
            local readable, callback = pcall(function() return connection.Function end)
            if readable and type(callback) == "function" and not self.Hooked[callback] then
                local original
                local wrapped = wrapClosure(function(...)
                    if TeleportGuard:ShouldBlock(...) then return end
                    return original(...)
                end)
                local hooked, previous = pcall(hookfunction, callback, wrapped)
                if hooked and type(previous) == "function" then
                    original = previous
                    self.Hooked[callback] = true
                    self.Records[#self.Records + 1] = {Function = callback, Original = previous}
                end
            end
        end
    end
    TeleportGuard:Scan()
    Liquidation.Connections.TeleportGuard = RunService.Heartbeat:Connect(function()
        if os.clock() >= TeleportGuard.NextScan then
            TeleportGuard.NextScan = os.clock() + 2
            TeleportGuard:Scan()
        end
    end)
    LiquidationLib:RegisterUnloadCallback(function()
        TeleportGuard.Enabled = false
        for index = #TeleportGuard.Records, 1, -1 do
            local item = TeleportGuard.Records[index]
            pcall(hookfunction, item.Function, item.Original)
        end
        table.clear(TeleportGuard.Records)
    end)
end

LiquidationLib:RegisterUnloadCallback(function() Motion:Restore(); table.clear(Motion.Requests) end)
local cachedAttack, cachedAttackCharacter, nextAttackSearch
local function upvalues(fn)
    local read = getupvalues or debug and debug.getupvalues
    if type(read) ~= "function" then return {} end
    local ok, values = pcall(read, fn)
    return ok and type(values) == "table" and values or {}
end
local function findAttack()
    if cachedAttack and cachedAttackCharacter == Player.Character then return cachedAttack end
    if os.clock() < (nextAttackSearch or 0) then return end
    nextAttackSearch = os.clock() + 1
    if type(getconnections) ~= "function" then return end
    local signals = {UserInputService.InputBegan}
    local gui = Player:FindFirstChildOfClass("PlayerGui")
    if gui then
        for _, button in ipairs(gui:GetDescendants()) do
            if button:IsA("GuiButton") and button.Name:lower() == "attack" then signals[#signals + 1] = button.MouseButton1Down end
        end
    end
    for _, signal in ipairs(signals) do
        local ok, connections = pcall(getconnections, signal)
        if ok and type(connections) == "table" then
            for _, connection in ipairs(connections) do
                local success, callback = pcall(function() return connection.Function end)
                if success and type(callback) == "function" then
                    for _, candidate in pairs(upvalues(callback)) do
                        if type(candidate) == "function" then
                            local context
                            for _, value in pairs(upvalues(candidate)) do
                                if type(value) == "table" and rawget(value, "character") == Player.Character
                                    and type(rawget(value, "state")) == "table" and type(rawget(value, "remotes")) == "table"
                                    and type(rawget(value, "canStartAction")) == "function" then context = value; break end
                            end
                            local attackState = false
                            if context then
                                for _, value in pairs(upvalues(candidate)) do
                                    if value == context.state and type(rawget(value, "holdingAttack")) == "boolean"
                                        and type(rawget(value, "attackTriggered")) == "boolean" then attackState = true; break end
                                end
                            end
                            if context and attackState then
                                cachedAttack, cachedAttackCharacter = {Handler = candidate, Context = context}, Player.Character
                                return cachedAttack
                            end
                        end
                    end
                end
            end
        end
    end
end
function Liquidation.NativeAttack()
    if os.clock() < Motion.NextAttack or UserInputService:GetFocusedTextBox() then return false end
    local attack = findAttack()
    if not attack then return false end
    local context, character = attack.Context, Player.Character
    if context.character ~= character or Motion:IsBlocked(character) then return false end
    if context.isAttackLocked and context.isAttackLocked() or not context.canStartAction() then return false end
    local ok = pcall(attack.Handler, Enum.UserInputState.Begin, nil)
    if not ok or not context.state.holdingAttack then return false end
    Motion.NextAttack = os.clock() + 0.6
    task.delay(0.04, function()
        if context.character == Player.Character then pcall(attack.Handler, Enum.UserInputState.End, nil) end
    end)
    return true
end

local SurvivorModule = loadModule("Survivor");
Liquidation.Modules.Survivor = SurvivorModule

--// Killer Module //--
local KillerModule = loadModule("Killer");
Liquidation.Modules.Killer = KillerModule

--// Movement Module //--
local MovementModule = loadModule("Movement");
Liquidation.Modules.Movement = MovementModule

--// Fun Module //--
local FunModule = loadModule("Fun");
Liquidation.Modules.Fun = FunModule

--// Visual Module //--
local VisualModule = loadModule("Visual");
Liquidation.Modules.Visual = VisualModule
local ExpansionModule = loadModule("Expansion")
Liquidation.Modules.Expansion = ExpansionModule

--// ═══════════════════════════════ //--
--//        SURVIVOR TAB            //--
--// ═══════════════════════════════ //--

local SurvivorTab = Window:CreateTab({
    Name = `Survivor`,
    Icon = `user`,
});

--// ── Combat ── //--
local CombatGroup = SurvivorTab:CreateGroup({
    Name = `Combat`,
    Icon = `crosshair`,
    Column = `Left`,
});

CombatGroup:CreateToggle({
    Name = 'Veil Spear Trajectory',
    Default = false,
    Description = 'Shows a normal-throw aim estimate, then the replicated launch trajectory. Charge is not estimated.',
    Callback = function(value)VisualModule.VeilSpear.SetEnabled(value)end,
});

CombatGroup:CreateSeparator({Text = `Other`});

CombatGroup:CreateToggle({
    Name = `Fake Parry`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.FakeParry.Enable() else SurvivorModule.FakeParry.Disable() end;
    end,
});

CombatGroup:CreateToggle({
    Name = `Twist Silent Aim`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.TwistSilentAim.Enable() else SurvivorModule.TwistSilentAim.Disable() end;
    end,
});

--// ── Movement ── //--
local MovementGroup = SurvivorTab:CreateGroup({
    Name = `Movement`,
    Icon = `move`,
    Column = `Left`,
});

local InvisibilityToggle
InvisibilityToggle = MovementGroup:CreateToggle({
    Name = `Invisibility (Test)`,
    Default = false,
    Callback = function(value)
        if value then SurvivorModule.Invisibility.Enable() else SurvivorModule.Invisibility.Disable() end
    end,
});
SurvivorModule.Invisibility.OnChanged = function(value)
    if InvisibilityToggle and InvisibilityToggle.Value ~= value then InvisibilityToggle:Set(value) end
end

MovementGroup:CreateToggle({
    Name = `No Slowdown`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.NoSlowdown.Enable() else SurvivorModule.NoSlowdown.Disable() end;
    end,
});

MovementGroup:CreateToggle({
    Name = `Fast Vault`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.FastVault.Enable() else SurvivorModule.FastVault.Disable() end;
    end,
});

MovementGroup:CreateToggle({
    Name = `No Fall`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.NoFall.Enable() else SurvivorModule.NoFall.Disable() end;
    end,
});

MovementGroup:CreateToggle({
    Name = `No Hitbox`,
    Default = false,
    Callback = function(Value)
        Liquidation.States.NoHitboxEnabled = Value;
        if Value then SurvivorModule.NoHitbox.Enable() else SurvivorModule.NoHitbox.Disable() end;
    end,
});

--// ── Visual ── //--
local VisualGroup = SurvivorTab:CreateGroup({
    Name = `Visual`,
    Icon = `eye`,
    Column = `Left`,
});

VisualGroup:CreateToggle({
    Name = `Crosshair`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.Crosshair.Enable() else SurvivorModule.Crosshair.Disable() end;
    end,
});

VisualGroup:CreateCombobox({
    Name = `Crosshair Type`,
    Options = {`crosshair`, `dot`, `circle`},
    Default = {`crosshair`},
    SingleSelect = true,
    Callback = function(Value)
        if Value then SurvivorModule.Crosshair.SetType(Value) end;
    end,
});

VisualGroup:CreateToggle({
    Name = `Rainbow Crosshair`,
    Default = false,
    Callback = function(Value)
        SurvivorModule.Crosshair.ToggleRainbow(Value);
    end,
});

--// ── Victory ── //--
local VictoryGroup = SurvivorTab:CreateGroup({
    Name = `Victory`,
    Icon = `trophy`,
    Column = `Right`,
});

VictoryGroup:CreateToggle({
    Name = `Auto Victory`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.AutoVictory.Enable() else SurvivorModule.AutoVictory.Disable() end;
    end,
});

VictoryGroup:CreateToggle({
    Name = `Auto Victory V2`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.AutoVictoryV2.Enable() else SurvivorModule.AutoVictoryV2.Disable() end;
    end,
});

VictoryGroup:CreateToggle({
    Name = `Gate Tool`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.GateTool.Enable() else SurvivorModule.GateTool.Disable() end;
    end,
});

--// ── Healing ── //--
local HealingGroup = SurvivorTab:CreateGroup({
    Name = `Healing`,
    Icon = `heart`,
    Column = `Right`,
});

HealingGroup:CreateToggle({
    Name = `God Mode`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.Gamemode.Enable() else SurvivorModule.Gamemode.Disable() end;
    end,
});

HealingGroup:CreateToggle({
    Name = `Instant Heal`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.StartInstantHeal() else SurvivorModule.StopInstantHeal() end;
    end,
});

HealingGroup:CreateToggle({
    Name = `Silent Heal`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.StartSilentHeal() else SurvivorModule.StopSilentHeal() end;
    end,
});

HealingGroup:CreateToggle({
    Name = `No fall skillcheck (heal surv)`,
    Default = false,
    Callback = function(value)
        if value then
            assert(SurvivorModule.NoFallSkillcheck.Enable(), `No fall skillcheck is unavailable`)
        else
            SurvivorModule.NoFallSkillcheck.Disable()
        end
    end,
});

local RecoveryToggle
RecoveryToggle = HealingGroup:CreateToggle({
    Name = `Self Recovery (Experimental)`,
    Description = `Uses native recovery while downed and stationary`,
    Default = false,
    Callback = function(value)
        if value then
            if not SurvivorModule.SelfRecovery.Enable() and RecoveryToggle then RecoveryToggle:Set(false) end
        else SurvivorModule.SelfRecovery.Disable() end
    end,
})
local RecoveryStatus = HealingGroup:CreateLabel({Text = `Recovery: OFF`})
SurvivorModule.SelfRecovery.OnStatusChanged = function(value) RecoveryStatus:SetDesc("Recovery: " .. value) end
SurvivorModule.SelfRecovery.OnChanged = function(value)
    if RecoveryToggle and RecoveryToggle.Value ~= value then RecoveryToggle:Set(value) end
end

--// ── Generators ── //--
local GeneratorGroup = SurvivorTab:CreateGroup({
    Name = `Generators`,
    Icon = `cpu`,
    Column = `Right`,
});

local PerfectSkillToggle, InstantSkillToggle
local function SyncSkillToggles()
    local perfect = SurvivorModule.AutoPerfectSkill.IsEnabled()
    local instant = SurvivorModule.InstantSkillCheck.IsEnabled()
    if PerfectSkillToggle and PerfectSkillToggle.Value ~= perfect then PerfectSkillToggle:Set(perfect) end
    if InstantSkillToggle and InstantSkillToggle.Value ~= instant then InstantSkillToggle:Set(instant) end
end
SurvivorModule.AutoPerfectSkill.OnChanged = SyncSkillToggles
SurvivorModule.InstantSkillCheck.OnChanged = SyncSkillToggles
PerfectSkillToggle = GeneratorGroup:CreateToggle({
    Name = `Auto Perfect Skill`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.AutoPerfectSkill.Enable() else SurvivorModule.AutoPerfectSkill.Disable() end
        SyncSkillToggles()
    end,
})
InstantSkillToggle = GeneratorGroup:CreateToggle({
    Name = `Instant Skill Check`,
    Description = `Instant perfect checks for generators`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.InstantSkillCheck.Enable() else SurvivorModule.InstantSkillCheck.Disable() end
        SyncSkillToggles()
    end,
})

--// ── Attributes ── //--
local AttrGroup = SurvivorTab:CreateGroup({
    Name = `Attributes`,
    Icon = `sliders`,
    Column = `Right`,
});

AttrGroup:CreateSeparator({Text = `Speed`});

AttrGroup:CreateToggle({
    Name = `Speed Vault`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.SpeedVault.Enable() else SurvivorModule.SpeedVault.Disable() end;
    end,
});

AttrGroup:CreateSlider({
    Name = `Vault Speed`,
    Min = 1,
    Max = 10,
    Default = 1,
    Rounding = 1,
    Suffix = `x`,
    Callback = function(Value)
        SurvivorModule.SpeedVault.SetValue(Value);
    end,
});

AttrGroup:CreateToggle({
    Name = `Speed Hack`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.SpeedHackAttr.Enable() else SurvivorModule.SpeedHackAttr.Disable() end;
    end,
});

AttrGroup:CreateSlider({
    Name = `Speed Boost`,
    Min = 1,
    Max = 3,
    Default = 1,
    Rounding = 1,
    Suffix = `x`,
    Callback = function(Value)
        SurvivorModule.SpeedHackAttr.SetValue(Value);
    end,
});

AttrGroup:CreateSeparator({Text = `Vault`});

AttrGroup:CreateToggle({
    Name = `Vault Distance`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.VaultDistance.Enable() else SurvivorModule.VaultDistance.Disable() end;
    end,
});

AttrGroup:CreateSlider({
    Name = `Vault Fire Count`,
    Min = 5,
    Max = 30,
    Default = 5,
    Suffix = ``,
    Callback = function(Value)
        SurvivorModule.VaultDistance.SetValue(Value);
    end,
});

AttrGroup:CreateSeparator({Text = `Healing`});

AttrGroup:CreateToggle({
    Name = `Heal Boost`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.HealBoost.Enable() else SurvivorModule.HealBoost.Disable() end;
    end,
});

AttrGroup:CreateSlider({
    Name = `Heal Boost Value`,
    Min = 1,
    Max = 10,
    Default = 1,
    Rounding = 1,
    Suffix = `x`,
    Callback = function(Value)
        SurvivorModule.HealBoost.SetValue(Value);
    end,
});

AttrGroup:CreateToggle({
    Name = `Repair Boost`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.RepairBoost.Enable() else SurvivorModule.RepairBoost.Disable() end;
    end,
});

AttrGroup:CreateSlider({
    Name = `Repair Boost Value`,
    Min = 0,
    Max = 10,
    Default = 0,
    Rounding = 1,
    Suffix = `x`,
    Callback = function(Value)
        SurvivorModule.RepairBoost.SetValue(Value);
    end,
});

AttrGroup:CreateSeparator({Text = `Bleed`});

AttrGroup:CreateToggle({
    Name = `Bleed Boost`,
    Default = false,
    Callback = function(Value)
        if Value then SurvivorModule.BleedBoost.Enable() else SurvivorModule.BleedBoost.Disable() end;
    end,
});

AttrGroup:CreateSlider({
    Name = `Bleed Boost Value`,
    Min = 0,
    Max = 1,
    Default = 0,
    Rounding = 2,
    Suffix = ``,
    Callback = function(Value)
        SurvivorModule.BleedBoost.SetValue(Value);
    end,
});

--// ═══════════════════════════════ //--
--//         KILLER TAB             //--
--// ═══════════════════════════════ //--

local KillerTab = Window:CreateTab({
    Name = `Killer`,
    Icon = `skull`,
});

--// Combat //--
local KillerCombatGroup = KillerTab:CreateGroup({
    Name = `Combat`,
    Icon = `sword`,
    Column = `Left`,
});

KillerCombatGroup:CreateToggle({
    Name = `Double Tap`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.DoubleTap.Enable() else KillerModule.DoubleTap.Disable() end;
    end,
});

KillerCombatGroup:CreateToggle({
    Name = `Hitbox Expand`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.Hitbox.Enable() else KillerModule.Hitbox.Disable() end;
    end,
});

KillerCombatGroup:CreateSlider({
    Name = `Hitbox Size`,
    Min = 20,
    Max = 500,
    Default = 20,
    Callback = function(Value)
        KillerModule.Hitbox.SetSize(Value);
    end,
});

KillerCombatGroup:CreateToggle({
    Name = `No Pallet Stun`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.NoPalletStun.Enable() else KillerModule.NoPalletStun.Disable() end;
    end,
});

KillerCombatGroup:CreateToggle({
    Name = `Anti Blind`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.AntiBlind.Enable() else KillerModule.AntiBlind.Disable() end;
    end,
});

--// Movement //--
local KillerMovementGroup = KillerTab:CreateGroup({
    Name = `Movement`,
    Icon = `move`,
    Column = `Left`,
});

KillerMovementGroup:CreateToggle({
    Name = `No Slowdown`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.NoSlowdown.Enable() else KillerModule.NoSlowdown.Disable() end;
    end,
});

KillerMovementGroup:CreateToggle({
    Name = `Third Person`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.ThirdPerson.Enable() else KillerModule.ThirdPerson.Disable() end;
    end,
});

--// Veil (Spear) //--
local KillerVeilGroup = KillerTab:CreateGroup({
    Name = `Veil`,
    Icon = `crosshair`,
    Column = `Left`,
});

KillerVeilGroup:CreateToggle({
    Name = `Spear Crosshair`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.SpearCrosshair.Enable() else KillerModule.SpearCrosshair.Disable() end;
    end,
});

KillerVeilGroup:CreateToggle({
    Name = `Spear Silent Aim`,
    Description = "Guides thrown spears toward nearby survivors without moving your camera.",
    Default = false,
    Callback = function(Value)
        if Value then assert(KillerModule.SpearAimBot.Enable(), "Spear Silent Aim is unavailable in this executor") else KillerModule.SpearAimBot.Disable() end;
    end,
});

--// Victory //--
local KillerVictoryGroup = KillerTab:CreateGroup({
    Name = `Victory`,
    Icon = `trophy`,
    Column = `Right`,
});

KillerVictoryGroup:CreateToggle({
    Name = `Beat Game (Killer)`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.BeatGameKiller.Enable() else KillerModule.BeatGameKiller.Disable() end;
    end,
});

--// Map //--
local KillerMapGroup = KillerTab:CreateGroup({
    Name = `Map`,
    Icon = `map`,
    Column = `Right`,
});

KillerMapGroup:CreateToggle({
    Name = `Destroy All Pallets`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.DestroyPallets.Enable() else KillerModule.DestroyPallets.Disable() end;
    end,
});

KillerMapGroup:CreateToggle({
    Name = `Break Generator`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.BreakGenerator.Enable() else KillerModule.BreakGenerator.Disable() end;
    end,
});

--// Masked //--
local KillerMaskedGroup = KillerTab:CreateGroup({
    Name = `Masked`,
    Icon = `layers`,
    Column = `Right`,
});

KillerMaskedGroup:CreateToggle({
    Name = `Use Fake Saw`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.UseFakeSaw.Enable() else KillerModule.UseFakeSaw.Disable() end;
    end,
});

KillerMaskedGroup:CreateToggle({
    Name = `Abysswalker Corrupt`,
    Default = false,
    Callback = function(Value)
        if Value then KillerModule.AbysswalkerCorrupt.Enable() else KillerModule.AbysswalkerCorrupt.Disable() end;
    end,
});

--// Mask Powers //--
local MaskPowersGroup = KillerTab:CreateGroup({
    Name = `Mask Powers`,
    Icon = `cpu`,
    Column = `Right`,
});

MaskPowersGroup:CreateLabel({
    Text = "Alex = Chainsaw\nTony = Fists\nBrandon = Speed\nJake = Long lunge\nRichter = Stealth\nGraham = Faster vaults\nRichard = Default mask",
});

local MaskPowersCombobox
MaskPowersCombobox = MaskPowersGroup:CreateCombobox({
    Name = `Activate Power`,
    Options = {`Alex`, `Tony`, `Brandon`, `Jake`, `Richter`, `Graham`, `Richard`},
    Default = {},
    SingleSelect = true,
    Callback = function(Value)
        if not Value then return end;
        KillerModule.ActivateMaskPower(Value);
        task.delay(0.1, function()
            MaskPowersCombobox:Set({});
        end);
    end,
});

--// ═══════════════════════════════ //--
--//        MOVEMENT TAB            //--
--// ═══════════════════════════════ //--

local MovementTab = Window:CreateTab({
    Name = `Movement`,
    Icon = `move`,
});

--// Speed //--
local SpeedGroup = MovementTab:CreateGroup({
    Name = `Speed`,
    Icon = `zap`,
    Column = `Left`,
});

SpeedGroup:CreateToggle({
    Name = `Walk Speed`,
    Default = false,
    Callback = function(Value)
        if Value then MovementModule.WalkSpeed.Enable() else MovementModule.WalkSpeed.Disable() end;
    end,
});

SpeedGroup:CreateSlider({
    Name = `Walk Speed Value`,
    Min = 16,
    Max = 500,
    Default = 50,
    Callback = function(Value)
        MovementModule.WalkSpeed.SetSpeed(Value);
    end,
});

--// Fly //--
local FlyGroup = MovementTab:CreateGroup({
    Name = `Fly`,
    Icon = `plane`,
    Column = `Left`,
});

FlyGroup:CreateToggle({
    Name = `Fly`,
    Default = false,
    Callback = function(Value)
        if Value then MovementModule.Fly.Enable() else MovementModule.Fly.Disable() end;
    end,
});

FlyGroup:CreateSlider({
    Name = `Fly Speed`,
    Min = 0,
    Max = 200,
    Default = 50,
    Callback = function(Value)
        MovementModule.Settings = MovementModule.Settings or {};
        MovementModule.Settings.flySpeed = Value;
    end,
});

--// Misc //--
local MovementMiscGroup = MovementTab:CreateGroup({
    Name = `Misc`,
    Icon = `settings`,
    Column = `Left`,
});

MovementMiscGroup:CreateToggle({
    Name = `Block Teleport Corrections`,
    Default = true,
    Callback = function(value) TeleportGuard.Enabled = value == true end,
});

MovementMiscGroup:CreateToggle({
    Name = `No Clip`,
    Default = false,
    Callback = function(Value)
        if Value then MovementModule.NoClip.Enable() else MovementModule.NoClip.Disable() end;
    end,
});

MovementMiscGroup:CreateToggle({
    Name = `Infinite Lunge`,
    Default = false,
    Callback = function(Value)
        if Value then MovementModule.InfiniteLunge.Enable() else MovementModule.InfiniteLunge.Disable() end;
    end,
});

MovementMiscGroup:CreateSlider({
    Name = `Lunge Speed`,
    Min = 10,
    Max = 200,
    Default = 50,
    Callback = function(Value)
        MovementModule.InfiniteLunge.SetSpeed(Value);
    end,
});

--// Teleport //--
local TeleportGroup = MovementTab:CreateGroup({
    Name = `Teleport`,
    Icon = `navigation`,
    Column = `Right`,
});

local function GetPlayerNames()
    local Names = {};
    for _, P in ipairs(game:GetService(`Players`):GetPlayers()) do
        if P ~= game:GetService(`Players`).LocalPlayer then
            table.insert(Names, P.Name);
        end;
    end;
    return Names;
end;

local TeleportCombobox
TeleportCombobox = TeleportGroup:CreateCombobox({
    Name = `Teleport to Player`,
    Options = GetPlayerNames(),
    Default = {},
    SingleSelect = true,
    Callback = function(Value)
        if not Value then return end;
        local TargetPlayer = game:GetService(`Players`):FindFirstChild(Value);
        if TargetPlayer and TargetPlayer.Character then
            local TargetRoot = TargetPlayer.Character:FindFirstChild(`HumanoidRootPart`);
            local LocalRoot = MovementModule.GetRootPart();
            if LocalRoot and TargetRoot then
                LocalRoot.CFrame = TargetRoot.CFrame + Vector3.new(0, 3, 0);
            end;
        end;
        task.delay(0.1, function() TeleportCombobox:Set({}) end);
    end,
});

TeleportGroup:CreateButton({
    Name = `Refresh Players`,
    Callback = function()
        TeleportCombobox:Refresh(GetPlayerNames());
    end,
});

--// Camera //--
local CameraGroup = MovementTab:CreateGroup({
    Name = `Camera`,
    Icon = `camera`,
    Column = `Right`,
});

CameraGroup:CreateToggle({
    Name = `Free Camera`,
    Default = false,
    Callback = function(Value)
        if Value then MovementModule.FreeCamera.Enable() else MovementModule.FreeCamera.Disable() end;
    end,
});

CameraGroup:CreateSlider({
    Name = `Free Camera Speed`,
    Min = 0,
    Max = 100,
    Default = 50,
    Callback = function(Value)
        MovementModule.Settings = MovementModule.Settings or {};
        MovementModule.Settings.freeCameraSpeed = Value;
    end,
});

CameraGroup:CreateToggle({
    Name = `Custom FOV`,
    Default = false,
    Callback = function(Value)
        MovementModule.FOV.SetEnabled(Value);
    end,
});

CameraGroup:CreateSlider({
    Name = `FOV Value`,
    Min = 30,
    Max = 120,
    Default = 95,
    Callback = function(Value)
        MovementModule.FOV.SetValue(Value);
    end,
});

--// ═══════════════════════════════ //--
--//           FUN TAB              //--
--// ═══════════════════════════════ //--

local FunTab = Window:CreateTab({
    Name = `Fun`,
    Icon = `smile`,
});

--// Emotes //--
local EmotesGroup = FunTab:CreateGroup({
    Name = `Emotes`,
    Icon = `music`,
    Column = `Left`,
});

local EmotesList = {};
local EmotesInitialized = FunModule.InitializeEmotesSystem();
if EmotesInitialized then
    for _, EmoteName in ipairs(FunModule.AvailableEmotes) do
        table.insert(EmotesList, EmoteName);
    end;
end;
table.insert(EmotesList, `Jerk`);

local EmoteCombobox;
EmoteCombobox = EmotesGroup:CreateCombobox({
    Name = `Select Emote`,
    Options = EmotesList,
    Default = {},
    SingleSelect = true,
    Callback = function(Value)
        if not Value then return end;
        if Value == `Jerk` then
            FunModule.Emotes.StartJerk();
        else
            FunModule.Emotes.Play(Value);
        end;
        task.delay(0.1, function()
            EmoteCombobox:Set({});
        end);
    end,
});

EmotesGroup:CreateButton({
    Name = `Stop Emote`,
    Callback = function()
        FunModule.Emotes.Stop();
        FunModule.Emotes.StopJerk();
    end,
});

EmotesGroup:CreateKeybind({
    Name = `Stop Emote`,
    Default = nil,
    Callback = RegisterActionKeybind(function()
        FunModule.Emotes.Stop();
        FunModule.Emotes.StopJerk();
    end),
});

--// Character //--
local CharGroup = FunTab:CreateGroup({
    Name = `Character`,
    Icon = `user`,
    Column = `Left`,
});

CharGroup:CreateToggle({
    Name = `Spin`,
    Default = false,
    Callback = function(Value)
        if Value then FunModule.Spin.Enable() else FunModule.Spin.Disable() end;
    end,
});

--// Fling //--
local FlingGroup = FunTab:CreateGroup({
    Name = `Fling`,
    Icon = `zap`,
    Column = `Right`,
});

FlingGroup:CreateButton({
    Name = `Fling Nearest`,
    Callback = function()
        FunModule.Fling.Once();
    end,
});

FlingGroup:CreateKeybind({
    Name = `Fling Nearest`,
    Default = nil,
    Callback = RegisterActionKeybind(function()
        FunModule.Fling.Once();
    end),
});

FlingGroup:CreateToggle({
    Name = `Auto Fling`,
    Default = false,
    Callback = function(Value)
        if Value then FunModule.Fling.StartAuto() else FunModule.Fling.StopAuto() end;
    end,
});

--// Utilities //--
local UtilsGroup = FunTab:CreateGroup({
    Name = `Utilities`,
    Icon = `settings`,
    Column = `Right`,
});

UtilsGroup:CreateButton({
    Name = `Reset Character`,
    Callback = function()
        FunModule.Utils.Reset();
    end,
});

UtilsGroup:CreateKeybind({
    Name = `Reset Character`,
    Default = nil,
    Callback = RegisterActionKeybind(function()
        FunModule.Utils.Reset();
    end),
});

UtilsGroup:CreateButton({
    Name = `Rejoin Game`,
    Callback = function()
        FunModule.Utils.Rejoin();
    end,
});

UtilsGroup:CreateButton({
    Name = `Server Hop`,
    Callback = function()
        FunModule.Utils.ServerHop();
    end,
});

--// ═══════════════════════════════ //--
--//          VISUAL TAB            //--
--// ═══════════════════════════════ //--

local VisualTab = Window:CreateTab({
    Name = `Visual`,
    Icon = `eye`,
});

local KillerRadiusGroup = SurvivorTab:CreateGroup({Name = "Combat Visuals", Column = "Right"});
KillerRadiusGroup:CreateToggle({
    Name = "Killer Attack Radius",
    Description = "Shows the attack area in front of nearby killers.",
    Default = false,
    Color = VisualModule.KillerAttackRadius.GetColor(),
    ColorCallback = function(value)VisualModule.KillerAttackRadius.SetColor(value)end,
    Callback = function(Value)
        if Value then VisualModule.KillerAttackRadius.Enable() else VisualModule.KillerAttackRadius.Disable() end;
    end,
});

do
    local changer = VisualModule.ItemSkinchanger
    local group = VisualTab:CreateGroup({Name = 'Item Skinchanger', Column = 'Right'})
    local itemDropdown, skinDropdown, selectedItem, refreshing
    local status = group:CreateLabel({Text = 'Select an item and skin.'})
    changer.SetStatusCallback(function(value)status:SetDesc(value)end)
    group:CreateToggle({
        Name = 'Item Skinchanger',
        Description = 'Applies loaded item appearances locally.',
        Default = false,
        Callback = function(value)if value then changer.Enable()else changer.Disable()end end
    })
    local function selectItem(item)
        selectedItem = item
        if not skinDropdown then return end
        refreshing = true
        skinDropdown:Refresh(changer.GetSkins(item))
        skinDropdown:Set(changer.GetChoice(item))
        refreshing = false
    end
    itemDropdown = group:CreateCombobox({
        Name = 'Item', Options = changer.GetItems(),
        Callback = selectItem
    })
    skinDropdown = group:CreateCombobox({
        Name = 'Item Skin', Options = {},
        Callback = function(skin)
            if selectedItem and not refreshing then changer.Select(selectedItem, skin)end
        end
    })
    group:CreateButton({Name = 'Refresh Skins', Callback = function()
        refreshing = true
        local previousItem = selectedItem
        itemDropdown:Refresh(changer.GetItems())
        itemDropdown:Set(previousItem)
        refreshing = false
        selectItem(previousItem)
        changer.Scan()
    end})
    group:CreateButton({Name = 'Restore Item Appearance', Callback = function()
        if selectedItem then changer.Select(selectedItem, nil);skinDropdown:Set(nil)end
    end})
end

do
    local changer = VisualModule.KillerSkinchanger
    local group = VisualTab:CreateGroup({Name = 'Killer Skinchanger', Column = 'Right'})
    local killerDropdown, skinDropdown, selectedKiller, refreshing
    local status = group:CreateLabel({Text = 'Select a Killer and skin.'})
    changer.SetStatusCallback(function(value)status:SetDesc(value)end)
    group:CreateToggle({
        Name = 'Killer Skinchanger',
        Description = 'Shows any Killer skin locally while playing Killer.',
        Default = false,
        Callback = function(value)if value then changer.Enable()else changer.Disable()end end
    })
    local function selectKiller(value)
        selectedKiller = value
        if not skinDropdown then return end
        refreshing = true
        skinDropdown:Refresh(changer.GetSkins(value))
        skinDropdown:Set(changer.GetChoice(value))
        refreshing = false
    end
    killerDropdown = group:CreateCombobox({Name = 'Killer', Options = changer.GetKillers(), Callback = selectKiller})
    skinDropdown = group:CreateCombobox({
        Name = 'Killer Skin', Options = {},
        Callback = function(value)if selectedKiller and not refreshing then changer.Select(selectedKiller,value)end end
    })
    group:CreateButton({Name = 'Refresh Killer Skins', Callback = function()
        refreshing = true
        local previous = selectedKiller
        killerDropdown:Refresh(changer.GetKillers())
        killerDropdown:Set(previous)
        refreshing = false
        selectKiller(previous)
        changer.Refresh()
    end})
    group:CreateButton({Name = 'Restore Killer Appearance', Callback = function()
        if selectedKiller then changer.Select(selectedKiller,nil);skinDropdown:Set(nil)end
    end})
end


--// Effects //--
local EffectsGroup = VisualTab:CreateGroup({
    Name = `Effects`,
    Icon = `sun`,
    Column = `Left`,
});

EffectsGroup:CreateToggle({
    Name = `No Shadow`,
    Default = false,
    Callback = function(Value)
        VisualModule.ToggleNoShadow(Value);
    end,
});

EffectsGroup:CreateToggle({
    Name = `No Fog`,
    Default = false,
    Callback = function(Value)
        VisualModule.ToggleNoFog(Value);
    end,
});

EffectsGroup:CreateToggle({
    Name = `Fullbright`,
    Default = false,
    Callback = function(Value)
        VisualModule.ToggleFullBright(Value);
    end,
});

EffectsGroup:CreateSeparator({Text = `Time`});

EffectsGroup:CreateToggle({
    Name = `Time Changer`,
    Default = false,
    Callback = function(Value)
        VisualModule.ToggleTimeChanger(Value);
    end,
});

EffectsGroup:CreateSlider({
    Name = `Time of Day`,
    Min = 0,
    Max = 24,
    Default = 14,
    Rounding = 1,
    Suffix = `h`,
    Callback = function(Value)
        VisualModule.SetTime(Value);
    end,
});

local ESPTab=Window:CreateTab({Name='ESP',Icon='eye'})
--// Basic ESP //--
local BasicESPGroup = ESPTab:CreateGroup({
    Name = `Basic ESP`,
    Icon = `activity`,
    Column = `Left`,
});

BasicESPGroup:CreateToggle({
    Name = `Show Generator %`,
    Default = true,
    Callback = function(Value)
        VisualModule.ESP.showGeneratorPercent = Value;
        VisualModule.UpdateESPDisplay();
    end,
});

BasicESPGroup:CreateSeparator({Text = `Players`});

BasicESPGroup:CreateToggle({
    Name = `Survivors ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Survivors.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`Survivors`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Survivors`, Color);
    end,
});

BasicESPGroup:CreateToggle({
    Name = `Killers ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Killers.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`Killers`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Killers`, Color);
    end,
});

BasicESPGroup:CreateSeparator({Text = `Map`});

local GeneratorESP,GeneratorColorESP
GeneratorESP=BasicESPGroup:CreateToggle({
    Name = `Generators ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Generators.Color,
    Callback = function(Value)
        if Value and GeneratorColorESP and GeneratorColorESP.Value then GeneratorColorESP:Set(false)end
        VisualModule.ToggleESPSetting(`Generators`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Generators`, Color);
    end,
});

GeneratorColorESP=BasicESPGroup:CreateToggle({
    Name='Generator Colors by Progress',
    Description='Colors generators red, yellow near 50%, then green at 100%. Replaces Generators ESP.',
    Default=false,
    Callback=function(value)
        if value and GeneratorESP and GeneratorESP.Value then GeneratorESP:Set(false)end
        VisualModule.ToggleGeneratorProgressColors(value)
    end,
})

BasicESPGroup:CreateToggle({
    Name = `Hooks ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Hooks.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`Hooks`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Hooks`, Color);
    end,
});

BasicESPGroup:CreateToggle({
    Name = `Pallets ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Pallets.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`Pallets`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Pallets`, Color);
    end,
});

BasicESPGroup:CreateToggle({
    Name = "ESP BearTrap",
    Description = "Highlights Butcher's bear traps through walls.",
    Default = false,
    Callback = function(Value)
        SurvivorModule.Advanced.Set("TrapESP", Value);
    end,
});

BasicESPGroup:CreateToggle({
    Name = `Exit Gates ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.ExitGates.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`ExitGates`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`ExitGates`, Color);
    end,
});

BasicESPGroup:CreateToggle({
    Name = `Windows ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Windows.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`Windows`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Windows`, Color);
    end,
});

BasicESPGroup:CreateToggle({
    Name = `Gifts ESP`,
    Default = false,
    Color = VisualModule.ESP.settings.Gifts.Color,
    Callback = function(Value)
        VisualModule.ToggleESPSetting(`Gifts`, Value);
    end,
    ColorCallback = function(Color)
        VisualModule.SetESPColor(`Gifts`, Color);
    end,
});

--// Advanced ESP //--
local AdvancedESPGroup = ESPTab:CreateGroup({
    Name = `Advanced ESP`,
    Icon = `layers`,
    Column = `Right`,
});

AdvancedESPGroup:CreateToggle({
    Name = `Enable Advanced ESP`,
    Default = false,
    Callback = function(Value)
        VisualModule.ToggleAdvancedESP(Value);
    end,
});

AdvancedESPGroup:CreateSeparator({Text = `Options`});

AdvancedESPGroup:CreateToggle({
    Name = `Player Boxes`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.box = Value;
    end,
});

AdvancedESPGroup:CreateToggle({
    Name = `Filled Box`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.boxFill = Value;
    end,
});

AdvancedESPGroup:CreateToggle({
    Name = `Player Names`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.name = Value;
    end,
});

AdvancedESPGroup:CreateToggle({
    Name = `Health Bar`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.healthbar = Value;
    end,
});

AdvancedESPGroup:CreateToggle({
    Name = `Distance`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.distance = Value;
    end,
});

AdvancedESPGroup:CreateToggle({
    Name = `Tracers`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.tracers = Value;
    end,
});

AdvancedESPGroup:CreateToggle({
    Name = `Bones`,
    Default = true,
    Callback = function(Value)
        VisualModule.AdvancedESP.settings.bones = Value;
    end,
});

local OutlineGroup=ESPTab:CreateGroup({Name='ESP Outlines',Column='Right'})
OutlineGroup:CreateToggle({Name='ESP Outlines',Default=true,Color=VisualModule.ESP.outline.Color,
    Callback=function(value)VisualModule.ESP.outline.Enabled=value;VisualModule.RefreshOutlines()end,
    ColorCallback=function(value)VisualModule.ESP.outline.Color=value;VisualModule.RefreshOutlines()end})
OutlineGroup:CreateSlider({Name='Outline Saturation',Min=0,Max=100,Default=0,Rounding=0,Suffix='%',Callback=function(value)VisualModule.ESP.outline.Saturation=value/100;VisualModule.RefreshOutlines()end})
OutlineGroup:CreateSlider({Name='Outline Opacity',Min=0,Max=100,Default=53,Rounding=0,Suffix='%',Callback=function(value)VisualModule.ESP.outline.Opacity=value/100;VisualModule.RefreshOutlines()end})
VisualModule.RefreshOutlines()

Window:CreateESPPreview(ESPTab,{GetSettings=function()return VisualModule.AdvancedESP.settings end,Colors=VisualModule.AdvancedESP.colorMap,GetSkeleton=VisualModule.GetSkeletonSegments})

SurvivorModule.Advanced.CreateUI(Window)
SurvivorModule.ModuleRage.CreateUI(Window)
ExpansionModule.BindAutoParry(SurvivorModule.AutoParry,SurvivorModule.AutoParryV2)
ExpansionModule.CreateUI(Window)
ExpansionModule.NativeCommits.CreateUI(Window)
ExpansionModule.NativeOverrides.CreateUI(Window)

Liquidation.Window = Window
Liquidation.Library = LiquidationLib
Liquidation.Modules = {Survivor = SurvivorModule, Killer = KillerModule, Movement = MovementModule, Fun = FunModule, Visual = VisualModule, Expansion = ExpansionModule}
return Liquidation
