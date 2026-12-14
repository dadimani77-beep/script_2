local Liquidation = _G.Liquidation

local Survivor = {
    Connections = {},
    States = {}
}

local function isSurvivorTeam()
    local player = Liquidation.Player
    if not player then return false end
    
    local team = player.Team
    if not team then return false end
    
    return team.Name:lower():find("survivor") or team.Name == "Survivors" or team.Name == "Survivor"
end

local function setupTeamListener(callback)

    local teamChangedConn = Liquidation.Player:GetPropertyChangedSignal("Team"):Connect(callback)
    
    local function onCharacterAdded(character)
        task.wait(0.5) 
        callback()
    end
    
    local charAddedConn = Liquidation.Player.CharacterAdded:Connect(onCharacterAdded)
    
    task.spawn(callback)
    
    return {teamChangedConn, charAddedConn}
end


local Invisibility = {Active = false}
do
    local player, run, input = Liquidation.Player, Liquidation.Services.RunService, Liquidation.Services.UserInputService
    local session, starting = nil, false
    local binding = "LiquidationSurvivorClone_" .. player.UserId
    local function changed(value)
        Invisibility.Active = value
        Liquidation.States.InvisibilityEnabled = value
        if Invisibility.OnChanged then pcall(Invisibility.OnChanged, value) end
    end
    local function stop(restore)
        local s = session
        session = nil
        run:UnbindFromRenderStep(binding)
        if s then
            for _, c in ipairs(s.connections) do c:Disconnect() end
            if s.controls.moveFunction == s.move then s.controls.moveFunction = s.oldMove end
            if s.original.Parent then
                if restore and player.Character == s.original and s.root.Parent and s.cloneRoot.Parent and s.humanoid.Health > 0 then
                    s.root.CFrame = s.cloneRoot.CFrame
                    s.root.AssemblyLinearVelocity = s.cloneRoot.AssemblyLinearVelocity
                    s.root.AssemblyAngularVelocity = Vector3.zero
                end
                s.humanoid.AutoRotate = s.autoRotate
                for part, properties in pairs(s.parts) do
                    if part.Parent then part.CanCollide = properties[1]; part.LocalTransparencyModifier = properties[2] end
                end
            end
            local camera = workspace.CurrentCamera
            if camera and camera.CameraSubject == s.cloneHumanoid then
                camera.CameraSubject = player.Character == s.original and s.humanoid or (player.Character and player.Character:FindFirstChildOfClass("Humanoid"))
            end
            s.clone:Destroy()
        end
        changed(false)
    end
    function Invisibility.Disable() stop(true) end
    function Invisibility.Enable()
        if session or starting then return session ~= nil end
        starting = true
        local ok, err = pcall(function()
            assert(isSurvivorTeam(), "Survivor only")
            assert(not (Liquidation.Motion and Liquidation.Motion.Fly), "Disable Fly first")
            local original = player.Character
            local humanoid = original and original:FindFirstChildOfClass("Humanoid")
            local root = original and original:FindFirstChild("HumanoidRootPart")
            assert(humanoid and root and humanoid.Health > 0 and not root.Anchored, "Character unavailable")
            for _, name in ipairs({"IsCarried", "IsHooked", "IsTrapped", "IsStunned", "Knocked"}) do assert(not original:GetAttribute(name), "Character is busy") end
            local floor = workspace.FallenPartsDestroyHeight
            assert(root.Position.Y - 80 > floor + 25, "Not enough space above the destruction boundary")
            local scripts = player:FindFirstChild("PlayerScripts")
            local module = scripts and scripts:FindFirstChild("PlayerModule")
            assert(module, "Player controls unavailable")
            local controls = require(module):GetControls()
            assert(type(controls.moveFunction) == "function", "Player movement unavailable")
            local archivable = original.Archivable
            original.Archivable = true
            local cloned, clone = pcall(original.Clone, original)
            original.Archivable = archivable
            assert(cloned and clone, "Cannot clone character")
            local cloneHumanoid = clone:FindFirstChildOfClass("Humanoid")
            local cloneRoot = clone:FindFirstChild("HumanoidRootPart")
            if not cloneHumanoid or not cloneRoot then clone:Destroy(); error("Clone rig unavailable") end
            session = {original = original, humanoid = humanoid, root = root, clone = clone, cloneHumanoid = cloneHumanoid, cloneRoot = cloneRoot, controls = controls, oldMove = controls.moveFunction, parts = {}, connections = {}, autoRotate = humanoid.AutoRotate, tracks = {}, animations = {}}
            local s = session
            clone.Name = "LiquidationSurvivorClone"
            for _, object in ipairs(clone:GetDescendants()) do
                if object:IsA("LuaSourceContainer") or object:IsA("Tool") or object:IsA("Sound") or object:IsA("BillboardGui") or object:IsA("Highlight") or object:IsA("BodyMover") or object:IsA("VectorForce") or object:IsA("LinearVelocity") or object:IsA("AlignPosition") or object:IsA("AlignOrientation") then
                    object:Destroy()
                elseif object:IsA("BasePart") then
                    object.Anchored = false
                    object.CanTouch = false
                    object.CanQuery = false
                    object.LocalTransparencyModifier = 0
                    object.Transparency = math.max(object.Transparency, 0.55)
                elseif object:IsA("Decal") then object.Transparency = math.max(object.Transparency, 0.55)
                elseif object:IsA("ParticleEmitter") or object:IsA("Trail") or object:IsA("Beam") then object.Enabled = false end
            end
            cloneHumanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            cloneHumanoid.BreakJointsOnDeath = false
            clone:PivotTo(original:GetPivot())
            clone.Parent = workspace
            cloneRoot.AssemblyLinearVelocity = root.AssemblyLinearVelocity
            local animator = cloneHumanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", cloneHumanoid)
            for _, track in ipairs(animator:GetPlayingAnimationTracks()) do track:Stop(0) end
            for _, object in ipairs(original:GetDescendants()) do
                if object:IsA("BasePart") then s.parts[object] = {object.CanCollide, object.LocalTransparencyModifier}; object.CanCollide = false; object.LocalTransparencyModifier = 1
                elseif object:IsA("Animation") then
                    local name = (object.Name .. " " .. object.Parent.Name):lower()
                    for _, kind in ipairs({"idle", "walk", "run", "jump", "fall"}) do
                        if name:find(kind, 1, true) and not s.animations[kind] then
                            local loaded, track = pcall(animator.LoadAnimation, animator, object)
                            if loaded then track.Looped = kind ~= "jump"; s.animations[kind] = track end
                        end
                    end
                end
            end
            local sourceAnimator = humanoid:FindFirstChildOfClass("Animator")
            local function mirror(source)
                if session ~= s or not source.Animation or s.tracks[source] then return end
                local loaded, track = pcall(animator.LoadAnimation, animator, source.Animation)
                if loaded then
                    s.tracks[source] = track
                    track.Priority = source.Priority; track.Looped = source.Looped
                    track:Play(0.05, math.max(source.WeightCurrent, 0.01), source.Speed)
                    pcall(function() track.TimePosition = source.TimePosition end)
                end
            end
            if sourceAnimator then
                for _, track in ipairs(sourceAnimator:GetPlayingAnimationTracks()) do mirror(track) end
                table.insert(s.connections, sourceAnimator.AnimationPlayed:Connect(mirror))
            end
            s.move = function(_, direction, relative)
                if session == s then cloneHumanoid:Move(direction, relative) end
            end
            controls.moveFunction = s.move
            humanoid.AutoRotate = false
            table.insert(s.connections, input.JumpRequest:Connect(function() if session == s then cloneHumanoid.Jump = true end end))
            table.insert(s.connections, player.CharacterRemoving:Connect(function(character) if character == original then stop(false) end end))
            table.insert(s.connections, player:GetPropertyChangedSignal("Team"):Connect(function() if not isSurvivorTeam() then stop(true) end end))
            table.insert(s.connections, humanoid.Died:Connect(function() stop(false) end))
            table.insert(s.connections, cloneHumanoid.Died:Connect(function() stop(true) end))
            table.insert(s.connections, run.PreSimulation:Connect(function()
                if session ~= s then return end
                if player.Character ~= original or not original.Parent or not clone.Parent or humanoid.Health <= 0 then stop(false); return end
                if not isSurvivorTeam() or cloneRoot.Position.Y - 80 <= workspace.FallenPartsDestroyHeight + 25 or Liquidation.Motion and Liquidation.Motion.Fly then stop(true); return end
                for _, name in ipairs({"IsCarried", "IsHooked", "IsTrapped", "IsStunned", "Knocked"}) do if original:GetAttribute(name) then stop(false); return end end
                cloneHumanoid.WalkSpeed = humanoid.WalkSpeed
                cloneHumanoid.UseJumpPower = humanoid.UseJumpPower
                cloneHumanoid.JumpPower = humanoid.JumpPower
                cloneHumanoid.JumpHeight = humanoid.JumpHeight
                if humanoid.Jump then cloneHumanoid.Jump = true; humanoid.Jump = false end
                root.CFrame = cloneRoot.CFrame + Vector3.new(0, -80, 0)
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
                local state = cloneHumanoid:GetState()
                local kind = state == Enum.HumanoidStateType.Jumping and "jump" or state == Enum.HumanoidStateType.Freefall and "fall" or cloneHumanoid.MoveDirection.Magnitude > 0.05 and "walk" or "idle"
                local locomotion = s.animations[kind] or kind == "walk" and s.animations.run
                for _, track in pairs(s.animations) do
                    if track == locomotion then if not track.IsPlaying then track:Play(0.12) end elseif track.IsPlaying then track:Stop(0.12) end
                end
                for source, track in pairs(s.tracks) do
                    if not source.IsPlaying then track:Stop(0.08); track:Destroy(); s.tracks[source] = nil
                    else track:AdjustSpeed(source.Speed); track:AdjustWeight(source.Priority.Value <= Enum.AnimationPriority.Movement.Value and 0 or source.WeightCurrent, 0.08) end
                end
            end))
            run:BindToRenderStep(binding, Enum.RenderPriority.Camera.Value - 2, function()
                if session == s and workspace.CurrentCamera then workspace.CurrentCamera.CameraSubject = cloneHumanoid end
            end)
            if workspace.CurrentCamera then workspace.CurrentCamera.CameraSubject = cloneHumanoid end
            root.CFrame = cloneRoot.CFrame + Vector3.new(0, -80, 0)
            root.AssemblyLinearVelocity = Vector3.zero
            changed(true)
        end)
        starting = false
        if not ok then stop(true); warn("[Liquidation] Invisibility: " .. tostring(err)) end
        return ok
    end
end

local Crosshair = (function()
    local enabled = false
    local rainbowEnabled = false
    local currentType = "crosshair"
    local screenGui = nil
    local frame = nil
    local rainbowConnection = nil
    local teamListeners = {}
    
    local crosshairTypes = {
        crosshair = {
            create = function(parent)
                local container = Instance.new("Frame")
                container.Name = "Crosshair"
                container.BackgroundTransparency = 1
                container.Size = UDim2.new(0, 20, 0, 20)
                container.Position = UDim2.new(0.5, -10, 0.5, -10)
                container.ZIndex = 999

                local line1 = Instance.new("Frame")
                line1.Name = "Line1"
                line1.BackgroundColor3 = Color3.new(1, 1, 1)
                line1.BorderSizePixel = 0
                line1.Size = UDim2.new(0, 2, 0, 12)
                line1.Position = UDim2.new(0.5, -1, 0.5, -6)
                line1.Parent = container
                
                local line2 = Instance.new("Frame")
                line2.Name = "Line2"
                line2.BackgroundColor3 = Color3.new(1, 1, 1)
                line2.BorderSizePixel = 0
                line2.Size = UDim2.new(0, 12, 0, 2)
                line2.Position = UDim2.new(0.5, -6, 0.5, -1)
                line2.Parent = container
                
                return container
            end
        },
        
        dot = {
            create = function(parent)
                local container = Instance.new("Frame")
                container.Name = "Crosshair"
                container.BackgroundTransparency = 1
                container.Size = UDim2.new(0, 10, 0, 10)
                container.Position = UDim2.new(0.5, -5, 0.5, -5)
                container.ZIndex = 999
                
                local dot = Instance.new("Frame")
                dot.Name = "Dot"
                dot.BackgroundColor3 = Color3.new(1, 1, 1)
                dot.BorderSizePixel = 0
                dot.Size = UDim2.new(1, 0, 1, 0)
                dot.Position = UDim2.new(0, 0, 0, 0)
                dot.Parent = container
                
                local corner = Instance.new("UICorner")
                corner.CornerRadius = UDim.new(1, 0)
                corner.Parent = dot
                
                return container
            end
        },
        
        circle = {
            create = function(parent)
                local container = Instance.new("Frame")
                container.Name = "Crosshair"
                container.BackgroundTransparency = 1
                container.Size = UDim2.new(0, 16, 0, 16)
                container.Position = UDim2.new(0.5, -8, 0.5, -8)
                container.ZIndex = 999
                
                local outerCircle = Instance.new("Frame")
                outerCircle.Name = "OuterCircle"
                outerCircle.BackgroundColor3 = Color3.new(1, 1, 1)
                outerCircle.BackgroundTransparency = 0.5
                outerCircle.BorderSizePixel = 0
                outerCircle.Size = UDim2.new(1, 0, 1, 0)
                outerCircle.Position = UDim2.new(0, 0, 0, 0)
                outerCircle.Parent = container
                
                local outerCorner = Instance.new("UICorner")
                outerCorner.CornerRadius = UDim.new(1, 0)
                outerCorner.Parent = outerCircle
                
                local innerCircle = Instance.new("Frame")
                innerCircle.Name = "InnerCircle"
                innerCircle.BackgroundColor3 = Color3.new(0, 0, 0)
                innerCircle.BorderSizePixel = 0
                innerCircle.Size = UDim2.new(0, 6, 0, 6)
                innerCircle.Position = UDim2.new(0.5, -3, 0.5, -3)
                innerCircle.Parent = container
                
                local innerCorner = Instance.new("UICorner")
                innerCorner.CornerRadius = UDim.new(1, 0)
                innerCorner.Parent = innerCircle
                
                return container
            end
        }
    }
    
    local function destroyCrosshair()
        if frame then
            frame:Destroy()
            frame = nil
        end
        
        if rainbowConnection then
            rainbowConnection:Disconnect()
            rainbowConnection = nil
        end
    end
    
    local function createCrosshair()
        destroyCrosshair()
        
        if not enabled then return end
        
        if not screenGui or not screenGui.Parent then
            screenGui = Instance.new("ScreenGui")
            screenGui.Name = "NexusCrosshair"
            screenGui.DisplayOrder = 999
            screenGui.ResetOnSpawn = false
            screenGui.IgnoreGuiInset = true
            screenGui.Parent = Liquidation.Player:WaitForChild("PlayerGui")
        end
        
        local crosshairConfig = crosshairTypes[currentType]
        if crosshairConfig then
            frame = crosshairConfig.create(screenGui)
            frame.Parent = screenGui
        end
    end
    
    local function updateRainbowEffect()
        if not rainbowEnabled or not frame then
            if rainbowConnection then
                rainbowConnection:Disconnect()
                rainbowConnection = nil
            end
            return
        end
        
        if rainbowConnection then
            rainbowConnection:Disconnect()
        end
        
        rainbowConnection = Liquidation.Services.RunService.RenderStepped:Connect(function()
            if not frame or not rainbowEnabled then return end
            
            local time = tick()
            local hue = (time % 5) / 5  
            local color = Color3.fromHSV(hue, 1, 1)
            
            if currentType == "crosshair" then
                local line1 = frame:FindFirstChild("Line1")
                local line2 = frame:FindFirstChild("Line2")
                if line1 then line1.BackgroundColor3 = color end
                if line2 then line2.BackgroundColor3 = color end
            elseif currentType == "dot" then
                local dot = frame:FindFirstChild("Dot")
                if dot then dot.BackgroundColor3 = color end
            elseif currentType == "circle" then
                local outerCircle = frame:FindFirstChild("OuterCircle")
                if outerCircle then outerCircle.BackgroundColor3 = color end
            end
        end)
    end
    
    local function updateCrosshairState()
        if enabled then
            createCrosshair()
            updateRainbowEffect()
        else
            destroyCrosshair()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.CrosshairEnabled = true
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
    
        table.insert(teamListeners, setupTeamListener(updateCrosshairState))
        
        updateCrosshairState()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.CrosshairEnabled = false
        Liquidation.States.RainbowCrosshairEnabled = false
        
        if rainbowConnection then
            rainbowConnection:Disconnect()
            rainbowConnection = nil
        end
        
        if frame then
            if currentType == "crosshair" then
                local line1 = frame:FindFirstChild("Line1")
                local line2 = frame:FindFirstChild("Line2")
                if line1 then line1.BackgroundColor3 = Color3.new(1, 1, 1) end
                if line2 then line2.BackgroundColor3 = Color3.new(1, 1, 1) end
            elseif currentType == "dot" then
                local dot = frame:FindFirstChild("Dot")
                if dot then dot.BackgroundColor3 = Color3.new(1, 1, 1) end
            elseif currentType == "circle" then
                local outerCircle = frame:FindFirstChild("OuterCircle")
                if outerCircle then outerCircle.BackgroundColor3 = Color3.new(1, 1, 1) end
            end
        end
        
        destroyCrosshair()
        
        if screenGui then
            screenGui:Destroy()
            screenGui = nil
        end
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end
    
    local function setType(typeName)
        if not crosshairTypes[typeName] then
            typeName = "crosshair"
        end
        
        currentType = typeName
        
        if enabled then
            updateCrosshairState()
        end
    end
    
    local function toggleRainbow(value)
        rainbowEnabled = value
        Liquidation.States.RainbowCrosshairEnabled = value
        
        if not value and frame then
            if currentType == "crosshair" then
                local line1 = frame:FindFirstChild("Line1")
                local line2 = frame:FindFirstChild("Line2")
                if line1 then line1.BackgroundColor3 = Color3.new(1, 1, 1) end
                if line2 then line2.BackgroundColor3 = Color3.new(1, 1, 1) end
            elseif currentType == "dot" then
                local dot = frame:FindFirstChild("Dot")
                if dot then dot.BackgroundColor3 = Color3.new(1, 1, 1) end
            elseif currentType == "circle" then
                local outerCircle = frame:FindFirstChild("OuterCircle")
                if outerCircle then outerCircle.BackgroundColor3 = Color3.new(1, 1, 1) end
            end
        end
        
        if enabled then
            updateRainbowEffect()
        end
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        SetType = setType,
        GetCurrentType = function() return currentType end,
        ToggleRainbow = toggleRainbow,
        IsRainbowEnabled = function() return rainbowEnabled end
    }
end)()

local TwistSilentAim = (function()
local enabled = false
local player, rs = Liquidation.Player, Liquidation.Services.ReplicatedStorage
local collection = game:GetService("CollectionService")
local env = getgenv and getgenv() or _G
local key = "LiquidationTwistAimHookV1"
local H = env[key]
if type(H) ~= "table" then H = {}; env[key] = H end
local module, replacement, original, handler, remote, updateConnection
local snapshot, lastUpdate = nil, 0
local function vector(v)
return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z and v.Magnitude < 1e7
end
local function isKiller(character, owner)
return character and (character:HasTag("Killer") or owner and owner.Team and owner.Team.Name:lower():find("killer", 1, true))
end
local function isSurvivor(character, owner)
return character and (character:HasTag("Survivor") or character:HasTag("SurvivorBot") or owner and owner.Team and owner.Team.Name:lower():find("survivor", 1, true))
end
local function exclusion(character)
local list, seen = {character}, {[character] = true}
for _, other in ipairs(Liquidation.Services.Players:GetPlayers()) do
local c = other.Character
if c and not seen[c] and isSurvivor(c, other) then list[#list + 1], seen[c] = c, true end
end
for _, tag in ipairs({"Survivor", "SurvivorBot"}) do
for _, c in ipairs(collection:GetTagged(tag)) do
if not seen[c] then list[#list + 1], seen[c] = c, true end
end
end
return list
end
local function muzzle(character)
local root = character and character:FindFirstChild("HumanoidRootPart")
if not root then return end
local center = root.Position + Vector3.new(0, 1.373, 0)
local point = (root.CFrame * CFrame.new(0.7, 1.373, -2.5)).Position
local delta = point - center
if delta.Magnitude < 0.001 then return center end
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.FilterDescendantsInstances = {character}
params.IgnoreWater = true
local hit = workspace:Blockcast(CFrame.lookAt(center, point), Vector3.new(0.5, 0.5, 0.5), delta, params)
return hit and hit.Position - delta.Unit * 0.5 or point
end
local function visible(origin, part, target, excluded)
local delta = part.Position - origin
if delta.Magnitude < 0.01 then return false end
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.IgnoreWater = true
local filter = table.clone(excluded)
for _ = 1, 12 do
params.FilterDescendantsInstances = filter
local hit = workspace:Blockcast(CFrame.lookAt(origin, part.Position), Vector3.new(0.5, 0.5, 0.5), delta, params)
if not hit then return true end
local object = hit.Instance
local accessory = object:FindFirstAncestorWhichIsA("Accessory")
if accessory then filter[#filter + 1] = accessory
elseif object:IsA("BasePart") and object.Transparency > 0.01 and object.Name ~= "HumanoidRootPart" and not object:HasTag("TrueInvis") then filter[#filter + 1] = object
elseif object:IsDescendantOf(target) then return true
else return false end
end
return false
end
local function aim(character)
if not enabled or character ~= player.Character then return end
local h = character and character:FindFirstChildOfClass("Humanoid")
if not h or h.Health <= 0 then return end
local origin = muzzle(character)
if not vector(origin) then return end
local excluded, checked = exclusion(character), {}
local nearest, distance = nil, 1000
local function inspect(c, owner)
if not c or c == character or checked[c] or not isKiller(c, owner) or not c:IsDescendantOf(workspace) then return end
checked[c] = true
local humanoid = c:FindFirstChildOfClass("Humanoid")
local root = c:FindFirstChild("HumanoidRootPart")
if not humanoid or humanoid.Health <= 0 or not root or not vector(root.Position) then return end
local d = (root.Position - origin).Magnitude
if d >= distance then return end
for _, name in ipairs({"UpperTorso", "Torso", "HumanoidRootPart", "Head"}) do
local part = c:FindFirstChild(name)
if part and part:IsA("BasePart") and vector(part.Position) and visible(origin, part, c, excluded) then
local delta = part.Position - origin
if delta.Magnitude > 0.01 then nearest, distance = delta.Unit, d; return end
end
end
end
for _, other in ipairs(Liquidation.Services.Players:GetPlayers()) do inspect(other.Character, other) end
for _, c in ipairs(collection:GetTagged("Killer")) do inspect(c) end
return nearest
end
local function refresh()
local character = player.Character
if not enabled or not character then snapshot = nil; return end
local owned = {}
for _, object in ipairs(character:GetDescendants()) do owned[object] = true end
local direction = aim(character)
snapshot = {Character = character, Owned = owned, Direction = direction, At = os.clock()}
return direction
end
local function rewrite(args)
local state = snapshot
if not enabled or not state or state.Character ~= player.Character or os.clock() - state.At > 0.2 or not vector(args[2]) or not state.Owned[args[1]] then return end
if state.Direction then args[2] = state.Direction; return true end
end
local function installHook()
if H.Installed then return true end
if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then return false end
local wrap = type(newcclosure) == "function" and newcclosure or function(f) return f end
local nextCall
local hook = wrap(function(self, ...)
local method = getnamecallmethod()
if method == "FireServer" and self == H.Remote and H.Handler then
local args = table.pack(...)
local ok, changed = pcall(H.Handler, args)
if type(setnamecallmethod) == "function" then setnamecallmethod(method) end
if ok and changed then return nextCall(self, table.unpack(args, 1, args.n)) end
end
return nextCall(self, ...)
end)
local ok, value = pcall(hookmetamethod, game, "__namecall", hook)
if not ok or type(value) ~= "function" then return false end
nextCall, H.Installed = value, true
return true
end
local function Disable()
enabled, Liquidation.States.TwistSilentAimEnabled = false, false
snapshot = nil
if updateConnection then updateConnection:Disconnect(); updateConnection = nil end
if H.Handler == handler then H.Handler, H.Remote = nil, nil end
if module and module.aimDirection == replacement then module.aimDirection = original end
module, replacement, original, handler, remote = nil, nil, nil, nil, nil
end
local function Enable()
if enabled then return true end
local remotes = rs:FindFirstChild("Remotes")
local items = remotes and remotes:FindFirstChild("Items")
local folder = items and items:FindFirstChild("Twist of Fate")
remote = folder and folder:FindFirstChild("Fire")
if not remote or not remote:IsA("RemoteEvent") then warn("[Liquidation] Twist Silent Aim: Fire remote unavailable"); return false end
local hooked = installHook()
enabled, Liquidation.States.TwistSilentAimEnabled = true, true
handler, H.Remote = rewrite, remote
H.Handler = handler
local modules = rs:FindFirstChild("Modules")
local itemModules = modules and modules:FindFirstChild("Items")
local twist = itemModules and itemModules:FindFirstChild("TwistOfFate")
local object = twist and twist:FindFirstChild("TwistoffateEffects")
if object then
local ok, value = pcall(require, object)
if ok and type(value) == "table" and type(value.aimDirection) == "function" then
local nextAim = value.aimDirection
local wrapper = function(character, frame)
if enabled and character == player.Character then
local ok, direction = pcall(refresh)
if ok and direction then return direction end
end
return nextAim(character, frame)
end
if pcall(function() value.aimDirection = wrapper end) then module, original, replacement = value, nextAim, wrapper end
end
end
pcall(refresh)
updateConnection = Liquidation.Services.RunService.Heartbeat:Connect(function()
if not enabled or os.clock() - lastUpdate < 0.05 then return end
lastUpdate = os.clock()
local ok = pcall(refresh)
if not ok then snapshot = nil end
end)
if not hooked and not module then Disable(); warn("[Liquidation] Twist Silent Aim: executor does not support an available aim hook"); return false end
return true
end
return {Enable = Enable, Disable = Disable, IsEnabled = function() return enabled end}
end)()

-- FAST VAULT --

local FastVault = (function()
    local enabled = false
    local hookInstalled = false
    local processing = false
    local originalNamecall = nil
    
    local VaultEvent = nil
    local VaultCompleteEvent = nil
    local PalletSlideEvent = nil
    local FastVaultRemote = nil
    
    local function setFlowstate()
        local character = Liquidation.Player.Character
        if character then
            pcall(character.SetAttribute, character, "Flowstate", true)
        end
    end
    
    local function setupHook()
        if hookInstalled then return true end
        
        local success = pcall(function()
            local Remotes = Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes")
            VaultEvent = Remotes.Window:WaitForChild("VaultEvent")
            VaultCompleteEvent = Remotes.Window:WaitForChild("VaultCompleteEvent")
            PalletSlideEvent = Remotes.Pallet:WaitForChild("PalletSlideEvent")
            FastVaultRemote = Remotes.Window:FindFirstChild("fastvault")
        end)
        
        if not success or not VaultEvent then return false end
        
        originalNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            if not enabled or processing then return originalNamecall(self, ...) end
            local method = getnamecallmethod()
            if method ~= "FireServer" then return originalNamecall(self, ...) end
            
            local args = {...}
            
            if self == VaultEvent and args[1] then
                setFlowstate()
                processing = true
                if FastVaultRemote then
                    FastVaultRemote:FireServer(Liquidation.Player)
                end
                VaultEvent:FireServer(args[1], true)
                processing = false
                return
            end
            
            if self == VaultCompleteEvent and args[1] then
                processing = true
                VaultCompleteEvent:FireServer(args[1], true)
                processing = false
                return
            end
            
            if self == PalletSlideEvent and args[1] then
                setFlowstate()
                processing = true
                if FastVaultRemote then
                    FastVaultRemote:FireServer(Liquidation.Player)
                end
                PalletSlideEvent:FireServer(args[1], true)
                processing = false
                return
            end
            
            return originalNamecall(self, ...)
        end))
        
        hookInstalled = true
        return true
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.FastVaultEnabled = true
        
        if not hookInstalled then
            setupHook()
        end
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.FastVaultEnabled = false
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end
    }
end)()

------ AUTO VICTORY (SURVIVOR) -----

local AutoVictory = (function()
    local enabled = false
    local lastFinishPos = nil
    local beatSurvivorDone = false
    local connection = nil
    local teamListeners = {}
    
    local function findExitPosition()
        local map = Liquidation.Services.Workspace:FindFirstChild("Map")
        if not map then return nil end
        
        local exitPos = nil
        
        if map:FindFirstChild("RooftopHitbox") or map:FindFirstChild("Rooftop") then
            exitPos = Vector3.new(3098.16, 454.04, -4918.74)
            return exitPos
        end
        
        if map:FindFirstChild("HooksMeat") then
            exitPos = Vector3.new(1546.12, 152.21, -796.72)
            return exitPos
        end
        
        if map:FindFirstChild("churchbell") then
            exitPos = Vector3.new(760.98, -20.14, -78.48)
            return exitPos
        end
        
        local finish = map:FindFirstChild("Finishline") or map:FindFirstChild("FinishLine") or map:FindFirstChild("Fininshline")
        if finish then
            if finish:IsA("BasePart") then
                exitPos = finish.Position
            elseif finish:IsA("Model") then
                local part = finish:FindFirstChildWhichIsA("BasePart")
                if part then exitPos = part.Position end
            end
            return exitPos
        end
        
        for _, obj in ipairs(map:GetDescendants()) do
            if obj.Name:lower():find("finish") then
                if obj:IsA("BasePart") then
                    exitPos = obj.Position
                    break
                elseif obj:IsA("Model") then
                    local part = obj:FindFirstChildWhichIsA("BasePart")
                    if part then 
                        exitPos = part.Position
                        break
                    end
                end
            end
        end
        
        if not exitPos then
            for _, obj in ipairs(map:GetDescendants()) do
                if obj:IsA("MeshPart") and obj.Material == Enum.Material.Limestone then
                    exitPos = Vector3.new(-947.90, 152.12, -7579.52)
                    break
                end
            end
        end
        
        if not exitPos then
            for _, obj in ipairs(map:GetDescendants()) do
                if obj:IsA("MeshPart") and obj.Material == Enum.Material.Leather then
                    exitPos = Vector3.new(1546.12, 152.21, -796.72)
                    break
                end
            end
        end
        
        return exitPos
    end
    
    local function teleportToExit()
        if not enabled then return end
        
        if not isSurvivorTeam() then 
            beatSurvivorDone = false
            lastFinishPos = nil
            return 
        end
        
        local character = Liquidation.getCharacter()
        if not character then return end
        
        local root = character:FindFirstChild("HumanoidRootPart")
        if not root then return end
        
        local exitPos = findExitPosition()
        if not exitPos then 
            return 
        end
        
        if lastFinishPos then
            local dist = (exitPos - lastFinishPos).Magnitude
            if dist > 50 then
                beatSurvivorDone = false
            end
        end
        
        if beatSurvivorDone then return end
        
        root.CFrame = CFrame.new(exitPos + Vector3.new(0, 3, 0))
        
        beatSurvivorDone = true
        lastFinishPos = exitPos
        
    end
    
    local function updateAutoVictory()
        if connection then
            connection:Disconnect()
            connection = nil
        end
        
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(function()
                if enabled and isSurvivorTeam() then
                    teleportToExit()
                end
            end)
        elseif enabled then
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.AutoVictoryEnabled = true
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        beatSurvivorDone = false
        lastFinishPos = nil
        
        table.insert(teamListeners, setupTeamListener(updateAutoVictory))
        
        updateAutoVictory()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.AutoVictoryEnabled = false
        
        if connection then
            connection:Disconnect()
            connection = nil
        end
        
        beatSurvivorDone = false
        lastFinishPos = nil
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        ResetState = function()
            beatSurvivorDone = false
            lastFinishPos = nil
        end
    }
end)()

-- AUTO VICTORY V2 (SURVIVOR) --

local AutoVictoryV2 = (function()
    local enabled = false
    local eventFired = false
    local teamListeners = {}
    
    local function getShowResultsEvent()
        local success, event = pcall(function()
            return Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Game"):WaitForChild("showresults")
        end)
        return success and event or nil
    end
    
    local function fireEventOnce()
        if eventFired then return end
        
        local Event = getShowResultsEvent()
        if Event then
            pcall(function()
                firesignal(Event.OnClientEvent)
                eventFired = true
            end)
        else
        end
    end
    
    local function resetEventState()
        eventFired = false
    end
    
    local function updateAutoVictoryV2State()
        if enabled and isSurvivorTeam() then
            resetEventState()
            fireEventOnce()
        else
            resetEventState()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.AutoVictoryV2Enabled = true
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        table.insert(teamListeners, setupTeamListener(updateAutoVictoryV2State))
        
        updateAutoVictoryV2State()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.AutoVictoryV2Enabled = false
        
        resetEventState()
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end
    }
end)()

-- NO SLOWDOWN --

local NoSlowdown = (function()
    local enabled = false
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.NoSlowdownEnabled = true
        Liquidation.Motion:Set("SurvivorNoSlow", {Role = "survivor", Multiplier = 1})
    end
    local function Disable()
        enabled = false
        Liquidation.States.NoSlowdownEnabled = false
        Liquidation.Motion:Remove("SurvivorNoSlow")
    end
    return {Enable = Enable, Disable = Disable, IsEnabled = function() return enabled end}
end)()

local AutoParry = (function()
    local enabled, generation, range = false, 0, 10
    local players, run = Liquidation.Services.Players, Liquidation.Services.RunService
    local localPlayer = Liquidation.Player
    local records, connections, pending = {}, {}, {}
    -- User supplied Killer animation IDs. Values are diagnostic names only.
    local PARRY_ANIMATIONS = {
        ['84926129581106'] = 'lungehold',
        ['123782306962803'] = 'lungeholdvm',
        ['81963230963908'] = 'attack',
        ['111427918159250'] = 'attackvm',
        ['129626174716003'] = 'lungehold',
        ['138606330835999'] = 'lungeholdvm',
        ['113691709436161'] = 'attack',
        ['132549827448757'] = 'attackvm',
        ['117042998468241'] = 'lungehold',
        ['104540716539347'] = 'frenzylungehold',
        ['79310600168078'] = 'attackfr',
        ['93902163029544'] = 'lungehold',
    }
    local unknownIds={}
    local function log(message)
        print('[AutoParry] '..message)
    end
    local function note(entry,key,message)
        entry.Logged=entry.Logged or {}
        if entry.Logged[key]then return end
        entry.Logged[key]=true;entry.LastReason=message
        log('ID '..entry.Id..' | '..message)
    end
    local function disconnect(list)for _,c in ipairs(list)do Liquidation.safeDisconnect(c)end;table.clear(list)end
    local function root(character)return character and character:FindFirstChild('HumanoidRootPart')end
    local function killer(player,character)
        return character and (character:HasTag('Killer') or player.Team and player.Team.Name:lower():find('killer',1,true))
    end
    local nativeContext, nativeModule
    local nativeHooks = {}
    local scanning, scanAt, invoking = false, 0, false

    local function capture(context)
        if not localPlayer.Character or type(context) ~= 'table' or rawget(context, 'character') ~= localPlayer.Character
            or rawget(context, 'player') ~= localPlayer then return end
        local tool, event = rawget(context, 'tool'), rawget(context, 'parryEvent')
        if typeof(tool) ~= 'Instance' or not tool:IsA('Tool') or not tool.Parent
            or typeof(event) ~= 'Instance' or not event:IsA('RemoteEvent')
            or type(context.CanUse) ~= 'function' or type(context.Parry) ~= 'function' then return end
        local previousTool = nativeContext and rawget(nativeContext, 'tool')
        if not nativeContext or not previousTool or not previousTool.Parent
            or nativeContext.character ~= localPlayer.Character or tool:IsDescendantOf(localPlayer.Character)
            or not previousTool:IsDescendantOf(localPlayer.Character) then nativeContext = context end
    end

    local function restoreNative()
        for i = #nativeHooks, 1, -1 do
            local hook = nativeHooks[i]
            if hook.Owner[hook.Key] == hook.Wrapper then hook.Owner[hook.Key] = hook.Original end
        end
        table.clear(nativeHooks)
        nativeContext, nativeModule = nil, nil
    end

    local function bindNative(token)
        local storage = Liquidation.Services.ReplicatedStorage
        local modules = storage and storage:FindFirstChild('Modules')
        local items = modules and modules:FindFirstChild('Items')
        local dagger = items and items:FindFirstChild('ParryingDagger')
        local script = dagger and dagger:FindFirstChild('ParryClient')
        if not script then log('ParryClient module unavailable'); return end
        local ok, module = pcall(require, script)
        if not enabled or generation ~= token then return end
        if not ok or type(module) ~= 'table' or type(module.Parry) ~= 'function' or type(module.CanUse) ~= 'function' then
            log('ParryClient could not be loaded'); return
        end
        nativeModule = module
        if table.isfrozen(module) then return end
        for _, key in ipairs({'CanUse', 'new'}) do
            local original = module[key]
            if type(original) == 'function' then
                local wrapper
                if key == 'CanUse' then
                    wrapper = function(context, ...)
                        if enabled and generation == token then pcall(capture, context) end
                        return original(context, ...)
                    end
                else
                    wrapper = function(...)
                        local result = table.pack(original(...))
                        if enabled and generation == token then pcall(capture, result[1]) end
                        return table.unpack(result, 1, result.n)
                    end
                end
                module[key] = wrapper
                nativeHooks[#nativeHooks + 1] = {Owner = module, Key = key, Original = original, Wrapper = wrapper}
            end
        end
    end

    local function discoverNative()
        if scanning or not enabled or os.clock() < scanAt then return end
        local current = nativeContext
        if current and current.character == localPlayer.Character and current.tool and current.tool.Parent
            and current.tool:IsDescendantOf(localPlayer.Character) then return end
        scanning = true
        scanAt = os.clock() + .5
        local token = generation
        local function currentRun() return enabled and generation == token end
        local ok, err = pcall(function()
            if type(getgc) == 'function' then
                for i, value in ipairs(getgc(true)) do
                    if not currentRun() then return end
                    if type(value) == 'table' and rawget(value, 'parryEvent') then capture(value) end
                    if i % 300 == 0 then task.wait() end
                end
            end
            local getter = type(getupvalues) == 'function' and getupvalues or debug and debug.getupvalues
            local input = Liquidation.Services.UserInputService
            if type(getconnections) == 'function' and type(getter) == 'function' and input then
                for _, connection in ipairs(getconnections(input.InputBegan)) do
                    if not currentRun() then return end
                    local readable, fn = pcall(function() return connection.Function end)
                    if readable and type(fn) == 'function' then
                        local success, values = pcall(getter, fn)
                        if success and type(values) == 'table' then for _, value in pairs(values) do capture(value) end end
                    end
                end
            end
        end)
        if generation == token then scanning = false end
        if not ok and currentRun() then log('Handler discovery failed: ' .. tostring(err)) end
    end

    local function invoke(entry)
        if invoking then note(entry, 'busy', 'Waiting: native Parry handler is still running'); return false end
        local context = nativeContext
        if not context or context.character ~= localPlayer.Character or not context.tool or not context.tool.Parent then
            note(entry, 'handler', 'Waiting for the existing ParryClient controller'); return false
        end
        local ok, canUse = pcall(context.CanUse, context)
        if not ok then note(entry, 'error', 'CanUse error: ' .. tostring(canUse)); return false end
        if not canUse then
            local reason = not context.tool:IsDescendantOf(localPlayer.Character) and 'dagger not equipped'
                or context.isSilenced and 'silenced' or context.isParryOnCooldown and 'cooldown'
                or context.isParryResolving and 'resolving' or 'busy or low health'
            note(entry, 'blocked_' .. reason, 'Native CanUse=false: ' .. reason)
            return false
        end
        invoking = true
        local token = generation
        local failed = false
        -- Штатный Parry ожидает завершения анимации: его очистку не прерываем.
        task.spawn(function()
            local success, err = pcall(context.Parry, context)
            failed = not success
            if enabled and generation == token then
                invoking = false
                if not success then note(entry, 'error', 'Native Parry error: ' .. tostring(err)) end
            end
        end)
        if failed then return false end
        note(entry, 'sent', ('Native ParryClient:Parry dispatched | animation time %.3fs'):format(entry.Track.TimePosition or 0))
        return true
    end

    local function tryAttack(record,track,entry)
        if not enabled or entry.Fired then return end
        if not isSurvivorTeam()then note(entry,'role','Skipped: own role is not Survivor');return end
        if not killer(record.Player,record.Character)then note(entry,'enemyrole','Skipped: target is no longer Killer');return end
        local a,b=root(localPlayer.Character),root(record.Character)
        if not a or not b then note(entry,'root','Skipped: own or Killer root missing');return end
        if not track.IsPlaying then note(entry,'stopped','Skipped: animation stopped');return end
        local offset=a.Position-b.Position
        if offset.Magnitude>range then note(entry,'range',('Skipped: distance %.1f > range %.1f'):format(offset.Magnitude,range));return end
        local character=localPlayer.Character
        local before=character and character:GetAttribute('ParryLands')
        if invoke(entry)then
            entry.Fired=true
            local token=generation
            task.delay(.5,function()
                if not enabled or token~=generation or localPlayer.Character~=character then return end
                local after=character:GetAttribute('ParryLands')
                if type(before)=='number'and type(after)=='number'and after>before then
                    note(entry,'result','ParryLands increased after input')
                else
                    note(entry,'result','No ParryLands increase observed in 0.5s; input sent, successful parry not confirmed')
                end
            end)
        end
    end
    local function played(record,track)
        if not enabled or not track or not killer(record.Player,record.Character)then return end
        local animation=track.Animation
        local id=animation and tostring(animation.AnimationId):match('%d+')
        if not id then return end
        if not PARRY_ANIMATIONS[id]then
            if not unknownIds[id]then
                unknownIds[id]=true
                log('Killer animation ID '..id..' | name '..tostring(animation and animation.Name or track.Name)..' | ignored: not in AutoParry table')
            end
            return
        end
        if pending[track]then return end
        log('Detected ID '..id..' | '..PARRY_ANIMATIONS[id]..(' | time %.3fs'):format(track.TimePosition or 0))
        local position=tonumber(track.TimePosition)or 0
        if position>.15 then log('ID '..id..' | skipped: detected late (>0.15s)');return end
        local now=os.clock()
        local entry={Record=record,Id=id,Track=track,At=now,Deadline=now+.12,Fired=false}
        pending[track]=entry
        tryAttack(record,track,entry)
    end
    local function bindCharacter(record,character)
        disconnect(record.CharacterConnections)
        for track,entry in pairs(pending)do if entry.Record==record then pending[track]=nil end end
        record.Character=character;record.Animators={}
        local function attach(object)
            if not object:IsA('Animator')or record.Animators[object]then return end
            record.Animators[object]=true
            table.insert(record.CharacterConnections,object.AnimationPlayed:Connect(function(track)played(record,track)end))
            for _,track in ipairs(object:GetPlayingAnimationTracks())do if track.TimePosition<=.18 then played(record,track)end end
        end
        table.insert(record.CharacterConnections,character.DescendantAdded:Connect(attach))
        for _,object in ipairs(character:GetDescendants())do attach(object)end
    end
    local function remove(player)
        local record=records[player];if not record then return end
        disconnect(record.Connections);disconnect(record.CharacterConnections);records[player]=nil
        for track,entry in pairs(pending)do if entry.Record==record then pending[track]=nil end end
    end
    local function add(player)
        if player==localPlayer or records[player]then return end
        local record={Player=player,Connections={},CharacterConnections={},Animators={}}
        records[player]=record
        table.insert(record.Connections,player.CharacterAdded:Connect(function(character)bindCharacter(record,character)end))
        table.insert(record.Connections,player.CharacterRemoving:Connect(function()disconnect(record.CharacterConnections);record.Character=nil end))
        if player.Character then bindCharacter(record,player.Character)end
    end
    local function Disable()
        if enabled then log('Disabled')end
        enabled=false;generation+=1;Liquidation.States.AutoParryEnabled=false
        invoking,scanning=false,false;restoreNative();disconnect(connections)
        for player in pairs(records)do remove(player)end
        table.clear(pending)
    end
    local function Enable()
        if enabled then return true end
        table.clear(unknownIds)
        log(('Enabled | trigger on animation detection | range %.1f'):format(range))
        enabled=true;generation+=1;scanAt=0;Liquidation.States.AutoParryEnabled=true
        local token=generation
        task.spawn(function()bindNative(token);if enabled and generation==token then discoverNative()end end)
        table.insert(connections,players.PlayerAdded:Connect(add));table.insert(connections,players.PlayerRemoving:Connect(remove))
        table.insert(connections,localPlayer.CharacterRemoving:Connect(function()nativeContext=nil;scanAt=0;table.clear(pending)end))
        for _,player in ipairs(players:GetPlayers())do add(player)end
        table.insert(connections,run.Heartbeat:Connect(function()
            local now=os.clock()
            if not scanning and now>=scanAt then task.spawn(discoverNative)end
            for track,entry in pairs(pending)do
                if entry.Fired then pending[track]=nil
                elseif not track.IsPlaying or now>entry.Deadline or entry.Record.Character~=entry.Record.Player.Character then
                    local reason=not track.IsPlaying and 'animation stopped' or entry.Record.Character~=entry.Record.Player.Character and 'Killer character replaced' or 'trigger window expired'
                    note(entry,'expired','Not triggered: '..reason..'; last reason: '..(entry.LastReason or 'attack input was not sent'))
                    pending[track]=nil
                else tryAttack(entry.Record,track,entry)end
            end
        end))
        return true
    end
    return {Enable=Enable,Disable=Disable,IsEnabled=function()return enabled end,SetRange=function(value)local n=tonumber(value);if n and n==n then range=math.clamp(n,0,20)end end,GetRange=function()return range end}
end)()


--  FAKE PARRY --

local FakeParry = (function()
    local enabled = false
    local animationId = "rbxassetid://127096285501517"
    local animationTrack = nil
    local characterConnection = nil
    local teamListeners = {}
    
    local function stopAnimation()
        if animationTrack then
            animationTrack:Stop()
            animationTrack = nil
        end
    end
    
    local function startAnimation()
        if not isSurvivorTeam() then return false end
        
        local character = Liquidation.getCharacter()
        if not character then return false end
        
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid then return false end
        
        local animation = Instance.new("Animation")
        animation.AnimationId = animationId
        
        animationTrack = humanoid:LoadAnimation(animation)
        if animationTrack then
            animationTrack:Play()
            
            animationTrack.Stopped:Connect(function()
                animationTrack = nil
            end)
            
            return true
        end
        
        return false
    end
    
    local function setupCharacterListeners()
        if characterConnection then
            characterConnection:Disconnect()
            characterConnection = nil
        end
        
        if not isSurvivorTeam() then return end
        
        local character = Liquidation.getCharacter()
        if character then
            local humanoid = character:FindFirstChildOfClass("Humanoid")
            if humanoid then
                humanoid.Died:Connect(stopAnimation)
            end
        end
        
        characterConnection = Liquidation.Player.CharacterAdded:Connect(function(newCharacter)
            if enabled and isSurvivorTeam() then
                task.wait(1) 
                
                local humanoid = newCharacter:WaitForChild("Humanoid", 5)
                if humanoid then
                            
                    humanoid.Died:Connect(stopAnimation)
                    
                    task.wait(0.5)
                            
                    startAnimation()
                end
            end
        end)
    end
    
    local function updateFakeParry()
        if not isSurvivorTeam() then
            stopAnimation()
            return
        end
        
        if enabled then
            setupCharacterListeners()
            if not startAnimation() then
            end
        else
            stopAnimation()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.FakeParryEnabled = true
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        table.insert(teamListeners, setupTeamListener(updateFakeParry))
        
        updateFakeParry()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.FakeParryEnabled = false
        
        stopAnimation()
        
        if characterConnection then
            characterConnection:Disconnect()
            characterConnection = nil
        end
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        RestartAnimation = function()
            if enabled and isSurvivorTeam() then
                stopAnimation()
                task.wait(0.1)
                startAnimation()
            end
        end
    }
end)()

local SelfRecovery = (function()
    -- Порог взят из SurvivorProximity.scan; таймеры ограничивают попытки ввода.
    local CONFIG = {DownedHealth = 50, Tick = 0.1, StartTimeout = 1, RetryDelay = 2,
        HoldTimeout = 40, MaxAttempts = 3, SnapshotTimeout = 1, MovementEpsilon = 0.05}
    local api = {}
    local player = Liquidation.Player
    local input = Liquidation.Services.UserInputService
    local virtual = Liquidation.Services.VirtualInputManager
    local enabled, starting, revision = false, false, 0
    local heartbeat, charAdded, teamChanged
    local hooks = {}
    local character, proximity, snapshotAt, activeContext, held, nativeActions, ownedContext
    local attempts, nextAttempt, pressedAt, accumulator = 0, 0, 0, 0
    local status = "OFF"
    local diagnostics = {Starts = 0, HealthGained = 0, Recovered = 0}

    local function setStatus(value)
        if status == value then return end
        status = value
        if api.OnStatusChanged then pcall(api.OnStatusChanged, value) end
    end

    local function release()
        local active = held
        held = nil
        if not active then return end
        pcall(function()
            if active.Mouse ~= nil then
                virtual:SendMouseButtonEvent(active.X, active.Y, active.Mouse, false, game, 0)
            else
                virtual:SendKeyEvent(false, active.Key, false, game)
            end
        end)
        local context = ownedContext
        ownedContext = nil
        if context and nativeActions and context.character == player.Character
            and context.script and context.script.Parent and context.script:GetAttribute("isHealing") == true then
            pcall(nativeActions.stopHeal, context)
        end
        nextAttempt = os.clock() + CONFIG.RetryDelay
    end

    local function resetCharacter()
        release()
        character = player.Character
        proximity, snapshotAt, activeContext = nil, nil, nil
        attempts, nextAttempt, accumulator = 0, 0, 0
    end

    local function install(owner, key, observe)
        local original = owner[key]
        assert(type(original) == "function", "Recovery handler unavailable: " .. key)
        local wrapper = function(...)
            local result = table.pack(original(...))
            if enabled then
                -- Результаты штатного обработчика и его аргументы сохраняются.
                local ok, err = pcall(observe, ...)
                if not ok then diagnostics.LastError = tostring(err) end
            end
            return table.unpack(result, 1, result.n)
        end
        owner[key] = wrapper
        hooks[#hooks + 1] = {Owner = owner, Key = key, Original = original, Wrapper = wrapper}
    end

    local function restore()
        for i = #hooks, 1, -1 do
            local entry = hooks[i]
            if entry.Owner[entry.Key] == entry.Wrapper then entry.Owner[entry.Key] = entry.Original end
        end
        table.clear(hooks)
    end

    local function press()
        if input:GetFocusedTextBox() then return false end
        local raw = player:GetAttribute("kb_interact")
        if type(raw) ~= "string" or raw == "" then raw = "MouseButton1" end
        local active = {}
        if raw == "MouseButton1" or raw == "MouseButton2" or raw == "MouseButton3" then
            local mouseType = Enum.UserInputType[raw]
            if input:IsMouseButtonPressed(mouseType) then return false end
            local point = input:GetMouseLocation()
            active.Mouse = raw == "MouseButton1" and 0 or raw == "MouseButton2" and 1 or 2
            active.X, active.Y = point.X, point.Y
        else
            local ok, key = pcall(function() return Enum.KeyCode[raw] end)
            if not ok or not key or key == Enum.KeyCode.Unknown or input:IsKeyDown(key) then return false end
            active.Key = key
        end
        held = active
        attempts += 1
        pressedAt = os.clock()
        local ok, err = pcall(function()
            if active.Mouse ~= nil then
                virtual:SendMouseButtonEvent(active.X, active.Y, active.Mouse, true, game, 0)
            else
                virtual:SendKeyEvent(true, active.Key, false, game)
            end
        end)
        if not ok then diagnostics.LastError = tostring(err); release(); return false end
        setStatus("Starting recovery")
        return true
    end

    local function tick(dt)
        accumulator += dt
        if accumulator < CONFIG.Tick then return end
        accumulator = 0
        if player.Character ~= character then resetCharacter() end
        if not isSurvivorTeam() then release(); setStatus("Waiting for Survivor team"); return end
        local human = character and character:FindFirstChildOfClass("Humanoid")
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if not human or not root or human.Health <= 0 then release(); setStatus("Waiting for character"); return end
        if human.Health > CONFIG.DownedHealth then
            if diagnostics.StartHealth and diagnostics.Character == character then
                diagnostics.HealthGained += math.max(0, human.Health - (diagnostics.LastHealth or human.Health))
                diagnostics.LastHealth = human.Health
                diagnostics.Recovered += 1
                diagnostics.StartHealth = nil
            end
            release(); attempts = 0; activeContext = nil
            setStatus("Waiting for downed state")
            return
        end
        for _, name in ipairs({"IsHooked", "IsCarried", "Trapped"}) do
            if character:GetAttribute(name) then release(); setStatus("Character is busy"); return end
        end
        local ragdoll = character:FindFirstChild("RagdollTrigger")
        if ragdoll and ragdoll.Value then release(); setStatus("Waiting for ragdoll"); return end
        if human.MoveDirection.Magnitude > CONFIG.MovementEpsilon or input:GetFocusedTextBox() then
            release(); setStatus("Waiting while stationary"); return
        end
        local native = activeContext and activeContext.character == character and activeContext.script
        if native and native.Parent and native.Enabled and native:GetAttribute("isHealing") == true then
            local last = diagnostics.LastHealth or human.Health
            diagnostics.HealthGained += math.max(0, human.Health - last)
            diagnostics.LastHealth = human.Health
            if held and os.clock() - pressedAt >= CONFIG.HoldTimeout then
                release(); setStatus("Recovery timeout")
            else
                setStatus("Recovering: " .. tostring(math.floor(human.Health)))
            end
            return
        end
        activeContext = nil
        if held then
            if os.clock() - pressedAt >= CONFIG.StartTimeout then release(); setStatus("No recovery response") end
            return
        end
        if attempts >= CONFIG.MaxAttempts then setStatus("Attempt limit: toggle to retry"); return end
        if os.clock() < nextAttempt then return end
        local context = proximity
        if not context or context.character ~= character or not snapshotAt or os.clock() - snapshotAt > CONFIG.SnapshotTimeout then
            setStatus("Waiting for recovery handler"); return
        end
        local nativeScript = context.script
        if not nativeScript or not nativeScript.Parent or not nativeScript.Enabled then
            setStatus("Waiting for recovery script"); return
        end
        -- Цель и доступность берём из штатного scan, ограничения не подменяем.
        if not context.state or context.state.healTarget ~= root or context.state.isMoving then
            setStatus("Waiting for native recovery"); return
        end
        if nativeScript:GetAttribute("isHealing") or nativeScript:GetAttribute("isRepairing") then return end
        press()
    end

    function api.Disable()
        revision += 1
        enabled, starting = false, false
        Liquidation.States.SelfRecoveryEnabled = false
        release()
        if heartbeat then heartbeat:Disconnect(); heartbeat = nil end
        if charAdded then charAdded:Disconnect(); charAdded = nil end
        if teamChanged then teamChanged:Disconnect(); teamChanged = nil end
        restore()
        proximity, snapshotAt, activeContext, character = nil, nil, nil, nil
        nativeActions, ownedContext = nil, nil
        diagnostics.StartHealth = nil
        setStatus("OFF")
        if api.OnChanged then pcall(api.OnChanged, false) end
    end

    function api.Enable()
        if enabled then return true end
        if starting then return false end
        revision += 1
        local token = revision
        starting = true
        setStatus("Loading recovery handlers")
        local ok, proximityModule, actions = pcall(function()
            local modules = Liquidation.Services.ReplicatedStorage:FindFirstChild("Modules")
            local folder = modules and modules:FindFirstChild("Survivors")
            assert(folder, "Survivor modules unavailable")
            return require(folder:FindFirstChild("SurvivorProximity")), require(folder:FindFirstChild("SurvivorActions"))
        end)
        if token ~= revision then return false end
        starting = false
        if not ok or type(proximityModule) ~= "table" or type(actions) ~= "table"
            or table.isfrozen(proximityModule) or table.isfrozen(actions) then
            diagnostics.LastError = not ok and tostring(proximityModule) or "Recovery modules unavailable"
            setStatus("Recovery handlers unavailable")
            return false
        end
        local installed, err = pcall(function()
            install(proximityModule, "scan", function(context)
                if context.character == player.Character then proximity = context; snapshotAt = os.clock() end
            end)
            install(actions, "startHeal", function(context, target)
                local current = player.Character
                local human = current and current:FindFirstChildOfClass("Humanoid")
                if context.character == current and current and human and human.Health > 0
                    and human.Health <= CONFIG.DownedHealth and target == current:FindFirstChild("HumanoidRootPart")
                    and context.script:GetAttribute("isHealing") == true then
                    activeContext = context
                    if held then ownedContext = context end
                    diagnostics.Starts += 1
                    diagnostics.Character = current
                    diagnostics.StartHealth, diagnostics.LastHealth = human.Health, human.Health
                end
            end)
            install(actions, "stopHeal", function(context)
                if activeContext == context then activeContext = nil; release() end
            end)
        end)
        if not installed then restore(); diagnostics.LastError = tostring(err); setStatus("Recovery hooks unavailable"); return false end
        nativeActions = actions
        enabled = true
        Liquidation.States.SelfRecoveryEnabled = true
        resetCharacter()
        heartbeat = Liquidation.Services.RunService.Heartbeat:Connect(tick)
        charAdded = player.CharacterAdded:Connect(resetCharacter)
        teamChanged = player:GetPropertyChangedSignal("Team"):Connect(function()
            release(); proximity, snapshotAt, activeContext = nil, nil, nil
        end)
        setStatus("Waiting for downed state")
        if api.OnChanged then pcall(api.OnChanged, true) end
        return true
    end

    function api.IsEnabled() return enabled end
    function api.GetStatus() return status end
    function api.GetDiagnostics()
        local result = table.clone(diagnostics)
        result.Status, result.Attempts = status, attempts
        return result
    end
    return api
end)()


-- HEALING -- (instant heal and silent heal) 

local healingStates = {
    silentHealRunning = false,
    instantHealRunning = false,
    lastHealTime = 0,
    healCooldown = 0.2
}

local function StartInstantHeal()
    Liquidation.States.InstantHealRunning = true
    healingStates.instantHealRunning = true
    
    Survivor.Connections.instantHeal = task.spawn(function()
        while healingStates.instantHealRunning do
            local char = Liquidation.getCharacter()
            local myRoot = char and char:FindFirstChild("HumanoidRootPart")
            
            if char and myRoot then
                local myPosition = myRoot.Position
                
                for _, target in ipairs(Liquidation.Services.Players:GetPlayers()) do
                    if target == Liquidation.Player then continue end
                    
                    if target.Character then
                        local targetRoot = target.Character:FindFirstChild("HumanoidRootPart")
                        if targetRoot then
                            local shouldHeal = true
                            
                            if not healingStates.silentHealRunning then
                                local distance = (myPosition - targetRoot.Position).Magnitude
                                shouldHeal = distance <= 15
                            end
                            
                            if shouldHeal then
                                local humanoid = target.Character:FindFirstChild("Humanoid")
                                if humanoid and humanoid.Health < humanoid.MaxHealth then
                                    pcall(function() 
                                        if Liquidation.Services.ReplicatedStorage.Remotes and 
                                           Liquidation.Services.ReplicatedStorage.Remotes.Healing then
                                            Liquidation.Services.ReplicatedStorage.Remotes.Healing.SkillCheckResultEvent:FireServer("success", 1, target.Character)
                                        end
                                    end)
                                end
                            end
                        end
                    end
                end
            end
            task.wait() 
        end
    end)
end

local function StopInstantHeal()
    healingStates.instantHealRunning = false
    Liquidation.States.InstantHealRunning = false
    Liquidation.safeDisconnect(Survivor.Connections.instantHeal)
end

local function SendStopHealEvent()
    pcall(function()
        if Liquidation.Services.ReplicatedStorage.Remotes and 
           Liquidation.Services.ReplicatedStorage.Remotes.Healing then
            local healEvent = Liquidation.Services.ReplicatedStorage.Remotes.Healing:FindFirstChild("HealEvent")
            if healEvent then
                healEvent:FireServer(false, false)
            end
        end
    end)
end

local function StartSilentHeal()
    if healingStates.silentHealRunning then return end
    
    healingStates.silentHealRunning = true
    Liquidation.States.SilentHealRunning = true
    local currentValue = true
    
    Survivor.Connections.silentHeal = task.spawn(function()
        while healingStates.silentHealRunning do
            local character = Liquidation.getCharacter()
            if not character or not Liquidation.getRootPart() then
                task.wait(0.4)
                continue
            end
            
            local humanoid = Liquidation.getHumanoid()
            if not humanoid or humanoid.Health <= 0 then
                task.wait(0.4)
                continue
            end
            
            local currentTime = tick()
            if currentTime - healingStates.lastHealTime < healingStates.healCooldown then
                task.wait(healingStates.healCooldown)
                continue
            end
            
            local needsHealing = false
            local playersHealed = 0
            
            for _, targetPlayer in ipairs(Liquidation.Services.Players:GetPlayers()) do
                if targetPlayer == Liquidation.Player then continue end
                
                if targetPlayer and targetPlayer.Character then
                    local targetHumanoid = targetPlayer.Character:FindFirstChildOfClass("Humanoid")
                    local targetRoot = targetPlayer.Character:FindFirstChild("HumanoidRootPart")
                    
                    if targetHumanoid and targetRoot and targetHumanoid.Health < targetHumanoid.MaxHealth then
                        needsHealing = true
                        playersHealed = playersHealed + 1
                        
                        if playersHealed <= 3 then
                            local args = {targetRoot, currentValue}
                            pcall(function() 
                                if Liquidation.Services.ReplicatedStorage.Remotes and 
                                   Liquidation.Services.ReplicatedStorage.Remotes.Healing then
                                    Liquidation.Services.ReplicatedStorage.Remotes.Healing.HealEvent:FireServer(unpack(args))
                                    healingStates.lastHealTime = tick()
                                    
                                    local healAnimRemote = Liquidation.Services.ReplicatedStorage.Remotes.Healing:FindFirstChild("HealAnim")
                                    if healAnimRemote then
                                        healAnimRemote:FireServer(false)
                                    end
                                end
                            end)
                        end
                    else
                        local args = {targetRoot, false}
                        pcall(function() 
                            if Liquidation.Services.ReplicatedStorage.Remotes and 
                               Liquidation.Services.ReplicatedStorage.Remotes.Healing then
                                Liquidation.Services.ReplicatedStorage.Remotes.Healing.HealEvent:FireServer(unpack(args))
                            end
                        end)
                    end
                end
            end
            
            if not needsHealing then 
                pcall(SendStopHealEvent)
            else 
                currentValue = not currentValue 
            end
            
            task.wait(0.1)
        end
        
        pcall(SendStopHealEvent)
    end)
end

local function StopSilentHeal()
    if not healingStates.silentHealRunning then return end
    
    healingStates.silentHealRunning = false
    Liquidation.States.SilentHealRunning = false
    
    task.wait(0.1)
    
    if Survivor.Connections.silentHeal then
        Liquidation.safeDisconnect(Survivor.Connections.silentHeal)
        Survivor.Connections.silentHeal = nil
    end
    
    pcall(function()
        if Liquidation.Services.ReplicatedStorage.Remotes and Liquidation.Services.ReplicatedStorage.Remotes.Healing then
            local healAnimRemote = Liquidation.Services.ReplicatedStorage.Remotes.Healing:FindFirstChild("HealAnim")
            if healAnimRemote then
                healAnimRemote:FireServer(false)
                healAnimRemote:FireServer(false)
            end
        end
    end)
    
    for i = 1, 2 do
        pcall(SendStopHealEvent)
        task.wait(0.05)
    end
    
    pcall(function()
        local character = Liquidation.getCharacter()
        if character then
            local humanoid = Liquidation.getHumanoid()
            if humanoid then
                humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
            end
        end
    end)
end

-- NO FALL -- 

local NoFall = (function()
    local enabled = false
    local hooked = false
    local originalNamecall = nil
    local mt = nil
    local teamListeners = {}
    
    local function getFallRemote()
        local success, remote = pcall(function()
            return Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Mechanics"):WaitForChild("Fall")
        end)
        return success and remote or nil
    end
    
    local function setupHook()
        if hooked then return end
        
        local fallRemote = getFallRemote()
        if not fallRemote then
            return false
        end
        
        mt = getrawmetatable(fallRemote)
        if not mt then
            return false
        end
        
        originalNamecall = mt.__namecall
        
        local wasReadonly = isreadonly and isreadonly(mt)
        if setreadonly then
            setreadonly(mt, false)
        end
        
        mt.__namecall = newcclosure(function(self, ...)
            local method = getnamecallmethod()
            
            if self == fallRemote and method == "FireServer" and enabled and isSurvivorTeam() then
                return nil 
            end
            
            return originalNamecall(self, ...)
        end)
        
        if setreadonly and wasReadonly then
            setreadonly(mt, true)
        end
        
        hooked = true
        return true
    end
    
    local function removeHook()
        if not hooked or not mt or not originalNamecall then return end
        
        local wasReadonly = isreadonly and isreadonly(mt)
        if setreadonly then
            setreadonly(mt, false)
        end
        
        mt.__namecall = originalNamecall
        
        if setreadonly and wasReadonly then
            setreadonly(mt, true)
        end
        
        hooked = false
        originalNamecall = nil
        mt = nil
    end
    
    local function updateNoFall()
        if enabled and isSurvivorTeam() then
            if not setupHook() then
                task.spawn(function()
                    for i = 1, 5 do
                        task.wait(1)
                        if enabled and isSurvivorTeam() and not hooked then
                            if setupHook() then break end
                        end
                    end
                end)
            end
        elseif enabled then
            removeHook()
        else
            removeHook()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.NoFallEnabled = true
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        table.insert(teamListeners, setupTeamListener(updateNoFall))
        
        updateNoFall()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.NoFallEnabled = false
        
        removeHook()
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end
    }
end)()

-- GATE TOOL --

local GateTool = (function()
    local toolInstance = nil
    local toolConnection = nil
    local teamListeners = {}

    local function CreateTool()
        if not Liquidation.Player:FindFirstChild("Backpack") then return nil end
        
        local existing = Liquidation.Player.Backpack:FindFirstChild("Gate")
        if existing then 
            pcall(function() 
                if toolConnection then
                    toolConnection:Disconnect()
                    toolConnection = nil
                end
                existing:Destroy() 
            end) 
        end
        
        local tool = Instance.new("Tool")
        tool.Name = "Gate"
        tool.RequiresHandle = false
        tool.CanBeDropped = false
        tool.ToolTip = "Gate Tool - Use to interact with gates"
        tool.Parent = Liquidation.Player.Backpack
        
        tool.ManualActivationOnly = true
        
        return tool
    end

    local function UseGate()
        if not isSurvivorTeam() then return false end
        
        local success = pcall(function()
            local remotes = Liquidation.Services.ReplicatedStorage:FindFirstChild("Remotes")
            if remotes then
                local items = remotes:FindFirstChild("Items")
                if items then
                    local gate = items:FindFirstChild("Gate")
                    if gate then
                        local gateEvent = gate:FindFirstChild("gate")
                        if gateEvent and gateEvent:IsA("RemoteEvent") then
                            gateEvent:FireServer()
                            return true
                        end
                    end
                end
                
                for _, remote in ipairs(remotes:GetDescendants()) do
                    if remote:IsA("RemoteEvent") and (remote.Name:lower() == "gate" or remote.Name:find("gate")) then
                        remote:FireServer()
                        return true
                    end
                end
            end
        end)
        
        if not success then
        end
        
        return success
    end

    local function updateGateTool()
        if Liquidation.States.GateToolEnabled and isSurvivorTeam() then
            toolInstance = CreateTool()
            if toolInstance then 
                toolConnection = toolInstance.Activated:Connect(function()
                    UseGate()
                end)
            end
        elseif Liquidation.States.GateToolEnabled then            
            if toolInstance then 
                pcall(function() 
                    if toolConnection then
                        toolConnection:Disconnect()
                        toolConnection = nil
                    end
                    toolInstance:Destroy() 
                end) 
                toolInstance = nil
            end
        else
            if toolInstance then 
                pcall(function() 
                    if toolConnection then
                        toolConnection:Disconnect()
                        toolConnection = nil
                    end
                    toolInstance:Destroy() 
                end) 
                toolInstance = nil
            end
        end
    end

    local function Enable()
        if Liquidation.States.GateToolEnabled then return end
        Liquidation.States.GateToolEnabled = true
        
            for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        table.insert(teamListeners, setupTeamListener(updateGateTool))
        
        updateGateTool()
        
        local charAddedConn = Liquidation.Player.CharacterAdded:Connect(function() 
            if Liquidation.States.GateToolEnabled then 
                task.wait(2)
                updateGateTool()
            end 
        end)
        
        table.insert(teamListeners, charAddedConn)
    end

    local function Disable()
        Liquidation.States.GateToolEnabled = false
        
        if toolConnection then
            Liquidation.safeDisconnect(toolConnection)
            toolConnection = nil
        end
        if toolInstance then 
            pcall(function() 
                toolInstance:Destroy() 
            end) 
            toolInstance = nil
        end
        
        local backpack = Liquidation.Player:FindFirstChild("Backpack")
        if backpack then
            local tool = backpack:FindFirstChild("Gate")
            if tool then 
                pcall(function() tool:Destroy() end) 
            end
        end
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end

    return {Enable=Enable, Disable=Disable}
end)()

-- ========== SKILL CHECKS ==========

local function createInstantSkillCore()
    local env = type(getgenv) == "function" and getgenv() or _G
    local player = Liquidation.Player
    local UIS = Liquidation.Services.UserInputService
    local RunService = Liquidation.Services.RunService
    local storage = Liquidation.Services.ReplicatedStorage
local InstantSkill=(function()
local enabled,scanning,queued=false,false,false
local epoch,nextScan,nextGC,count=0,0,0,0
local status='OFF'
local preparation
local visibleAt
local wakeVersion=0
local queueAttempt,startVisible
local frameSerial=0
local triggerDelay=.155
local character,sourceScript,checkGui,check,line,goal,remote,startEvent,handler,inputHandler,normalContext
local connections={}
local completed={}
local diagnostics={}
local perfectMinimum,perfectMaximum=102,116
local rangeSource='saved client source'
local observerKey='LiquidationVDInstantSkillObserverV5'
local observer=env[observerKey]
if type(observer)~='table'then observer={};env[observerKey]=observer end
local function capture(self,...)
local current=observer.Active
if not current or self~=current.Remote then return end
local result,amount,generator,point,id,owner=...
if id~=current.Id or owner~=current.Character or generator~=current.Generator or point~=current.Point then return end
local args=table.pack(...)
current.NativeResult,current.NativeAmount=result,amount
if current.ForcePerfect then args[1],args[2]='success',1;result,amount='success',1 end
current.Result,current.Amount=result,amount
current.LineRotation=current.Line.Rotation;current.GoalRotation=current.Goal.Rotation
return args
end
local function installObserver()
local wrap=type(newcclosure)=='function'and newcclosure or function(fn)return fn end
if not observer.Installed and type(hookmetamethod)=='function'and type(getnamecallmethod)=='function'then
local nextCall
local ok,original=pcall(hookmetamethod,game,'__namecall',wrap(function(self,...)
if getnamecallmethod()=='FireServer'then
local args=capture(self,...)
if args then return nextCall(self,table.unpack(args,1,args.n))end
end
return nextCall(self,...)
end))
if ok and type(original)=='function'then nextCall=original;observer.Installed=true end
end
end
local function connect(signal,fn)local c=signal:Connect(fn);connections[#connections+1]=c;return c end
local function readUpvalues(fn)
local getter=type(getupvalues)=='function'and getupvalues or debug and debug.getupvalues
if type(getter)=='function'then local ok,value=pcall(getter,fn);if ok and type(value)=='table'then return value end end
local get=debug and debug.getupvalue
if type(get)~='function'then return end
local values={}
for i=1,64 do
local args=table.pack(pcall(get,fn,i))
if args[1]then if args.n>=3 and type(args[2])=='string'then values[i]=args[3]else values[i]=args[2]end end
end
return values
end
local function readPerfectRange(fn)
perfectMinimum,perfectMaximum=102,116;rangeSource='saved client source'
local getter=type(getconstants)=='function'and getconstants or debug and debug.getconstants
if type(getter)~='function'then return end
local ok,constants=pcall(getter,fn)
if not ok or type(constants)~='table'then return end
local numbers,seen={},{}
for _,value in pairs(constants)do
if type(value)=='number'and value==value and math.abs(value)<=360 and math.abs(value)>=20 and not seen[value]then seen[value]=true;numbers[#numbers+1]=value end
end
local ordered,unique={},{}
for _,value in ipairs(constants)do
if type(value)=='number'and value==value and math.abs(value)<=360 and math.abs(value)>=20 and not unique[value]then unique[value]=true;ordered[#ordered+1]=value end
end
if #ordered==3 then
local high,neutral,low=ordered[1],ordered[2],ordered[3]
if low<high and high<neutral and high-low>=2 and high-low<=30 then perfectMinimum,perfectMaximum=low,high;rangeSource='live handler constants';return end
if high<neutral and neutral<low and neutral-high>=2 and neutral-high<=30 then perfectMinimum,perfectMaximum=high,neutral;rangeSource='live handler constants';return end
end
table.sort(numbers)
local candidates={}
for i=1,#numbers-1 do
local low,high=numbers[i],numbers[i+1]
if high-low>=2 and high-low<=30 then candidates[#candidates+1]={low,high}end
end
if #candidates==1 then perfectMinimum,perfectMaximum=candidates[1][1],candidates[1][2];rangeSource='live handler constants'
elseif seen[102]and seen[116]then perfectMinimum,perfectMaximum=102,116;rangeSource='live handler constants'end
end
local function setHandler(fn)
if handler~=fn then handler=fn;readPerfectRange(fn);if queueAttempt then queueAttempt()end end
end
local function matches(values,structural)
return values and values[4]==check and values[5]==line and values[6]==goal and values[7]==remote and values[11]==character and(structural or not normalContext or normalContext.Id==values[10]and normalContext.Generator==values[8]and normalContext.Point==values[9])
end
local function inspect(fn)
if type(fn)~='function'then return end
if type(getfenv)=='function'then local ok,scope=pcall(getfenv,fn);if ok and type(scope)=='table'and scope.script and scope.script~=sourceScript then return end end
local values=readUpvalues(fn);if not values then return end
if matches(values,true)then setHandler(fn)end
if values[4]==line and values[5]==goal and type(values[3])=='boolean'then
for _,child in pairs(values)do
if type(child)=='function'and matches(readUpvalues(child),true)then setHandler(child);inputHandler=fn;return end
end
end
end
local function discover()
if scanning or handler and inputHandler or os.clock()<nextScan or not check or not character then return end
scanning=true;nextScan=os.clock()+(check and check.Visible and .05 or .4)
local token,current,frame=epoch,character,check
local function currentRun()return enabled and epoch==token and character==current and check==frame end
local ok=pcall(function()
if type(getconnections)=='function'then
local success,list=pcall(getconnections,UIS.InputBegan)
if success and type(list)=='table'then for _,connection in ipairs(list)do
if not currentRun()then return end
local available,fn=pcall(function()return connection.Function end)
local success,on=pcall(function()return connection.Enabled end)
if available and(not success or on~=false)then inspect(fn)end
if handler and inputHandler then return end
end end
end
if type(getgc)=='function'and os.clock()>=nextGC then
nextGC=os.clock()+.75
local success,list=pcall(getgc,true)
if success and type(list)=='table'then for i,value in ipairs(list)do
if not currentRun()then return end
if type(value)=='function'then
local scoped=true
if type(getfenv)=='function'then
local good,scope=pcall(getfenv,value)
if good and type(scope)=='table'and scope.script and scope.script~=sourceScript then scoped=false end
end
if scoped then inspect(value)end
end
if handler and inputHandler then break end
if i%300==0 then task.wait()end
end end
end
end)
scanning=false
if not ok and enabled then status='Waiting for the skill-check handler'end
end
local function refresh()
local current=player.Character
local currentScript=current and current:FindFirstChild('Skillcheck-gen')
if current and not currentScript then
for _,child in ipairs(current:GetChildren())do if child:IsA('LocalScript')and child.Name:lower():find('skillcheck',1,true)and child.Name:lower():find('gen',1,true)then currentScript=child;break end end
end
local pg=player:FindFirstChild('PlayerGui');local screen=pg and pg:FindFirstChild('SkillCheckPromptGui')
if pg then
for _,candidate in ipairs(pg:GetChildren())do
if candidate:IsA('ScreenGui')and candidate.Name:find('SkillCheckPromptGui',1,true)==1 and candidate.Enabled then
local frame=candidate:FindFirstChild('Check')
if frame and frame.Visible and frame:FindFirstChild('Line')and frame:FindFirstChild('Goal')then screen=candidate;break end
end
end
end
local frame=screen and screen:FindFirstChild('Check')
local newLine=frame and frame:FindFirstChild('Line');local newGoal=frame and frame:FindFirstChild('Goal')
local remotes=storage:FindFirstChild('Remotes');local generator=remotes and remotes:FindFirstChild('Generator')
local event=generator and generator:FindFirstChild('SkillCheckResultEvent')
local incoming=generator and generator:FindFirstChild('SkillCheckEvent')
if current~=character or currentScript~=sourceScript or frame~=check or event~=remote or incoming~=startEvent or newLine~=line or newGoal~=goal then
for _,connection in ipairs(connections)do connection:Disconnect()end;table.clear(connections)
character,sourceScript,checkGui,check,remote,startEvent=current,currentScript,screen,frame,event,incoming
normalContext=nil;preparation=nil;visibleAt=nil;wakeVersion+=1
line,goal=newLine,newGoal
handler,inputHandler=nil,nil;nextScan=0;nextGC=0;table.clear(completed)
return true
end
end
local function attempt()
if not enabled or not character or player.Character~=character or not check or not check.Parent
or not checkGui or not checkGui.Enabled or not check.Visible or not line or not goal or not remote then return end
local source=sourceScript
if not source then status='Waiting for Skillcheck-gen';return end
if source.Enabled==false then status='Skillcheck-gen is disabled';return end
if not visibleAt then startVisible();return end
if not handler then status='Locating skill-check handler';nextScan=0;return end
if inputHandler then
local input=readUpvalues(inputHandler)
if not input or input[4]~=line or input[5]~=goal then inputHandler=nil;nextScan=0
elseif input[3]==true then status='Waiting for a generator check';return end
end
local values=readUpvalues(handler)
if not matches(values)then handler,inputHandler=nil,nil;nextScan=0;return end
local id=values[10]
if not inputHandler and not(normalContext and normalContext.Id==id and normalContext.Character==character and normalContext.Generator==values[8]and normalContext.Point==values[9])then status='Waiting for check context';return end
if type(id)~='string'or id==''or completed[id]then return end
local generator,point=values[8],values[9]
if typeof(generator)~='Instance'or typeof(point)~='Instance'or not generator.Parent or not point:IsDescendantOf(generator)then return end
local tween=values[3]
local rotation=goal.Rotation
if type(rotation)~='number'or rotation~=rotation then return end
if not preparation or preparation.Id~=id then
preparation={Id=id,ReadyFrame=frameSerial,ShownAt=visibleAt,ReadyAt=visibleAt+triggerDelay}
status='Preparing skill check'
end
if os.clock()<preparation.ReadyAt then return end
if tween then
local stopped=pcall(function()tween:Cancel()end)
if not stopped then status='Waiting for the check animation';return end
end
local current=readUpvalues(handler)
if not matches(current)or current[10]~=id then return end
local rotation=goal.Rotation
if type(rotation)~='number'or rotation~=rotation then return end
local minimum,maximum=rotation+perfectMinimum,rotation+perfectMaximum
local target=minimum+(maximum-minimum)*.5
local old=line.Rotation
line.Rotation=target
local actual=line.Rotation
if actual<minimum or actual>maximum then status='Perfect position unavailable';return end
local observation={Remote=remote,Id=id,Character=character,Generator=generator,Point=point,Line=line,Goal=goal}
observer.Active=observation
observation.ForcePerfect=false
local ok,failure=pcall(handler,'success')
if observer.Active==observation then observer.Active=nil end
local after=readUpvalues(handler)
diagnostics={Id=id,Result=observation.Result,Amount=observation.Amount,NativeResult=observation.NativeResult,NativeAmount=observation.NativeAmount,ServerConfirmed=false,Target=target,Line=observation.LineRotation or line.Rotation,Goal=observation.GoalRotation or rotation,Minimum=perfectMinimum,Maximum=perfectMaximum,RangeSource=rangeSource,Instant=true,ReadyFrame=preparation.ReadyFrame,TriggerDelay=triggerDelay,ShownAt=preparation.ShownAt,Elapsed=os.clock()-preparation.ShownAt,ResultOverride=observation.ForcePerfect,Error=not ok and tostring(failure)or nil}
if after and after[2]==true then
completed[id]=true
local perfect=observation.Result=='success'and observation.Amount==1
if perfect then count+=1;status='Sent success: '..count
elseif observation.Result=='neutral'then status='Neutral - checking range'
elseif observation.Result=='fail'then status='Missed - checking range'
else status='Result not confirmed'end
elseif not ok then
if line.Rotation==target then line.Rotation=old end
status='Handler not ready'
end
end
queueAttempt=function()
if queued or not enabled then return end
queued=true;local token=epoch
task.defer(function()
queued=false
if enabled and epoch==token then
local ok,message=pcall(attempt)
if not ok then diagnostics.Error=tostring(message);status='Check error: '..tostring(message)end
end
end)
end
startVisible=function()
if not enabled or not check or not check.Visible then return end
visibleAt=os.clock();preparation=nil;wakeVersion+=1
local version,token,frame=wakeVersion,epoch,check
task.delay(triggerDelay,function()
if not enabled or epoch~=token or wakeVersion~=version or check~=frame or not frame.Parent or not frame.Visible then return end
local ok,message=pcall(attempt)
if not ok then diagnostics.Error=tostring(message);status='Check error: '..tostring(message)end
end)
end
local function bind()
local remotes=storage:FindFirstChild('Remotes');local perks=remotes and remotes:FindFirstChild('KillerPerks');local scourge=perks and perks:FindFirstChild('kingscourge');local start=scourge and scourge:FindFirstChild('KingScourgeStart')
if start then connect(start.OnClientEvent,function(_,_,_,_,owner)if owner==character then normalContext=nil;visibleAt=nil;preparation=nil;wakeVersion+=1 end end)end
if startEvent then connect(startEvent.OnClientEvent,function(generator,point,id,owner,requestId)
if owner~=player.Character or owner~=character or type(id)~='string'then return end
local repair=owner:FindFirstChild('CheckInterractable')
if not repair or repair:GetAttribute('isRepairing')~=true or requestId and repair:GetAttribute('RepairRequestId')~=requestId then return end
normalContext={Id=id,Character=owner,Generator=generator,Point=point}
preparation=nil
completed[id]=nil;nextScan=0
if not scanning and(not handler or not inputHandler)then task.spawn(discover)end
queueAttempt()
end)end
if check then
connect(check:GetPropertyChangedSignal('Visible'),function()
preparation=nil;visibleAt=nil;wakeVersion+=1
if not check.Visible then table.clear(completed);return end
startVisible()
nextScan=0
if not scanning and(not handler or not inputHandler)then task.spawn(discover)end
queueAttempt()
end)
if goal then connect(goal:GetPropertyChangedSignal('Rotation'),function()if check.Visible then queueAttempt()end end)end
if check.Visible then startVisible()end
end
end
local heartbeat,render
local function Enable()
if enabled then return true end
if type(getupvalues)~='function'and not(debug and(type(debug.getupvalues)=='function'or type(debug.getupvalue)=='function'))then return false end
if type(getconnections)~='function'and type(getgc)~='function'then return false end
enabled=true;epoch+=1;installObserver();status='Waiting for a skill check';refresh();bind()
heartbeat=RunService.Heartbeat:Connect(function()
if refresh()then bind()end
if not scanning and(not handler or not inputHandler)and check and os.clock()>=nextScan then task.spawn(discover)end
end)
render=RunService.PreSimulation:Connect(function()frameSerial+=1;queueAttempt()end)
task.spawn(discover);queueAttempt();return true
end
local function Disable()
enabled=false;epoch+=1;queued=false;status='OFF';observer.Active=nil;preparation=nil;visibleAt=nil;wakeVersion+=1
if heartbeat then heartbeat:Disconnect();heartbeat=nil end
if render then render:Disconnect();render=nil end
for _,connection in ipairs(connections)do connection:Disconnect()end;table.clear(connections)
character,sourceScript,checkGui,check,line,goal,remote,startEvent,handler,inputHandler,normalContext=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
nextScan,nextGC=0,0;table.clear(completed)
end
return {Enable=Enable,Disable=Disable,IsEnabled=function()return enabled end,GetStatus=function()return status end,GetDiagnostics=function()return table.clone(diagnostics)end}
end)()

    return InstantSkill
end

local SkillChecks = (function()
    local CONFIG = {PerfectMin = 104, PerfectMax = 114, Circle = 360, KeyHold = 0.01}
    local player = Liquidation.Player
    local input = Liquidation.Services.UserInputService
    local virtual = Liquidation.Services.VirtualInputManager
    local instant = createInstantSkillCore()
    local mode, heartbeat, teamChanged, characterAdded, held
    local prompts = {}
    local perfectAPI, instantAPI = {}, {}

    local function release()
        local active = held
        held = nil
        if active then
            pcall(function()
                if active.Mouse then
                    virtual:SendMouseButtonEvent(active.X, active.Y, active.Mouse, false, game, 0)
                else
                    virtual:SendKeyEvent(false, active.Key, false, game)
                end
            end)
        end
    end

    local function press()
        if held or input:GetFocusedTextBox() then return false end
        local raw = player:GetAttribute("kb_skillcheck")
        if type(raw) ~= "string" or raw == "" then raw = "Space" end
        local active = {}
        if raw == "MouseButton1" or raw == "MouseButton2" or raw == "MouseButton3" then
            local position = input:GetMouseLocation()
            active.Mouse = raw == "MouseButton1" and 0 or raw == "MouseButton2" and 1 or 2
            active.X, active.Y = position.X, position.Y
        else
            local ok, key = pcall(function() return Enum.KeyCode[raw] end)
            if not ok or not key or key == Enum.KeyCode.Unknown then return false end
            active.Key = key
        end
        held = active
        local ok = pcall(function()
            if active.Mouse then
                virtual:SendMouseButtonEvent(active.X, active.Y, active.Mouse, true, game, 0)
            else
                virtual:SendKeyEvent(true, active.Key, false, game)
            end
        end)
        if not ok then release(); return false end
        task.delay(CONFIG.KeyHold, function() if held == active then release() end end)
        return true
    end

    local function tickPerfect()
        if mode ~= "perfect" or not isSurvivorTeam() then return end
        local character = player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local gui = player:FindFirstChild("PlayerGui")
        if not gui or not humanoid or humanoid.Health <= 0 then return end
        local seen = {}
        for _, screen in ipairs(gui:GetChildren()) do
            if screen:IsA("ScreenGui") and screen.Name:find("SkillCheckPromptGui", 1, true) == 1 then
                local check = screen:FindFirstChild("Check")
                local line = check and check:FindFirstChild("Line")
                local goal = check and check:FindFirstChild("Goal")
                if check and line and goal and screen.Enabled and check.Visible then
                    seen[check] = true
                    local state = prompts[check]
                    if not state or state.Goal ~= goal or state.Line ~= line or state.Rotation ~= goal.Rotation then
                        state = {Goal = goal, Line = line, Rotation = goal.Rotation, Fired = false}
                        prompts[check] = state
                    end
                    local delta = (line.Rotation - goal.Rotation) % CONFIG.Circle
                    if not state.Fired and delta >= CONFIG.PerfectMin and delta <= CONFIG.PerfectMax then
                        if press() then
                            -- Клоны окна получают тот же ввод: повторно в этом кадре не нажимаем.
                            for _, active in pairs(prompts) do active.Fired = true end
                            return
                        end
                    end
                end
            end
        end
        for check in pairs(prompts) do if not seen[check] then prompts[check] = nil end end
    end

    local function notify()
        if perfectAPI.OnChanged then pcall(perfectAPI.OnChanged, mode == "perfect") end
        if instantAPI.OnChanged then pcall(instantAPI.OnChanged, mode == "instant") end
    end

    local function updateTeam()
        if not isSurvivorTeam() then
            instant.Disable()
            release()
            table.clear(prompts)
        elseif mode == "instant" then
            instant.Enable()
        end
    end

    local function setMode(nextMode)
        if mode == nextMode then return true end
        if heartbeat then heartbeat:Disconnect(); heartbeat = nil end
        if teamChanged then teamChanged:Disconnect(); teamChanged = nil end
        if characterAdded then characterAdded:Disconnect(); characterAdded = nil end
        instant.Disable()
        release()
        table.clear(prompts)
        mode = nextMode
        Liquidation.States.autoSkillEnabled = mode == "perfect"
        Liquidation.States.instantSkillEnabled = mode == "instant"
        if mode == "instant" and isSurvivorTeam() then
            local ok, enabled = pcall(instant.Enable)
            if not ok or enabled ~= true then
                instant.Disable()
                mode = nil
                Liquidation.States.instantSkillEnabled = false
                notify()
                return false
            end
        end
        if mode then
            teamChanged = player:GetPropertyChangedSignal("Team"):Connect(updateTeam)
            characterAdded = player.CharacterAdded:Connect(function()
                release()
                table.clear(prompts)
            end)
            if mode == "perfect" then
                heartbeat = Liquidation.Services.RunService.Heartbeat:Connect(tickPerfect)
            end
        end
        notify()
        return true
    end

    function perfectAPI.Enable() return setMode("perfect") end
    function perfectAPI.Disable() if mode == "perfect" then setMode(nil) end end
    function perfectAPI.IsEnabled() return mode == "perfect" end
    function instantAPI.Enable() return setMode("instant") end
    function instantAPI.Disable() if mode == "instant" then setMode(nil) end end
    function instantAPI.IsEnabled() return mode == "instant" end
    function instantAPI.GetStatus()
        if mode ~= "instant" then return "OFF" end
        if not isSurvivorTeam() then return "Waiting for Survivor team" end
        return instant.GetStatus()
    end
    instantAPI.GetDiagnostics = instant.GetDiagnostics
    return {Perfect = perfectAPI, Instant = instantAPI, Cleanup = function() setMode(nil) end}
end)()
local AutoPerfectSkill = SkillChecks.Perfect
local InstantSkillCheck = SkillChecks.Instant


-- GAMEMODE (HEAL) --

local Gamemode = (function()
    local connection = nil
    local teamListeners = {}

    local function updateGamemode()
        if connection then
            connection:Disconnect()
            connection = nil
        end
        
        if Liquidation.States.autoHealEnabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(function()
                if not Liquidation.States.autoHealEnabled or not isSurvivorTeam() or not Liquidation.Player.Character then 
                    return 
                end
                local hum = Liquidation.Player.Character:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health < hum.MaxHealth then hum.Health = hum.MaxHealth end
            end)
            elseif Liquidation.States.autoHealEnabled then
        end
    end

    local function Enable()
        if Liquidation.States.autoHealEnabled then return end
        Liquidation.States.autoHealEnabled = true
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        table.insert(teamListeners, setupTeamListener(updateGamemode))
        
        updateGamemode()
    end

    local function Disable()
        Liquidation.States.autoHealEnabled = false
        
        if connection then
            connection:Disconnect()
            connection = nil
        end
        
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end

    return {Enable = Enable, Disable = Disable}
end)()

-- NO HITBOX --

local NoHitbox = (function()
    local teamListeners = {}

    local function updateNoHitbox(value)
        if not isSurvivorTeam() then 
            return 
        end
        
        local char = Liquidation.getCharacter()
        if not char then return end
        
        for _, part in ipairs(char:GetDescendants()) do 
            if part:IsA("BasePart") then 
                part.CanTouch = not value 
            end 
        end
        
        if value then
            Liquidation.Player.CharacterAdded:Connect(function(newChar)
                task.wait(1)
                if isSurvivorTeam() then
                    for _, part in ipairs(newChar:GetDescendants()) do 
                        if part:IsA("BasePart") then 
                            part.CanTouch = false 
                        end 
                    end
                end
            end)
        end
    end

    local function Enable()
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        
        teamListeners = {}
        
        table.insert(teamListeners, setupTeamListener(function()
            if Liquidation.States.NoHitboxEnabled then
                updateNoHitbox(true)
            end
        end))
        
        if isSurvivorTeam() and Liquidation.States.NoHitboxEnabled then
            updateNoHitbox(true)
        elseif Liquidation.States.NoHitboxEnabled then
        end
    end

    local function Disable()
        if isSurvivorTeam() then
            updateNoHitbox(false)
        end
        
            for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do
                    Liquidation.safeDisconnect(conn)
                end
            else
                Liquidation.safeDisconnect(listener)
            end
        end
        teamListeners = {}
    end

    return {Enable = Enable, Disable = Disable}
end)()

-- SPEED VAULT --

local SpeedVault = (function()
    local enabled = false
    local currentValue = 1.0
    local connection = nil
    local teamListeners = {}

    local function applyAttribute()
        if not enabled or not isSurvivorTeam() then return end
        local char = Liquidation.getCharacter()
        if not char then return end
        pcall(function() char:SetAttribute("vaultspeed", currentValue) end)
    end

    local function updateState()
        if connection then connection:Disconnect(); connection = nil end
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(applyAttribute)
        else
            local char = Liquidation.getCharacter()
            if char then pcall(function() char:SetAttribute("vaultspeed", nil) end) end
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.SpeedVaultEnabled = true
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
        table.insert(teamListeners, setupTeamListener(updateState))
        updateState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.SpeedVaultEnabled = false
        if connection then connection:Disconnect(); connection = nil end
        local char = Liquidation.getCharacter()
        if char then pcall(function() char:SetAttribute("vaultspeed", nil) end) end
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
    end

    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        SetValue = function(v) currentValue = v; if enabled then applyAttribute() end end
    }
end)()

-- SPEED HACK [ATTRIBUTE] --

local SpeedHackAttr = (function()
    local enabled, currentValue = false, 1
    local function apply()
        if enabled then Liquidation.Motion:Set("SpeedHack", {Role = "survivor", Multiplier = currentValue}) end
    end
    local function Enable()
        enabled, Liquidation.States.SpeedHackAttrEnabled = true, true
        apply()
    end
    local function Disable()
        enabled, Liquidation.States.SpeedHackAttrEnabled = false, false
        Liquidation.Motion:Remove("SpeedHack")
    end
    local function SetValue(value)
        value = tonumber(value)
        if not value or value ~= value then return end
        currentValue = math.clamp(value, 0.1, 10)
        apply()
    end
    return {Enable = Enable, Disable = Disable, IsEnabled = function() return enabled end, SetValue = SetValue}
end)()

local VaultDistance = (function()
    local enabled = false
    local currentValue = 5
    local connection = nil
    local teamListeners = {}

    local function applyAttribute()
        if not enabled or not isSurvivorTeam() then return end
        local char = Liquidation.getCharacter()
        if not char then return end
        pcall(function() char:SetAttribute("__VaultFireCount", currentValue) end)
    end

    local function updateState()
        if connection then connection:Disconnect(); connection = nil end
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(applyAttribute)
        else
            local char = Liquidation.getCharacter()
            if char then pcall(function() char:SetAttribute("__VaultFireCount", nil) end) end
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.VaultDistanceEnabled = true
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
        table.insert(teamListeners, setupTeamListener(updateState))
        updateState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.VaultDistanceEnabled = false
        if connection then connection:Disconnect(); connection = nil end
        local char = Liquidation.getCharacter()
        if char then pcall(function() char:SetAttribute("__VaultFireCount", nil) end) end
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
    end

    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        SetValue = function(v) currentValue = v; if enabled then applyAttribute() end end
    }
end)()

-- HEAL BOOST --

local HealBoost = (function()
    local enabled = false
    local currentValue = 1.0
    local connection = nil
    local teamListeners = {}

    local function applyAttribute()
        if not enabled or not isSurvivorTeam() then return end
        local char = Liquidation.getCharacter()
        if not char then return end
        pcall(function() char:SetAttribute("healboost", currentValue) end)
    end

    local function updateState()
        if connection then connection:Disconnect(); connection = nil end
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(applyAttribute)
        else
            local char = Liquidation.getCharacter()
            if char then pcall(function() char:SetAttribute("healboost", nil) end) end
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.HealBoostEnabled = true
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
        table.insert(teamListeners, setupTeamListener(updateState))
        updateState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.HealBoostEnabled = false
        if connection then connection:Disconnect(); connection = nil end
        local char = Liquidation.getCharacter()
        if char then pcall(function() char:SetAttribute("healboost", nil) end) end
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
    end

    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        SetValue = function(v) currentValue = v; if enabled then applyAttribute() end end
    }
end)()

-- REPAIR BOOST --

local RepairBoost = (function()
    local enabled = false
    local currentValue = 0
    local connection = nil
    local teamListeners = {}

    local function applyAttribute()
        if not enabled or not isSurvivorTeam() then return end
        local char = Liquidation.getCharacter()
        if not char then return end
        pcall(function() char:SetAttribute("repairboost", currentValue) end)
    end

    local function updateState()
        if connection then connection:Disconnect(); connection = nil end
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(applyAttribute)
        else
            local char = Liquidation.getCharacter()
            if char then pcall(function() char:SetAttribute("repairboost", nil) end) end
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.RepairBoostEnabled = true
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
        table.insert(teamListeners, setupTeamListener(updateState))
        updateState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.RepairBoostEnabled = false
        if connection then connection:Disconnect(); connection = nil end
        local char = Liquidation.getCharacter()
        if char then pcall(function() char:SetAttribute("repairboost", nil) end) end
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
    end

    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        SetValue = function(v) currentValue = v; if enabled then applyAttribute() end end
    }
end)()

-- BLEED BOOST --

local BleedBoost = (function()
    local enabled = false
    local currentValue = 0.0
    local connection = nil
    local teamListeners = {}

    local function applyAttribute()
        if not enabled or not isSurvivorTeam() then return end
        local char = Liquidation.getCharacter()
        if not char then return end
        pcall(function() char:SetAttribute("bleedboost", currentValue) end)
    end

    local function updateState()
        if connection then connection:Disconnect(); connection = nil end
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(applyAttribute)
        else
            local char = Liquidation.getCharacter()
            if char then pcall(function() char:SetAttribute("bleedboost", nil) end) end
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.BleedBoostEnabled = true
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
        table.insert(teamListeners, setupTeamListener(updateState))
        updateState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.BleedBoostEnabled = false
        if connection then connection:Disconnect(); connection = nil end
        local char = Liquidation.getCharacter()
        if char then pcall(function() char:SetAttribute("bleedboost", nil) end) end
        for _, listener in ipairs(teamListeners) do
            if type(listener) == "table" then
                for _, conn in ipairs(listener) do Liquidation.safeDisconnect(conn) end
            else Liquidation.safeDisconnect(listener) end
        end
        teamListeners = {}
    end

    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        SetValue = function(v) currentValue = v; if enabled then applyAttribute() end end
    }
end)()

-- VISUAL PARRY DISTANCE --

local ParryCircleVisual = (function()
    local enabled, folder, connection = false, nil, nil
    local color = Color3.fromRGB(95, 185, 135)
    local teamListeners, parts, directions, points = {}, {}, {}, {}
    local nextFilter, nextProjection, lastPosition, lastRadius, lastSurfaceAt = 0, 0, nil, nil, 0
    local world = Liquidation.Services.Workspace or workspace
    local COUNT, THICKNESS, OFFSET = 64, .045, .045
    local cast = RaycastParams.new()
    cast.FilterType, cast.IgnoreWater, cast.RespectCanCollide = Enum.RaycastFilterType.Exclude, true, true
    for i = 1, COUNT do
        local angle = (i - 1) * math.pi * 2 / COUNT
        directions[i] = Vector3.new(math.cos(angle), 0, math.sin(angle))
    end
    local function destroyCircle()
        if folder then folder:Destroy() end
        folder = nil
        table.clear(parts)
        table.clear(points)
        lastPosition, lastRadius = nil, nil
    end
    local function clearListeners()
        for _, listener in ipairs(teamListeners) do
            if type(listener) == 'table' and not listener.Disconnect then
                for _, c in ipairs(listener) do Liquidation.safeDisconnect(c) end
            else Liquidation.safeDisconnect(listener) end
        end
        table.clear(teamListeners)
    end
    local function createCircle()
        folder = Instance.new('Folder')
        folder.Name = 'LiquidationParryRange'
        folder.Parent = world
        for i = 1, COUNT do
            local line = Instance.new('Part')
            line.Name = 'RangeLine'
            line.Anchored, line.CanCollide, line.CanTouch, line.CanQuery, line.CastShadow = true, false, false, false, false
            line.Material, line.Color, line.Transparency = Enum.Material.Neon, color, 1
            line.Size = Vector3.new(THICKNESS, THICKNESS, THICKNESS)
            line.Parent = folder
            parts[i] = line
        end
        nextFilter, nextProjection = 0, 0
    end
    local function hideCircle()
        for _, line in ipairs(parts) do if line.Transparency ~= 1 then line.Transparency = 1 end end
        lastPosition = nil
    end
    local function line(index, a, b)
        local part = parts[index]
        local length = a and b and (b - a).Magnitude or 0
        if length < .005 then
            if part.Transparency ~= 1 then part.Transparency = 1 end
            return
        end
        part.Size = Vector3.new(THICKNESS, THICKNESS, length + THICKNESS * .5)
        part.CFrame = CFrame.lookAt((a + b) * .5, b)
        part.Transparency = .12
    end
    local function updateVisual()
        if not enabled or not isSurvivorTeam() then destroyCircle(); return end
        local character = Liquidation.getCharacter()
        local root = character and character:FindFirstChild('HumanoidRootPart')
        local humanoid = character and character:FindFirstChildOfClass('Humanoid')
        local radius = AutoParry.GetRange()
        if not root or not humanoid or humanoid.Health <= 0 or radius <= 0 then hideCircle(); return end
        local now = os.clock()
        if now < nextProjection then return end
        nextProjection = now + .05
        if not folder or not folder.Parent then createCircle() end
        if now >= nextFilter then
            local excluded = {folder}
            for _, player in ipairs(Liquidation.Services.Players:GetPlayers()) do
                if player.Character then excluded[#excluded + 1] = player.Character end
            end
            cast.FilterDescendantsInstances = excluded
            nextFilter = now + .3
        end
        local position = root.Position
        if lastPosition and (position - lastPosition).Magnitude < .025 and radius == lastRadius and now < (lastSurfaceAt or 0) then return end
        lastPosition, lastRadius, lastSurfaceAt = position, radius, now + .2
        local floor = world:Raycast(position + Vector3.new(0, 1, 0), Vector3.new(0, -24, 0), cast)
        if not floor then hideCircle(); return end
        local center=Vector3.new(position.X,floor.Position.Y+OFFSET,position.Z)
        for i,direction in ipairs(directions)do points[i]=center+direction*radius end
        for i=1,COUNT do line(i,points[i],points[i%COUNT+1])end
    end
    local function startLoop()
        if connection then connection:Disconnect(); connection = nil end
        if enabled and isSurvivorTeam() then
            connection = Liquidation.Services.RunService.Heartbeat:Connect(updateVisual)
            updateVisual()
        end
    end
    local function Enable()
        if enabled then return end
        enabled, Liquidation.States.ParryCircleEnabled = true, true
        clearListeners()
        teamListeners[#teamListeners + 1] = setupTeamListener(function()destroyCircle();startLoop()end)
        startLoop()
    end
    local function Disable()
        enabled, Liquidation.States.ParryCircleEnabled = false, false
        if connection then connection:Disconnect(); connection = nil end
        destroyCircle()
        clearListeners()
    end
    return {
        Enable = Enable, Disable = Disable, IsEnabled = function()return enabled end,
        GetColor = function()return color end,
        SetColor = function(value)
            if typeof(value) ~= 'Color3' then return end
            color = value
            for _, part in ipairs(parts) do part.Color = value end
        end
    }
end)()

local function ResetAllHealing()
    healingStates.silentHealRunning = false
    healingStates.instantHealRunning = false
    Liquidation.States.SilentHealRunning = false
    Liquidation.States.InstantHealRunning = false
    Liquidation.States.autoHealEnabled = false
    
    if Survivor.Connections.silentHeal then
        Liquidation.safeDisconnect(Survivor.Connections.silentHeal)
        Survivor.Connections.silentHeal = nil
    end
    if Survivor.Connections.instantHeal then
        Liquidation.safeDisconnect(Survivor.Connections.instantHeal)
        Survivor.Connections.instantHeal = nil
    end
end


function Survivor.Init(nxs)
    Liquidation = nxs
    
    local Tabs = Liquidation.Tabs
    local Options = Liquidation.Options
    
    Tabs.Main:AddParagraph({
        Title = "Hello, " .. Liquidation.Player.Name .. "!",
        Content = "Enjoy using the script"
    })

    local CrosshairToggle = Tabs.Main:AddToggle("Crosshair", {
        Title = "Crosshair Flashlight & Gun", 
        Description = "", 
        Default = false
    })

    CrosshairToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                Crosshair.Enable() 
            else 
                Crosshair.Disable() 
            end 
        end)
    end)

    local CrosshairTypeDropdown = Tabs.Main:AddDropdown("CrosshairType", {
        Title = "Crosshair Type",
        Description = "Select crosshair type",
        Values = {"crosshair", "dot", "circle"},
        Default = "crosshair",
        Callback = function(value)
            Liquidation.SafeCallback(function()
                Crosshair.SetType(value)
            end)
        end
    })

    local RainbowCrosshairToggle = Tabs.Main:AddToggle("RainbowCrosshair", {
        Title = "Rainbow Crosshair", 
        Description = "Enable rainbow color effect on crosshair", 
        Default = false
    })

    RainbowCrosshairToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            Crosshair.ToggleRainbow(v)
        end)
    end)

    local AutoVictoryToggle = Tabs.Main:AddToggle("AutoVictory", {
        Title = "Auto Victory (Survivor)", 
        Description = "Automatically teleports to exit for victory", 
        Default = false
    })

    AutoVictoryToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                AutoVictory.Enable() 
            else 
                AutoVictory.Disable() 
            end 
        end)
    end)

    local AutoVictoryV2Toggle = Tabs.Main:AddToggle("AutoVictoryV2", {
        Title = "Auto Victory V2", 
        Description = "You can win even if you are hung on a Hook", 
        Default = false
    })

    AutoVictoryV2Toggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                AutoVictoryV2.Enable() 
            else 
                AutoVictoryV2.Disable() 
            end 
        end)
    end)

    local NoSlowdownToggle = Tabs.Main:AddToggle("NoSlowdown", {
        Title = "No Slowdown&NoStun + FastDropPallet", 
        Description = "Prevents all slowdown effects", 
        Default = false
    })

    NoSlowdownToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                NoSlowdown.Enable() 
            else 
                NoSlowdown.Disable() 
            end 
        end)
    end)

    local AutoParryToggle = Tabs.Main:AddToggle("AutoParry", {
        Title = "AutoParry", 
        Description = "Parries nearby killer attacks as their swing animation starts.", 
        Default = false
    })

    AutoParryToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                AutoParry.Enable() 
            else 
                AutoParry.Disable() 
            end 
        end)
    end)

    local AutoParryRangeSlider = Tabs.Main:AddSlider("AutoParryRange", {
        Title = "parry distance",
        Description = "",
        Default = 10,
        Min = 0,
        Max = 20,
        Rounding = 2,
        Callback = function(value)
            Liquidation.SafeCallback(function()
                AutoParry.SetRange(value)
            end)
        end
    })

    local ParryCircleToggle = Tabs.Main:AddToggle("ParryCircleVisual", {
        Title = "Visual Parry Distance",
        Description = "Shows parry range circle: green = safe, red = killer in range",
        Default = false
    })
    ParryCircleToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then ParryCircleVisual.Enable() else ParryCircleVisual.Disable() end
        end)
    end)

local FastVaultToggle = Tabs.Main:AddToggle("FastVault", {
        Title = "Fast Vault", 
        Description = "Instant vault through windows and pallets", 
        Default = false
    })

    FastVaultToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                FastVault.Enable() 
            else 
                FastVault.Disable() 
            end 
        end)
    end)

    local TwistSilentAimToggle = Tabs.Main:AddToggle("TwistSilentAim", {
        Title = "Twist of Fate Silent Aim", 
        Description = "Auto silent aim", 
        Default = false
    })

    TwistSilentAimToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                TwistSilentAim.Enable() 
            else 
                TwistSilentAim.Disable() 
            end 
        end)
    end)

    local FakeParryToggle = Tabs.Main:AddToggle("FakeParry", {
        Title = "Fake Parry", 
        Description = "Plays parry animation continuously", 
        Default = false
    })

    FakeParryToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                FakeParry.Enable() 
            else 
                FakeParry.Disable() 
            end 
        end)
    end)

    local NoFallToggle = Tabs.Main:AddToggle("NoFall", {
        Title = "No Fall [temporarily no work]", 
        Description = "Disables the penalty when falling", 
        Default = false
    })

    NoFallToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                NoFall.Enable() 
            else 
                NoFall.Disable() 
            end
        end)
    end)

    local HealToggle = Tabs.Main:AddToggle("Heal", {
        Title = "GodMode", 
        Description = "Automatic health regeneration", 
        Default = false
    })

    HealToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                Gamemode.Enable()
            else 
                Gamemode.Disable()
            end
        end)
    end)

    local InstantHealToggle = Tabs.Main:AddToggle("InstantHeal", {
        Title = "Instant Heal", 
        Description = "instant treatment", 
        Default = false
    })

    InstantHealToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                StartInstantHeal() 
            else 
                StopInstantHeal() 
            end 
        end)
    end)

    local SilentHealToggle = Tabs.Main:AddToggle("SilentHeal", {
        Title = "Silent Heal", 
        Description = "Heals all players anywhere on the map", 
        Default = false
    })

    SilentHealToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                StartSilentHeal() 
            else 
                StopSilentHeal() 
            end 
        end)
    end)

    Tabs.Main:AddToggle("SelfRecovery", {
        Title = "Self Recovery (Experimental)",
        Description = "Uses native recovery while downed and stationary",
        Default = false,
        Callback = function(value)
            if value then
                if not SelfRecovery.Enable() and Options.SelfRecovery then Options.SelfRecovery:SetValue(false) end
            else SelfRecovery.Disable() end
        end
    })
    local RecoveryStatus = Tabs.Main:AddParagraph({Title = "Recovery", Content = SelfRecovery.GetStatus()})
    SelfRecovery.OnStatusChanged = function(value) RecoveryStatus:SetDesc(value) end
    SelfRecovery.OnChanged = function(value)
        local option = Options.SelfRecovery
        if option and option.Value ~= value then option:SetValue(value) end
    end

    local GateToolToggle = Tabs.Main:AddToggle("GateTool", {
        Title = "Fast use [Gate Tool]", 
        Description = "Quick usage of the Gate Tool", 
        Default = false
    })

    GateToolToggle:OnChanged(function(v) 
        Liquidation.SafeCallback(function()
            if v then 
                GateTool.Enable() 
            else 
                GateTool.Disable() 
            end 
        end)
    end)

    local NoHitboxToggle = Tabs.Main:AddToggle("NoHitbox", {
        Title = "No Hitbox", 
        Description = "Disables collision with other players", 
        Default = false
    })

    NoHitboxToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            Liquidation.States.NoHitboxEnabled = v
            if v then 
                NoHitbox.Enable() 
            else 
                NoHitbox.Disable() 
            end
        end)
    end)

    Tabs.Main:AddSection("Generators")
    
    local AutoSkillToggle = Tabs.Main:AddToggle("AutoPerfectSkill", {
        Title = "Auto Perfect Skill Check", 
        Description = "automatically clicks in the perfect location", 
        Default = false
    })

    local InstantSkillToggle = Tabs.Main:AddToggle("InstantSkillCheck", {
        Title = "Instant Skill Check",
        Description = "Instant perfect checks for generators",
        Default = false
    })

    local function syncSkillToggles()
        local options = Liquidation.Options
        if not options then return end
        local perfect, instant = options.AutoPerfectSkill, options.InstantSkillCheck
        if perfect and perfect.Value ~= AutoPerfectSkill.IsEnabled() then
            perfect:SetValue(AutoPerfectSkill.IsEnabled())
        end
        if instant and instant.Value ~= InstantSkillCheck.IsEnabled() then
            instant:SetValue(InstantSkillCheck.IsEnabled())
        end
    end
    AutoPerfectSkill.OnChanged = syncSkillToggles
    InstantSkillCheck.OnChanged = syncSkillToggles
    AutoSkillToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then AutoPerfectSkill.Enable() else AutoPerfectSkill.Disable() end
            syncSkillToggles()
        end)
    end)
    InstantSkillToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then InstantSkillCheck.Enable() else InstantSkillCheck.Disable() end
            syncSkillToggles()
        end)
    end)

    Tabs.Main:AddSection("Attributes")

    local SpeedVaultToggle = Tabs.Main:AddToggle("SpeedVault", {
        Title = "Speed Vault",
        Description = "Increases vault speed via vaultspeed attribute",
        Default = false
    })
    SpeedVaultToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then SpeedVault.Enable() else SpeedVault.Disable() end
        end)
    end)
    Tabs.Main:AddSlider("SpeedVaultValue", {
        Title = "Vault Speed Value",
        Description = "Set vaultspeed attribute (1 - 50)",
        Default = 1,
        Min = 1,
        Max = 50,
        Rounding = 2,
        Callback = function(value)
            Liquidation.SafeCallback(function() SpeedVault.SetValue(value) end)
        end
    })

    local SpeedHackAttrToggle = Tabs.Main:AddToggle("SpeedHackAttr", {
        Title = "Speed Hack [Attribute]",
        Description = "Increases movement speed via speedboost attribute",
        Default = false
    })
    SpeedHackAttrToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then SpeedHackAttr.Enable() else SpeedHackAttr.Disable() end
        end)
    end)
    Tabs.Main:AddSlider("SpeedHackAttrValue", {
        Title = "Speed Boost Value",
        Description = "Set speedboost attribute (1 - 100)",
        Default = 1,
        Min = 1,
        Max = 100,
        Rounding = 2,
        Callback = function(value)
            Liquidation.SafeCallback(function() SpeedHackAttr.SetValue(value) end)
        end
    })

    local VaultDistanceToggle = Tabs.Main:AddToggle("VaultDistance", {
        Title = "Vault Distance",
        Description = "Increases vault distance via __VaultFireCount attribute",
        Default = false
    })
    VaultDistanceToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then VaultDistance.Enable() else VaultDistance.Disable() end
        end)
    end)
    Tabs.Main:AddSlider("VaultDistanceValue", {
        Title = "Vault Fire Count",
        Description = "Set __VaultFireCount attribute (5 - 30)",
        Default = 5,
        Min = 5,
        Max = 30,
        Rounding = 1,
        Callback = function(value)
            Liquidation.SafeCallback(function() VaultDistance.SetValue(value) end)
        end
    })

    local HealBoostToggle = Tabs.Main:AddToggle("HealBoost", {
        Title = "Heal Boost",
        Description = "Increases healing speed via healboost attribute",
        Default = false
    })
    HealBoostToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then HealBoost.Enable() else HealBoost.Disable() end
        end)
    end)
    Tabs.Main:AddSlider("HealBoostValue", {
        Title = "Heal Boost Value",
        Description = "Set healboost attribute (1 - 100)",
        Default = 1,
        Min = 1,
        Max = 100,
        Rounding = 2,
        Callback = function(value)
            Liquidation.SafeCallback(function() HealBoost.SetValue(value) end)
        end
    })

    local RepairBoostToggle = Tabs.Main:AddToggle("RepairBoost", {
        Title = "Repair Boost",
        Description = "Increases repair speed via repairboost attribute",
        Default = false
    })
    RepairBoostToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then RepairBoost.Enable() else RepairBoost.Disable() end
        end)
    end)
    Tabs.Main:AddSlider("RepairBoostValue", {
        Title = "Repair Boost Value",
        Description = "Set repairboost attribute (0 - 100)",
        Default = 0,
        Min = 0,
        Max = 100,
        Rounding = 2,
        Callback = function(value)
            Liquidation.SafeCallback(function() RepairBoost.SetValue(value) end)
        end
    })

    local BleedBoostToggle = Tabs.Main:AddToggle("BleedBoost", {
        Title = "Bleed Boost",
        Description = "Reduces bleed via bleedboost attribute (0 = min bleed)",
        Default = false
    })
    BleedBoostToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then BleedBoost.Enable() else BleedBoost.Disable() end
        end)
    end)
    Tabs.Main:AddSlider("BleedBoostValue", {
        Title = "Bleed Boost Value",
        Description = "Set bleedboost attribute (0 = min, 1 = max)",
        Default = 0,
        Min = 0,
        Max = 1,
        Rounding = 2,
        Callback = function(value)
            Liquidation.SafeCallback(function() BleedBoost.SetValue(value) end)
        end
    })
    
end

function Survivor.Cleanup()
    if Survivor.ModuleRage then Survivor.ModuleRage.Cleanup() end
    if Survivor.Advanced then Survivor.Advanced.Cleanup() end
    Invisibility.Disable()
    Crosshair.Disable()
    AutoVictory.Disable()
    AutoVictoryV2.Disable()
    NoSlowdown.Disable()
    AutoParry.Disable()
    FakeParry.Disable()
    NoFall.Disable()  
    Gamemode.Disable()
    SelfRecovery.Disable()
    ResetAllHealing()
    GateTool.Disable()
    FastVault.Disable()
    TwistSilentAim.Disable()
    NoHitbox.Disable()
    SkillChecks.Cleanup()
    SpeedVault.Disable()
    SpeedHackAttr.Disable()
    VaultDistance.Disable()
    HealBoost.Disable()
    RepairBoost.Disable()
    BleedBoost.Disable()
    ParryCircleVisual.Disable()
    
    for key, connection in pairs(Survivor.Connections) do
        Liquidation.safeDisconnect(connection)
    end
    Survivor.Connections = {}
end

--// Exports //--
Survivor.Invisibility = Invisibility;
Survivor.Crosshair = Crosshair;
Survivor.AutoVictory = AutoVictory;
Survivor.AutoVictoryV2 = AutoVictoryV2;
Survivor.NoSlowdown = NoSlowdown;
Survivor.AutoParry = AutoParry;
Survivor.FakeParry = FakeParry;
Survivor.NoFall = NoFall;
Survivor.Gamemode = Gamemode;
Survivor.SelfRecovery = SelfRecovery;
Survivor.GateTool = GateTool;
Survivor.FastVault = FastVault;
Survivor.TwistSilentAim = TwistSilentAim;
Survivor.NoHitbox = NoHitbox;
Survivor.AutoPerfectSkill = AutoPerfectSkill;
Survivor.InstantSkillCheck = InstantSkillCheck;
Survivor.SpeedVault = SpeedVault;
Survivor.SpeedHackAttr = SpeedHackAttr;
Survivor.VaultDistance = VaultDistance;
Survivor.HealBoost = HealBoost;
Survivor.RepairBoost = RepairBoost;
Survivor.BleedBoost = BleedBoost;
Survivor.ParryCircleVisual = ParryCircleVisual;
Survivor.StartInstantHeal = StartInstantHeal;
Survivor.StopInstantHeal = StopInstantHeal;
Survivor.StartSilentHeal = StartSilentHeal;
Survivor.StopSilentHeal = StopSilentHeal;

Survivor.Advanced = (function()
local A = {Flags = {}, Range = 4, ActionScale = 0.35, DodgeDistance = 6, DodgeLead = 0.3, WarningRange = 90, AttackRange = 6}
local player, run, rs = Liquidation.Player, Liquidation.Services.RunService, Liquidation.Services.ReplicatedStorage
local collection = game:GetService("CollectionService")
local connections, patches, threats, trapVisuals = {}, {}, {}, {}
local rootFolder, hud, message, sound, destroyed
local nextScan, nextVisual, nextDodge, nextReset, nextAttack = 0, 0, 0, 0, 0
local modules, lookup, sequence = {}, {}, 0
local kinds = {Spear = Color3.fromRGB(240, 110, 255), Chain = Color3.fromRGB(255, 170, 80), Flask = Color3.fromRGB(100, 245, 160)}
local function finite(n) return type(n) == "number" and n == n and math.abs(n) < 1e8 end
local function vector(v) return typeof(v) == "Vector3" and finite(v.X) and finite(v.Y) and finite(v.Z) end
local function characterRoot()
local c = player.Character
local h = c and c:FindFirstChildOfClass("Humanoid")
local r = c and c:FindFirstChild("HumanoidRootPart")
if h and r and h.Health > 0 then return c, h, r end
end
local function survivor(c)
return c and (c:HasTag("Survivor") or player.Team and player.Team.Name:lower():find("survivor", 1, true))
end
local function busy(c, h, r)
if not c or not h or not r or r.Anchored or h.Sit or h.PlatformStand then return true end
for _, key in ipairs({"IsCarried", "IsHooked", "Knocked", "Trapped", "IsStunned", "Ragdolled", "Chained", "ChainLatched", "Immobile"}) do
if c:GetAttribute(key) == true then return true end
end
local env = getgenv and getgenv() or _G
local standalone = env.LiquidationStandaloneInvisibility
if Invisibility.Active or type(standalone) == "table" and standalone.Active then return true end
if Liquidation.Motion and Liquidation.Motion.Fly then return true end
return Liquidation.Services.UserInputService:GetFocusedTextBox() ~= nil
end
local function findModule(path)
if modules[path] then return modules[path] end
local object = rs:FindFirstChild("Modules")
for name in path:gmatch("[^.]+") do object = object and object:FindFirstChild(name) end
if not object or not object:IsA("ModuleScript") then return end
local ok, value = pcall(require, object)
if ok and type(value) == "table" then modules[path] = value; return value end
end
local specs = {
SurvivorNoCD = {"Survivors.SurvivorConfig", {MOUSE_COOLDOWN = 0.02, SPACE_COOLDOWN = 0.02, GIFT_DROP_COOLDOWN = 0.02, UNHOOK_COOLDOWN = 0.02}},
KillerNoCD = {"Killers.KillerConfig", {DEBOUNCE_TIME = 0.02, CARRY_COOLDOWN_TIME = 0.05}},
FastUnhook = {"Survivors.SurvivorConfig", {UNHOOK_DURATION = 0.2, SELF_UNHOOK_HOLD_DURATION = 0.1}},
FastPrompts = {"Survivors.SurvivorConfig", {PROXIMITY_INTERVAL = 0.025, STATIONARY_TIME_THRESHOLD = 0.01}},
ExtendedInteract = {"Survivors.SurvivorConfig", {DETECTION_RADIUS = "Range", GENERATOR_DETECTION_RADIUS = "Range", TRAVERSAL_DETECTION_RADIUS = "Range"}},
ExtendedKillerInteract = {"Killers.KillerConfig", {DETECTION_RADIUS = "Range", GENERATOR_DETECTION_RADIUS = "Range", SURVIVOR_CARRY_RADIUS = "Range"}},
FastKillerActions = {"Killers.KillerConfig", {PALLET_BREAK_DURATION = "ActionScale", GEN_BREAK_DURATION = "ActionScale", VAULT_DURATION = "ActionScale"}}
}
local function restorePatch(key)
local p = patches[key]
if not p then return end
for field, saved in pairs(p.Fields) do
if p.Module[field] == saved.Applied then p.Module[field] = saved.Original end
end
patches[key] = nil
end
local function applyPatch(key)
local spec = specs[key]
if not spec or not A.Flags[key] then restorePatch(key); return end
local m = findModule(spec[1])
if not m then return end
local p = patches[key] or {Module = m, Fields = {}}
patches[key] = p
for field, target in pairs(spec[2]) do
if type(m[field]) == "number" then
local saved = p.Fields[field] or {Original = m[field]}
if type(target) == "string" then
target = target == "ActionScale" and math.max(0.05, saved.Original * A.ActionScale) or A[target]
end
saved.Applied = target
p.Fields[field] = saved
m[field] = target
end
end
end
local function visuals()
if rootFolder then return end
rootFolder = Instance.new("Folder")
rootFolder.Name = "LiquidationThreatVisuals"
rootFolder.Parent = workspace
end
local function makeHUD()
if hud then return end
hud = Instance.new("ScreenGui")
hud.Name, hud.ResetOnSpawn, hud.DisplayOrder = "LiquidationThreatWarning", false, 120
hud.Parent = player:FindFirstChildOfClass("PlayerGui")
message = Instance.new("TextLabel")
message.AnchorPoint, message.Position = Vector2.new(0.5, 0), UDim2.fromScale(0.5, 0.14)
message.Size = UDim2.new(0.84, 0, 0, 64)
message.BackgroundTransparency, message.TextColor3 = 1, Color3.fromRGB(255, 135, 135)
message.Font, message.TextSize, message.TextWrapped = Enum.Font.GothamBold, 18, true
message.TextStrokeTransparency, message.Visible = 0.45, false
message.Parent = hud
sound = Instance.new("Sound")
sound.SoundId, sound.Volume, sound.Parent = "rbxasset://sounds/electronicpingshort.wav", 0.5, hud
end
local function removeThreat(key)
local t = threats[key]
if t and t.Lines then for _, line in ipairs(t.Lines) do line:Destroy() end end
threats[key] = nil
end
local function clearThreats()
for key in pairs(threats) do removeThreat(key) end
table.clear(lookup)
if message then message.Visible = false end
end
local function sample(t, age)
if t.Points then
local distance = math.max(age, 0) * 70
for i = 2, #t.Points do
local finish = t.Distances[i]
if distance <= finish then
local length = finish - t.Distances[i - 1]
return t.Points[i - 1]:Lerp(t.Points[i], length > 0 and (distance - t.Distances[i - 1]) / length or 0)
end
end
return t.Points[#t.Points]
end
return t.Origin + t.Velocity * age + t.Gravity * (age * age * 0.5)
end
local function addThreat(kind, id, data, source)
if type(data) ~= "table" or source == player or source == player.Character then return end
local now = workspace:GetServerTimeNow()
local t = {Kind = kind, Source = source, Start = data.LaunchTime or data.StartedAt, Gravity = Vector3.zero}
if not finite(t.Start) or t.Start > now + 0.5 then return end
if kind == "Flask" then
if type(data.Points) ~= "table" or #data.Points < 2 or #data.Points > 160 then return end
t.Points, t.Distances = {}, {0}
for i, point in ipairs(data.Points) do
if not vector(point) then return end
t.Points[i] = point
if i > 1 then t.Distances[i] = t.Distances[i - 1] + (point - t.Points[i - 1]).Magnitude end
end
t.Life = t.Distances[#t.Points] / 70
else
if not vector(data.Origin) or not vector(data.Direction) or data.Direction.Magnitude < 0.001 then return end
local speed = kind == "Chain" and 140 or data.Speed
if not finite(speed) or speed < 1 or speed > 500 then return end
t.Origin, t.Velocity = data.Origin, data.Direction.Unit * speed
t.Gravity = kind == "Spear" and Vector3.new(0, -98.1, 0) or Vector3.zero
t.Life = kind == "Spear" and 4 or 50 / 140
end
if t.Life <= 0 or now - t.Start >= t.Life then return end
local key = kind .. ":" .. tostring(id)
removeThreat(key)
local count = 0
for _ in pairs(threats) do count += 1 end
if count >= 24 then return end
threats[key] = t
end
local function nearestSegment(a, b)
local d = b - a
local alpha = d:Dot(d) > 1e-8 and math.clamp(-a:Dot(d) / d:Dot(d), 0, 1) or 0
return (a + d * alpha).Magnitude, alpha
end
local function prediction(t, age, position, velocity)
local remaining = math.min(0.8, t.Life - age)
if remaining <= 0 then return end
local previous = sample(t, age) - position
local bestDistance, bestTime = math.huge, 0
for i = 1, 24 do
local elapsed = remaining * i / 24
local current = sample(t, age + elapsed) - position - velocity * elapsed
local d, alpha = nearestSegment(previous, current)
if d < bestDistance then bestDistance, bestTime = d, remaining * (i - 1 + alpha) / 24 end
previous = current
end
return bestDistance, bestTime
end
local function blockedByWorld(t, age, seconds, character)
if t.Kind == "Flask" then return false end
local params = RaycastParams.new()
params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
local excluded = {character, rootFolder}
if typeof(t.Source) == "Instance" then excluded[#excluded + 1] = t.Source end
params.FilterDescendantsInstances = excluded
local previous = sample(t, age)
for i = 1, 4 do
local point = sample(t, age + seconds * i / 4)
if workspace:Raycast(previous, point - previous, params) then return true end
previous = point
end
return false
end
local function dodge(t, age, c, h, root)
if busy(c, h, root) or os.clock() < nextDodge then return false end
local v = sample(t, age + 0.03) - sample(t, age)
local sideways = Vector3.new(-v.Z, 0, v.X)
if sideways.Magnitude < 0.01 then return false end
sideways = sideways.Unit
local params = RaycastParams.new()
params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
params.FilterDescendantsInstances = {c, rootFolder}
local chosen, score
for _, sign in ipairs({1, -1}) do
local offset = sideways * sign * A.DodgeDistance
local wall = workspace:Blockcast(root.CFrame, Vector3.new(3, 4, 3), offset, params)
local target = root.Position + offset
local floor = workspace:Raycast(target + Vector3.new(0, 1, 0), Vector3.new(0, -9, 0), params)
if not wall and floor and floor.Normal.Y >= 0.55 and math.abs((root.Position.Y - h.HipHeight - root.Size.Y * 0.5) - floor.Position.Y) <= 6 then
local separation = prediction(t, age, target, Vector3.zero)
if separation and separation > 4 and (not score or separation > score) then chosen, score = offset, separation end
end
end
if not chosen then return false end
root.CFrame = root.CFrame + chosen
root.AssemblyLinearVelocity = Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
nextDodge, t.Dodged = os.clock() + 0.65, true
return true
end
local function drawPath(t, age)
if not A.Flags.Trajectories then
if t.Lines then for _, line in ipairs(t.Lines) do line:Destroy() end; t.Lines = nil end
return
end
visuals()
t.Lines = t.Lines or {}
local duration = math.min(0.8, t.Life - age)
for i = 1, 16 do
local line = t.Lines[i]
if not line then
line = Instance.new("Part")
line.Name, line.Anchored, line.CanCollide, line.CanTouch, line.CanQuery = "ThreatPath", true, false, false, false
line.Material, line.Color, line.Transparency = Enum.Material.Neon, kinds[t.Kind], 0.25
line.Parent, t.Lines[i] = rootFolder, line
end
local a, b = sample(t, age + duration * (i - 1) / 16), sample(t, age + duration * i / 16)
local length = (b - a).Magnitude
line.Transparency = length > 0.001 and 0.25 or 1
if length > 0.001 then line.Size = Vector3.new(0.09, 0.09, length); line.CFrame = CFrame.lookAt((a + b) * 0.5, b) end
end
end
local function updateTraps(c, root)
local nearest = math.huge
local live = {}
for _, trap in ipairs(collection:GetTagged("BearTrap")) do
if trap:IsDescendantOf(workspace) then
local p = trap:IsA("BasePart") and trap.Position or trap:IsA("Model") and trap:GetPivot().Position
if p then
live[trap] = true
local d = (p - root.Position).Magnitude
nearest = math.min(nearest, d)
if A.Flags.TrapESP and not trapVisuals[trap] then
visuals()
local highlight = Instance.new("Highlight")
highlight.Name, highlight.Adornee = "BearTrapWarning", trap
highlight.FillColor, highlight.OutlineColor = Color3.fromRGB(255, 110, 60), Color3.fromRGB(255, 225, 160)
highlight.FillTransparency, highlight.DepthMode = 0.5, Enum.HighlightDepthMode.AlwaysOnTop
highlight.Parent, trapVisuals[trap] = rootFolder, highlight
end
end
end
end
for trap, highlight in pairs(trapVisuals) do
if not live[trap] or not A.Flags.TrapESP then highlight:Destroy(); trapVisuals[trap] = nil end
end
A.NearTrap = A.Flags.TrapWarning and survivor(c) and nearest <= 12 and nearest or nil
end
local function updateAttack(c, h, root)
if not A.Flags.AutoAttack or survivor(c) or busy(c, h, root) then return end
if not c:HasTag("Killer") and not (player.Team and player.Team.Name:lower():find("killer", 1, true)) then return end
local nearest, distance = nil, A.AttackRange
for _, other in ipairs(Liquidation.Services.Players:GetPlayers()) do
local target = other.Character
local targetRoot = target and target:FindFirstChild("HumanoidRootPart")
local targetHumanoid = target and target:FindFirstChildOfClass("Humanoid")
if other ~= player and targetRoot and targetHumanoid and targetHumanoid.Health > 20 and target:HasTag("Survivor") and not target:GetAttribute("IsHooked") and not target:GetAttribute("IsCarried") then
local delta = targetRoot.Position - root.Position
if delta.Magnitude < distance and root.CFrame.LookVector:Dot(delta.Unit) > 0.35 then
nearest, distance = target, delta.Magnitude
end
end
end
if not nearest then return end
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.FilterDescendantsInstances = {c, rootFolder}
local hit = workspace:Raycast(root.Position, nearest.HumanoidRootPart.Position - root.Position, params)
if not hit or hit.Instance:IsDescendantOf(nearest) then Liquidation.NativeAttack() end
end
local function hasThreatFeatures()
return A.Flags.SpearWarning or A.Flags.SpearDodge or A.Flags.ChainWarning or A.Flags.ChainDodge or A.Flags.FlaskWarning or A.Flags.FlaskDodge or A.Flags.Trajectories
end
function A.Set(key, value)
if destroyed then return end
A.Flags[key] = value == true
if specs[key] then applyPatch(key) end
if not hasThreatFeatures() then clearThreats() end
if key == "TrapESP" and not value then for trap, highlight in pairs(trapVisuals) do highlight:Destroy(); trapVisuals[trap] = nil end end
end
local function remote(path, callback)
local node = rs:FindFirstChild("Remotes")
for name in path:gmatch("[^.]+") do node = node and node:FindFirstChild(name) end
if node and node:IsA("RemoteEvent") then connections[#connections + 1] = node.OnClientEvent:Connect(callback) end
end
remote("Killers.Veil.SpearState", function(action, data)
if not hasThreatFeatures() or type(data) ~= "table" then return end
if action == "launch" and data.Id ~= nil then addThreat("Spear", data.Id, data, data.Source)
elseif action == "stop" and data.Id ~= nil then removeThreat("Spear:" .. tostring(data.Id)) end
end)
remote("Killers.Butcher.ChainState", function(owner, points, a, b, target, d, e, phase, data)
if not hasThreatFeatures() then return end
local key = tostring(owner)
if phase == "flying" and type(data) == "table" then
if lookup[key] ~= data.LaunchTime then
removeThreat("Chain:" .. key)
lookup[key] = data.LaunchTime
addThreat("Chain", key, data, owner)
end
else removeThreat("Chain:" .. key); lookup[key] = nil end
end)
remote("Killers.Butcher.ChainClear", function(owner)
removeThreat("Chain:" .. tostring(owner)); lookup[tostring(owner)] = nil
end)
remote("Killers.Cure.VisualizeFlask", function(action, data)
if not hasThreatFeatures() or type(data) ~= "table" then return end
if action == "launch" then
local id = tostring(data.Owner) .. ":" .. tostring(data.Source) .. ":" .. tostring(data.Sequence)
addThreat("Flask", id, data, data.Source)
end
end)
connections[#connections + 1] = player.CharacterRemoving:Connect(function() clearThreats(); A.NearTrap = nil end)
local lastSound, wasWarning = 0, false
connections[#connections + 1] = run.Heartbeat:Connect(function()
if destroyed then return end
local now = os.clock()
local c, h, root = characterRoot()
if not c then if message then message.Visible = false end; return end
if now >= nextScan then
nextScan = now + 0.2
if A.Flags.TrapESP or A.Flags.TrapWarning then updateTraps(c, root) else A.NearTrap = nil end
end
if A.Flags.LocalNoCD and now >= nextReset then
nextReset = now + 0.25
if not busy(c, h, root) then
local n = player:GetAttribute("BaseplateCooldownReset")
player:SetAttribute("BaseplateCooldownReset", (finite(n) and n or 0) + 1)
end
end
if A.Flags.AutoAttack and now >= nextAttack then nextAttack = now + 0.1; updateAttack(c, h, root) end
if not hasThreatFeatures() and not A.NearTrap then if message then message.Visible = false end; wasWarning = false; return end
local lines, best, bestAge, soonest = {}, nil, nil, math.huge
local serverNow = workspace:GetServerTimeNow()
local draw = now >= nextVisual
if draw then nextVisual = now + 0.05 end
local velocity = root.AssemblyLinearVelocity
if velocity.Magnitude > 80 then velocity = Vector3.zero end
for key, t in pairs(threats) do
local age = math.max(0, serverNow - t.Start)
if age >= t.Life then removeThreat(key)
else
if draw then drawPath(t, age) end
if survivor(c) and (sample(t, age) - root.Position).Magnitude <= A.WarningRange then
local distance, seconds = prediction(t, age, root.Position, velocity)
if distance and distance <= 3.5 and not blockedByWorld(t, age, seconds, c) then
if A.Flags[t.Kind .. "Warning"] then lines[#lines + 1] = string.format("%s INCOMING  %.0f ms", t.Kind:upper(), seconds * 1000) end
if A.Flags[t.Kind .. "Dodge"] and not t.Dodged and seconds <= A.DodgeLead and seconds < soonest then best, bestAge, soonest = t, age, seconds end
end
end
end
end
if best then dodge(best, bestAge, c, h, root) end
if A.NearTrap then lines[#lines + 1] = string.format("BEAR TRAP  %.1f studs", A.NearTrap) end
if #lines > 0 then
makeHUD()
message.Text, message.Visible = table.concat(lines, "  |  "), true
if A.Flags.WarningSound and (not wasWarning or now - lastSound > 1.5) then sound:Play(); lastSound = now end
wasWarning = true
else if message then message.Visible = false end; wasWarning = false end
end)
function A.CreateUI(window)
local survivorTab = window:CreateTab({Name = "Survivor"})
local defense = survivorTab:CreateGroup({Name = "Projectile Defense", Column = "Left"})
local rageTab = window:CreateTab({Name = "Rage"})
local recovery = rageTab:CreateGroup({Name = "Recovery", Column = "Left"})
local interactions = rageTab:CreateGroup({Name = "Interactions", Column = "Right"})
local attack = rageTab:CreateGroup({Name = "Combat Assist", Column = "Left"})
local visualTab = window:CreateTab({Name = "Visual"})
local visualsGroup = visualTab:CreateGroup({Name = "Threat Visuals", Column = "Right"})
local function toggle(group, key, title, description)
group:CreateToggle({Name = title, Description = description, Default = false, Callback = function(value) A.Set(key, value) end})
end
local function slider(group, key, title, minimum, maximum, default, rounding)
group:CreateSlider({Name = title, Min = minimum, Max = maximum, Default = default, Rounding = rounding or 0, Callback = function(value)
A[key] = value
for patch in pairs(patches) do applyPatch(patch) end
end})
end
toggle(defense, "SpearWarning", "Veil Spear Warning", "Warns when a thrown spear is heading toward you.")
toggle(defense, "SpearDodge", "[Experimental] Auto Dodge Veil Spear", "Sidesteps incoming spears when a clear landing is available.")
toggle(defense, "ChainWarning", "Butcher Chain Warning", "Warns when a thrown chain is heading toward you.")
toggle(defense, "ChainDodge", "[Experimental] Auto Dodge Chain", "Attempts a sidestep before an incoming chain reaches you.")
toggle(defense, "FlaskWarning", "Cure Flask Warning", "Warns when a flying flask is heading toward you.")
toggle(defense, "FlaskDodge", "[Experimental] Auto Dodge Flask", "Attempts to sidestep a flask in flight.")
slider(defense, "DodgeDistance", "Dodge Distance", 4, 10, 6)
slider(defense, "DodgeLead", "Dodge Lead Time", 0.1, 0.6, 0.3, 2)
slider(defense, "WarningRange", "Warning Range", 20, 150, 90)
toggle(recovery, "LocalNoCD", "[Experimental] No Cooldown (Client)", "Clears supported local item and ability recovery. Server cooldowns may remain.")
toggle(recovery, "SurvivorNoCD", "No Survivor Input Cooldown", "Reduces delays between survivor interaction inputs.")
toggle(recovery, "KillerNoCD", "[Experimental] No Killer Action Cooldown", "Reduces local action and carry delays.")
toggle(interactions, "FastUnhook", "[Experimental] Fast Unhook", "Shortens local unhook preparation and rescue timing.")
toggle(interactions, "FastPrompts", "Fast Interaction Prompts", "Refreshes nearby interaction prompts more frequently.")
toggle(interactions, "ExtendedInteract", "[Experimental] Survivor Interaction Range", "Extends local detection of nearby interactions.")
toggle(interactions, "ExtendedKillerInteract", "[Experimental] Killer Interaction Range", "Extends local detection of carry, pallet and generator interactions.")
slider(interactions, "Range", "Interaction Range", 4, 12, 4)
toggle(interactions, "FastKillerActions", "[Experimental] Fast Killer Actions", "Shortens local pallet, generator and vault action timing.")
slider(interactions, "ActionScale", "Action Duration Multiplier", 0.1, 1, 0.35, 2)
toggle(attack, "AutoAttack", "Auto Attack Nearby", "Uses a normal attack on a visible survivor in front of you.")
slider(attack, "AttackRange", "Auto Attack Range", 3, 8, 6)
toggle(visualsGroup, "Trajectories", "Projectile Trajectories", "Shows predicted spear, chain and flask flight paths.")
toggle(visualsGroup, "TrapESP", "Bear Trap ESP", "Highlights bear traps through walls.")
toggle(visualsGroup, "TrapWarning", "Bear Trap Warning", "Warns when a bear trap is close to you.")
toggle(visualsGroup, "WarningSound", "Threat Warning Sound", "Plays a short alert with threat warnings.")
end
function A.Cleanup()
destroyed = true
for _, connection in ipairs(connections) do connection:Disconnect() end
table.clear(connections)
for key in pairs(patches) do restorePatch(key) end
clearThreats()
for trap, highlight in pairs(trapVisuals) do highlight:Destroy(); trapVisuals[trap] = nil end
if hud then hud:Destroy(); hud, message, sound = nil, nil, nil end
if rootFolder then rootFolder:Destroy(); rootFolder = nil end
table.clear(A.Flags)
end
return A
end)()

Survivor.ModuleRage = (function()
local M = {Flags = {}, DashScale = 1.5, RushScale = 1.5, DaggerScale = 0.1, ParrySpeed = 2, DashMode = "Camera", DashRange = 70}
local player, rs, run = Liquidation.Player, Liquidation.Services.ReplicatedStorage, Liquidation.Services.RunService
local records, modules, connections = {}, {}, {}
local dashStates = setmetatable({}, {__mode = "k"})
local daggerStates = setmetatable({}, {__mode = "k"})
local disposed = false
local binding = "LiquidationModuleRush_" .. player.UserId
local function own(c) return c ~= nil and c == player.Character end
local function flat(v)
local result = Vector3.new(v.X, 0, v.Z)
return result.Magnitude > 0.001 and result.Unit or nil
end
local function getModule(path)
if modules[path] then return modules[path] end
local object = rs:FindFirstChild("Modules")
for name in path:gmatch("[^.]+") do object = object and object:FindFirstChild(name) end
if not object or not object:IsA("ModuleScript") then return end
if path == "Items.ParryingDagger.ParryClient" and type(rs:GetAttribute("ItemRechargeEpoch")) ~= "number" then return end
local ok, value = pcall(require, object)
if ok and type(value) == "table" then modules[path] = value; return value end
end
local function replace(group, path, key, make)
local module = getModule(path)
if not module or type(module[key]) ~= "function" then return false end
records[group] = records[group] or {}
for _, record in ipairs(records[group]) do if record.Module == module and record.Key == key then return true end end
local original = module[key]
local replacement = make(original, module)
records[group][#records[group] + 1] = {Module = module, Key = key, Original = original, Replacement = replacement}
module[key] = replacement
return true
end
local function restore(group)
for _, record in ipairs(records[group] or {}) do
if record.Module[record.Key] == record.Replacement then record.Module[record.Key] = record.Original end
end
records[group] = nil
end
local function dashDirection(state)
if M.DashMode == "Nearest Survivor" then
local nearest, distance = nil, M.DashRange
for _, other in ipairs(Liquidation.Services.Players:GetPlayers()) do
local c = other.Character
local root = c and c:FindFirstChild("HumanoidRootPart")
local humanoid = c and c:FindFirstChildOfClass("Humanoid")
if other ~= player and c and c:HasTag("Survivor") and root and humanoid and humanoid.Health > 20 and not c:GetAttribute("IsHooked") and not c:GetAttribute("IsCarried") then
local d = (root.Position - state.root.Position).Magnitude
if d < distance then
local params = RaycastParams.new()
params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
params.FilterDescendantsInstances = {state.character}
local hit = workspace:Raycast(state.root.Position, root.Position - state.root.Position, params)
if not hit or hit.Instance:IsDescendantOf(c) then nearest, distance = root, d end
end
end
end
if nearest then
local lead = math.min(distance / (102.5 * math.max(state.speed, 0.1)), 0.25)
return flat(nearest.Position + nearest.AssemblyLinearVelocity * lead - state.root.Position)
end
return nil
end
local camera = workspace.CurrentCamera
return camera and flat(camera.CFrame.LookVector)
end
local function releaseDashes()
for state, saved in pairs(dashStates) do
if rawget(state, "step") == saved.Wrapper then rawset(state, "step", saved.OwnStep) end
if not state.stopped and type(state.speed) == "number" and saved.Scale ~= 0 then state.speed /= saved.Scale end
dashStates[state] = nil
end
end
local function installDash()
replace("Dash", "Killers.HiddenMarkDash", "new", function(original)
return function(character, direction, ...)
local state = original(character, direction, ...)
if not own(character) or type(state) ~= "table" or type(state.step) ~= "function" then return state end
local saved = {OwnStep = rawget(state, "step"), Step = state.step, Scale = 1}
saved.Wrapper = function(self, dt)
if not disposed and own(self.character) and not self.stopped and not self.finishing then
local scale = M.Flags.HiddenDistance and M.DashScale or 1
if type(self.speed) == "number" then self.speed = self.speed * scale / saved.Scale end
saved.Scale = scale
if M.Flags.HiddenSteering then
local selected = dashDirection(self)
if selected then self.direction = selected end
end
end
return saved.Step(self, dt)
end
state.step, dashStates[state] = saved.Wrapper, saved
return state
end
end)
end
local function installDagger()
replace("Dagger", "Items.ParryingDagger.ParryClient", "_startCooldown", function(original)
return function(self, duration, ...)
if own(self.character) then
daggerStates[self] = true
if M.Flags.DaggerCooldown and type(duration) == "number" then duration = math.max(0.05, duration * M.DaggerScale) end
end
return original(self, duration, ...)
end
end)
replace("Dagger", "Items.ParryingDagger.ParryClient", "CanUse", function(original)
return function(self, ...)
if own(self.character) and M.Flags.DaggerCooldown and self.isParryOnCooldown and not self.isParryLocked and not self.isParryResolving then self:_clearCooldown() end
return original(self, ...)
end
end)
replace("Dagger", "Items.ParryingDagger.ParryClient", "Parry", function(original)
return function(self, ...)
local active = true
if own(self.character) and M.Flags.DaggerRecovery then
daggerStates[self] = true
task.defer(function()
local track = self.parryTrack
if active and not disposed and M.Flags.DaggerRecovery and own(self.character) and track and track.IsPlaying then
local saved = {Track = track, Speed = track.Speed, Applied = M.ParrySpeed}
daggerStates[self] = saved
track:AdjustSpeed(M.ParrySpeed)
end
end)
end
local result = table.pack(original(self, ...))
active = false
local saved = daggerStates[self]
if type(saved) == "table" and saved.Track.Speed == saved.Applied then saved.Track:AdjustSpeed(saved.Speed) end
daggerStates[self] = nil
return table.unpack(result, 1, result.n)
end
end)
end
local function restoreDaggerTracks()
for context, saved in pairs(daggerStates) do
if type(saved) == "table" and saved.Track.Speed == saved.Applied then saved.Track:AdjustSpeed(saved.Speed) end
daggerStates[context] = nil
end
end
function M.Refresh()
if M.Flags.HiddenDistance or M.Flags.HiddenSteering then installDash() else releaseDashes(); restore("Dash") end
if M.Flags.DaggerCooldown or M.Flags.DaggerRecovery then installDagger() else restoreDaggerTracks(); restore("Dagger") end
if M.Flags.TwistCharge then
replace("TwistCharge", "Items.TwistOfFate.TwistoffateTuning", "stepFor", function(original, module)
return function(held, ...)
if M.Flags.TwistCharge and player.Character then return #module.STEPS end
return original(held, ...)
end
end)
else restore("TwistCharge") end
end
function M.Set(key, value)
if disposed then return end
M.Flags[key] = value == true
if key == "DaggerRecovery" and not value then restoreDaggerTracks() end
M.Refresh()
end
local function rushContext()
local character = player.Character
local root = character and character:FindFirstChild("HumanoidRootPart")
local h = character and character:FindFirstChildOfClass("Humanoid")
local mover = root and root:FindFirstChild("RushVelocity")
if not h or h.Health <= 0 or not mover or not mover:IsA("LinearVelocity") or root.Anchored then return end
for _, attribute in ipairs({"IsCarried", "IsHooked", "Trapped", "Chained", "IsStunned"}) do if character:GetAttribute(attribute) == true then return end end
return character, root, h, mover
end
run:BindToRenderStep(binding .. "Steering", Enum.RenderPriority.Character.Value, function()
if disposed or not M.Flags.ShieldSteering or Liquidation.Services.UserInputService:GetFocusedTextBox() then return end
local c, root, h, mover = rushContext()
if not c or mover.VectorVelocity.Magnitude < 0.1 then return end
local camera = workspace.CurrentCamera
local direction = camera and flat(camera.CFrame.LookVector)
if direction then h:Move(direction, false) end
end)
run:BindToRenderStep(binding .. "Speed", Enum.RenderPriority.Character.Value + 2, function(dt)
if disposed or not M.Flags.ShieldSpeed or dt <= 0 then return end
local c, root, h, mover = rushContext()
if not c then return end
local velocity = mover.VectorVelocity
if velocity.Magnitude < 0.1 then return end
local desired = Vector3.new(velocity.X * M.RushScale, velocity.Y, velocity.Z * M.RushScale)
local params = RaycastParams.new()
params.FilterType, params.RespectCanCollide = Enum.RaycastFilterType.Exclude, true
params.FilterDescendantsInstances = {c}
local hit = workspace:Blockcast(root.CFrame, Vector3.new(2, 4, 2), desired * math.min(dt, 0.1), params)
if hit then desired = desired.Unit * math.min(desired.Magnitude, math.max(0, hit.Distance - 0.2) / math.min(dt, 0.1)) end
mover.VectorVelocity = desired
end)
connections[#connections + 1] = rs:GetAttributeChangedSignal("ItemRechargeEpoch"):Connect(function() if not disposed then M.Refresh() end end)
connections[#connections + 1] = player.CharacterRemoving:Connect(function() releaseDashes(); restoreDaggerTracks() end)
function M.CreateUI(window)
local tab = window:CreateTab({Name = "Rage"})
local hidden = tab:CreateGroup({Name = "Hidden Dash", Column = "Left"})
local shield = tab:CreateGroup({Name = "Riot Shield", Column = "Right"})
local dagger = tab:CreateGroup({Name = "Parrying Dagger", Column = "Left"})
local twist = tab:CreateGroup({Name = "Twist of Fate", Column = "Right"})
local function toggle(group, key, name, description)
group:CreateToggle({Name = name, Description = description, Default = false, Callback = function(value) M.Set(key, value) end})
end
local function slider(group, key, name, minimum, maximum, default)
group:CreateSlider({Name = name, Min = minimum, Max = maximum, Default = default, Rounding = 2, Callback = function(value) M[key] = value end})
end
toggle(hidden, "HiddenDistance", "[Experimental] Hidden Dash Distance", "Extends the native dash while keeping its wall checks.")
slider(hidden, "DashScale", "Dash Distance Multiplier", 1, 2.5, 1.5)
toggle(hidden, "HiddenSteering", "Hidden Dash Steering", "Steers an active dash with the camera or toward a survivor.")
hidden:CreateCombobox({Name = "Dash Steering Mode", Options = {"Camera", "Nearest Survivor"}, Default = "Camera", Callback = function(value) M.DashMode = value or "Camera" end})
slider(hidden, "DashRange", "Dash Target Range", 10, 100, 70)
toggle(shield, "ShieldSpeed", "[Experimental] Shield Rush Speed", "Accelerates the active shield rush with collision checks.")
slider(shield, "RushScale", "Shield Rush Multiplier", 1, 2.5, 1.5)
toggle(shield, "ShieldSteering", "Shield Rush Camera Steering", "Uses camera direction to steer the native shield rush.")
toggle(dagger, "DaggerCooldown", "[Experimental] No CD Parry", "Clears local reusable parry recovery; server cooldowns may remain.")
slider(dagger, "DaggerScale", "Dagger Recovery Multiplier", 0, 1, 0.1)
toggle(dagger, "DaggerRecovery", "[Experimental] Fast Parry Recovery", "Speeds up the parry animation and releases its local action lock sooner.")
slider(dagger, "ParrySpeed", "Parry Animation Speed", 1, 4, 2)
toggle(twist, "TwistCharge", "[Experimental] Twist Full Charge", "Selects the highest native shot charge step; server validation may remain.")
end
function M.Cleanup()
disposed = true
run:UnbindFromRenderStep(binding .. "Steering")
run:UnbindFromRenderStep(binding .. "Speed")
for _, connection in ipairs(connections) do connection:Disconnect() end
table.clear(connections)
releaseDashes()
restoreDaggerTracks()
for group in pairs(records) do restore(group) end
table.clear(M.Flags)
end
return M
end)()

return Survivor
