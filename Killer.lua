local Liquidation = _G.Liquidation

local Killer = {
    Connections = {},
    States = {},
    Objects = {},
    HitboxCache = {}
}

local function isKillerTeam()
    local player = Liquidation.Player
    if not player then return false end
    
    local team = player.Team
    if not team then return false end
    
    local teamName = team.Name:lower()
    return teamName:find("killer") or teamName == "Killer" or teamName == "Killers"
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

-- FAKE SAW --

local UseFakeSaw = (function()
    local enabled, nextUse = false, 0
    local teamListeners = {}
    local connection = nil
    
    local function getMaskedAlexAttackRemote()
        local success, result = pcall(function()
            return Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Killers"):WaitForChild("Masked"):WaitForChild("alexattack")
        end)
        return success and result or nil
    end
    
    local function executeFakeSaw()
        if not enabled then return end
        
        local Event = getMaskedAlexAttackRemote()
        if not Event then
            return
        end
        
        local success = pcall(function()
            Event:FireServer()
        end)
    end
    
    local function updateFakeSawState()
        if enabled and isKillerTeam() then
            if connection then
                connection:Disconnect()
            end
            
            connection = Liquidation.Services.RunService.Heartbeat:Connect(function()
                if enabled and isKillerTeam() and os.clock() >= nextUse then
                    nextUse = os.clock() + 35
                    executeFakeSaw()
                end
            end)
        elseif enabled then
            if connection then
                connection:Disconnect()
                connection = nil
            end
        else
            if connection then
                connection:Disconnect()
                connection = nil
            end
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.UseFakeSawEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateFakeSawState))
        
        updateFakeSawState()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.UseFakeSawEnabled = false
        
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
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        ActivateOnce = function()
            if enabled and isKillerTeam() then
                executeFakeSaw()
            end
        end
    }
end)()

-- SPEAR CROSSHAIR - -

local SpearCrosshair = (function()
    local enabled,gui,mark=false,nil,nil
    local connections={}
    local function destroy()
        if gui then gui:Destroy()end
        gui,mark=nil,nil
    end
    local function update()
        local character=Liquidation.Player.Character
        local mode=character and character:GetAttribute('spearmode')
        local aiming=mode=='spearing'or mode=='charging'or mode==true
            or character and character:GetAttribute('Veil')==true and character:GetAttribute('Aiming')==true
        local hum=character and character:FindFirstChildOfClass('Humanoid')
        local show=enabled and isKillerTeam()and aiming and hum and hum.Health>0
        if not show then if gui then gui.Enabled=false end;return end
        if not gui then
            local parent=Liquidation.Player:FindFirstChildOfClass('PlayerGui')
            if not parent then return end
            gui=Instance.new('ScreenGui');gui.Name='SpearCrosshair';gui.ResetOnSpawn=false
            gui.IgnoreGuiInset=true;gui.DisplayOrder=40;gui.Parent=parent
            mark=Instance.new('Frame');mark.Name='CrosshairFrame';mark.BackgroundTransparency=1
            mark.AnchorPoint=Vector2.new(.5,.5);mark.Position=UDim2.fromScale(.5,.5);mark.Size=UDim2.fromOffset(24,24);mark.Parent=gui
            for _,shape in ipairs({{0,11,7,2},{17,11,7,2},{11,0,2,7},{11,17,2,7}})do
                local line=Instance.new('Frame');line.BorderSizePixel=0;line.BackgroundColor3=Color3.fromRGB(221,227,224)
                line.Position=UDim2.fromOffset(shape[1],shape[2]);line.Size=UDim2.fromOffset(shape[3],shape[4]);line.Parent=mark
                local outline=Instance.new('UIStroke');outline.Color=Color3.new(0,0,0);outline.Thickness=1;outline.Transparency=.25;outline.Parent=line
            end
        end
        gui.Enabled=true
    end
    local function Disable()
        enabled=false;Liquidation.States.SpearCrosshairEnabled=false
        for _,connection in ipairs(connections)do connection:Disconnect()end
        table.clear(connections);destroy()
    end
    local function Enable()
        if enabled then return end
        enabled=true;Liquidation.States.SpearCrosshairEnabled=true
        local elapsed=0
        connections[#connections+1]=Liquidation.Services.RunService.Heartbeat:Connect(function(dt)
            elapsed+=dt;if elapsed<.05 then return end;elapsed=0;update()
        end)
        update()
    end
    return {Enable=Enable,Disable=Disable,IsEnabled=function()return enabled end}
end)()


--  DOUBLE TAP --

local DoubleTap = (function()
    local enabled = false
    local hooked = false
    local originalNamecall = nil
    local mt = nil
    local teamListeners = {}
    
    local function GetBasicAttackRemote()
        local success, result = pcall(function()
            return Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Attacks"):WaitForChild("BasicAttack")
        end)
        return success and result or nil
    end
    
    local function setupHook()
        if hooked then return end
        
        local basicAttack = GetBasicAttackRemote()
        if not basicAttack then
            return false
        end
        
        mt = getrawmetatable(basicAttack)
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
            
            if self == basicAttack and method == "FireServer" and enabled and isKillerTeam() then
                local args = {...}
                
                originalNamecall(self, unpack(args))
                
                task.wait(0.03)
                originalNamecall(self, unpack(args))
                
                return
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
    
    local function updateDoubleTap()
        if enabled and isKillerTeam() then
            if not setupHook() then
                task.spawn(function()
                    task.wait(2)
                    if enabled and isKillerTeam() then
                        setupHook()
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
        Liquidation.States.DoubleTapEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateDoubleTap))
        
        updateDoubleTap()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.DoubleTapEnabled = false
        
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

-- DESTROY PALLETS --

local DestroyPallets = (function()
    local enabled = false
    local destroyed = false
    local teamListeners = {}
    local connection = nil
    local mapCheckConnection = nil
    
    local function destroyAllPallets()
        if destroyed then
            return
        end
        
        local DestroyGlobal = Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Pallet"):WaitForChild("Jason"):WaitForChild("Destroy-Global")
        
        local character = Liquidation.getCharacter()
        local savedPosition = nil
        
        if character and character:FindFirstChild("HumanoidRootPart") then
            savedPosition = character.HumanoidRootPart.CFrame
        end
        
        destroyed = true
        
        local palletsFound = 0
        for _, obj in ipairs(Liquidation.Services.Workspace:GetDescendants()) do
            if obj.Name:find("PalletPoint") then
                palletsFound = palletsFound + 1
                DestroyGlobal:FireServer(obj)
            end
        end
        
        task.delay(3.2, function()
            if savedPosition and character and character:FindFirstChild("HumanoidRootPart") then
                character.HumanoidRootPart.CFrame = savedPosition
            end
        end)
    end
    
    local function resetPalletsState()
        destroyed = false
    end
    
    local function checkForNewMap()
        resetPalletsState()
    end
    
    local function updateDestroyPallets()
        if enabled then
            resetPalletsState()
            
            if connection then
                connection:Disconnect()
            end
            
            if mapCheckConnection then
                mapCheckConnection:Disconnect()
            end
            
            mapCheckConnection = Liquidation.Services.Workspace.DescendantAdded:Connect(function(obj)
                if obj.Name:find("PalletPoint") then
                    task.wait(0.1)
                    resetPalletsState()
                end
            end)
            
            connection = Liquidation.Services.RunService.Heartbeat:Connect(function()
                if enabled then
                    destroyAllPallets()
                end
            end)
        else
            if connection then
                connection:Disconnect()
                connection = nil
            end
            if mapCheckConnection then
                mapCheckConnection:Disconnect()
                mapCheckConnection = nil
            end
            resetPalletsState()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.DestroyPalletsEnabled = true
        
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
        
        updateDestroyPallets()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.DestroyPalletsEnabled = false
        
        if connection then
            connection:Disconnect()
            connection = nil
        end
        
        if mapCheckConnection then
            mapCheckConnection:Disconnect()
            mapCheckConnection = nil
        end
        
        resetPalletsState()
        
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

--  NO SLOWDOWN --

local NoSlowdown = (function()
    local enabled=false
    local connections={}
    local player=Liquidation.Player
    local changedHumanoid,previousSpeed,lastApplied
    local function restore()
        if changedHumanoid and changedHumanoid.Parent and changedHumanoid.WalkSpeed==lastApplied then
            changedHumanoid.WalkSpeed=previousSpeed
        end
        changedHumanoid,previousSpeed,lastApplied=nil,nil,nil
    end
    local function finite(value)return typeof(value)=='number'and value==value and math.abs(value)<math.huge end
    local function update()
        if not enabled then return end
        local team=player.Team
        local character=player.Character
        if not team or team.Name~='Killer' or not character or not character.Parent then restore();return end
        if character:GetAttribute('Immobile')and not character:GetAttribute('IsStunned')then restore();return end
        local humanoid=character:FindFirstChildOfClass('Humanoid')
        if not humanoid or humanoid.Health<=0 or humanoid.Sit then restore();return end
        if changedHumanoid and changedHumanoid~=humanoid then restore()end
        local speed=character:GetAttribute('Speed')
        if not finite(speed)or speed<=0 then restore();return end
        local boost=character:GetAttribute('speedboost')
        local minimum=speed*(finite(boost)and math.max(1,boost)or 1)
        if not finite(minimum)then restore();return end
        if humanoid.WalkSpeed<minimum then
            changedHumanoid,previousSpeed,lastApplied=humanoid,humanoid.WalkSpeed,minimum
            humanoid.WalkSpeed=minimum
        elseif changedHumanoid==humanoid and humanoid.WalkSpeed~=lastApplied then
            changedHumanoid,previousSpeed,lastApplied=nil,nil,nil
        end
    end
    local function Disable()
        enabled=false;Liquidation.States.NoSlowdownEnabled=false
        for _,connection in ipairs(connections)do connection:Disconnect()end
        table.clear(connections);restore()
        if Liquidation.Motion then Liquidation.Motion:Remove('KillerNoSlow')end
    end
    local function Enable()
        if enabled then return true end
        if Liquidation.Motion then Liquidation.Motion:Remove('KillerNoSlow')end
        enabled=true;Liquidation.States.NoSlowdownEnabled=true
        connections[#connections+1]=Liquidation.Services.RunService.PreSimulation:Connect(update)
        connections[#connections+1]=player.CharacterRemoving:Connect(restore)
        connections[#connections+1]=player:GetPropertyChangedSignal('Team'):Connect(restore)
        return true
    end
    return {Enable=Enable,Disable=Disable,IsEnabled=function()return enabled end}
end)()

local Hitbox = (function()
    local enabled = false
    local size = 20
    local originalSizes = {}
    local teamListeners = {}

    local function GetHealthPercent(hum)
        if not hum or hum.MaxHealth <= 0 then return 0 end
        return hum.Health / hum.MaxHealth
    end

    local function IsPlayerAlive(hum)
        local pct = GetHealthPercent(hum)
        return pct > 0.25
    end

    local function UpdateHitboxes()
        if not enabled or not isKillerTeam() then
            for player, originalSize in pairs(originalSizes) do
                if player and player.Character then
                    local root = player.Character:FindFirstChild("HumanoidRootPart")
                    if root then
                        root.Size = originalSize
                        root.Transparency = 1
                        root.CanCollide = true
                    end
                end
            end
            originalSizes = {}
            return
        end
        
        for _, player in ipairs(Liquidation.Services.Players:GetPlayers()) do
            if player ~= Liquidation.Player then
                local char = player.Character
                if char then
                    local root = char:FindFirstChild("HumanoidRootPart")
                    local hum = char:FindFirstChildOfClass("Humanoid")
                    
                    if root and hum and hum.Health > 0 then
                        if not originalSizes[player] then
                            originalSizes[player] = root.Size
                        end
                        
                        root.Size = Vector3.new(size, size, size)
                        root.CanCollide = false
                        root.Transparency = 0.7
                    elseif root then
                        if originalSizes[player] then
                            root.Size = originalSizes[player]
                            root.Transparency = 1
                            root.CanCollide = true
                            originalSizes[player] = nil
                        end
                    end
                end
            end
        end
    end

    local function updateHitboxState()
        if enabled and isKillerTeam() then
            if not Killer.Connections.Hitbox then
                Killer.Connections.Hitbox = Liquidation.Services.RunService.Heartbeat:Connect(UpdateHitboxes)
            end
        elseif enabled then
            UpdateHitboxes()
            if Killer.Connections.Hitbox then
                Killer.Connections.Hitbox:Disconnect()
                Killer.Connections.Hitbox = nil
            end
        else
            UpdateHitboxes()
            if Killer.Connections.Hitbox then
                Killer.Connections.Hitbox:Disconnect()
                Killer.Connections.Hitbox = nil
            end
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.HitboxEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateHitboxState))
        
        updateHitboxState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.HitboxEnabled = false
        
        if Killer.Connections.Hitbox then
            Killer.Connections.Hitbox:Disconnect()
            Killer.Connections.Hitbox = nil
        end
        
        UpdateHitboxes()
        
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

    local function SetSize(newSize)
        size = math.clamp(newSize, 20, 500)
        if enabled and isKillerTeam() then
            UpdateHitboxes()
        end
    end

    local function GetSize()
        return size
    end

    return {
        Enable = Enable,
        Disable = Disable,
        SetSize = SetSize,
        GetSize = GetSize,
        IsEnabled = function() return enabled end
    }
end)()

-- BREAK GENERATOR --

local BreakGenerator = (function()
    local enabled = false
    local spamInProgress = false
    local maxSpamCount = 1000
    local teamListeners = {}
    
    local function getGeneratorProgress(gen)
        local progress = 0
        if gen:GetAttribute("Progress") then
            progress = gen:GetAttribute("Progress")
        elseif gen:GetAttribute("RepairProgress") then
            progress = gen:GetAttribute("RepairProgress")
        else
            for _, child in ipairs(gen:GetDescendants()) do
                if child:IsA("NumberValue") or child:IsA("IntValue") then
                    local n = child.Name:lower()
                    if n:find("progress") or n:find("repair") or n:find("percent") then
                        progress = child.Value
                        break
                    end
                end
            end
        end
        progress = (progress > 1) and progress / 100 or progress
        return math.clamp(progress, 0, 1)
    end

    local function FindNearestGenerator(maxDistance)
        local character = Liquidation.getCharacter()
        if not character then return nil end
        
        local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
        if not humanoidRootPart then return nil end
        
        local playerPosition = humanoidRootPart.Position
        local nearestGenerator = nil
        local nearestDistance = math.huge
        
        for _, obj in ipairs(Liquidation.Services.Workspace:GetDescendants()) do
            if obj.Name == "Generator" then
                local hitBox = obj:FindFirstChild("HitBox")
                if hitBox then
                    local distance = (hitBox.Position - playerPosition).Magnitude
                    if distance < nearestDistance and distance <= maxDistance then
                        nearestDistance = distance
                        nearestGenerator = obj
                    end
                end
            end
        end
        
        return nearestGenerator, nearestDistance
    end

    local function FullGeneratorBreak()
        if not isKillerTeam() then return false end
        
        local nearestGenerator, distance = FindNearestGenerator(10)
        if not nearestGenerator then return false end
        
        local progress = getGeneratorProgress(nearestGenerator)
        if progress <= 0 then return false end
        
        local BreakGenEvent = Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Generator"):WaitForChild("BreakGenEvent")
        local hitBox = nearestGenerator:FindFirstChild("HitBox")
        
        if hitBox then
            BreakGenEvent:FireServer(hitBox, 0, true)
            return true
        end
        
        return false
    end

    local function SpamGeneratorBreak()
        if spamInProgress then return end
        
        if not isKillerTeam() then return end
        if not Liquidation.Player.Character then return end
        
        local nearestGenerator = FindNearestGenerator(10)
        if not nearestGenerator then return end
        
        spamInProgress = true
        local spamCount = 0
        
        local connection
        connection = Liquidation.Services.RunService.Heartbeat:Connect(function()
            if not spamInProgress then
                if connection then connection:Disconnect() end
                return
            end
            
            if not isKillerTeam() or not Liquidation.Player.Character then
                spamInProgress = false
                if connection then connection:Disconnect() end
                return
            end
            
            local currentGenerator = FindNearestGenerator(10)
            if not currentGenerator then
                spamInProgress = false
                if connection then connection:Disconnect() end
                return
            end
            
            local progress = getGeneratorProgress(currentGenerator)
            if progress <= 0 then
                spamInProgress = false
                if connection then connection:Disconnect() end
                return
            end
            
            local hitBox = currentGenerator:FindFirstChild("HitBox")
            if hitBox then
                local BreakGenEvent = Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Generator"):WaitForChild("BreakGenEvent")
                BreakGenEvent:FireServer(hitBox, 0, true)
                spamCount = spamCount + 1
                
                if spamCount >= maxSpamCount then
                    spamInProgress = false
                    if connection then connection:Disconnect() end
                    return
                end
            else
                spamInProgress = false
                if connection then connection:Disconnect() end
                return
            end
        end)
        
        local stopConnection
        stopConnection = Liquidation.Services.UserInputService.InputBegan:Connect(function(input, gameProcessed)
            if not gameProcessed and input.KeyCode == Enum.KeyCode.Space then
                if spamInProgress then
                    spamInProgress = false
                    if connection then connection:Disconnect() end
                    if stopConnection then stopConnection:Disconnect() end
                end
            end
        end)
    end
    
    local function updateBreakGenerator()
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.BreakGeneratorEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateBreakGenerator))
        
        updateBreakGenerator()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.BreakGeneratorEnabled = false
        
        spamInProgress = false
        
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
        FullGeneratorBreak = FullGeneratorBreak,
        SpamGeneratorBreak = SpamGeneratorBreak
    }
end)()

-- THIRD PERSON --

local ThirdPerson = (function()
    local enabled = false
    local originalCameraType = nil
    local thirdPersonWasActive = false
    local offset = Vector3.new(2, 1, 8)
    local teamListeners = {}

    local function UpdateThirdPerson()
        local cam = Liquidation.Services.Workspace.CurrentCamera
        if not cam then return end
        local shouldBeActive = enabled and isKillerTeam()
        
        if shouldBeActive then
            if not thirdPersonWasActive then
                originalCameraType = cam.CameraType
            end
            cam.CameraType = Enum.CameraType.Custom
            local char = Liquidation.getCharacter()
            if char then
                local hum = Liquidation.getHumanoid()
                if hum then hum.CameraOffset = offset end
            end
            thirdPersonWasActive = true
        elseif thirdPersonWasActive then
            if originalCameraType then
                cam.CameraType = originalCameraType
                originalCameraType = nil
            end
            local char = Liquidation.getCharacter()
            if char then
                local hum = Liquidation.getHumanoid()
                if hum then hum.CameraOffset = Vector3.new(0, 0, 0) end
            end
            thirdPersonWasActive = false
        end
    end

    local function updateThirdPersonState()
        if enabled and isKillerTeam() then
            if not Killer.Connections.ThirdPerson then
                Killer.Connections.ThirdPerson = Liquidation.Services.RunService.Heartbeat:Connect(UpdateThirdPerson)
            end
        elseif enabled then
            if Killer.Connections.ThirdPerson then
                Killer.Connections.ThirdPerson:Disconnect()
                Killer.Connections.ThirdPerson = nil
            end
            
            task.wait(0.1)
            local cam = Liquidation.Services.Workspace.CurrentCamera
            if cam and originalCameraType then
                cam.CameraType = originalCameraType
                originalCameraType = nil
            end
            
            local char = Liquidation.getCharacter()
            if char then
                local hum = Liquidation.getHumanoid()
                if hum then 
                    hum.CameraOffset = Vector3.new(0, 0, 0)
                end
            end
            thirdPersonWasActive = false
        else
            if Killer.Connections.ThirdPerson then
                Killer.Connections.ThirdPerson:Disconnect()
                Killer.Connections.ThirdPerson = nil
            end
            
            task.wait(0.1)
            local cam = Liquidation.Services.Workspace.CurrentCamera
            if cam and originalCameraType then
                cam.CameraType = originalCameraType
                originalCameraType = nil
            end
            
            local char = Liquidation.getCharacter()
            if char then
                local hum = Liquidation.getHumanoid()
                if hum then 
                    hum.CameraOffset = Vector3.new(0, 0, 0)
                end
            end
            thirdPersonWasActive = false
        end
    end

    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.ThirdPersonEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateThirdPersonState))
        
        updateThirdPersonState()
    end

    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.ThirdPersonEnabled = false
        
        if Killer.Connections.ThirdPerson then
            Killer.Connections.ThirdPerson:Disconnect()
            Killer.Connections.ThirdPerson = nil
        end
        
        task.wait(0.1)
        
        local cam = Liquidation.Services.Workspace.CurrentCamera
        if cam and originalCameraType then
            cam.CameraType = originalCameraType
            originalCameraType = nil
        end
        
        local char = Liquidation.getCharacter()
        if char then
            local hum = Liquidation.getHumanoid()
            if hum then 
                hum.CameraOffset = Vector3.new(0, 0, 0)
            end
        end
        thirdPersonWasActive = false
        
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
        SetOffset = function(x, y, z)
            offset = Vector3.new(x or 2, y or 1, z or 8)
            if enabled and isKillerTeam() then
                UpdateThirdPerson()
            end
        end
    }
end)()

-- =BEAT GAME (KILLER) --

local BeatGameKiller = (function()
    local enabled, target, elapsed, pathAt, planning, generation = false, nil, 0, 0, false, 0
    local points, pointIndex, pathGoal, listeners = {}, 1, nil, {}
    local pathfinding = game:GetService("PathfindingService")
    local function valid(player)
        if not player or player == Liquidation.Player or not player.Team or not player.Team.Name:lower():find("survivor", 1, true) then return false end
        local character = player.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not root or not humanoid or humanoid.Health <= 20 then return false end
        return character:GetAttribute("IsHooked") ~= true and character:GetAttribute("IsCarried") ~= true and character:GetAttribute("IsTrapped") ~= true
    end
    local function plan(root, goal)
        if planning or os.clock() < pathAt then return end
        pathAt, planning = os.clock() + 0.8, true
        generation += 1
        local token, origin, character = generation, root.Position, Liquidation.getCharacter()
        task.spawn(function()
            local path = pathfinding:CreatePath({AgentRadius = 1.8, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 4})
            local ok = pcall(path.ComputeAsync, path, origin, goal)
            if token == generation then
                planning = false
                if enabled and Liquidation.getCharacter() == character and ok and path.Status == Enum.PathStatus.Success then
                    points, pointIndex, pathGoal = path:GetWaypoints(), 2, goal
                else points, pointIndex = {}, 1 end
            end
            path:Destroy()
        end)
    end
    local function update(dt)
        if not enabled or not isKillerTeam() or Liquidation.Motion.Fly then return end
        local character, root, humanoid = Liquidation.getCharacter(), Liquidation.getRootPart(), Liquidation.getHumanoid()
        if not character or not root or not humanoid or humanoid.Health <= 0 then return end
        if os.clock() < Liquidation.Motion.PauseUntil or Liquidation.Motion:IsBlocked(character) then return end
        elapsed += dt
        if elapsed < 0.08 then return end
        elapsed = 0
        if not valid(target) then
            target = nil
            local nearest = math.huge
            for _, player in ipairs(Liquidation.Services.Players:GetPlayers()) do
                if valid(player) then
                    local distance = (player.Character.HumanoidRootPart.Position - root.Position).Magnitude
                    if distance < nearest then nearest, target = distance, player end
                end
            end
            points, pointIndex, pathGoal, pathAt = {}, 1, nil, 0
        end
        if not target then humanoid:Move(Vector3.zero, false); return end
        local targetRoot = target.Character:FindFirstChild("HumanoidRootPart")
        if not targetRoot then target = nil; return end
        local offset = root.Position - targetRoot.Position
        local horizontal = Vector3.new(offset.X, 0, offset.Z)
        local distance = offset.Magnitude
        if distance <= 4 then
            humanoid:Move(Vector3.zero, false)
            if horizontal.Magnitude > 0.01 then
                root.CFrame = CFrame.lookAt(root.Position, Vector3.new(targetRoot.Position.X, root.Position.Y, targetRoot.Position.Z))
            end
            Liquidation.NativeAttack()
            return
        end
        local direction = horizontal.Magnitude > 0.01 and horizontal.Unit or Vector3.new(1, 0, 0)
        local goal = targetRoot.Position + direction * 2.8
        if not pathGoal or (pathGoal - goal).Magnitude > 6 or #points == 0 then plan(root, goal) end
        local point = points[pointIndex]
        while point and (root.Position - point.Position).Magnitude <= 3 do
            pointIndex += 1
            point = points[pointIndex]
        end
        if point then
            if point.Action == Enum.PathWaypointAction.Jump then humanoid.Jump = true end
            humanoid:MoveTo(point.Position)
        else humanoid:MoveTo(goal) end
    end
    local function bind()
        Liquidation.safeDisconnect(Killer.Connections.BeatGame)
        Killer.Connections.BeatGame = nil
        generation += 1
        target, points, pathGoal, planning, pathAt = nil, {}, nil, false, 0
        if enabled and isKillerTeam() then Killer.Connections.BeatGame = Liquidation.Services.RunService.Heartbeat:Connect(update) end
    end
    local function clearListeners()
        for _, listener in ipairs(listeners) do
            if type(listener) == "table" then for _, connection in ipairs(listener) do Liquidation.safeDisconnect(connection) end
            else Liquidation.safeDisconnect(listener) end
        end
        table.clear(listeners)
    end
    local function Enable()
        if enabled then return end
        enabled, Liquidation.States.BeatGameKillerEnabled = true, true
        clearListeners()
        listeners[#listeners + 1] = setupTeamListener(bind)
        bind()
    end
    local function Disable()
        enabled, Liquidation.States.BeatGameKillerEnabled = false, false
        clearListeners()
        bind()
        local humanoid = Liquidation.getHumanoid()
        if humanoid then humanoid:Move(Vector3.zero, false) end
    end
    return {Enable = Enable, Disable = Disable, IsEnabled = function() return enabled end, GetCurrentTarget = function() return target end}
end)()

local AbysswalkerCorrupt = (function()
    local enabled = false
    local keybindEnabled = false
    local teamListeners = {}
    local inputConnection = nil
    
    local function canActivate()
        return enabled and keybindEnabled and isKillerTeam()
    end
    
    local function fireCorruptEvent()
        if not canActivate() then
            return
        end
        
        local success = pcall(function()
            local CorruptRemote = Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Killers"):WaitForChild("Abysswalker"):WaitForChild("corrupt")
            CorruptRemote:FireServer()
        end)
    end
    
    local function setupKeybind()
        if inputConnection then
            inputConnection:Disconnect()
            inputConnection = nil
        end
        
        if enabled then
            inputConnection = Liquidation.Services.UserInputService.InputBegan:Connect(function(input, gameProcessed)
                if gameProcessed or not canActivate() then return end
                
                if input.KeyCode == Enum.KeyCode.Q then
                    fireCorruptEvent()
                end
            end)
        end
    end
    
    local function updateAbysswalkerState()
        if enabled and isKillerTeam() then
            keybindEnabled = true
            setupKeybind()
        elseif enabled then
            keybindEnabled = false
            if inputConnection then
                inputConnection:Disconnect()
                inputConnection = nil
            end
        else
            keybindEnabled = false
            if inputConnection then
                inputConnection:Disconnect()
                inputConnection = nil
            end
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.AbysswalkerCorruptEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateAbysswalkerState))
        
        updateAbysswalkerState()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        keybindEnabled = false
        Liquidation.States.AbysswalkerCorruptEnabled = false
        
        if inputConnection then
            inputConnection:Disconnect()
            inputConnection = nil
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
    
    local function ForceActivate()
        if enabled and isKillerTeam() then
            fireCorruptEvent()
        end
    end
    
    return {
        Enable = Enable,
        Disable = Disable,
        IsEnabled = function() return enabled end,
        IsKeybindReady = function() return keybindEnabled end,
        Activate = ForceActivate
    }
end)()

--  ANTI BLIND --

local AntiBlind = (function()
    local enabled = false
    local isAntiBlindEnabled = false
    local hooked = false
    local originalNamecall = nil
    local mt = nil
    local teamListeners = {}
    
    local function findBlindRemotes()
        local remotes = {}
        local ReplicatedStorage = Liquidation.Services.ReplicatedStorage
        
        local function searchInFolder(folder)
            if not folder then return end
            for _, child in ipairs(folder:GetDescendants()) do
                if child:IsA("RemoteEvent") then
                    local nameLower = child.Name:lower()
                    if nameLower:find("blind") or nameLower:find("flash") or 
                       nameLower:find("gotblinded") or nameLower:find("blinded") then
                        table.insert(remotes, child)
                    end
                end
            end
        end
        
        searchInFolder(ReplicatedStorage:FindFirstChild("Remotes"))
        searchInFolder(ReplicatedStorage:FindFirstChild("Events"))
        
        for _, child in ipairs(ReplicatedStorage:GetDescendants()) do
            if child:IsA("RemoteEvent") then
                local nameLower = child.Name:lower()
                if nameLower:find("blind") or nameLower:find("flash") then
                    table.insert(remotes, child)
                end
            end
        end
        
        return remotes
    end
    
    local function setupHook()
        if hooked then return true end
        
        local blindRemotes = findBlindRemotes()
        if #blindRemotes == 0 then
            return false
        end
        
        mt = getrawmetatable(game)
        if not mt then return false end
        
        originalNamecall = mt.__namecall
        
        local wasReadonly = isreadonly and isreadonly(mt)
        if setreadonly then
            setreadonly(mt, false)
        end
        
        mt.__namecall = newcclosure(function(self, ...)
            local method = getnamecallmethod()
            
            if method == "FireServer" and isAntiBlindEnabled and isKillerTeam() then
                local remoteName = tostring(self)
                local remoteNameLower = remoteName:lower()
                
                for _, blindRemote in ipairs(blindRemotes) do
                    if self == blindRemote then
                        return nil -- block 
                    end
                end
                
                if remoteNameLower:find("blind") or 
                   remoteNameLower:find("flash") or 
                   remoteNameLower:find("gotblinded") or
                   remoteNameLower:find("blinded") then
                    return nil 
                end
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
    
    local function updateAntiBlind()
        if enabled and isKillerTeam() then
            isAntiBlindEnabled = true
            Liquidation.States.KillerAntiBlindEnabled = true
            
            if not setupHook() then
                task.spawn(function()
                    for i = 1, 5 do
                        task.wait(1)
                        if enabled and isKillerTeam() and not hooked then
                            if setupHook() then break end
                        end
                    end
                end)
            end
            
        elseif enabled then
            isAntiBlindEnabled = false
            Liquidation.States.KillerAntiBlindEnabled = false
            removeHook()
            
        else
            isAntiBlindEnabled = false
            Liquidation.States.KillerAntiBlindEnabled = false
            removeHook()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateAntiBlind))
        
        updateAntiBlind()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        
        isAntiBlindEnabled = false
        Liquidation.States.KillerAntiBlindEnabled = false
        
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

-- NO PALLET STUN --

local NoPalletStun = (function()
    local enabled = false
    local hooked = false
    local originalNamecall = nil
    local mt = nil
    local teamListeners = {}
    local stunRemote, stunOverRemote
    
    local function getRemotes()
        if stunRemote and stunOverRemote then
            return stunRemote, stunOverRemote
        end
        
        local success1, result1 = pcall(function()
            return Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes", 5)
                :WaitForChild("Pallet", 5)
                :WaitForChild("Jason", 5)
                :WaitForChild("Stun", 5)
        end)
        
        local success2, result2 = pcall(function()
            return Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes", 5)
                :WaitForChild("Pallet", 5)
                :WaitForChild("Jason", 5)
                :WaitForChild("Stunover", 5)
        end)
        
        if success1 then stunRemote = result1 end
        if success2 then stunOverRemote = result2 end
        
        return stunRemote, stunOverRemote
    end
    
    local function callStunOver()
        if not stunOverRemote then
            getRemotes()
        end
        
        if stunOverRemote then
            pcall(function()
                stunOverRemote:FireServer()
            end)
        end
    end
    
    local function setupHook()
        if hooked then return true end
        
        local stunRemoteFound, stunOverRemoteFound = getRemotes()
        if not stunRemoteFound then
            return false
        end
        
        mt = getrawmetatable(stunRemoteFound)
        if not mt then return false end
        
        originalNamecall = mt.__namecall
        
        local wasReadonly = isreadonly and isreadonly(mt)
        if setreadonly then
            setreadonly(mt, false)
        end
        
        mt.__namecall = newcclosure(function(self, ...)
            local method = getnamecallmethod()
            
            if self == stunRemoteFound and method == "FireServer" and enabled and isKillerTeam() then
                local result = originalNamecall(self, ...)
                
                task.spawn(function()
                    callStunOver()
                end)
                
                return result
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
        stunRemote = nil
        stunOverRemote = nil
    end
    
    local function updateNoPalletStun()
        if enabled and isKillerTeam() then
            if not setupHook() then
                task.spawn(function()
                    for i = 1, 5 do
                        task.wait(1)
                        if enabled and isKillerTeam() and not hooked then
                            if setupHook() then 
                                break 
                            end
                        end
                    end
                end)
            end
        else
            removeHook()
        end
    end
    
    local function Enable()
        if enabled then return end
        enabled = true
        Liquidation.States.NoPalletStunEnabled = true
        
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
        
        table.insert(teamListeners, setupTeamListener(updateNoPalletStun))
        
        updateNoPalletStun()
    end
    
    local function Disable()
        if not enabled then return end
        enabled = false
        Liquidation.States.NoPalletStunEnabled = false
        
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
        IsEnabled = function() return enabled end,
        GetStatus = function() 
            return {
                hooked = hooked,
                stunRemoteFound = stunRemote ~= nil,
                stunOverRemoteFound = stunOverRemote ~= nil
            }
        end
    }
end)()

-- SPEAR AIMBOT --

local SpearAimBot = (function()
local enabled,active=false,true
local env=getgenv and getgenv()or _G
local player,Players,RunService=Liquidation.Player,Liquidation.Services.Players,Liquidation.Services.RunService
local priority,selectedPlayer='Nearest survivor',''
local FAR_DISTANCE=65
local old=env.LiquidationVeilSpearHookV3
if type(old)=='table'then old.Handler,old.Remote,old.StateHandler,old.StateRemote=nil,nil,nil,nil end
local hookKey='LiquidationVeilSpearCombinedV1'
local H=env[hookKey]
if type(H)~='table'then H={};env[hookKey]=H end
local remote,stateRemote,handler,stateHandler,charge
local speed,gravity,lifetime,spawnOffset=165,Vector3.new(0,-98.1,0),4,3
local trailIds,trails={},{}
local trailConnection,trailHeartbeat,nextTrail= nil,nil,0
local rayParams=RaycastParams.new()
rayParams.FilterType=Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater=true
local function clearTrails()
for _,entry in pairs(trails)do for _,object in ipairs(entry)do object:Destroy()end end
table.clear(trails);table.clear(trailIds)
end
local function updateTrails()
local now=os.clock();if now<nextTrail then return end;nextTrail=now+.06
for id,expires in pairs(trailIds)do if expires<now then trailIds[id]=nil end end
for model,entry in pairs(trails)do
if not model.Parent then for _,object in ipairs(entry)do object:Destroy()end;trails[model]=nil
else entry[1].Enabled=model:GetAttribute('VeilSpearPhase')=='flight'end
end
if not next(trailIds)then return end
for _,model in ipairs(workspace:GetChildren())do
if model:IsA('Model')and not trails[model]and trailIds[model:GetAttribute('VeilSpearId')]and model:GetAttribute('VeilSpearPhase')=='flight'then
local part=model.PrimaryPart or model:FindFirstChildWhichIsA('BasePart',true)
if part then
local a,b=Instance.new('Attachment'),Instance.new('Attachment');a.Name='LiquidationTrailA';b.Name='LiquidationTrailB'
a.Position=Vector3.new(-.09,0,0);b.Position=Vector3.new(.09,0,0);a.Parent=part;b.Parent=part
local trail=Instance.new('Trail');trail.Name='LiquidationWhiteSpearTrail';trail.Attachment0=a;trail.Attachment1=b
trail.Color=ColorSequence.new(Color3.new(1,1,1));trail.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,.08),NumberSequenceKeypoint.new(1,1)})
trail.WidthScale=NumberSequence.new({NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(1,0)})
trail.Lifetime=.45;trail.MinLength=.025;trail.FaceCamera=true;trail.LightEmission=1;trail.LightInfluence=0;trail.Parent=part
trails[model]={trail,a,b}
end
end
end
end
local function validVector(value)
return typeof(value)=='Vector3'and value.X==value.X and value.Y==value.Y and value.Z==value.Z and math.max(math.abs(value.X),math.abs(value.Y),math.abs(value.Z))<1e8
end
local function finite(n)return type(n)=='number'and n==n and math.abs(n)<1e8 end
local function playerXP(other)
local value=other:GetAttribute('XP') or other:GetAttribute('xp') or other:GetAttribute('Experience')
local stats=other:FindFirstChild('leaderstats')
local stat=stats and (stats:FindFirstChild('XP') or stats:FindFirstChild('Exp') or stats:FindFirstChild('Experience'))
if stat and stat:IsA('ValueBase') then value=stat.Value end
return tonumber(value) or math.huge
end
local function closestSurvivor(origin)
local myCharacter=player.Character
local myRoot=myCharacter and myCharacter:FindFirstChild('HumanoidRootPart')
local reference=myRoot and myRoot.Position or origin
local targets={}
for _,other in ipairs(Players:GetPlayers())do
local character=other.Character
if other~=player and character then
local humanoid=character:FindFirstChildOfClass('Humanoid')
local root=character:FindFirstChild('HumanoidRootPart')
local survivor=character:HasTag('Survivor')or other.Team and other.Team.Name:lower():find('survivor',1,true)
if survivor and not character:HasTag('Killer')and humanoid and humanoid.Health>0 and root and validVector(root.Position)and not character:GetAttribute('Knocked')and not character:GetAttribute('IsHooked')and not character:GetAttribute('IsCarried')then
if priority~='Choose by nickname' or other.Name==selectedPlayer then
targets[#targets+1]={Root=root,Distance=(root.Position-reference).Magnitude,XP=playerXP(other),Name=other.Name}
end
end
end
end
table.sort(targets,function(a,b)
if priority=='Lowest XP' and a.XP~=b.XP then return a.XP<b.XP end
if a.Distance~=b.Distance then return a.Distance<b.Distance end
return a.Name<b.Name
end)
local target=targets[1]
return target and target.Root,target and target.Distance
end
local function polynomial(c,t)
local value=c[#c];for i=#c-1,1,-1 do value=value*t+c[i]end;return value
end
local function rootTolerance(c,t)
local scale=math.abs(c[#c]);for i=#c-1,1,-1 do scale=scale*math.abs(t)+math.abs(c[i])end
return math.max(1,scale)*1e-10
end
local function rootsInInterval(coefficients,low,high)
local c=table.clone(coefficients)
while #c>1 and c[#c]==0 do table.remove(c)end
local result={}
if #c<=1 then return result end
local function add(t)
if t<low-1e-8 or t>high+1e-8 then return end
for _,old in ipairs(result)do if math.abs(old-t)<1e-6 then return end end
result[#result+1]=math.clamp(t,low,high)
end
if #c==2 then add(-c[1]/c[2]);return result end
local derivative={};for i=2,#c do derivative[i-1]=c[i]*(i-1)end
local critical=rootsInInterval(derivative,low,high)
local points={low};for _,t in ipairs(critical)do points[#points+1]=t end;points[#points+1]=high;table.sort(points)
for _,t in ipairs(points)do if math.abs(polynomial(c,t))<=rootTolerance(c,t)then add(t)end end
for i=1,#points-1 do
local a,b=points[i],points[i+1];local fa,fb=polynomial(c,a),polynomial(c,b)
if fa*fb<0 then
for _=1,52 do local mid=(a+b)*.5;local fm=polynomial(c,mid);if (fa>0)==(fm>0)then a=mid;fa=fm else b=mid end end
add((a+b)*.5)
end
end
table.sort(result);return result
end
local function solveAim(origin,target,velocity,power)
if not validVector(origin)or not validVector(target)or not validVector(velocity)or not finite(power)or power<=0 then return end
local r=target-origin;if r.Magnitude<=spawnOffset+.05 then return end
local c={r:Dot(r)-spawnOffset*spawnOffset,2*r:Dot(velocity)-2*power*spawnOffset,velocity:Dot(velocity)-r:Dot(gravity)-power*power,-velocity:Dot(gravity),.25*gravity:Dot(gravity)}
local roots=rootsInInterval(c,1e-5,lifetime)
for i=1,#roots do
local t=roots[i];local displacement=r+velocity*t-gravity*(.5*t*t)
if displacement.Magnitude>.001 then
local direction=displacement.Unit
local landed=origin+direction*(spawnOffset+power*t)+gravity*(.5*t*t)
if (landed-target-velocity*t).Magnitude<.025 then return direction,t end
end
end
end
local function isBlocked(origin,target,ignoreList)
rayParams.FilterDescendantsInstances=ignoreList or {}
local dir=target-origin
if dir.Magnitude<0.01 then return false end
return workspace:Raycast(origin,dir,rayParams)~=nil
end
local function pathClear(origin,direction,power,tMax,ignoreList)
local samples=10
local prev=origin
for i=1,samples do
local t=tMax*i/samples
local pos=origin+direction*(spawnOffset+power*t)+gravity*(0.5*t*t)
if isBlocked(prev,pos,ignoreList)then return false end
prev=pos
end
return true
end
local function solveAimWithObstacles(origin,target,velocity,power,ignoreList)
local baseDir,baseT=solveAim(origin,target,velocity,power)
if not baseDir then return nil end
if pathClear(origin,baseDir,power,baseT,ignoreList)then return baseDir,baseT end
local candidates={}
local dist=(target-origin).Magnitude
for _,dy in ipairs({0.12,0.25,0.45,0.7,-0.12,-0.25})do
local adj=target+Vector3.new(0,dy*dist,0)
local dir,t=solveAim(origin,adj,velocity,power)
if dir and t then candidates[#candidates+1]={dir=dir,t=t,score=math.abs(dy)*dist}end
end
local flat=Vector3.new((target-origin).X,0,(target-origin).Z)
if flat.Magnitude>0.01 then
local right=Vector3.new(flat.Z,0,-flat.X).Unit
for _,side in ipairs({1,-1})do
for _,off in ipairs({4,8,14,22,32})do
local adj=target+right*(side*off)
local dir,t=solveAim(origin,adj,velocity,power)
if dir and t then candidates[#candidates+1]={dir=dir,t=t,score=off+dist*0.01}end
end
end
end
table.sort(candidates,function(a,b)return a.score<b.score end)
for _,c in ipairs(candidates)do
if pathClear(origin,c.dir,power,c.t,ignoreList)then return c.dir,c.t end
end
return nil
end
local function observeState(args)
if not enabled or not active then return end
if args[1]=='charge'and finite(args[2])and finite(args[3])then charge={Character=player.Character,Sequence=args[2],At=args[3]}
elseif args[1]=='cancel'and charge and charge.Sequence==args[2]then charge=nil end
end
local function rewrite(args)
if not enabled or not active or not isKillerTeam()then return end
local camera=workspace.CurrentCamera
if not camera or not validVector(camera.CFrame.Position)then return end
local packet=args[1]
local isPacket=type(packet)=='table'and validVector(packet.Direction)
local legacy=validVector(packet)and args.n>=2 and type(args[2])=='number'
if not isPacket and not legacy then return end
local origin=isPacket and validVector(packet.Origin)and packet.Origin or camera.CFrame.Position
local target,distance=closestSurvivor(origin)
if not target then return end
local power=speed
if isPacket and charge and charge.Character==player.Character and packet.Sequence==charge.Sequence and finite(packet.ReleasedAt)then
local duration=packet.ReleasedAt-charge.At
if duration>0 and duration<=8 then power=math.clamp(duration*speed,1,speed)end
end
local velocity=target.AssemblyLinearVelocity
if not validVector(velocity)or velocity.Magnitude>100 then velocity=Vector3.zero end
local ignoreList={player.Character,target.Parent}
local direction
if distance>FAR_DISTANCE then
direction=solveAim(origin,target.Position,velocity,power)
else
direction=solveAimWithObstacles(origin,target.Position,velocity,power,ignoreList)
end
if not direction then return end
if not validVector(direction)then return end
if isPacket then
local character=player.Character
trailIds[tostring(character and character:GetAttribute('VeilSpearSession')or 'pending')..':'..tostring(packet.Sequence)]=os.clock()+lifetime+1
local copy=table.clone(packet);copy.Direction=direction;args[1]=copy
else args[1]=direction end
return true
end
local function install()
if H.Installed then return true end
if type(hookmetamethod)~='function'or type(getnamecallmethod)~='function'then return false end
local wrap=type(newcclosure)=='function'and newcclosure or function(f)return f end
local nextCall
local replacement=wrap(function(self,...)
local method=getnamecallmethod()
if method=='FireServer'and(self==H.Remote or self==H.StateRemote)then
local args=table.pack(...)
local ok,changed=true,false
if self==H.StateRemote and H.StateHandler then pcall(H.StateHandler,args)
elseif self==H.Remote and H.Handler then ok,changed=pcall(H.Handler,args)end
if type(setnamecallmethod)=='function'then
setnamecallmethod(method)
if ok and changed then return nextCall(self,table.unpack(args,1,args.n))end
return nextCall(self,...)
elseif type(H.Forward)=='function'then
if ok and changed then return H.Forward(self,table.unpack(args,1,args.n))end
return H.Forward(self,...)
end
end
return nextCall(self,...)
end)
local ok,original=pcall(hookmetamethod,game,'__namecall',replacement)
if not ok or type(original)~='function'then return false end
nextCall=original;H.Installed=true;return true
end
local function SetPriority(value) priority=value end
local function SetPlayer(value) selectedPlayer=value end
local function Enable()
if enabled then return true end
local object=Liquidation.Services.ReplicatedStorage
for _,name in ipairs({'Remotes','Killers','Veil','Spearthrow'})do object=object and object:FindFirstChild(name)end
if not object or not object:IsA('RemoteEvent')then return false end
remote=object;H.Forward=remote.FireServer
local veil=remote.Parent;stateRemote=veil and veil:FindFirstChild('SpearState')
local modules=Liquidation.Services.ReplicatedStorage:FindFirstChild('Modules')
local killers=modules and modules:FindFirstChild('Killers');local folder=killers and killers:FindFirstChild('Veil')
local mathObject=folder and folder:FindFirstChild('SpearMath')
if mathObject then
local ok,mathModule=pcall(require,mathObject)
if ok and type(mathModule)=='table'then
if finite(mathModule.Speed)and mathModule.Speed>0 then speed=mathModule.Speed end
if validVector(mathModule.Gravity)then gravity=mathModule.Gravity end
if finite(mathModule.MaxLife)and mathModule.MaxLife>0 then lifetime=mathModule.MaxLife end
if finite(mathModule.SpawnOffset)and mathModule.SpawnOffset>=0 then spawnOffset=mathModule.SpawnOffset end
end
end
if not install()then return false end
enabled,active=true,true;charge=nil;handler,stateHandler=rewrite,observeState
nextTrail=0
if stateRemote then trailConnection=stateRemote.OnClientEvent:Connect(function(kind,packet)
if kind=='launch'and type(packet)=='table'and packet.Source==player.Character and packet.Id then trailIds[packet.Id]=os.clock()+lifetime+1 end
end)end
trailHeartbeat=RunService.Heartbeat:Connect(function()pcall(updateTrails)end)
H.Handler,H.Remote,H.StateHandler,H.StateRemote=handler,remote,stateHandler,stateRemote
Liquidation.States.SpearAimbotEnabled=true
return true
end
local function Disable()
enabled=false;charge=nil;Liquidation.States.SpearAimbotEnabled=false
if trailConnection then trailConnection:Disconnect();trailConnection=nil end
if trailHeartbeat then trailHeartbeat:Disconnect();trailHeartbeat=nil end
clearTrails()
if H.Handler==handler then H.Handler,H.Remote,H.StateHandler,H.StateRemote=nil,nil,nil,nil end
end
return {Enable=Enable,Disable=Disable,IsEnabled=function()return enabled end,Toggle=function()active=not active;return active end,SetPriority=SetPriority,SetPlayer=SetPlayer}
end)()

-- MASK POWERS --

local function activateMaskPower(maskName)
    local success, result = pcall(function()
        if not isKillerTeam() then
            return false
        end
        
        local remotes = Liquidation.Services.ReplicatedStorage:WaitForChild("Remotes")
        local killers = remotes:WaitForChild("Killers")
        local masked = killers:WaitForChild("Masked")
        local activatePower = masked:WaitForChild("Activatepower")
        
        activatePower:FireServer(maskName)
        return true
    end)
    
    return success and result
end

-- TOGGLE FUNCTIONS --

function Killer.Init(nxs)
    Liquidation = nxs
    
    local Tabs = Liquidation.Tabs
    local Options = Liquidation.Options
    
    local SpearCrosshairToggle = Tabs.Killer:AddToggle("SpearCrosshair", {
        Title = "Spear Crosshair (Veil)", 
        Description = "Shows the scope in Veil spear mode", 
        Default = false
    })

    SpearCrosshairToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                SpearCrosshair.Enable() 
            else 
                SpearCrosshair.Disable() 
            end
        end)
    end)

    local DestroyPalletsToggle = Tabs.Killer:AddToggle("DestroyPallets", {
        Title = "Destroy All Pallets [He also works for the survivor]", 
        Description = "Smash all the pallets on the map", 
        Default = false
    })

    DestroyPalletsToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                DestroyPallets.Enable() 
            else 
                DestroyPallets.Disable() 
            end
        end)
    end)

    local NoSlowdownToggle = Tabs.Killer:AddToggle("NoSlowdown", {
        Title = "No Slowdown", 
        Description = "Prevents slowdown when attacking", 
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

    local HitboxToggle = Tabs.Killer:AddToggle("Hitbox", {
        Title = "Hitbox Expand", 
        Description = "Expand survivor hitboxes for easier hits", 
        Default = false
    })

    HitboxToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                Hitbox.Enable() 
            else 
                Hitbox.Disable() 
            end
        end)
    end)

    local HitboxSlider = Tabs.Killer:AddSlider("HitboxSize", {
        Title = "Hitbox Size",
        Description = "Adjust hitbox size",
        Default = 20,
        Min = 20,
        Max = 500,
        Rounding = 1,
        Callback = function(value)
            Liquidation.SafeCallback(function()
                Hitbox.SetSize(value)
            end)
        end
    })

    local BreakGeneratorToggle = Tabs.Killer:AddToggle("BreakGenerator", {
        Title = "FullGeneratorBreak", 
        Description = "Complete generator failure", 
        Default = false
    })

    BreakGeneratorToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                BreakGenerator.Enable() 
            else 
                BreakGenerator.Disable() 
            end
        end)
    end)

    local ThirdPersonToggle = Tabs.Killer:AddToggle("ThirdPerson", {
        Title = "Third Person", 
        Description = "Toggle third person view", 
        Default = false
    })

    ThirdPersonToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                ThirdPerson.Enable() 
            else 
                ThirdPerson.Disable() 
            end
        end)
    end)

    local NoPalletStunToggle = Tabs.Killer:AddToggle("NoPalletStun", {
        Title = "No Pallet Stun", 
        Description = "Protection against pallet stunning", 
        Default = false
    })

    NoPalletStunToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                NoPalletStun.Enable() 
            else 
                NoPalletStun.Disable() 
            end
        end)
    end)

    local DoubleTapToggle = Tabs.Killer:AddToggle("DoubleTap", {
        Title = "Double Tap", 
        Description = "Attacks twice with one attack", 
        Default = false
    })

    DoubleTapToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                DoubleTap.Enable() 
            else 
                DoubleTap.Disable() 
            end
        end)
    end)
    
    local BeatGameToggle = Tabs.Killer:AddToggle("BeatGame", {
        Title = "Beat Game (Killer)", 
        Description = "Automatically hunt and kill all survivors", 
        Default = false
    })

    BeatGameToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                BeatGameKiller.Enable() 
            else 
                BeatGameKiller.Disable() 
            end
        end)
    end)

    local UseFakeSawToggle = Tabs.Killer:AddToggle("UseFakeSaw", {
        Title = "Use Fake Saw [ONLY MASKED]", 
        Description = "Continuously activates Alex's chainsaw attack (kills from 1 time)", 
        Default = false
    })

    UseFakeSawToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                UseFakeSaw.Enable() 
            else 
                UseFakeSaw.Disable() 
            end
        end)
    end)
    
    local AbysswalkerCorruptToggle = Tabs.Killer:AddToggle("AbysswalkerCorrupt", {
        Title = "Abysswalker Corrupt NO CD",
        Description = "no cooldown",
        Default = false
    })

    AbysswalkerCorruptToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                AbysswalkerCorrupt.Enable() 
            else 
                AbysswalkerCorrupt.Disable() 
            end
        end)
    end)

    local AntiBlindToggle = Tabs.Killer:AddToggle("AntiBlind", {
        Title = "Anti Blind", 
        Description = "prevents you from being blinded by a flashlight", 
        Default = false
    })

    AntiBlindToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then 
                AntiBlind.Enable() 
            else 
                AntiBlind.Disable() 
            end
        end)
    end)

    local SpearAimbotToggle = Tabs.Killer:AddToggle("SpearAimbot", {
        Title = "Spear Silent Aim (Veil)",
        Description = "Long range ballistic aim and close range obstacle aware aim.",
        Default = false
    })

    SpearAimbotToggle:OnChanged(function(v)
        Liquidation.SafeCallback(function()
            if v then
                SpearAimBot.Enable()
            else
                SpearAimBot.Disable()
            end
        end)
    end)

    local SpearPriority = Tabs.Killer:AddDropdown("SpearTargetPriority", {
        Title = "Spear target priority",
        Values = {"Nearest survivor", "Lowest XP", "Choose by nickname"},
        Multi = false,
        Default = "Nearest survivor"
    })
    SpearPriority:OnChanged(function(value) SpearAimBot.SetPriority(value) end)

    local function survivorNames()
        local names = {"--"}
        for _, other in ipairs(Liquidation.Services.Players:GetPlayers()) do
            if other ~= Liquidation.Player then names[#names + 1] = other.Name end
        end
        table.sort(names, function(a, b) return a == "--" or (b ~= "--" and a < b) end)
        return names
    end
    local SpearPlayer = Tabs.Killer:AddDropdown("SpearTargetPlayer", {
        Title = "Survivor nickname",
        Description = "Used when target priority is Choose by nickname",
        Values = survivorNames(),
        Multi = false,
        Default = "--"
    })
    SpearPlayer:OnChanged(function(value) SpearAimBot.SetPlayer(value) end)
    local function refreshSpearPlayers() SpearPlayer:SetValues(survivorNames()) end
    table.insert(Killer.Connections, Liquidation.Services.Players.PlayerAdded:Connect(refreshSpearPlayers))
    table.insert(Killer.Connections, Liquidation.Services.Players.PlayerRemoving:Connect(function()
        task.defer(refreshSpearPlayers)
    end))

    local MaskPowers = Tabs.Killer:AddDropdown("MaskPowers", {
        Title = "Mask Powers",
        Description = "Select mask power to activate immediately",
        Values = {"Alex", "Tony", "Brandon", "Jake", "Richter", "Graham", "Richard"},
        Multi = false,
        Default = ""
    })

    MaskPowers:OnChanged(function(value)
        Liquidation.SafeCallback(function()
            if value and value ~= "" then
                activateMaskPower(value)
            end
        end)
    end)

    Tabs.Killer:AddParagraph({
        Title = "Mask Powers Information",
        Content = "Alex - Chainsaw\nTony - Fists\nBrandon - Speed\nJake - Long lunge\nRichter - Stealth\nGraham - Faster vaults\nRichard - Default mask"
    })

    Liquidation.Services.UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if not gameProcessed and input.KeyCode == Enum.KeyCode.Space then
            if Liquidation.States.BreakGeneratorEnabled then
                BreakGenerator.SpamGeneratorBreak()
            end
        end
    end)
end

function Killer.Cleanup()
    
    SpearCrosshair.Disable()
    DestroyPallets.Disable()
    NoSlowdown.Disable()
    Hitbox.Disable()
    BreakGenerator.Disable()
    ThirdPerson.Disable()
    NoPalletStun.Disable()
    DoubleTap.Disable()      
    BeatGameKiller.Disable()
    AbysswalkerCorrupt.Disable()
    UseFakeSaw.Disable() 
    AntiBlind.Disable()
    SpearAimBot.Disable()
    
    for key, connection in pairs(Killer.Connections) do
        Liquidation.safeDisconnect(connection)
    end
    Killer.Connections = {}
    
    Killer.HitboxCache = {}
end

Killer.SpearCrosshair = SpearCrosshair;
Killer.DestroyPallets = DestroyPallets;
Killer.NoSlowdown = NoSlowdown;
Killer.Hitbox = Hitbox;
Killer.BreakGenerator = BreakGenerator;
Killer.ThirdPerson = ThirdPerson;
Killer.NoPalletStun = NoPalletStun;
Killer.DoubleTap = DoubleTap;
Killer.BeatGameKiller = BeatGameKiller;
Killer.AbysswalkerCorrupt = AbysswalkerCorrupt;
Killer.UseFakeSaw = UseFakeSaw;
Killer.AntiBlind = AntiBlind;
Killer.SpearAimBot = SpearAimBot;
Killer.SpearSilentAim = SpearAimBot;
Killer.ActivateMaskPower = activateMaskPower;

return Killer
