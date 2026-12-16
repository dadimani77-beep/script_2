local Liquidation = _G.Liquidation
assert(Liquidation, "Liquidation must initialize first")
local X = {Flags = {}, RecoveryScale = 0.1, ChainRange = 100, ChainSpeed = 220, ChainRadius = 3,
TrapDistance = 8, ShieldRadius = 2, AutoRange = 5, HealThreshold = 85, DodgeRadius = 9,
AimRange = 100, AimFov = 180, AimSmooth = 14, ParryRange = 10, ParryLead = 0.12, ThreatStopRange = 14,
Stats = {Patches = 0, Contexts = 0, Actions = 0, Errors = 0}}
local players, rs, run, input = Liquidation.Services.Players, Liquidation.Services.ReplicatedStorage, Liquidation.Services.RunService, Liquidation.Services.UserInputService
local player, collection = Liquidation.Player, game:GetService("CollectionService")
local destroyed, scanning, scanGeneration, nextScan, nextAction, nextStep = false, false, 0, 0, 0, 0
local groups, cache, connections, recent, options, ownedActions = {}, {}, {}, {}, {}, {}
local contexts = {Gate = setmetatable({}, {__mode = "k"}), Bandage = setmetatable({}, {__mode = "k"}),
Dagger = setmetatable({}, {__mode = "k"}), Survivor = setmetatable({}, {__mode = "k"}), Killer = setmetatable({}, {__mode = "k"})}
local killerConnections, attackTracks = {}, {}
local banner, bannerLabel
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < 1e8 end
local function alive()
local c = player.Character
local h = c and c:FindFirstChildOfClass("Humanoid")
local r = c and c:FindFirstChild("HumanoidRootPart")
if c and h and r and h.Health > 0 then return c, h, r end
end
local function own(c) return c ~= nil and c == player.Character end
local function usable(c, allowKnocked)
if not own(c) then return false end
for _, key in ipairs({"IsCarried", "IsHooked", "Trapped", "Rooted", "IsDead"}) do if c:GetAttribute(key) == true then return false end end
if not allowKnocked and c:GetAttribute("Knocked") == true then return false end
return true
end
local function warnOnce(key, failure)
X.Stats.Errors += 1
if recent["warn:" .. key] then return end
recent["warn:" .. key] = true
warn("[Liquidation N4] " .. key .. ": " .. tostring(failure))
end
local function mod(path)
if cache[path] then return cache[path] end
local object = rs:FindFirstChild("Modules")
for name in path:gmatch("[^.]+") do object = object and object:FindFirstChild(name) end
if not object or not object:IsA("ModuleScript") then return nil end
local ok, value = pcall(require, object)
if ok and type(value) == "table" then cache[path] = value; return value end
if not ok then warnOnce(path, value) end
end
local function restore(group)
local entries = groups[group]
if not entries then return end
for i = #entries, 1, -1 do
local p = entries[i]
pcall(function() if p.Target[p.Key] == p.Applied then p.Target[p.Key] = p.RawOriginal end end)
end
groups[group] = nil
end
local function put(group, target, key, value)
if type(target) ~= "table" then return false end
local entries = groups[group]
if not entries then entries = {}; groups[group] = entries end
for _, p in ipairs(entries) do
if p.Target == target and p.Key == key then
if target[key] ~= p.Applied then return false end
local ok = pcall(function() target[key] = value end)
if ok then p.Applied = value end
return ok
end
end
local before, rawBefore = target[key], rawget(target, key)
local ok, err = pcall(function() target[key] = value end)
if not ok then warnOnce(group, err); return false end
entries[#entries + 1] = {Target = target, Key = key, Original = before, RawOriginal = rawBefore, Applied = value}
X.Stats.Patches += 1
return true
end
local function wrap(group, target, key, factory)
if not target or type(target[key]) ~= "function" then return false end
for _, entry in ipairs(groups[group] or {}) do if entry.Target == target and entry.Key == key then return true end end
return put(group, target, key, factory(target[key]))
end
local function consider(t)
if type(t) ~= "table" or not player.Character or rawget(t, "character") ~= player.Character then return end
local kind
if rawget(t, "parryEvent") and type(t.Parry) == "function" then kind = "Dagger"
elseif rawget(t, "gateDuration") and type(t.StartGate) == "function" then kind = "Gate"
elseif rawget(t, "healingStarted") ~= nil and type(t._setAiming) == "function" then kind = "Bandage"
elseif rawget(t, "proximity") and rawget(t, "state") and rawget(t, "startCooldown") then kind = "Survivor"
elseif rawget(t, "config") and rawget(t, "remotes") and rawget(t, "state") and type(t.isAttackLocked) == "function" then kind = "Killer" end
if kind and not contexts[kind][t] then contexts[kind][t] = true; X.Stats.Contexts += 1 end
end
local contextFlags = {
Gate = {"GateCooldown", "GateCast", "GateLowHealth"},
Bandage = {"AutoBandage", "BandageLowHealth"},
Dagger = {"NativeAutoParry", "DaggerLowHealth", "DaggerSilence"},
Survivor = {"AutoRepair", "AutoHeal", "AutoUnhook", "AutoExit", "AutoEventPickup", "SmartPallet", "StopRepairThreat", "StopHealThreat"},
Killer = {"KillerRecovery", "KillerMoveCooldown", "KillerAttackLock"}
}
local function needsContextScan()
for kind, flags in pairs(contextFlags) do
local needed, found = false, false
for _, key in ipairs(flags) do if X.Flags[key] then needed = true; break end end
if needed then
for context in pairs(contexts[kind]) do
if own(context.character) and (not context.tool or context.tool.Parent ~= nil) then found = true; break end
end
if not found then return true end
end
end
return false
end
local function scanContexts(force)
if destroyed or scanning or type(getgc) ~= "function" or not force and not needsContextScan() then return end
scanning = true
local generation = scanGeneration
task.spawn(function()
local ok, values = pcall(getgc, true)
if ok and type(values) == "table" then
for i, value in ipairs(values) do
if destroyed or generation ~= scanGeneration then break end
if type(value) == "table" then pcall(consider, value) end
if i % 400 == 0 then
if not force and not needsContextScan() then break end
task.wait()
end
end
end
scanning = false
end)
end
local function remote(path)
local object = rs:FindFirstChild("Remotes")
for name in path:gmatch("[^.]+") do object = object and object:FindFirstChild(name) end
return object
end
local function fire(path, ...)
local r = remote(path)
if not r or not r:IsA("RemoteEvent") then return false end
local args = table.pack(...)
local ok, err = pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end)
if ok then X.Stats.Actions += 1 else warnOnce(path, err) end
return ok
end
local function due(key, delay)
local now = os.clock()
if now < (recent[key] or 0) then return false end
recent[key] = now + delay
return true
end
local specs = {
ChainCooldown = {"Killers.Butcher.ChainConfig", {ThrowCooldown = 0.1, RecastDelay = 0.1}},
ChainNoThrowSlow = {"Killers.Butcher.ChainConfig", {ThrowSlowDuration = 0, MissSlowDuration = 0}},
ChainRange = {"Killers.Butcher.ChainProjectile", {MAX_RANGE = "ChainRange"}},
ChainSpeed = {"Killers.Butcher.ChainProjectile", {SPEED = "ChainSpeed"}},
ChainHitbox = {"Killers.Butcher.ChainProjectile", {HIT_RADIUS = "ChainRadius"}},
ChainAngle = {"Killers.Butcher.ChainProjectile", {AIM_MIN_DOT = -1}},
TrapDistance = {"Killers.Butcher.ButcherTrapPlacement", {PLACE_DISTANCE = "TrapDistance"}},
TrapSlopes = {"Killers.Butcher.ButcherTrapPlacement", {MAX_SLOPE_DEG = 85, MAX_STEP_HEIGHT = 3, MAX_SURFACE_RISE = 3}},
TrapNearHooks = {"Killers.Butcher.ButcherTrapPlacement", {HOOK_CLEARANCE = 0}},
PalletLead = {"Survivors.SurvivorConfig", {PALLET_DROP_START_RADIUS = 4, PALLET_DROP_LEAD = 0.3, PALLET_STUN_ARM = 0.02}},
InteractionNoLOS = {"Survivors.SurvivorConfig", {INTERACTION_NO_LOS_RADIUS = 12}},
HealWhileMoving = {"Survivors.SurvivorConfig", {HEAL_VELOCITY_THRESHOLD = 100}},
FastEventPickup = {"Survivors.SurvivorConfig", {PUMPKIN_DURATION = 0.15, GIFT_DURATION = 0.15}},
VaultInputBuffer = {"Survivors.SurvivorConfig", {VAULT_INPUT_BUFFER = 0.5}},
FastKillerAlignment = {"Killers.KillerConfig", {TWEEN_DURATION_AT_REF_DIST = 0.04, TWEEN_MIN_DURATION = 0.02, TWEEN_MAX_DURATION = 0.06}},
HookReach = {"Killers.KillerConfig", {HOOK_DETECTION_RADIUS_BONUS = 15}},
TwistJamRecovery = {"Items.TwistOfFate.TwistoffateTuning", {JAM_LOCK = 0.1, EMPTY_JAM_LOCK = 0.1}},
TwistEmptyRecovery = {"Items.TwistOfFate.TwistoffateTuning", {EMPTY_LOCK = 0.1}},
TwistNoAntiheal = {"Items.TwistOfFate.TwistoffateTuning", {JAM_ANTIHEAL = 0}},
ShieldHitbox = {"Items.RiotShield.RiotShieldHitbox", {KILLER_SIZE = function() return Vector3.new(2.5, 3, 5.5) * X.ShieldRadius end}},
}
local function applySpec(key)
local spec = specs[key]
if not X.Flags[key] then restore(key); return end
local module = mod(spec[1])
if not module then warnOnce(key, "Module is unavailable"); return end
for field, value in pairs(spec[2]) do
if type(value) == "string" then value = X[value] elseif type(value) == "function" then value = value() end
if type(module[field]) == "number" and finite(value) or typeof(module[field]) == "Vector3" and typeof(value) == "Vector3" then put(key, module, field, value) end
end
end
local function installHooks()
local chain = X.Flags.ChainNoSlow or X.Flags.ChainMelee
if chain then
local m = mod("Killers.Butcher.ChainConfig")
if m then
wrap("ChainFunctions", m, "limitWalkSpeed", function(original) return function(c, speed, ...)
if not destroyed and own(c) and X.Flags.ChainNoSlow then return speed end
return original(c, speed, ...)
end end)
wrap("ChainFunctions", m, "isAttackBlocked", function(original) return function(c, ...)
if not destroyed and own(c) and X.Flags.ChainMelee and not c:GetAttribute("PlacingTrap") then return false end
return original(c, ...)
end end)
end
else restore("ChainFunctions") end
if X.Flags.TrapOverlap then
wrap("TrapOverlap", mod("Killers.Butcher.ButcherTrapPlacement"), "spotClearOfPlayers", function(original) return function(...)
if X.Flags.TrapOverlap and not destroyed then return true end
return original(...)
end end)
else restore("TrapOverlap") end
if X.Flags.LocalActionLocks then
wrap("LocalActionLocks", mod("Survivors.ActionLocks"), "isBlocked", function(original) return function(c, action, ...)
if X.Flags.LocalActionLocks and not destroyed and usable(c) then return false end
return original(c, action, ...)
end end)
else restore("LocalActionLocks") end
local dagger = X.Flags.DaggerLowHealth or X.Flags.DaggerSilence or X.Flags.NativeAutoParry
if dagger then
local m = mod("Items.ParryingDagger.ParryClient")
if m then
wrap("DaggerAccess", m, "new", function(original) return function(...)
local result = original(...); consider(result); return result
end end)
wrap("DaggerAccess", m, "_isLowHealth", function(original) return function(self, ...)
consider(self)
if X.Flags.DaggerLowHealth and own(self.character) and usable(self.character) then return false end
return original(self, ...)
end end)
wrap("DaggerAccess", m, "CanUse", function(original) return function(self, ...)
consider(self)
if X.Flags.DaggerSilence and own(self.character) and usable(self.character) then
local previous = self.isSilenced
self.isSilenced = false
local result = table.pack(pcall(original, self, ...))
self.isSilenced = previous
if not result[1] then error(result[2], 0) end
return table.unpack(result, 2, result.n)
end
return original(self, ...)
end end)
end
else restore("DaggerAccess") end
if X.Flags.BandageLowHealth or X.Flags.AutoBandage then
local m = mod("Items.Bandage.BandageClient")
if m then
wrap("BandageAccess", m, "new", function(original) return function(...)
local result = original(...); consider(result); return result
end end)
wrap("BandageAccess", m, "_isLowHealth", function(original) return function(self, ...)
consider(self)
if X.Flags.BandageLowHealth and own(self.character) and usable(self.character, true) then return false end
return original(self, ...)
end end)
end
else restore("BandageAccess") end
if X.Flags.GateCooldown or X.Flags.GateCast or X.Flags.GateLowHealth then
local m = mod("Items.Gate.GateClient")
if m then
wrap("GateAccess", m, "new", function(original) return function(...)
local result = original(...); consider(result); return result
end end)
wrap("GateAccess", m, "CanUse", function(original) return function(self, ...)
consider(self)
return original(self, ...)
end end)
wrap("GateAccess", m, "_isLowHealth", function(original) return function(self, ...)
if X.Flags.GateLowHealth and own(self.character) and usable(self.character, true) then return false end
return original(self, ...)
end end)
end
else restore("GateAccess") end
local survivorAuto = X.Flags.AutoRepair or X.Flags.AutoHeal or X.Flags.AutoUnhook or X.Flags.AutoExit or X.Flags.AutoEventPickup or X.Flags.SmartPallet or X.Flags.StopRepairThreat or X.Flags.StopHealThreat
if survivorAuto then
local m = mod("Survivors.SurvivorActions")
if m then
for _, method in ipairs({"startRepair", "startHeal", "startExit", "startUnhook", "startPalletDrop", "stopRepair", "stopHeal", "stopExit"}) do
wrap("SurvivorContext", m, method, function(original) return function(self, ...)
consider(self); return original(self, ...)
end end)
end
end
else restore("SurvivorContext") end
if X.Flags.KillerRecovery or X.Flags.KillerMoveCooldown or X.Flags.KillerAttackLock then
wrap("KillerContext", mod("Killers.KillerActionController"), "start", function(original) return function(...)
local result = original(...); consider(result); return result
end end)
else restore("KillerContext") end
end
local function restoreContextChanges()
for _, key in ipairs({"GateCooldownState", "GateCastState", "GateHealthState", "BandageHealthState", "DaggerHealthState", "DaggerSilenceState", "KillerRecoveryState", "KillerMoveState", "KillerAttackState"}) do restore(key) end
end
local function applyContexts()
for context in pairs(contexts.Gate) do
if own(context.character) then
if X.Flags.GateLowHealth then wrap("GateHealthState", context, "_isLowHealth", function(original) return function(self, ...)
if not destroyed and X.Flags.GateLowHealth and usable(self.character, true) then return false end
return original(self, ...)
end end) end
if X.Flags.GateCooldown then
put("GateCooldownState", context, "cooldownSuccess", 0.1)
put("GateCooldownState", context, "cooldownCancel", 0.1)
if finite(context.currentCooldown) then put("GateCooldownState", context, "currentCooldown", 0.1) end
end
if X.Flags.GateCast then put("GateCastState", context, "gateDuration", 0.05) end
end
end
for context in pairs(contexts.Bandage) do
if own(context.character) and X.Flags.BandageLowHealth then wrap("BandageHealthState", context, "_isLowHealth", function(original) return function(self, ...)
if not destroyed and X.Flags.BandageLowHealth and usable(self.character, true) then return false end
return original(self, ...)
end end) end
end
for context in pairs(contexts.Dagger) do
if own(context.character) then
if X.Flags.DaggerLowHealth then wrap("DaggerHealthState", context, "_isLowHealth", function(original) return function(self, ...)
if not destroyed and X.Flags.DaggerLowHealth and usable(self.character) then return false end
return original(self, ...)
end end) end
if X.Flags.DaggerSilence then wrap("DaggerSilenceState", context, "CanUse", function(original) return function(self, ...)
if not destroyed and X.Flags.DaggerSilence and usable(self.character) then
local saved = self.isSilenced
self.isSilenced = false
local result = table.pack(pcall(original, self, ...))
self.isSilenced = saved
if not result[1] then error(result[2], 0) end
return table.unpack(result, 2, result.n)
end
return original(self, ...)
end end) end
end
end
for context in pairs(contexts.Killer) do
if own(context.character) then
if X.Flags.KillerRecovery then
wrap("KillerRecoveryState", context, "hitRecoveryDuration", function(original) return function(...)
local value = original(...)
return not destroyed and X.Flags.KillerRecovery and own(context.character) and type(value) == "number" and math.max(0.02, value * X.RecoveryScale) or value
end end)
end
if X.Flags.KillerMoveCooldown then
wrap("KillerMoveState", context, "makeMoveCooldown", function(original) return function(duration, ...)
return original(not destroyed and X.Flags.KillerMoveCooldown and own(context.character) and type(duration) == "number" and math.max(0.05, duration * X.RecoveryScale) or duration, ...)
end end)
end
if X.Flags.KillerAttackLock then wrap("KillerAttackState", context, "isAttackLocked", function(original) return function(...)
if not destroyed and X.Flags.KillerAttackLock and own(context.character) then return false end
return original(...)
end end) end
end
end
if not X.Flags.GateCooldown then restore("GateCooldownState") end
if not X.Flags.GateCast then restore("GateCastState") end
if not X.Flags.GateLowHealth then restore("GateHealthState") end
if not X.Flags.BandageLowHealth then restore("BandageHealthState") end
if not X.Flags.DaggerLowHealth then restore("DaggerHealthState") end
if not X.Flags.DaggerSilence then restore("DaggerSilenceState") end
if not X.Flags.KillerRecovery then restore("KillerRecoveryState") end
if not X.Flags.KillerMoveCooldown then restore("KillerMoveState") end
if not X.Flags.KillerAttackLock then restore("KillerAttackState") end
end
local function stopOwned()
local actions = cache["Survivors.SurvivorActions"]
for context, kind in pairs(ownedActions) do
local method = kind == "repair" and "stopRepair" or kind == "heal" and "stopHeal" or kind == "exit" and "stopExit"
if method and actions and type(actions[method]) == "function" and own(context.character) then pcall(actions[method], context) end
ownedActions[context] = nil
end
for context in pairs(contexts.Bandage) do
if context._liquidationAutoBandage then
context._liquidationAutoBandage = nil
if own(context.character) and context.isAiming then pcall(context._setAiming, context, false) end
end
end
end
local function nearestTarget(radius, kind, sight, fov)
local c, _, root = alive()
if not c then return end
local camera = workspace.CurrentCamera
local best, score
for _, other in ipairs(players:GetPlayers()) do
local target = other.Character
local h = target and target:FindFirstChildOfClass("Humanoid")
local r = target and target:FindFirstChild("HumanoidRootPart")
local role = target and (target:HasTag(kind) or other.Team and other.Team.Name:lower():find(kind:lower(), 1, true))
if other ~= player and role and h and r and h.Health > (kind == "Survivor" and 20 or 0) and not target:GetAttribute("IsHooked") and not target:GetAttribute("IsCarried") then
local delta = r.Position - root.Position
local distance = delta.Magnitude
if distance <= radius then
local permitted, value = true, distance
if fov and camera then
local view = camera:WorldToViewportPoint(r.Position)
local center = camera.ViewportSize * 0.5
local pixel = (Vector2.new(view.X, view.Y) - center).Magnitude
permitted = view.Z > 0 and pixel <= fov
value = pixel
end
if sight and permitted then
local p = RaycastParams.new()
p.FilterType, p.FilterDescendantsInstances, p.RespectCanCollide = Enum.RaycastFilterType.Exclude, {c}, true
local hit = workspace:Raycast(root.Position, delta, p)
permitted = not hit or hit.Instance:IsDescendantOf(target)
end
if permitted and (not score or value < score) then best, score = r, value end
end
end
end
return best
end
local function nativeAutoActions()
local c, h, root = alive()
if not c or not usable(c) or input:GetFocusedTextBox() then return end
if X.Flags.AutoBandage then
for context in pairs(contexts.Bandage) do
if own(context.character) and context.tool and context.tool.Parent == c then
local wants = h.Health / h.MaxHealth * 100 <= X.HealThreshold and (context.tool:GetAttribute("charge") or 0) > 0 and not c:HasTag("Antiheal")
if wants and not context.isAiming and due("bandage", 1) and context:_canUse() then context:_setAiming(true); context._liquidationAutoBandage = true
elseif not wants and context._liquidationAutoBandage then context:_setAiming(false); context._liquidationAutoBandage = nil end
end
end
end
local actions = cache["Survivors.SurvivorActions"]
if not actions then return end
for context in pairs(contexts.Survivor) do
if own(context.character) and context.proximity and context.script and context.state then
local danger = (X.Flags.StopRepairThreat or X.Flags.StopHealThreat) and nearestTarget(X.ThreatStopRange, "Killer", true)
if danger then
if X.Flags.StopRepairThreat and context.script:GetAttribute("isRepairing") then
actions.stopRepair(context)
ownedActions[context] = nil
recent.interaction = os.clock() + 2
elseif X.Flags.StopHealThreat and context.script:GetAttribute("isHealing") then
actions.stopHeal(context)
ownedActions[context] = nil
recent.interaction = os.clock() + 2
end
end
local actionActive = false
for _, key in ipairs({"isRepairing", "isHealing", "isUnhooking", "isExiting", "isVaulting", "isSliding", "isDroppingPallet"}) do
if context.script:GetAttribute(key) then actionActive = true; break end
end
if not actionActive then
local p = context.proximity.state
local chosen, point, ownerKind
local threat = X.Flags.SmartPallet and nearestTarget(X.DodgeRadius, "Killer", true)
if threat and X.Flags.PalletOnSwing then
local swinging = false
for track, killer in pairs(attackTracks) do if killer == threat.Parent and track.IsPlaying then swinging = true; break end end
if not swinging then threat = nil end
end
if X.Flags.AutoUnhook and p.unhookPoint then chosen, point = "startUnhook", p.unhookPoint
elseif threat and p.palletDropPoint then chosen, point = "startPalletDrop", p.palletDropPoint
elseif X.Flags.AutoHeal and p.healTarget and not (danger and X.Flags.StopHealThreat) then chosen, point, ownerKind = "startHeal", p.healTarget, "heal"
elseif X.Flags.AutoExit and p.exitPoint then chosen, point, ownerKind = "startExit", p.exitPoint, "exit"
elseif X.Flags.AutoRepair and p.generatorPoint and not (danger and X.Flags.StopRepairThreat) then chosen, point, ownerKind = "startRepair", p.generatorPoint, "repair"
elseif X.Flags.AutoEventPickup and p.pumpkin then chosen, point = "startPumpkin", p.pumpkin end
if chosen and point and point.Parent and (point.Position - root.Position).Magnitude <= X.AutoRange and due("interaction", 0.8) and type(actions[chosen]) == "function" then
local ok, err = pcall(actions[chosen], context, point)
if ok then X.Stats.Actions += 1; if ownerKind then ownedActions[context] = ownerKind end else warnOnce(chosen, err) end
end
end
end
end
end
local function itemRequests()
local c, h, root = alive()
if not c or input:GetFocusedTextBox() then return end
if X.Flags.AutoAdrenaline and usable(c, true) then
local tool = c:FindFirstChild("Adrenaline Shot")
if tool and tool:IsA("Tool") and tool:GetAttribute("usable") ~= false then
local knocked = c:GetAttribute("Knocked") == true or h.Health <= h.MaxHealth * 0.5
if (not knocked or (c:GetAttribute("HealProgress") or 0) >= 15) and h.Health / h.MaxHealth * 100 <= X.HealThreshold and due("adrenaline", 60) then
fire(knocked and "Items.Adrenaline Shot.Knocked" or "Items.Adrenaline Shot.Healthy", tool)
end
end
end
if X.Flags.AutoShadowClone and usable(c) and nearestTarget(14, "Killer", true) and due("shadowClone", 60) then
local tool = c:FindFirstChild("Shadow Clone")
local camera = workspace.CurrentCamera
if tool and tool:IsA("Tool") and camera then fire("Items.Shadow Clone.clonespawn", camera.CFrame.LookVector, c) else recent.shadowClone = nil end
end
end
local function parry(track, killer)
if not X.Flags.NativeAutoParry or destroyed or not track.IsPlaying then return end
local c, _, root = alive()
local enemyRoot = killer and killer:FindFirstChild("HumanoidRootPart")
if not c or not root or not enemyRoot or not usable(c) or input:GetFocusedTextBox() then return end
local delta = root.Position - enemyRoot.Position
local closing = (root.AssemblyLinearVelocity - enemyRoot.AssemblyLinearVelocity).Magnitude * X.ParryLead
if delta.Magnitude > X.ParryRange + math.min(3, closing) then return end
if X.Flags.ParryFacing and delta.Magnitude > 0.1 and enemyRoot.CFrame.LookVector:Dot(delta.Unit) < -0.1 then return end
local p = RaycastParams.new()
p.FilterType, p.FilterDescendantsInstances, p.RespectCanCollide = Enum.RaycastFilterType.Exclude, {c}, true
local hit = workspace:Raycast(root.Position, enemyRoot.Position - root.Position, p)
if hit and not hit.Instance:IsDescendantOf(killer) then return end
for context in pairs(contexts.Dagger) do
if own(context.character) and context.tool and context.tool.Parent == c and context:CanUse() and due("nativeParry", 0.25) then
task.spawn(function()
local ok, err = pcall(context.Parry, context)
if not ok then warnOnce("NativeAutoParry", err) end
end)
X.Stats.Actions += 1
return
end
end
if X.Flags.ParryAutoEquip then
local backpack = player:FindFirstChildOfClass("Backpack")
local dagger = backpack and backpack:FindFirstChild("Parrying Dagger")
local h = c:FindFirstChildOfClass("Humanoid")
if dagger and h and due("equipDagger", 1) then h:EquipTool(dagger) end
end
end
local attackIds = {
["110355011987939"]=true,["139369275981139"]=true,["117042998468241"]=true,["133963973694098"]=true,
["113255068724446"]=true,["74968262036854"]=true,["118907603246885"]=true,["78432063483146"]=true,
["129784271201071"]=true,["122812055447896"]=true,["138720291317243"]=true,["106871536134254"]=true,
["109402730355822"]=true,["111920872708571"]=true,["105374834496520"]=true,["137795837089724"]=true,["121216847022485"]=true}
local function attackLike(animation, name)
local id = animation and tostring(animation.AnimationId):match("%d+")
if id and attackIds[id] then return true end
name = (name or animation and animation.Name or ""):lower()
for _, word in ipairs({"attack", "swing", "slash", "melee", "lunge", "cleave", "stab"}) do if name:find(word, 1, true) then return true end end
return false
end
local function bindKiller(character)
if killerConnections[character] then return end
local list, bound = {}, setmetatable({}, {__mode = "k"})
killerConnections[character] = list
local function watch(value)
if value:IsA("Animation") and attackLike(value) then
local id = value.AnimationId:match("%d+")
if id then attackIds[id] = true end
end
if not value:IsA("Animator") or bound[value] then return end
bound[value] = true
local function played(track)
if not attackLike(track.Animation, track.Name) then return end
attackTracks[track] = character
parry(track, character)
end
list[#list + 1] = value.AnimationPlayed:Connect(played)
for _, track in ipairs(value:GetPlayingAnimationTracks()) do played(track) end
end
list[#list + 1] = character.DescendantAdded:Connect(watch)
for _, value in ipairs(character:GetDescendants()) do watch(value) end
end
local function clearKillers()
for _, list in pairs(killerConnections) do for _, connection in ipairs(list) do connection:Disconnect() end end
table.clear(killerConnections); table.clear(attackTracks)
end
local function refreshKillers()
if not X.Flags.NativeAutoParry and not X.Flags.SmartPallet then clearKillers(); return end
for c, list in pairs(killerConnections) do if not c.Parent then for _, connection in ipairs(list) do connection:Disconnect() end; killerConnections[c] = nil end end
for _, other in ipairs(players:GetPlayers()) do
local c = other.Character
if c and other ~= player and (c:HasTag("Killer") or other.Team and other.Team.Name:lower():find("killer", 1, true)) then bindKiller(c) end
end
end
local function solveBallistic(origin, target, velocity, speed, gravity, bias, high)
if typeof(origin) ~= "Vector3" or typeof(target) ~= "Vector3" or typeof(velocity) ~= "Vector3" or typeof(gravity) ~= "Vector3" or not finite(speed) or speed <= 0 then return end
local offset = target - origin
local function residual(t)
local displacement = offset + velocity * t - gravity * (0.5 * t * t)
return displacement:Dot(displacement) - speed * speed * t * t
end
local low, upper, previousTime, previousValue = nil, nil, 0.001, residual(0.001)
for i = 1, 100 do
local t = i * 0.04
local value = residual(t)
if previousValue * value <= 0 then
low, upper = previousTime, t
if not high then break end
end
previousTime, previousValue = t, value
end
if not low then return end
local leftValue = residual(low)
for _ = 1, 24 do
local middle = (low + upper) * 0.5
local value = residual(middle)
if leftValue * value <= 0 then upper = middle else low, leftValue = middle, value end
end
local flightTime = (low + upper) * 0.5
local required = offset + velocity * flightTime - gravity * (0.5 * flightTime * flightTime)
if required.Magnitude < 0.001 then return end
local q = required.Unit
bias = math.clamp(tonumber(bias) or 0, -0.9, 0.9)
local factor = q.Y * bias + math.sqrt(1 - bias * bias + q.Y * q.Y * bias * bias)
local direction = q * factor - Vector3.new(0, bias, 0)
if direction.Magnitude < 0.001 then return end
return direction.Unit, flightTime
end
X.SolveBallistic = solveBallistic
local function aimStep(dt)
local c = player.Character
if not c or not usable(c) or input:GetFocusedTextBox() or not input:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then return end
if not X.Flags.ChainAim and not X.Flags.FlaskAim then return end
if not c:GetAttribute("Butcher") and not c:GetAttribute("Cure") then return end
if c:GetAttribute("Butcher") and not X.Flags.ChainAim or c:GetAttribute("Cure") and not X.Flags.FlaskAim then return end
local target = nearestTarget(X.AimRange, "Survivor", true, X.AimFov)
local camera, root = workspace.CurrentCamera, c:FindFirstChild("HumanoidRootPart")
if not target or not camera or not root then return end
local point
if c:GetAttribute("Cure") then
local trajectory = mod("Killers.Cure.FlaskTrajectory")
if not trajectory then return end
local direction = solveBallistic(root.Position, target.Position, target.AssemblyLinearVelocity, trajectory.ThrowSpeed, trajectory.Gravity, trajectory.UpBias, X.Flags.FlaskHighArc)
if not direction then return end
point = camera.CFrame.Position + direction * 100
else
local chain = mod("Killers.Butcher.ChainProjectile")
local speed = chain and chain.SPEED or 140
local time = math.min((target.Position - root.Position).Magnitude / math.max(1, speed), 0.4)
point = target.Position + target.AssemblyLinearVelocity * time
end
camera.CFrame = camera.CFrame:Lerp(CFrame.lookAt(camera.CFrame.Position, point), 1 - math.exp(-X.AimSmooth * math.min(dt, 0.1)))
end
local function anyFlags()
for key, enabled in pairs(X.Flags) do if enabled and key ~= "ParryFacing" and key ~= "ParryAutoEquip" and key ~= "FlaskHighArc" and key ~= "PalletOnSwing" then return true end end
return false
end
function X.Refresh()
for key in pairs(specs) do applySpec(key) end
installHooks(); applyContexts(); refreshKillers()
end
function X.Set(key, enabled)
if destroyed then return end
X.Flags[key] = enabled == true
if key == "NativeAutoParry" or key == "AutoParryV2" then
X.Flags[key] = false
local parry=key=="NativeAutoParry"and X.PrimaryParry or X.SecondaryParry
if parry then
 if enabled then parry.Enable()else parry.Disable()end
end
return
end
if not enabled and (key == "AutoRepair" or key == "AutoHeal" or key == "AutoExit" or key == "AutoBandage") then stopOwned() end
X.Refresh()
if enabled then scanContexts() end
end
connections[#connections + 1] = run.Heartbeat:Connect(function(dt)
if destroyed or not anyFlags() then return end
local now = os.clock()
if now < nextStep then return end
nextStep = now + 0.1
local ok, err = pcall(function()
applyContexts()
if now >= nextScan then
nextScan = now + 3
scanContexts(); refreshKillers()
end
for track, killer in pairs(attackTracks) do
if track.IsPlaying then parry(track, killer) else attackTracks[track] = nil end
end
if now >= nextAction then nextAction = now + 0.25; nativeAutoActions(); itemRequests() end
end)
if not ok then warnOnce("Update", err) end
end)
connections[#connections + 1] = run.RenderStepped:Connect(function(dt)
if not destroyed and (X.Flags.ChainAim or X.Flags.FlaskAim) then
local ok, err = pcall(aimStep, dt); if not ok then warnOnce("AimAssist", err) end
end
end)
connections[#connections + 1] = player.CharacterRemoving:Connect(function()
scanGeneration += 1; stopOwned(); restoreContextChanges()
for _, group in pairs(contexts) do table.clear(group) end
table.clear(attackTracks)
end)
connections[#connections + 1] = player.CharacterAdded:Connect(function()
if anyFlags() then task.delay(1, function() if not destroyed then scanContexts() end end) end
end)
local definitions = {
{"Butcher","Chain","ChainCooldown","[Experimental] Fast Chain Recast","Reduces the wait between chain throws and recasts."},
{"Butcher","Chain","ChainNoThrowSlow","[Experimental] No Chain Throw Recovery","Removes the local slow after throwing or missing a chain."},
{"Butcher","Chain","ChainNoSlow","[Experimental] No Chain Movement Slow","Keeps your movement speed while a chain is active."},
{"Butcher","Chain","ChainMelee","[Experimental] Melee While Tethered","Allows local melee input during a chain action."},
{"Butcher","Chain","ChainRange","[Experimental] Extended Chain Range","Increases the local chain flight distance."},
{"Butcher","Chain","ChainSpeed","[Experimental] Faster Chain Projectile","Increases the local chain projectile speed."},
{"Butcher","Chain","ChainHitbox","[Experimental] Wider Chain Hitbox","Widens local chain contact detection."},
{"Butcher","Chain","ChainAngle","[Experimental] Chain Angle Unlock","Allows a wider chain aiming angle."},
{"Butcher","Aiming","ChainAim","Chain Aim Assist","Hold right mouse to lead a visible survivor with your chain."},
{"Butcher","Traps","TrapDistance","[Experimental] Distant Trap Placement","Moves the trap placement preview farther ahead."},
{"Butcher","Traps","TrapSlopes","[Experimental] Trap Slope Unlock","Allows local placement previews on steeper surfaces."},
{"Butcher","Traps","TrapNearHooks","[Experimental] Trap Near Hooks","Removes the local hook clearance restriction."},
{"Butcher","Traps","TrapOverlap","[Experimental] Trap Player Clearance","Removes the local player clearance restriction."},
{"Survivor","Auto Parry","NativeAutoParry","Auto Parry","Parries detected nearby killer windups and swings."},
{"Survivor","Auto Parry","AutoParryV2","AutoParry V2","Parries nearby attacks through the dagger remote."},
{"Items","Parrying Dagger","DaggerLowHealth","[Experimental] Low Health Parry","Allows local parry attempts at low health."},
{"Items","Parrying Dagger","DaggerSilence","[Experimental] Parry While Silenced","Allows local parry attempts while silenced."},
{"Items","Healing","AutoBandage","Auto Use Bandage","Starts your equipped bandage when your health drops."},
{"Items","Healing","BandageLowHealth","[Experimental] Low Health Bandage","Allows bandage use below the normal local health threshold."},
{"Items","Healing","AutoAdrenaline","[Experimental] Auto Adrenaline Shot","Attempts to use your equipped shot when health is low."},
{"Items","Gate","GateCooldown","[Experimental] Gate No Cooldown","Shortens the local wait after using or cancelling Gate."},
{"Items","Gate","GateCast","[Experimental] Instant Gate Cast","Shortens the local Gate activation hold."},
{"Items","Gate","GateLowHealth","[Experimental] Low Health Gate","Allows local Gate attempts at low health."},
{"Items","Twist of Fate","TwistJamRecovery","[Experimental] Fast Twist Unjam","Shortens local recovery after a jam."},
{"Items","Twist of Fate","TwistEmptyRecovery","[Experimental] Fast Empty Recovery","Shortens local recovery after an empty shot."},
{"Items","Twist of Fate","TwistNoAntiheal","[Experimental] No Twist Antiheal","Removes the local antiheal duration requested after a jam."},
{"Items","Riot Shield","ShieldHitbox","[Experimental] Shield Contact Range","Enlarges local killer contact detection during a shield rush."},
{"Items","Shadow Clone","AutoShadowClone","[Experimental] Panic Shadow Clone","Attempts to use your equipped clone when a killer gets close."},
{"Survivor","Automation","AutoRepair","Auto Start Repair","Starts repairing when a valid generator point is close."},
{"Survivor","Automation","AutoHeal","Auto Heal Nearby","Starts healing a valid nearby teammate."},
{"Survivor","Automation","AutoUnhook","Auto Rescue Nearby","Starts rescuing a nearby hooked teammate."},
{"Survivor","Automation","AutoExit","Auto Open Exit","Starts opening a nearby available exit."},
{"Survivor","Automation","AutoEventPickup","Auto Collect Nearby Pumpkins","Collects a nearby pumpkin when an interaction is available."},
{"Survivor","Automation","StopRepairThreat","Stop Repair Near Killer","Stops repairing when a visible killer gets close."},
{"Survivor","Automation","StopHealThreat","Stop Healing Near Killer","Stops healing when a visible killer gets close."},
{"Survivor","Pallet Assist","SmartPallet","Smart Auto Pallet","Drops a valid nearby pallet when a visible killer gets close."},
{"Survivor","Pallet Assist","PalletOnSwing","Pallet Only During Attack","Waits for a detected killer swing before dropping a pallet."},
{"Survivor","Pallet Assist","PalletLead","[Experimental] Early Pallet Drop","Extends local pallet anticipation and reduces stun arming delay."},
{"Rage","Interaction Tuning","InteractionNoLOS","[Experimental] Nearby Interaction Through Walls","Skips local sight checks for close interaction points."},
{"Rage","Interaction Tuning","HealWhileMoving","[Experimental] Heal Movement Tolerance","Raises the local movement limit for healing interactions."},
{"Rage","Interaction Tuning","FastEventPickup","[Experimental] Fast Event Pickup","Shortens local gift and pumpkin interaction holds."},
{"Rage","Interaction Tuning","VaultInputBuffer","Vault Input Buffer","Keeps vault input buffered for longer."},
{"Rage","Interaction Tuning","LocalActionLocks","[Experimental] Local Action Lock Bypass","Allows local interaction attempts during supported action locks."},
{"Killer","Combat Tuning","KillerRecovery","[Experimental] Fast Successful Hit Recovery","Shortens local recovery after supported successful attacks."},
{"Killer","Combat Tuning","KillerMoveCooldown","[Experimental] Fast Ability Recovery","Shortens local ability cooldown timers."},
{"Killer","Combat Tuning","KillerAttackLock","[Experimental] No Attack Input Lock","Removes the local wait before another attack input."},
{"Killer","Combat Tuning","FastKillerAlignment","[Experimental] Fast Action Alignment","Moves into nearby interaction positions faster."},
{"Killer","Combat Tuning","HookReach","[Experimental] Extended Hook Detection","Finds hook interaction points from farther away."},
{"Killer","Cure","FlaskAim","Cure Flask Aim Assist","Hold right mouse to lead a visible survivor along the flask arc."},
{"Killer","Cure","FlaskHighArc","Flask High Arc","Uses the higher flask trajectory while flask aim assist is active."},
}
function X.CreateUI(window)
local tabs, sections, sectionCount = {}, {}, 0
local function group(tab, section)
tabs[tab] = tabs[tab] or window:CreateTab({Name = tab})
local key = tab .. ":" .. section
if not sections[key] then
sectionCount += 1
sections[key] = tabs[tab]:CreateGroup({Name = section, Column = (sectionCount % 2 == 1) and "Left" or "Right"})
end
return sections[key]
end
for _, def in ipairs(definitions) do
local key = def[3]
local icon
if key=='NativeAutoParry'or key=='AutoParryV2'then
 local items=rs:FindFirstChild('Items');local dagger=items and items:FindFirstChild('Parrying Dagger')
 icon=dagger and dagger:IsA('Decal')and dagger.Texture or 'rbxassetid://76822757630703'
end
options[key] = group(def[1], def[2]):CreateToggle({Name = def[4], Description = def[5], Default = false, Icon=icon, Callback = function(value) X.Set(key, value) end})
end
local function slider(tab, section, key, name, low, high, rounding)
group(tab, section):CreateSlider({Name = name, Description = "Adjusts " .. name:lower() .. ".", Min = low, Max = high, Default = X[key], Rounding = rounding or 0,
Callback = function(value)
if finite(value) then X[key] = math.clamp(value, low, high); if key=="ParryRange"and X.PrimaryParry then X.PrimaryParry.SetRange(X[key])else X.Refresh()end end
end})
end
slider("Butcher","Chain","ChainRange","Chain Flight Range",50,200)
slider("Butcher","Chain","ChainSpeed","Chain Projectile Speed",140,400)
slider("Butcher","Chain","ChainRadius","Chain Contact Radius",1,8,1)
slider("Butcher","Traps","TrapDistance","Trap Placement Distance",2,16,1)
slider("Items","Riot Shield","ShieldRadius","Shield Hitbox Multiplier",1,3,1)
slider("Items","Healing","HealThreshold","Auto Item Health Percent",30,100)
slider("Survivor","Automation","AutoRange","Automation Distance",2,10,1)
slider("Survivor","Automation","ThreatStopRange","Stop Action Threat Distance",6,24,1)
slider("Survivor","Pallet Assist","DodgeRadius","Pallet Threat Distance",4,14,1)
slider("Butcher","Aiming","AimRange","Projectile Aim Range",20,180)
slider("Butcher","Aiming","AimFov","Projectile Aim FOV",40,400)
slider("Butcher","Aiming","AimSmooth","Projectile Aim Smoothness",3,30)
slider("Killer","Combat Tuning","RecoveryScale","Recovery Time Multiplier",0.02,1,2)
group("Rage","Diagnostics"):CreateButton({Name = "Refresh Module Contexts", Description = "Refreshes supported item and action controllers.", Callback = function() scanContexts(true) end})
group("Rage","Diagnostics"):CreateButton({Name = "Disable New Features", Description = "Turns off the added features and restores their changes.", Callback = function()
for key in pairs(X.Flags) do X.Set(key, false); if options[key] then options[key]:Set(false) end end
end})
group("Rage","Diagnostics"):CreateButton({Name = "Print Module Status", Description = "Prints controller and hook counts to the console.", Callback = function()
print("[Liquidation N4] contexts=" .. X.Stats.Contexts .. " patches=" .. X.Stats.Patches .. " actions=" .. X.Stats.Actions .. " errors=" .. X.Stats.Errors)
end})
end
function X.BindAutoParry(primary,secondary)
X.PrimaryParry=primary
X.SecondaryParry=secondary
X.ParryRange=primary.GetRange()
local a,b=primary.OnChanged,secondary.OnChanged
local function sync()
 local p,v=options.NativeAutoParry,options.AutoParryV2
 if p and p.Value~=primary.IsEnabled()then p:Set(primary.IsEnabled())end
 if v and v.Value~=secondary.IsEnabled()then v:Set(secondary.IsEnabled())end
end
primary.OnChanged=function()if a then a()end;sync()end
secondary.OnChanged=function()if b then b()end;sync()end
X.RestorePrimaryParry=function()primary.OnChanged=a;secondary.OnChanged=b end
end
function X.Cleanup()
if destroyed then return end
if X.NativeCommits then X.NativeCommits.Cleanup()end
if X.NativeOverrides then X.NativeOverrides.Cleanup()end
if X.RestorePrimaryParry then X.RestorePrimaryParry()end
stopOwned()
destroyed = true; scanGeneration += 1
clearKillers()
for _, connection in ipairs(connections) do connection:Disconnect() end
local names = {}; for name in pairs(groups) do names[#names + 1] = name end
for _, name in ipairs(names) do restore(name) end
for _, group in pairs(contexts) do table.clear(group) end
table.clear(cache); table.clear(X.Flags)
if banner then banner:Destroy() end
end
X.NativeCommits=(function()
    local N={Flags={},PreviewStep='Current charge'}
    local hooks,shooters={},{}
    local seen=setmetatable({},{__mode='k'})
    local disposed,scanning,epoch=false,false,0
    local nextScan,elapsed=0,0
    local screen,text,statusLabel
    local status='Enable a feature to inspect its controller.'
    local function report(value)
        if status==value then return end
        status=value
        if statusLabel then statusLabel:SetDesc(value)end
    end
    local function values(fn)
        local getter=getupvalues or debug and debug.getupvalues
        if type(getter)=='function'then
            local ok,result=pcall(getter,fn)
            if ok and type(result)=='table'then return result end
        end
        local single=getupvalue or debug and debug.getupvalue
        if type(single)~='function'then return end
        local result={}
        for i=1,32 do
            local ok,a,b=pcall(single,fn,i)
            if not ok then break end
            if a==nil and b==nil then break end
            result[i]=type(a)=='string'and b~=nil and b or a
        end
        return result
    end
    local function named(fn)
        if debug and type(debug.info)=='function'then local ok,name=pcall(debug.info,fn,'n');if ok and name and name~=''then return name end end
        local getter=getinfo or debug and debug.getinfo
        if type(getter)=='function'then local ok,result=pcall(getter,fn);if ok and type(result)=='table'then return result.name end end
    end
    local function scriptName(fn)
        if type(getfenv)~='function'then return end
        local ok,environment=pcall(getfenv,fn)
        local object=ok and type(environment)=='table'and environment.script
        if typeof(object)=='Instance'and object:IsA('ModuleScript')then return object.Name end
    end
    local function shotSignature(fn)
        local u=values(fn)
        if not u or type(u[3])~='table'or type(u[3].STEPS)~='table'or type(u[3].stepFor)~='function'or not finite(u[4])or typeof(u[5])~='Instance'then return false end
        local name=named(fn)
        if name=='shootNow'then return true end
        local constants=getconstants or debug and debug.getconstants
        if type(constants)=='function'then
            local ok,list=pcall(constants,fn)
            local roll,shots=false,false
            if ok and type(list)=='table'then for _,v in pairs(list)do if v=='tofRoll'then roll=true elseif v=='shots'then shots=true end end end
            return roll and shots
        end
        return false
    end
    local function readShot(fn,now,requestedStep)
        local u=values(fn)
        if not u then return end
        local tuning,started,item=u[3],u[4],u[5]
        if type(tuning)~='table'or type(tuning.STEPS)~='table'or type(tuning.stepFor)~='function'or not finite(started)then return end
        if typeof(item)~='Instance'or not item.Parent then return end
        local c=player.Character
        if not c or (u[7]~=c and not item:IsDescendantOf(c))then return end
        local roll=item:GetAttribute('tofRoll')
        local shots=item:GetAttribute('shots')
        if shots==nil then shots=1 end
        if not finite(shots)then return end
        local ok,step=pcall(tuning.stepFor,math.max(0,now-started))
        if not ok then return end
        step=requestedStep or (X.NativeOverrides and X.NativeOverrides.Flags.TwistCharge and 3)or step
        local config=tuning.STEPS[step]
        if type(config)~='table'then return end
        local threshold=shots>0 and config.jam or config.empty
        if not finite(threshold)then return end
        local known=finite(roll)and roll>=0 and roll<=1
        return {Item=item,Step=step,Roll=roll,Shots=shots,Threshold=threshold,Known=known,
            Jam=known and roll<threshold,Outcome=not known and 'UNKNOWN'or roll<threshold and 'JAM'or shots<=0 and 'EMPTY'or 'SHOT'}
    end
    local function bindShoot(fn)
        if hooks[fn]then return end
        local entry={Function=fn,Original=fn}
        if type(hookfunction)~='function'then hooks[fn]=entry;seen[fn]=true;shooters[#shooters+1]=entry;return end
        local function guard(...)
            if not disposed and N.Flags.JamGuard then
                local now=select(1,...)
                if finite(now)then
                    local prediction=readShot(entry.Original,now)
                    if prediction and prediction.Known and prediction.Jam then
                        report('Blocked a predicted Twist jam before the shot request.')
                        return false
                    end
                end
            end
            return entry.Original(...)
        end
        local ok,original=pcall(hookfunction,fn,guard)
        if not ok or type(original)~='function'then hooks[fn]=entry;seen[fn]=true;shooters[#shooters+1]=entry;return end
        entry.Hooked=true;entry.Original=original;hooks[fn]=entry;seen[fn]=true;seen[original]=true;shooters[#shooters+1]=entry
    end
    local sent=setmetatable({},{__mode='k'})
    local function bindBreak(fn)
        if hooks[fn]then return end
        local entry={Function=fn}
        local function commit(kind,target,id,character,...)
            if not disposed and ((N.Flags.FastBreak and kind=='generator')or (N.Flags.FastPallet and kind=='pallet'))and id~=nil and character==player.Character then
                local u=values(entry.Original)
                local validate,controller,state,mother=u and u[1],u and u[4],u and u[5],u and u[2]
                local activeCharacter=u and u[7]
                if type(validate)=='function'and type(controller)=='table'and type(controller.isActionToken)=='function'and type(state)=='table'and activeCharacter==character and typeof(mother)=='Instance'and typeof(target)=='Instance'and target.Parent then
                    local validOk,current=pcall(validate,kind,id,character)
                    if validOk and current then
                        local before=state.actionToken
                        local token=epoch
                        task.defer(function()
                            if disposed or token~=epoch or not ((kind=='generator'and N.Flags.FastBreak)or (kind=='pallet'and N.Flags.FastPallet))or player.Character~=character or not target.Parent then return end
                            if not finite(before)or state.actionToken~=before+1 or not state.isBreaking or mother:GetAttribute('InteractionAnswered')~=id then return end
                            local ok,valid=pcall(validate,kind,id,character)
                            if not ok or not valid or not controller.isActionToken(state.actionToken)then return end
                            if sent[character]==id then return end
                            local marker
                            if kind=='generator'then marker=remote('Generator.BreakGenMarker')
                            else marker=remote('Pallet.Jason.PalletBreakMarker')end
                            if not marker or not marker:IsA('RemoteEvent')then return end
                            sent[character]=id
                            local success
                            if kind=='generator'then success=pcall(marker.FireServer,marker,target,id,character,'Break')
                            else success=pcall(marker.FireServer,marker,id,character)end
                            if success then report('Early '..kind..' Break marker sent; server acceptance is not confirmed.')
                            else sent[character]=nil;report('Could not send '..kind..' commit.')end
                        end)
                    end
                end
            end
            return entry.Original(kind,target,id,character,...)
        end
        local ok,original=pcall(hookfunction,fn,commit)
        if ok and type(original)=='function'then entry.Hooked=true;entry.Original=original;hooks[fn]=entry;seen[fn]=true;seen[original]=true end
    end
    local function scan()
        if scanning or disposed then return end
        if type(getgc)~='function'and type(getconnections)~='function'then report('This executor cannot inspect the loaded controllers.');return end
        if (N.Flags.JamGuard or N.Flags.FastBreak or N.Flags.FastPallet)and type(hookfunction)~='function'then report('Function hooks are unavailable; only preview can work.')end
        scanning=true
        local token=epoch
        local objects={}
        if type(getgc)=='function'then
            local ok,result=pcall(getgc,true)
            if not ok then ok,result=pcall(getgc)end
            if ok and type(result)=='table'then objects=result end
        end
        local inspected={}
        local function collect(fn,depth)
            if type(fn)~='function'or inspected[fn]or seen[fn]then return end
            inspected[fn]=true
            if shotSignature(fn)then objects[#objects+1]=fn;return end
            if depth>0 then local u=values(fn);if u then for _,value in pairs(u)do if type(value)=='function'then collect(value,depth-1)end end end end
        end
        if type(getconnections)=='function'then
            local function signalFunctions(signal)
                local ok,list=pcall(getconnections,signal)
                if ok and type(list)=='table'then for _,connection in ipairs(list)do
                    local good,fn=pcall(function()return connection.Function end)
                    if good then collect(fn,3)end
                end end
            end
            signalFunctions(input.InputBegan);signalFunctions(input.InputEnded)
            local gui=player:FindFirstChildOfClass('PlayerGui')
            local mobile=gui and gui:FindFirstChild('Survivor-mob')
            local controls=mobile and mobile:FindFirstChild('Controls')
            if controls then for _,button in ipairs(controls:GetChildren())do if button:IsA('GuiButton')then signalFunctions(button.MouseButton1Down);signalFunctions(button.MouseButton1Up)end end end
        end
        if type(objects)=='table'then
            for i,fn in ipairs(objects)do
                if disposed or token~=epoch then break end
                if type(fn)=='function'and not seen[fn]then
                    local name=named(fn)
                    if (N.Flags.Preview or N.Flags.JamGuard)and shotSignature(fn)then
                        bindShoot(fn)
                    elseif name=='handleBreak'and (N.Flags.FastBreak or N.Flags.FastPallet) and type(hookfunction)=='function'and scriptName(fn)=='KillerActionController'then bindBreak(fn)end
                end
                if i%200==0 then task.wait()end
            end
        end
        scanning=false
    end
    local function hidePreview()if screen then screen.Enabled=false end end
    local function updatePreview()
        if not N.Flags.Preview then hidePreview();return end
        local now=tick()
        local prediction,source
        for i=#shooters,1,-1 do
            local entry=shooters[i]
            local current=readShot(entry.Original,now)
            if current then prediction,source=current,entry.Original;break end
        end
        if not prediction then hidePreview();return end
        local playerGui=player:FindFirstChildOfClass('PlayerGui')
        local crosshairGui,crosshair
        if playerGui then for _,candidate in ipairs(playerGui:GetChildren())do
            if candidate.Name=='TofCrosshair'and candidate:IsA('ScreenGui')and candidate.Enabled then
                local aim=candidate:FindFirstChild('Crosshair')
                if aim and aim.Visible then crosshairGui,crosshair=candidate,aim end
            end
        end end
        if not crosshair then hidePreview();return end
        local requested=tonumber(N.PreviewStep:match('%d+'))
        if requested then prediction=readShot(source,now,requested)or prediction end
        if not screen then
            screen=Instance.new('ScreenGui');screen.Name='LiquidationTwistPreview';screen.ResetOnSpawn=false;screen.DisplayOrder=45
            screen.Parent=player:FindFirstChildOfClass('PlayerGui')
            screen.IgnoreGuiInset=true
            text=Instance.new('TextLabel');text.Name='Outcome';text.AnchorPoint=Vector2.new(0,.5)
            text.Size=UDim2.fromOffset(188,30)
            text.BackgroundTransparency=1;text.BorderSizePixel=0
            text.Font=Enum.Font.RobotoMono;text.TextSize=11;text.TextColor3=Color3.fromRGB(217,222,219)
            text.TextXAlignment=Enum.TextXAlignment.Left;text.TextWrapped=false
            text.TextStrokeColor3=Color3.new(0,0,0);text.TextStrokeTransparency=.35;text.Parent=screen
        end
        screen.Enabled=true
        local camera=workspace.CurrentCamera
        local view=camera and camera.ViewportSize or Vector2.new(1280,720)
        local center=crosshair.AbsolutePosition+crosshair.AbsoluteSize*.5
        local scale=crosshair:FindFirstChildOfClass('UIScale')
        local offset=math.max(32,38*(scale and scale.Scale or 1))
        text.Position=UDim2.fromOffset(math.clamp(center.X+offset,4,math.max(4,view.X-192)),math.clamp(center.Y,18,math.max(18,view.Y-18)))
        local stages={}
        for i=1,3 do local shot=readShot(source,now,i);stages[i]=i..': '..(shot and shot.Outcome or 'UNKNOWN')end
        local message=string.format('Step %d | %s\n%s',prediction.Step,prediction.Outcome,table.concat(stages,'  '))
        if text.Text~=message then text.Text=message end
    end
    function N.Set(key,on)
        N.Flags[key]=on==true;epoch+=1;nextScan=0
        if not on and key=='Preview'then hidePreview()end
        if on then task.spawn(scan)end
    end
    local heartbeat=run.Heartbeat:Connect(function(dt)
        if disposed or not (N.Flags.FastBreak or N.Flags.FastPallet or N.Flags.JamGuard or N.Flags.Preview)then return end
        elapsed+=dt;if elapsed<.1 then return end;elapsed=0
        if os.clock()>=nextScan then nextScan=os.clock()+.75;task.spawn(scan)end
        updatePreview()
    end)
    local inputWatch=input.InputBegan:Connect(function()
        if not disposed and (N.Flags.Preview or N.Flags.JamGuard)then task.defer(scan)end
    end)
    function N.CreateUI(window)
        local killer=window:CreateTab({Name='Killer'}):CreateGroup({Name='Generator Commit',Column='Right'})
        killer:CreateToggle({Name='Fast Generator Break Commit',Default=false,Description='Sends an early Break marker for the active generator action.',Callback=function(on)N.Set('FastBreak',on)end})
        local twist=window:CreateTab({Name='Items'}):CreateGroup({Name='Twist Outcome',Column='Right'})
        twist:CreateToggle({Name='Twist Outcome Preview',Default=false,Callback=function(on)N.Set('Preview',on)end})
        twist:CreateCombobox({Name='Preview Charge Step',Options={'Current charge','Step 1','Step 2','Step 3'},Default='Current charge',Callback=function(value)N.PreviewStep=value or 'Current charge'end})
        twist:CreateToggle({Name='Twist Jam Guard',Default=false,Description='Blocks a predicted jam before shootNow sends the request.',Callback=function(on)N.Set('JamGuard',on)end})
        statusLabel=twist:CreateLabel({Text=status})
    end
    function N.Cleanup()
        if disposed then return end
        disposed=true;epoch+=1;heartbeat:Disconnect();inputWatch:Disconnect()
        if screen then screen:Destroy();screen=nil end
        for fn,entry in pairs(hooks)do if entry.Hooked then pcall(hookfunction,fn,entry.Original)end end
        table.clear(hooks);table.clear(seen);table.clear(shooters);table.clear(N.Flags)
    end
    return N
end)()

X.NativeOverrides=(function()
    local O={Flags={},EndlagSpeed=16,EndlagTime=.15,UnhookTime=.4,DashExtension=.2}
    local disposed=false
    local hooks,upvalues,watchers,labels={}, {}, {}, {}
    local dashStates=setmetatable({},{__mode='k'})
    local nextScan,scanning=0,false
    local callOriginal,callWrapper
    local lastCarry
    local function status(key,message)
        if labels[key]then labels[key]:SetDesc(message)end
    end
    local function active(key)return not disposed and O.Flags[key]==true end
    local function getValues(fn)
        local getter=getupvalues or debug and debug.getupvalues
        if type(getter)~='function'then return nil end
        local ok,result=pcall(getter,fn)
        return ok and type(result)=='table'and result or nil
    end
    local function source(fn)
        local ok,env=pcall(getfenv,fn)
        return ok and type(env)=='table'and env.script or nil
    end
    local function fnName(fn)
        local ok,name=pcall(function()return debug.info(fn,'n')end)
        return ok and name or nil
    end
    local function bind(fn,factory)
        if type(fn)~='function'or hooks[fn]or type(hookfunction)~='function'then return false end
        local entry={Target=fn}
        local wrapper=factory(function(...)return entry.Original(...)end)
        local ok,original=pcall(hookfunction,fn,wrapper)
        if not ok or type(original)~='function'then return false end
        entry.Original=original;hooks[fn]=entry;hooks[original]=entry
        return true
    end
    local function patchValue(fn,index,value)
        local setter=setupvalue or debug and debug.setupvalue
        if type(setter)~='function'then return false end
        local values=getValues(fn)
        if not values or type(values[index])~='number'then return false end
        local list=upvalues[fn]or {};upvalues[fn]=list
        local entry=list[index]
        if entry and values[index]~=entry.Applied then return false end
        if not entry then entry={Original=values[index]};list[index]=entry end
        local ok=pcall(setter,fn,index,value)
        if ok then entry.Applied=value end
        return ok
    end
    local function restoreValues()
        local setter=setupvalue or debug and debug.setupvalue
        if type(setter)=='function'then for fn,list in pairs(upvalues)do
            local values=getValues(fn)
            for index,entry in pairs(list)do if values and values[index]==entry.Applied then pcall(setter,fn,index,entry.Original)end end
        end end
        table.clear(upvalues)
    end
    local function shieldDirection(original,root,direction,...)
        if active('ShieldFacing')and player.Character and root:IsDescendantOf(player.Character)then
            local target=nearestTarget(25,'Killer',false)
            if target then
                local offset=target.Position-root.Position
                offset=Vector3.new(offset.X,0,offset.Z)
                if offset.Magnitude>.01 then direction=offset.Unit end
            end
        end
        return original(root,direction,...)
    end
    local function attachDash(state)
        if type(state)~='table'or not own(state.character)or dashStates[state]then return state end
        local raw=rawget(state,'stop')
        local original=state.stop
        if type(original)~='function'then return state end
        local entry={Original=original,Raw=raw};dashStates[state]=entry
        entry.Wrapper=function(self,reason)
            reason=reason or self.reason or 'finished'
            local c=self.character
            local safe=own(c)and c.Parent and self.root and self.root.Parent and not self.root.Anchored and self.humanoid and self.humanoid.Health>0
                and not c:GetAttribute('IsStunned')and not c:GetAttribute('IsCarrying')
            local override=(reason=='finished'and active('DashTime'))or (reason=='blocked'and active('DashCollision'))
            if safe and override then
                local now=os.clock()
                entry.Until=entry.Until or now+O.DashExtension
                if now<entry.Until then
                    self.finishing=false;self.reason=nil
                    if reason=='finished'then self.time=0 end
                    return
                end
            end
            return original(self,reason)
        end
        state.stop=entry.Wrapper
        return state
    end
    local function requestHook()
        if callWrapper or type(hookmetamethod)~='function'or type(getnamecallmethod)~='function'then return end
        local wrapper=function(self,...)
            if disposed or getnamecallmethod()~='FireServer'then return callOriginal(self,...)end
            local args=table.pack(...)
            if active('TwistCharge')and self==remote('Items.Twist of Fate.Fire')and args.n>=3 then
                args[3]=3
            elseif active('FlaskSilent')and self==remote('Killers.Cure.ThrowFlask')then
                -- Only rewrite an unambiguous (origin, unit direction, ...) request.
                if typeof(args[1])=='Vector3'and typeof(args[2])=='Vector3'and math.abs(args[2].Magnitude-1)<.05 then
                    local c=player.Character;local root=c and c:FindFirstChild('HumanoidRootPart')
                    local target=nearestTarget(X.AimRange,'Survivor',true,X.AimFov)
                    local tuning=mod('Killers.Cure.FlaskTrajectory')
                    if root and (args[1]-root.Position).Magnitude<=15 and target and tuning then
                        local direction=solveBallistic(args[1],target.Position,target.AssemblyLinearVelocity,tuning.ThrowSpeed,tuning.Gravity,tuning.UpBias,X.Flags.FlaskHighArc)
                        if direction then args[2]=direction;status('FlaskSilent','Throw direction updated using ballistic lead.')end
                    end
                else status('FlaskSilent','ThrowFlask schema differs: request left unchanged.')end
            end
            return callOriginal(self,table.unpack(args,1,args.n))
        end
        if type(newcclosure)=='function'then wrapper=newcclosure(wrapper)end
        local ok,original=pcall(hookmetamethod,game,'__namecall',wrapper)
        if ok and type(original)=='function'then callOriginal=original;callWrapper=wrapper end
    end
    local function cameraHook()
        local event=remote('Mechanics.cameshake')
        if not event then
            local remotes=rs:FindFirstChild('Remotes')
            event=remotes and remotes:FindFirstChild('cameshake',true)
        end
        if not event or type(getconnections)~='function'then return end
        local ok,list=pcall(getconnections,event.OnClientEvent)
        if not ok then return end
        for _,connection in ipairs(list)do
            local success,fn=pcall(function()return connection.Function end)
            local scriptObject=success and type(fn)=='function'and source(fn)
            if scriptObject and scriptObject.Name=='forgevfx and shakes'and fnName(fn)=='onCamShake'then
                bind(fn,function(original)return function(...)
                    if active('CameraBlock')then return end
                    return original(...)
                end end)
                status('CameraBlock','Only onCamShake is filtered; other event listeners are preserved.')
            end
        end
    end
    local function carryHook()
        if watchers.Carry then return end
        local event=remote('Carry.CarryAnim')
        if not event then return end
        watchers.Carry=event.OnClientEvent:Connect(function(_,token)
            if not active('CarrySkip')or token==nil or token==lastCarry then return end
            local c=player.Character
            if not c or not player.Team or not player.Team.Name:lower():find('killer',1,true)then return end
            lastCarry=token
            task.defer(function()
                if active('CarrySkip')and player.Character==c then
                    fire('Carry.CarryAnimDone',token)
                    status('CarrySkip','CarryAnimDone sent with the received token; server acceptance unconfirmed.')
                end
            end)
        end)
    end
    local function inspect()
        if disposed or scanning then return end
        scanning=true
        if active('CameraBlock')then cameraHook()end
        if active('CarrySkip')then carryHook()end
        local needs=active('ShieldEndlag')
        if needs and type(getgc)=='function'then
            local ok,list=pcall(getgc,true)
            if ok and type(list)=='table'then for i,fn in ipairs(list)do
                if disposed then break end
                if type(fn)=='function'and not hooks[fn]then
                    local name=fnName(fn)
                    if name=='startEndlag'and active('ShieldEndlag')then
                        local object=source(fn);local u=object and object.Name=='RiotShieldClient'and getValues(fn)
                        if u and type(u[1])=='number'and type(u[3])=='number'and type(u[6])=='number'and type(u[7])=='function'then
                            patchValue(fn,3,O.EndlagSpeed);patchValue(fn,6,O.EndlagTime)
                            local coast=getValues(u[7])
                            if coast and type(coast[10])=='number'then
                                patchValue(u[7],10,O.EndlagSpeed)
                                if type(coast[6])=='number'then patchValue(u[7],6,math.min(.5,O.EndlagTime))end
                            end
                            status('ShieldEndlag','Local recovery speed and duration updated.')
                        end
                    elseif name=='stopRushVisual'and active('ShieldEndlag')then
                        local object=source(fn);local u=object and object.Name=='RiotShieldClient'and getValues(fn)
                        if u and typeof(u[2])=='Instance'and type(u[3])=='number'then patchValue(fn,3,O.EndlagTime)end
                    end
                end
                if i%300==0 then task.wait()end
            end end
        end
        scanning=false
    end
    function O.Refresh()
        if active('UnhookTime')then
            local config=mod('Survivors.SurvivorConfig')
            if config then put('NativeUnhookTime',config,'UNHOOK_DURATION',O.UnhookTime)end
        else restore('NativeUnhookTime')end
        if active('ShieldEndlag')then
            local config=mod('Items.RiotShield.RiotShieldHitbox')
            if config then put('NativeShieldEndlag',config,'ENDLAG_SPEED',O.EndlagSpeed);put('NativeShieldEndlag',config,'ENDLAG_TIME',O.EndlagTime);put('NativeShieldEndlag',config,'ENDLAG_EASE_TIME',math.min(.5,O.EndlagTime))end
        else restoreValues();restore('NativeShieldEndlag')end
        if active('ShieldFacing')then
            wrap('NativeShieldFacing',mod('Items.RiotShield.RiotShieldHitbox'),'killerCFrame',function(original)return function(...)return shieldDirection(original,...)end end)
        else restore('NativeShieldFacing')end
        if active('DashTime')or active('DashCollision')then
            wrap('NativeDash',mod('Killers.HiddenMarkDash'),'new',function(original)return function(c,d,...)
                local state=original(c,d,...)
                return attachDash(state)
            end end)
        else
            restore('NativeDash')
            for state,entry in pairs(dashStates)do
                if state.stop==entry.Wrapper then state.stop=entry.Raw end
                if not state.stopped then pcall(entry.Original,state,'cancelled')end
                dashStates[state]=nil
            end
        end
        if active('TwistCharge')or active('FlaskSilent')then requestHook()end
        nextScan=0;task.spawn(inspect)
    end
    function O.Set(key,on)
        O.Flags[key]=on==true
        if key=='PalletCommit'then X.NativeCommits.Set('FastPallet',on)end
        O.Refresh()
    end
    local heartbeat=run.Heartbeat:Connect(function()
        if disposed or os.clock()<nextScan then return end
        local wanted=false;for _,on in pairs(O.Flags)do if on then wanted=true;break end end
        if not wanted then return end
        nextScan=os.clock()+1.5;task.spawn(inspect)
    end)
    function O.CreateUI(window)
        local function group(tab,name)return window:CreateTab({Name=tab}):CreateGroup({Name=name,Column='Right'})end
        local function toggle(g,key,title,description)
            g:CreateToggle({Name=title,Default=false,Description=description,Callback=function(on)O.Set(key,on)end})
        end
        local function slider(g,key,title,low,high,rounding)
            g:CreateSlider({Name=title,Min=low,Max=high,Default=O[key],Rounding=rounding or 0,Callback=function(value)if finite(value)then O[key]=math.clamp(value,low,high);O.Refresh()end end})
        end
        local twist=group('Items','Twist Outcome')
        toggle(twist,'TwistCharge','Twist Charge Override','Sets the outgoing Fire charge step to 3.')
        local actions=group('Killer','Action Commits')
        toggle(actions,'PalletCommit','Fast Pallet Break Commit','Commits the confirmed active pallet action early.')
        labels.PalletCommit=actions:CreateLabel({Text='Uses the current interaction ID and action token.'})
        toggle(actions,'CarrySkip','Carry Animation Skip','Sends CarryAnimDone with the received carry token.')
        labels.CarrySkip=actions:CreateLabel({Text='Waiting for an enabled carry action.'})
        local camera=group('Visual','Camera Effects')
        toggle(camera,'CameraBlock','Selective Camera Effect Block','Filters only the onCamShake callback.')
        labels.CameraBlock=camera:CreateLabel({Text='Other listeners remain connected.'})
        local shield=group('Items','Riot Shield')
        toggle(shield,'ShieldEndlag','Shield Endlag Override','Changes local recovery speed and duration.')
        labels.ShieldEndlag=shield:CreateLabel({Text='Applies to the loaded shield controller.'})
        slider(shield,'EndlagSpeed','Shield Endlag Speed',1,30)
        slider(shield,'EndlagTime','Shield Endlag Duration',.05,2,2)
        toggle(shield,'ShieldFacing','Shield Contact Faces Killer','Rotates the local contact box toward the nearest Killer.')
        local dash=group('Killer','Hidden Dash')
        toggle(dash,'DashTime','[Experimental] Override Dash Time Stop','Extends the local finished stop within a bounded extra window.')
        toggle(dash,'DashCollision','[Experimental] Override Dash Collision Stop','Delays blocked stops; death, stun and cancellation still stop the dash.')
        slider(dash,'DashExtension','Dash Extra Window',.05,.5,2)
        local flask=group('Killer','Cure')
        toggle(flask,'FlaskSilent','Flask Silent Aim','Ballistic lead for unambiguous ThrowFlask origin/direction requests.')
        labels.FlaskSilent=flask:CreateLabel({Text='Requires an outgoing (origin, unit direction) request; other schemas are left unchanged.'})
        local interactions=group('Survivor','Interactions')
        toggle(interactions,'UnhookTime','Local Unhook Time Override','Changes the local UNHOOK_DURATION configuration.')
        slider(interactions,'UnhookTime','Unhook Hold Duration',.1,3,2)
    end
    function O.Cleanup()
        if disposed then return end
        table.clear(O.Flags);O.Refresh();disposed=true
        heartbeat:Disconnect()
        for _,connection in pairs(watchers)do connection:Disconnect()end
        local restored={}
        for _,entry in pairs(hooks)do if not restored[entry]then restored[entry]=true;pcall(hookfunction,entry.Target,entry.Original)end end
        if callWrapper and type(getrawmetatable)=='function'then
            local ok,mt=pcall(getrawmetatable,game)
            if ok and mt.__namecall==callWrapper then pcall(hookmetamethod,game,'__namecall',callOriginal)end
        end
        restoreValues();table.clear(hooks)
    end
    return O
end)()

X.FeatureCount = #definitions
return X

