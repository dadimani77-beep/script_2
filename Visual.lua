--[[
    ──◦ rwque ◦──
]]

local Liquidation = _G.Liquidation
local CollectionService = game:GetService("CollectionService")

local Visual = {
    Connections = {},
    ESP = {
        lastUpdate = 0,
        UPDATE_INTERVAL = 0.2,
        settings = {
            Survivors  = {Enabled=false, Color=Color3.fromRGB(100,255,100), Colorpicker = nil},
            Killers    = {Enabled=false, Color=Color3.fromRGB(255,100,100), Colorpicker = nil},
            Generators = {Enabled=false, Color=Color3.fromRGB(100,170,255), Colorpicker = nil},
            Pallets    = {Enabled=false, Color=Color3.fromRGB(120,80,40), Colorpicker = nil},
            ExitGates  = {Enabled=false, Color=Color3.fromRGB(200,200,100), Colorpicker = nil},
            Windows    = {Enabled=false, Color=Color3.fromRGB(100,200,200), Colorpicker = nil},
            Hooks      = {Enabled=false, Color=Color3.fromRGB(100, 50, 150), Colorpicker = nil},
            Gifts      = {Enabled=false, Color=Color3.fromRGB(255, 182, 193), Colorpicker = nil}  -- Добавлен Gift ESP
        },
        trackedObjects = {},
        espConnections = {},
        espLoopRunning = false,
        showGeneratorPercent = true,
        autoFarmGiftEnabled = false,  
        autoFarmRunning = false,
        currentGiftIndex = 1
    },
    AdvancedESP = {
        settings = {
            enabled = false,
            name = true,
            distance = true,
            healthbar = true,
            box = true,
            boxType = "full",
            bones = true,
            boneColorName = "White",
            tracers = true,
            tracerColorName = "White",
            scale = 1.5,
            healthBarTopColorName = "Green",
            healthBarMidColorName = "Yellow",
            healthBarBottomColorName = "Red",
            stateColorName = "Orange",
            boxOutline = true,
            boxOutlineColorName = "Black",
            boxOutlineThickness = 0.4,
            boxColorName = "White",
            boxFill = true,
            boxFillColorName = "White",
            boxFillTransparency = 0.9,
            healthBarLeftOffset = 10
        },
        colorMap = {
            Red = Color3.fromRGB(255,0,0),
            DarkRed = Color3.fromRGB(100,0,0),
            Green = Color3.fromRGB(0,255,0),
            DarkGreen = Color3.fromRGB(0,80,0),
            Blue = Color3.fromRGB(0,0,255),
            LightBlue = Color3.fromRGB(200,200,255),
            Yellow = Color3.fromRGB(255,255,0),
            Orange = Color3.fromRGB(255,165,0),
            DarkOrange = Color3.fromRGB(140,70,0),
            Purple = Color3.fromRGB(128,0,128),
            White = Color3.fromRGB(255,255,255),
            Black = Color3.fromRGB(0,0,0)
        },
        connections = {},
        espObjects = {},
        playerConnections = {}
    },
    Effects = {
        noShadowEnabled = false,
        noFogEnabled = false,
        fullbrightEnabled = false,
        timeChangerEnabled = false,
        originalFogEnd = nil,
        originalFogStart = nil,
        originalFogColor = nil,
        fogCache = nil,
        originalClockTime = nil        
    }
}

Visual.ESP.generatorProgressColors=false
Visual.ESP.generatorBars={}
Visual.ESP.progressSources=setmetatable({},{__mode='k'})
Visual.ESP.progressSearchAt=setmetatable({},{__mode='k'})
function Visual.GetGeneratorColor(progress,muted)
    local p=math.clamp(tonumber(progress)or 0,0,1)
    local red,yellow,green=Color3.fromRGB(245,72,80),Color3.fromRGB(248,207,75),Color3.fromRGB(70,225,129)
    if muted then red,yellow,green=Color3.fromRGB(148,78,82),Color3.fromRGB(157,137,77),Color3.fromRGB(73,139,99)end
    local t=p<=.475 and p/.475 or (p-.475)/.525;t=t*t*(3-2*t)
    return p<=.475 and red:Lerp(yellow,t)or yellow:Lerp(green,t)
end
function Visual.RemoveGeneratorBar(generator)
    local entry=Visual.ESP.generatorBars[generator];if not entry then return end
    for _,object in ipairs(entry.Objects)do pcall(function()object:Remove()end)end
    Visual.ESP.generatorBars[generator]=nil
end
function Visual.ClearGeneratorBars()
    for generator in pairs(Visual.ESP.generatorBars)do Visual.RemoveGeneratorBar(generator)end
end
local GENERATOR_BAR_WIDTH,GENERATOR_BAR_HEIGHT,GENERATOR_TEXT_SIZE=100,18,14
local GENERATOR_SEGMENTS,GENERATOR_BAR_PADDING=12,1
local GENERATOR_MIN_WIDTH=40
local GENERATOR_SCALE_NEAR,GENERATOR_SCALE_FAR,GENERATOR_MIN_SCALE=35,180,.55
function Visual.EnsureGeneratorBar(generator,progress)
    if not Visual.ESP.showGeneratorPercent then Visual.RemoveGeneratorBar(generator);return end
    if not Drawing or type(Drawing.new)~='function'then return end
    local entry=Visual.ESP.generatorBars[generator]
    if not entry then
        entry={Objects={},Segments={},Target=progress,Progress=progress}
        local function draw(kind,props)
            local object=Drawing.new(kind);entry.Objects[#entry.Objects+1]=object
            for key,value in pairs(props)do object[key]=value end
            return object
        end
        local ok=pcall(function()
            entry.Background=draw('Square',{Filled=true,Color=Color3.fromRGB(24,25,26),Transparency=.94,Size=Vector2.new(GENERATOR_BAR_WIDTH,GENERATOR_BAR_HEIGHT),Visible=false,ZIndex=20})
            entry.Border=draw('Square',{Filled=false,Thickness=1,Color=Color3.fromRGB(58,60,63),Transparency=1,Size=Vector2.new(GENERATOR_BAR_WIDTH,GENERATOR_BAR_HEIGHT),Visible=false,ZIndex=22})
            entry.Text=draw('Text',{Size=GENERATOR_TEXT_SIZE,Font=2,Center=true,Outline=true,Color=Color3.fromRGB(208,211,214),Transparency=1,Visible=false,ZIndex=23})
            for i=1,GENERATOR_SEGMENTS do entry.Segments[i]=draw('Square',{Filled=true,Color=Color3.fromRGB(198,203,207),Transparency=1,Visible=false,ZIndex=21})end
        end)
        if not ok then for _,object in ipairs(entry.Objects)do pcall(function()object:Remove()end)end;return end
        Visual.ESP.generatorBars[generator]=entry
    end
    entry.Target=progress
    if not entry.Body or not entry.Body.Parent then
        entry.Body=generator:FindFirstChild('GeneratorBody',true)
        if not entry.Body then
            for _,part in ipairs(generator:GetDescendants())do
                if part:IsA('BasePart')and part.Transparency<.95 then entry.Body=part;break end
            end
        end
        if not entry.Body and not entry.Anchor then
            local ok,cf,size=pcall(generator.GetBoundingBox,generator)
            if ok then entry.Anchor=cf.Position+Vector3.new(0,size.Y/2,0)end
        end
    end
end
function Visual.RenderGeneratorBars(dt)
    local camera=workspace.CurrentCamera;if not camera then return end
    local view=camera.ViewportSize
    local cameraRight=camera.CFrame.RightVector
    for generator,entry in pairs(Visual.ESP.generatorBars)do
        if not generator.Parent then Visual.RemoveGeneratorBar(generator);continue end
        if entry.Body and entry.Body.Parent then
            local cf,size=entry.Body.CFrame,entry.Body.Size
            if cf~=entry.BodyFrame or size~=entry.BodySize then
                local extent=(math.abs(cf.RightVector.Y)*size.X+math.abs(cf.UpVector.Y)*size.Y+math.abs(cf.LookVector.Y)*size.Z)*.5
                entry.Anchor=cf.Position+Vector3.new(0,extent,0);entry.Center=cf.Position;entry.BodyFrame=cf;entry.BodySize=size
            end
        end
        local anchor=entry.Anchor
        local projected=anchor and camera:WorldToViewportPoint(anchor)
        local center=entry.Center and camera:WorldToViewportPoint(entry.Center)or projected
        local distance=anchor and (anchor-camera.CFrame.Position).Magnitude
        local visible=projected and center and projected.Z>.05 and center.Z>.05 and center.X>=-60 and center.X<=view.X+60 and center.Y>=-80 and center.Y<=view.Y+80 and distance<=1000
        if not visible then
            if entry.Shown then for _,object in ipairs(entry.Objects)do object.Visible=false end;entry.Shown=false end
            continue
        end
        entry.Progress+=(entry.Target-entry.Progress)*(1-math.exp(-12*math.min(dt,.1)))
        if math.abs(entry.Target-entry.Progress)<.0005 then entry.Progress=entry.Target end
        local p=entry.Progress
        local distanceRatio=math.clamp((distance-GENERATOR_SCALE_NEAR)/(GENERATOR_SCALE_FAR-GENERATOR_SCALE_NEAR),0,1)
        distanceRatio=distanceRatio*distanceRatio*(3-2*distanceRatio)
        local scale=1-(1-GENERATOR_MIN_SCALE)*distanceRatio
        local height=math.max(10,math.floor(GENERATOR_BAR_HEIGHT*scale+.5))
        local textSize=math.max(9,math.floor(GENERATOR_TEXT_SIZE*scale+.5))
        local gap=math.max(2,math.floor(3*scale+.5))
        local minWidth=math.max(28,math.floor(GENERATOR_MIN_WIDTH*scale+.5))
        local maxWidth=math.min(math.floor(140*scale+.5),math.max(minWidth,view.X-4))
        local width=math.floor(GENERATOR_BAR_WIDTH*scale+.5)
        if entry.BodyFrame and entry.BodySize then
            local cf,size=entry.BodyFrame,entry.BodySize
            local function projectedExtent(axis)
                return math.abs(cameraRight.X*axis.X+cameraRight.Y*axis.Y+cameraRight.Z*axis.Z)
            end
            local halfWidth=(projectedExtent(cf.RightVector)*size.X+projectedExtent(cf.UpVector)*size.Y+projectedExtent(cf.LookVector)*size.Z)*.5
            local leftEdge=camera:WorldToViewportPoint(anchor-cameraRight*halfWidth)
            local rightEdge=camera:WorldToViewportPoint(anchor+cameraRight*halfWidth)
            if leftEdge.Z>.05 and rightEdge.Z>.05 then
                width=math.floor(math.clamp(math.abs(rightEdge.X-leftEdge.X)*.82,minWidth,maxWidth)+.5)
            end
        end
        local innerWidth=width-GENERATOR_BAR_PADDING*2
        local segmentCount=math.min(GENERATOR_SEGMENTS,math.max(1,math.floor(innerWidth/4)))
        local resized=entry.Width~=width or entry.Height~=height or entry.TextSize~=textSize or entry.Gap~=gap
        local left=math.floor(math.clamp(projected.X,width/2+2,math.max(width/2+2,view.X-width/2-2))-width/2)
        local top=math.floor(math.clamp(projected.Y-height-gap,textSize+gap,math.max(textSize+gap,view.Y-height-2)))
        local moved=not entry.Shown or resized or entry.Left~=left or entry.Top~=top
        local changed=not entry.Shown or resized or entry.LastTarget~=entry.Target or math.abs((entry.LastProgress or -1)-p)>.0005
        if resized then
            entry.Background.Size=Vector2.new(width,height)
            entry.Border.Size=entry.Background.Size
            entry.Text.Size=textSize
            entry.Width,entry.Height,entry.TextSize,entry.Gap=width,height,textSize,gap
        end
        if moved then
            entry.Background.Position=Vector2.new(left,top);entry.Border.Position=entry.Background.Position
            entry.Text.Position=Vector2.new(left+width/2,top-textSize-gap)
            for i,segment in ipairs(entry.Segments)do segment.Position=Vector2.new(left+GENERATOR_BAR_PADDING+math.floor((math.min(i,segmentCount)-1)*innerWidth/segmentCount),top+GENERATOR_BAR_PADDING)end
            entry.Left,entry.Top=left,top
        end
        if changed then
            local target=math.clamp(entry.Target,0,1)
            local percent=target>=.99999 and 100 or math.floor(target*100+1e-6)
            local color=Visual.GetGeneratorColor(p)
            entry.Text.Color=color
            if entry.Percent~=percent then entry.Text.Text=percent..'%';entry.Percent=percent end
            local filledPixels=math.floor(innerWidth*math.clamp(p,0,1)+.5)
            for i,segment in ipairs(entry.Segments)do
                local filled=0
                if i<=segmentCount then
                    local start=math.floor((i-1)*innerWidth/segmentCount)
                    local finish=math.floor(i*innerWidth/segmentCount)-(i<segmentCount and 1 or 0)
                    filled=math.clamp(filledPixels-start,0,finish-start)
                end
                segment.Size=Vector2.new(filled,height-GENERATOR_BAR_PADDING*2);segment.Color=color;segment.Visible=filled>0
            end
            if Visual.ESP.generatorProgressColors then
                local highlight=generator:FindFirstChild('Liquidation_Highlight')
                if highlight then highlight.FillColor=Visual.GetGeneratorColor(p,true)end
            end
            entry.LastProgress=p;entry.LastTarget=entry.Target
        end
        if not entry.Shown then entry.Background.Visible=true;entry.Border.Visible=true;entry.Text.Visible=true;entry.Shown=true end
    end
end
function Visual.RefreshGeneratorBarLoop()
    local enabled=Visual.ESP.espLoopRunning and Visual.ESP.showGeneratorPercent and (Visual.ESP.settings.Generators.Enabled or Visual.ESP.generatorProgressColors)
    if enabled and not Visual.Connections.GeneratorBars then
        local elapsed=0
        Visual.Connections.GeneratorBars=Liquidation.Services.RunService.RenderStepped:Connect(function(dt)
            elapsed+=dt;if elapsed<1/30 then return end;local step=elapsed;elapsed=0;Visual.RenderGeneratorBars(step)
        end)
    elseif not enabled then
        Liquidation.safeDisconnect(Visual.Connections.GeneratorBars);Visual.Connections.GeneratorBars=nil;Visual.ClearGeneratorBars()
    end
end

function Visual.ToggleGeneratorProgressColors(enabled)
    Visual.ESP.generatorProgressColors=enabled==true
    if enabled then Visual.ESP.settings.Generators.Enabled=false end
    Visual.ToggleESPSetting('Generators',Visual.ESP.settings.Generators.Enabled)
    Visual.UpdateESPDisplay()
end

function Visual.GetGeneratorProgress(gen)
    local repair=tonumber(gen:GetAttribute('RepairProgress'))
    if repair then return repair==repair and math.clamp(repair/100,0,1)or 0 end
    local progress=tonumber(gen:GetAttribute('Progress'))
    if not progress then
        local source=Visual.ESP.progressSources[gen]
        if (not source or not source.Parent)and (not Visual.ESP.progressSearchAt[gen]or os.clock()>=Visual.ESP.progressSearchAt[gen])then
            Visual.ESP.progressSearchAt[gen]=os.clock()+2
            for _,child in ipairs(gen:GetDescendants())do
                if child:IsA('NumberValue')or child:IsA('IntValue')then
                    local name=child.Name:lower()
                    if name:find('progress')or name:find('repair')or name:find('percent')then source=child;Visual.ESP.progressSources[gen]=source;break end
                end
            end
        end
        progress=source and tonumber(source.Value)or 0
    end
    if progress~=progress then return 0 end
    return math.clamp(progress>1 and progress/100 or progress,0,1)
end

Visual.ESP.outline={Enabled=true,Color=Color3.new(0,0,0),Saturation=0,Opacity=.53}
function Visual.GetOutlineColor()
    local setting=Visual.ESP.outline
    local h,s,v=setting.Color:ToHSV()
    return Color3.fromHSV(h,s*setting.Saturation,v)
end
function Visual.ApplyOutline(highlight)
    local setting=Visual.ESP.outline
    highlight.OutlineColor=Visual.GetOutlineColor()
    highlight.OutlineTransparency=setting.Enabled and 1-setting.Opacity or 1
end
function Visual.RefreshOutlines()
    local function refresh(model)
        local highlight=model and model:FindFirstChild('Liquidation_Highlight')
        if highlight then Visual.ApplyOutline(highlight)end
    end
    for _,player in ipairs(Liquidation.Services.Players:GetPlayers())do refresh(player.Character)end
    for model in pairs(Visual.ESP.trackedObjects)do refresh(model)end
    Visual.AdvancedESP.settings.outlines=Visual.ESP.outline.Enabled
    Visual.AdvancedESP.settings.outlineColor=Visual.GetOutlineColor()
    Visual.AdvancedESP.settings.outlineOpacity=Visual.ESP.outline.Opacity
end

function Visual.EnsureHighlight(model,color,isObject)
    if not model then return end
    local highlight=model:FindFirstChild('Liquidation_Highlight')
    if not highlight then
        highlight=Instance.new('Highlight');highlight.Name='Liquidation_Highlight';highlight.Adornee=model
        highlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop;highlight.Parent=model
    end
    if highlight.FillColor~=color then highlight.FillColor=color end
    highlight.FillTransparency=.7
    Visual.ApplyOutline(highlight)
end

function Visual.ClearHighlight(model)
    if model and model:FindFirstChild("Liquidation_Highlight") then
        pcall(function() model.Liquidation_Highlight:Destroy() end)
    end
end

function Visual.EnsureLabel(model, text, isGenerator, textColor)
    if not model then return end
    local lbl = model:FindFirstChild("Liquidation_Label")
    if not lbl then
        lbl = Instance.new("BillboardGui")
        lbl.Name = "Liquidation_Label"
        if isGenerator then
            lbl.Size = UDim2.new(0,100,0,25)
            lbl.StudsOffset = Vector3.new(0,2.5,0)
        else
            lbl.Size = UDim2.new(0,120,0,20)
            lbl.StudsOffset = Vector3.new(0,3,0)
        end
        lbl.AlwaysOnTop = true
        lbl.MaxDistance = 1000
        lbl.Parent = model
        
        local textLabel = Instance.new("TextLabel")
        textLabel.Name = "TextLabel"
        textLabel.Size = UDim2.new(1,0,1,0)
        textLabel.BackgroundTransparency = 1
        textLabel.TextScaled = false
        if isGenerator then
            textLabel.TextSize = 10
        else
            textLabel.TextSize = 10
        end
        textLabel.Font = Enum.Font.SourceSansBold
        textLabel.RichText = true
        textLabel.TextStrokeTransparency = 0.1
        textLabel.TextStrokeColor3 = Color3.fromRGB(0,0,0)
        textLabel.TextColor3 = textColor or Color3.fromRGB(255,255,255)
        textLabel.Text = text
        textLabel.Parent = lbl
    else
        local textLabel = lbl:FindFirstChild("TextLabel")
        if textLabel then
            textLabel.RichText = true
            textLabel.Text = text
            if isGenerator then
                textLabel.TextSize = 10
                lbl.StudsOffset = Vector3.new(0,2.5,0)
            else
                textLabel.TextSize = 10
                lbl.StudsOffset = Vector3.new(0,3,0)
            end
            textLabel.TextStrokeTransparency = 0.1
            textLabel.TextColor3 = textColor or Color3.fromRGB(255,255,255)
        end
    end
end

function Visual.ClearLabel(model)
    if model and model:FindFirstChild("Liquidation_Label") then
        pcall(function() model.Liquidation_Label:Destroy() end)
    end
end

function Visual.EnsureGeneratorESP(generator,progress,color)
    if not generator then return end
    local dynamic=Visual.ESP.generatorProgressColors
    local entry=Visual.ESP.generatorBars[generator]
    color=dynamic and Visual.GetGeneratorColor(entry and entry.Progress or progress,true)or color
    Visual.EnsureHighlight(generator,color,true)
    local highlight=generator:FindFirstChild('Liquidation_Highlight')
    if highlight then Visual.ApplyOutline(highlight)end
    Visual.ClearLabel(generator)
    Visual.EnsureGeneratorBar(generator,progress)
end

function Visual.GetRole(targetPlayer)
    if targetPlayer.Team and targetPlayer.Team.Name then
        local n = targetPlayer.Team.Name:lower()
        if n:find("killer") then return "Killer" end
        if n:find("survivor") then return "Survivor" end
    end
    return "Survivor"
end

--  GIFT ESP --

function Visual.IsValidGift(obj)
    if obj.Name:lower():find("gift") then
        for _, child in ipairs(obj:GetDescendants()) do
            if child:IsA("SurfaceAppearance") then
                return true
            end
        end
    end
    return false
end

function Visual.GetAllGifts()
    local gifts = {}
    for obj, typeName in pairs(Visual.ESP.trackedObjects) do
        if obj and obj.Parent and typeName == "Gifts" and Visual.IsValidGift(obj) then
            table.insert(gifts, obj)
        end
    end
    return gifts
end

function Visual.FindChristmasTree()
    local map = Liquidation.Services.Workspace:FindFirstChild("Map")
    if not map then return nil end
    
    local christmasTree = map:FindFirstChild("chris")
    if christmasTree then
        christmasTree = christmasTree:FindFirstChild("chrismta tute")
        if christmasTree then
            christmasTree = christmasTree:FindFirstChild("Model")
            if christmasTree then
                christmasTree = christmasTree:FindFirstChild("ChristmasTree")
                if christmasTree then
                    local treePine = christmasTree:FindFirstChild("TreePine")
                    if treePine then
                        return treePine
                    end
                end
            end
        end
    end
    
    for _, obj in ipairs(Liquidation.Services.Workspace:GetDescendants()) do
        if obj.Name == "TreePine" then
            return obj
        end
    end
    
    return nil
end

function Visual.TeleportToObject(obj)
    local localPlayer = Liquidation.Player
    if not localPlayer or not localPlayer.Character then
        return false
    end
    
    local humanoid = localPlayer.Character:FindFirstChild("Humanoid")
    local rootPart = localPlayer.Character:FindFirstChild("HumanoidRootPart")
    
    if not humanoid or not rootPart then
        return false
    end
    
    if obj then
        local targetPosition
        if obj:IsA("BasePart") then
            targetPosition = obj.Position + Vector3.new(0, 3, 0)
        elseif obj:IsA("Model") and obj.PrimaryPart then
            targetPosition = obj.PrimaryPart.Position + Vector3.new(0, 3, 0)
        else
            targetPosition = obj.Position + Vector3.new(0, 3, 0)
        end
        
        local success = pcall(function()
            rootPart.CFrame = CFrame.new(targetPosition)
        end)
        
        return success
    end
    
    return false
end

function Visual.SimulateMouseClick()
    local virtualInputManager = game:GetService("VirtualInputManager")
    if virtualInputManager then
        pcall(function()
            virtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 1)
            task.wait(0.1)
            virtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 1)
        end)
    end
end

function Visual.AutoFarmGiftLoop()
    if Visual.ESP.autoFarmRunning then
        return
    end
    
    Visual.ESP.autoFarmRunning = true
    Visual.ESP.currentGiftIndex = 1
    
    task.spawn(function()
        while Visual.ESP.autoFarmGiftEnabled do
            local gifts = Visual.GetAllGifts()
            
            if #gifts > 0 then
                if Visual.ESP.currentGiftIndex > #gifts then
                    Visual.ESP.currentGiftIndex = 1
                end
                
                local currentGift = gifts[Visual.ESP.currentGiftIndex]
                
                if currentGift and currentGift.Parent and Visual.IsValidGift(currentGift) then
                    Visual.TeleportToObject(currentGift)
                    task.wait(0.5)
                    
                    Visual.SimulateMouseClick()
                    task.wait(3)
                    
                    local christmasTree = Visual.FindChristmasTree()
                    if christmasTree then
                        Visual.TeleportToObject(christmasTree)
                        task.wait(3)
                    else
                        task.wait(3)
                    end
                    
                    Visual.ESP.currentGiftIndex = Visual.ESP.currentGiftIndex + 1
                else
                    Visual.ESP.currentGiftIndex = Visual.ESP.currentGiftIndex + 1
                end
            else
                task.wait(2)
            end
            
            task.wait(0.5)
        end
        
        Visual.ESP.autoFarmRunning = false
    end)
end

function Visual.ToggleAutoFarmGift(enabled)
    Visual.ESP.autoFarmGiftEnabled = enabled
    
    if enabled then
        Visual.AutoFarmGiftLoop()
    else
        Visual.ESP.autoFarmRunning = false
    end
end

function Visual.GetPalletModel(object)
    local world = Liquidation.Services.Workspace
    local node = object
    while node and node ~= world do
        if node:IsA("Model") then
            if node:GetAttribute("PalletState") ~= nil or CollectionService:HasTag(node, "pallet") then return node end
            if node:FindFirstChild("Intact") and node:FindFirstChild("Broken") then return node end
        end
        node = node.Parent
    end
    if not object or not object:IsA("Model") then return end
    if object.Name:lower():find("palletpoint", 1, true) then return object end
    if object.Name:lower():find("pallet", 1, true) and object:FindFirstChildWhichIsA("BasePart", true) then return object end
    if object:FindFirstChild("PalletPoint", true) or object:FindFirstChild("PrimaryPartPallet", true) then return object end
end
function Visual.IsValidPallet(object) return Visual.GetPalletModel(object) ~= nil end
function Visual.AddObjectToTrack(object)
    if not object or not object:IsDescendantOf(Liquidation.Services.Workspace) then return end
    local pallet = Visual.GetPalletModel(object)
    if pallet then
        Visual.ESP.trackedObjects[pallet] = "Pallets"
        return
    end
    if not object:IsA("Model") then return end
    local name = object.Name:lower()
    if name:find("generator", 1, true) then Visual.ESP.trackedObjects[object] = "Generators"
    elseif name:find("gate", 1, true) then Visual.ESP.trackedObjects[object] = "ExitGates"
    elseif name:find("window", 1, true) then Visual.ESP.trackedObjects[object] = "Windows"
    elseif name:find("hook", 1, true) then Visual.ESP.trackedObjects[object] = "Hooks"
    elseif name:find("gift", 1, true) and Visual.IsValidGift(object) then Visual.ESP.trackedObjects[object] = "Gifts" end
end
function Visual.TrackObjects()
    for _, key in ipairs({"descendantAdded", "descendantRemoving", "palletAdded", "palletRemoved"}) do
        Liquidation.safeDisconnect(Visual.ESP.espConnections[key])
        Visual.ESP.espConnections[key] = nil
    end
    table.clear(Visual.ESP.trackedObjects)
    local world = Liquidation.Services.Workspace
    for _, object in ipairs(world:GetDescendants()) do
        if object:IsA("Model") then Visual.AddObjectToTrack(object) end
    end
    for _, object in ipairs(CollectionService:GetTagged("pallet")) do Visual.AddObjectToTrack(object) end
    Visual.ESP.espConnections.descendantAdded = world.DescendantAdded:Connect(function(object)
        if not object:IsA("Model") and not object:IsA("BasePart") then return end
        task.defer(function()
            if not Visual.ESP.espLoopRunning then return end
            Visual.AddObjectToTrack(object)
            if object.Parent then Visual.AddObjectToTrack(object.Parent) end
        end)
    end)
    Visual.ESP.espConnections.descendantRemoving = world.DescendantRemoving:Connect(function(object)
        if Visual.ESP.trackedObjects[object] then
            Visual.ClearHighlight(object)
            Visual.ClearLabel(object)
            Visual.RemoveGeneratorBar(object)
            Visual.ESP.trackedObjects[object] = nil
        end
    end)
    Visual.ESP.espConnections.palletAdded = CollectionService:GetInstanceAddedSignal("pallet"):Connect(Visual.AddObjectToTrack)
    Visual.ESP.espConnections.palletRemoved = CollectionService:GetInstanceRemovedSignal("pallet"):Connect(function(object)
        if object:GetAttribute("PalletState") == nil then
            Visual.ClearHighlight(object)
            Visual.ESP.trackedObjects[object] = nil
        end
    end)
end

function Visual.UpdateESP(force)
    local currentTime = tick()
    if not force and currentTime - Visual.ESP.lastUpdate < Visual.ESP.UPDATE_INTERVAL then return end
    Visual.ESP.lastUpdate = currentTime
    
    -- Update players
    for _, targetPlayer in ipairs(Liquidation.Services.Players:GetPlayers()) do
        if targetPlayer ~= Liquidation.Player and targetPlayer.Character then
            local hrp = targetPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp then
                local role = Visual.GetRole(targetPlayer)
                local setting = (role == "Killer") and Visual.ESP.settings.Killers or Visual.ESP.settings.Survivors
                
                if setting and setting.Enabled then
                    Visual.EnsureHighlight(targetPlayer.Character, setting.Color, false)
                else
                    Visual.ClearHighlight(targetPlayer.Character)
                    Visual.ClearLabel(targetPlayer.Character)
                end
            end
        end
    end
    
    -- Update objects
    for obj, typeName in pairs(Visual.ESP.trackedObjects) do
        if obj and obj.Parent then
            local setting = Visual.ESP.settings[typeName]
            if setting and (setting.Enabled or typeName=="Generators" and Visual.ESP.generatorProgressColors) and (typeName ~= "Pallets" or obj:GetAttribute("PalletState") ~= "Broken") then
                if typeName == "Generators" then
                    local progress = Visual.GetGeneratorProgress(obj)
                    Visual.EnsureGeneratorESP(obj, progress, setting.Color)
                else
                    Visual.EnsureHighlight(obj, setting.Color, true)
                    Visual.ClearLabel(obj)
                end
            else
                Visual.ClearHighlight(obj)
                Visual.ClearLabel(obj)
                Visual.RemoveGeneratorBar(obj)
            end
        end
    end
end

function Visual.StartESPLoop()
    Visual.ESP.espConnections.mainLoop = task.spawn(function()
        while Visual.ESP.espLoopRunning do
            Visual.UpdateESP()
            task.wait(Visual.ESP.UPDATE_INTERVAL)
        end
    end)
end

function Visual.StartESP()
    if Visual.ESP.espLoopRunning then return end
    Visual.ESP.espLoopRunning = true
    
    Visual.TrackObjects()
    Visual.StartESPLoop()
    Visual.RefreshGeneratorBarLoop()
end

function Visual.StopESP()
    Visual.ESP.espLoopRunning = false
    Visual.RefreshGeneratorBarLoop()
    
    Visual.ClearAllESP()
    
    for _, connection in pairs(Visual.ESP.espConnections) do
        Liquidation.safeDisconnect(connection)
    end
    Visual.ESP.espConnections = {}
end

function Visual.ClearAllESP()
    Visual.ClearGeneratorBars()
    for _, targetPlayer in ipairs(Liquidation.Services.Players:GetPlayers()) do
        if targetPlayer.Character then
            Visual.ClearHighlight(targetPlayer.Character)
            Visual.ClearLabel(targetPlayer.Character)
        end
    end
    
    for obj, _ in pairs(Visual.ESP.trackedObjects) do
        if obj and obj.Parent then
            Visual.ClearHighlight(obj)
            Visual.ClearLabel(obj)
        end
    end
end

function Visual.ToggleESPSetting(settingName, enabled)
    if Visual.ESP.settings[settingName] then
        Visual.ESP.settings[settingName].Enabled = enabled
        
        if settingName=="Generators" and enabled then Visual.ESP.generatorProgressColors=false end
        local anyEnabled = Visual.ESP.generatorProgressColors
        for _, setting in pairs(Visual.ESP.settings) do
            if setting.Enabled then
                anyEnabled = true
                break
            end
        end
        
        if anyEnabled and not Visual.ESP.espLoopRunning then
            Visual.StartESP()
        elseif not anyEnabled and Visual.ESP.espLoopRunning then
            Visual.StopESP()
        end
    end
    Visual.RefreshGeneratorBarLoop()
    Visual.UpdateESP(true)
end

function Visual.SetESPColor(settingName, color)
    local setting = Visual.ESP.settings[settingName]
    if setting and typeof(color) == "Color3" then
        setting.Color = color
        Visual.UpdateESPColors()
    end
end

function Visual.UpdateESPColors()
    Visual.RefreshGeneratorBarLoop()
    if Visual.ESP.espLoopRunning then
        Visual.UpdateESP(true)
    end
end

function Visual.UpdateESPDisplay()
    Visual.RefreshGeneratorBarLoop()
    if Visual.ESP.espLoopRunning then
        Visual.UpdateESP(true)
    end
end

function Visual.ToggleAdvancedESP(enabled)
    Visual.AdvancedESP.settings.enabled = enabled
    
    if enabled then
        Visual.StartAdvancedESP()
    else
        Visual.StopAdvancedESP()
    end
end

function Visual.HideAdvancedESP(plr)
    local d = Visual.AdvancedESP.espObjects[plr]
    if d then
        if d.Hidden then return end
        d.Hidden=true
        for _,key in ipairs({'BoxFill','Name','Distance','Tracer','HealthBg','HealthBar','HealthMask','HealthText','Box','BoxOutline'})do
            local object=d[key]
            if object then pcall(function()object.Visible=false end)end
        end

        for i = 1, 24 do
            if d["HealthStripe"..i] then
                pcall(function() 
                    d["HealthStripe"..i].Visible = false 
                end)
            end
        end
        
        for _,line in ipairs(d.BoneOutlines or {})do line.Visible=false end
        if d.Bones then
            for _, bone in ipairs(d.Bones) do
                if bone then
                    pcall(function() 
                        bone.Visible = false 
                    end)
                end
            end
        end
    end
end

function Visual.DestroyAdvancedESP(player)
    local record=Visual.AdvancedESP.espObjects[player]
    if not record then return end
    for key,value in pairs(record)do
        if key=='Bones'or key=='BoneOutlines'then
            for _,object in ipairs(value)do pcall(function()object:Remove()end)end
        elseif value then pcall(function()value:Remove()end)end
    end
    Visual.AdvancedESP.espObjects[player]=nil
    if player.Character then Visual.AdvancedESP.rigs[player.Character]=nil end
end

function Visual.CreateAdvancedESP(plr)
    if Visual.AdvancedESP.espObjects[plr] then
        Visual.HideAdvancedESP(plr)
        return Visual.AdvancedESP.espObjects[plr]
    end
    
    local settings = Visual.AdvancedESP.settings
    local colorMap = Visual.AdvancedESP.colorMap
    
    local boneColor = colorMap[settings.boneColorName] or colorMap.White
    local tracerColor = colorMap[settings.tracerColorName] or colorMap.White
    local boxColor = colorMap[settings.boxColorName] or colorMap.White
    local boxOutlineColor = colorMap[settings.boxOutlineColorName] or colorMap.Black
    local boxFillColor = colorMap[settings.boxFillColorName] or colorMap.White
    
    local function create(tp, props)
        local o = Drawing.new(tp)
        for i,v in pairs(props) do o[i]=v end
        return o
    end
    
    local d = {
        Bones = {},
        BoneOutlines = {},
        BoxFill = nil,
        Name = nil,
        Distance = nil,
        Tracer = nil,
        HealthBg = nil,
        HealthBar = nil,
        HealthMask = nil,
        HealthText = nil,
        Box = nil,
        BoxOutline = nil
    }
    
    d.BoxFill = create("Square",{
        Thickness = 0,
        Color = boxFillColor,
        Visible = false,
        Filled = true,
        Transparency = 1 - (settings.boxFillTransparency or 0.9)
    })
    
    d.Name = create("Text",{
        Size = 10,
        Center = true,
        Outline = true,
        Color = Color3.new(1,1,1),
        Visible = false
    })
    
    d.Distance = create("Text",{
        Size = 10,
        Center = true,
        Outline = true,
        Color = Color3.new(0.8,0.8,0.8),
        Visible = false
    })
    
    d.Tracer = create("Line",{
        Thickness = 1.5,
        Color = tracerColor,
        Visible = false
    })
    
    d.HealthBg = Drawing.new("Square")
    d.HealthBg.Visible = false
    d.HealthBg.Filled = true
    d.HealthBg.Color = Color3.new(0,0,0)
    d.HealthBg.Transparency = 1
    
    d.HealthBar = Drawing.new("Square")
    d.HealthBar.Visible = false
    d.HealthBar.Filled = true
    d.HealthBar.Transparency = 1
    
    d.HealthMask = Drawing.new("Square")
    d.HealthMask.Visible = false
    d.HealthMask.Filled = true
    d.HealthMask.Color = Color3.new(0,0,0)
    d.HealthMask.Transparency = 0.3
    
    d.HealthText = create("Text",{
        Size = 9,
        Center = true,
        Outline = true,
        Color = Color3.new(1,1,1),
        Visible = false
    })
    
    d.Box = create("Square", {
        Thickness = 1.7,
        Color = boxColor,
        Visible = false,
        Filled = false
    })
    
    d.BoxOutline = create("Square", {
        Thickness = 1.7 + (settings.boxOutlineThickness or 0.4) * 2,
        Color = boxOutlineColor,
        Visible = false,
        Filled = false
    })
    
    d.HealthBg.ZIndex=4;d.HealthBar.ZIndex=4;d.HealthMask.ZIndex=4;d.HealthText.ZIndex=7
    for i=1,24 do d['HealthStripe'..i]=create('Square',{Filled=true,Visible=false,Transparency=1,ZIndex=6})end
    for i=1,24 do
        d.BoneOutlines[i]=create('Line',{Thickness=2.35,Color=Color3.new(),Transparency=.8,Visible=false})
        d.Bones[i]=create('Line',{Thickness=1.35,Color=boneColor,Transparency=1,Visible=false})
    end

    Visual.AdvancedESP.espObjects[plr] = d
    
    if not Visual.AdvancedESP.playerConnections[plr] then
        Visual.AdvancedESP.playerConnections[plr] = {}
    end
    
    return d
end

function Visual.SetupPlayerAdvancedESP(plr)
    if plr == Liquidation.Player then return end
    
    Visual.CreateAdvancedESP(plr)
    
    local function handleCharacterChanged()
     
        Visual.HideAdvancedESP(plr)
    end
    
    local charAddedConnection = plr.CharacterAdded:Connect(handleCharacterChanged)
    
    local charRemovingConnection = plr.CharacterRemoving:Connect(function()
        Visual.HideAdvancedESP(plr)
    end)
    
    local ancestryChangedConnection = plr.AncestryChanged:Connect(function(_, parent)
        if not parent then
            Visual.HideAdvancedESP(plr)
            if Visual.AdvancedESP.playerConnections[plr] then
                for _, conn in pairs(Visual.AdvancedESP.playerConnections[plr]) do
                    pcall(function() conn:Disconnect() end)
                end
                Visual.AdvancedESP.playerConnections[plr] = nil
            end
        end
    end)
    
    Visual.AdvancedESP.playerConnections[plr] = {
        charAdded = charAddedConnection,
        charRemoving = charRemovingConnection,
        ancestryChanged = ancestryChangedConnection
    }
    
    if plr.Character then
        task.spawn(function()
            wait(0.5)
            if not Visual.AdvancedESP.espObjects[plr] then
                Visual.CreateAdvancedESP(plr)
            end
        end)
    end
end

function Visual.GetHealthPalette()
    local settings=Visual.AdvancedESP.settings
    local key=tostring(settings.healthBarTopColorName)..'/'..tostring(settings.healthBarMidColorName)..'/'..tostring(settings.healthBarBottomColorName)
    if Visual.AdvancedESP.healthPaletteKey~=key then
        local palette={}
        for i=1,24 do palette[i]=Visual.GetHealthGradientColor((i-.5)/24,1)end
        Visual.AdvancedESP.healthPalette=palette;Visual.AdvancedESP.healthPaletteKey=key
    end
    return Visual.AdvancedESP.healthPalette
end
function Visual.GetHealthGradientColor(y, h)
    local settings = Visual.AdvancedESP.settings
    local colorMap = Visual.AdvancedESP.colorMap
    
    local t = 1 - (y / math.max(h, 1))
    if t >= 0.5 then
        local s = (t - 0.5) * 2
        local midColor = colorMap[settings.healthBarMidColorName] or colorMap.Yellow
        local topColor = colorMap[settings.healthBarTopColorName] or colorMap.Green
        return midColor:Lerp(topColor, s)
    else
        local s = t * 2
        local bottomColor = colorMap[settings.healthBarBottomColorName] or colorMap.Red
        local midColor = colorMap[settings.healthBarMidColorName] or colorMap.Yellow
        return bottomColor:Lerp(midColor, s)
    end
end

Visual.AdvancedESP.rigs=setmetatable({},{__mode='k'})
function Visual.GetSkeletonSegments(character)
    local rig=Visual.AdvancedESP.rigs[character]
    local root=character:FindFirstChild('HumanoidRootPart')
    if not rig or rig.Root~=root then
        rig={Root=root,Points={},Chains={},Positions={},Segments={}}
        local r15=character:FindFirstChild('UpperTorso')~=nil
        local torso=r15 and 'UpperTorso'or 'Torso'
        local function point(key,partName,attachment,motor,tip)
            local part=character:FindFirstChild(partName)
            if not part or not part:IsA('BasePart')then return end
            local object=attachment and part:FindFirstChild(attachment)
            local joint=motor and part:FindFirstChild(motor)
            rig.Points[key]=object and object:IsA('Attachment')and {Object=object,Kind='Attachment'}or joint and joint:IsA('Motor6D')and {Object=joint,Kind='Motor'}or {Object=part,Kind='Part',Tip=tip}
        end
        point('Head','Head');point('Neck',torso,'NeckRigAttachment','Neck')
        point('Waist',r15 and 'LowerTorso'or 'Torso','WaistRigAttachment')
        point('Pelvis',r15 and 'LowerTorso'or 'Torso',nil,nil,r15 and Vector3.new()or Vector3.new(0,-.4,0))
        rig.Chains[1]={'Head','Neck','Waist','Pelvis'}
        for _,side in ipairs({'Left','Right'})do
            point(side..'Shoulder',torso,side..'ShoulderRigAttachment',side..' Shoulder')
            point(side..'Elbow',side..'UpperArm',side..'ElbowRigAttachment')
            point(side..'Wrist',side..'LowerArm',side..'WristRigAttachment')
            point(side..'Hand',r15 and side..'Hand'or side..' Arm',nil,nil,Vector3.new(0,-.45,0))
            point(side..'Hip',r15 and 'LowerTorso'or 'Torso',side..'HipRigAttachment',side..' Hip')
            point(side..'Knee',side..'UpperLeg',side..'KneeRigAttachment')
            point(side..'Ankle',side..'LowerLeg',side..'AnkleRigAttachment')
            point(side..'Foot',r15 and side..'Foot'or side..' Leg',nil,nil,r15 and Vector3.new(0,-.25,-.25)or Vector3.new(0,-.5,0))
            rig.Chains[#rig.Chains+1]={'Neck',side..'Shoulder',side..'Elbow',side..'Wrist',side..'Hand'}
            rig.Chains[#rig.Chains+1]={'Pelvis',side..'Hip',side..'Knee',side..'Ankle',side..'Foot'}
        end
        Visual.AdvancedESP.rigs[character]=rig
    end
    local points,segments=rig.Positions,rig.Segments
    local count=0
    for key,source in pairs(rig.Points)do
        local object=source.Object
        points[key]=nil
        if object.Parent then
            if source.Kind=='Attachment'then points[key]=object.WorldPosition
            elseif source.Kind=='Motor'then
                if object.Part1 then points[key]=(object.Part1.CFrame*object.C1).Position end
            elseif source.Tip then points[key]=object.CFrame:PointToWorldSpace(Vector3.new(object.Size.X*source.Tip.X,object.Size.Y*source.Tip.Y,object.Size.Z*source.Tip.Z))
            else points[key]=object.Position end
        end
    end
    for _,chain in ipairs(rig.Chains)do
        local previous
        for _,key in ipairs(chain)do
            local current=points[key]
            if current then
                if previous then count+=1;local edge=segments[count];if edge then edge[1]=previous;edge[2]=current else segments[count]={previous,current}end end
                previous=current
            end
        end
    end
    for i=#segments,count+1,-1 do segments[i]=nil end
    return segments
end

function Visual.IsR6(char)
    return char:FindFirstChild("Torso") and not char:FindFirstChild("UpperTorso")
end

function Visual.UpdateAdvancedESP()
    local settings = Visual.AdvancedESP.settings
    if not settings.enabled then return end
    local outlineColor=Visual.GetOutlineColor()
    local outlineOpacity=Visual.ESP.outline.Opacity
    local healthPalette=settings.healthbar and Visual.GetHealthPalette()or nil
    
    local Camera = Liquidation.Camera
    local camPos = Camera.CFrame.Position
    local screenCenter = Vector2.new(Camera.ViewportSize.X / 2, Camera.ViewportSize.Y)
    
    for plr, d in pairs(Visual.AdvancedESP.espObjects) do
        if not plr or not plr.Parent then
            Visual.DestroyAdvancedESP(plr)
            continue
        end
        
        local char = plr.Character
        if char and char:FindFirstChild("HumanoidRootPart") and char:FindFirstChild("Head") and char:FindFirstChildOfClass("Humanoid") then
            local hum = char:FindFirstChildOfClass("Humanoid")
            
            if hum and hum.Health <= 0 then
             
                Visual.HideAdvancedESP(plr)
                continue
            end
            
            local root = char.HumanoidRootPart
            local head = char.Head

            local headPos, onScreen = Camera:WorldToViewportPoint(head.Position + Vector3.new(0, 0.5, 0))
            local footPos = Camera:WorldToViewportPoint(root.Position - Vector3.new(0, 2.5, 0))

            if onScreen then
                d.Hidden=false
                local rawHeight = footPos.Y - headPos.Y
                local height = rawHeight * settings.scale
                local width = (height / 2) * settings.scale
                local x = headPos.X - width / 2
                local y = headPos.Y - (height - rawHeight) / 2

                if d.BoxFill then
                    d.BoxFill.Position = Vector2.new(x, y)
                    d.BoxFill.Size = Vector2.new(width, height)
                    d.BoxFill.Color = Visual.AdvancedESP.colorMap[settings.boxFillColorName] or Visual.AdvancedESP.colorMap.White
                    d.BoxFill.Filled = true
                    d.BoxFill.Transparency = 1 - (settings.boxFillTransparency or 0.9)
                    d.BoxFill.Visible = settings.boxFill and settings.enabled
                end

                if d.Box then
                    d.Box.Position = Vector2.new(x, y)
                    d.Box.Size = Vector2.new(width, height)
                    d.Box.Color = Visual.AdvancedESP.colorMap[settings.boxColorName] or Visual.AdvancedESP.colorMap.White
                    d.Box.Thickness = 1.7
                    d.Box.Visible = settings.box and settings.enabled
                end
                
                if d.BoxOutline then
                    local thickness = settings.boxOutlineThickness or 0.4
                    d.BoxOutline.Position = Vector2.new(x - thickness, y - thickness)
                    d.BoxOutline.Size = Vector2.new(width + thickness * 2, height + thickness * 2)
                    d.BoxOutline.Color = outlineColor
                    d.BoxOutline.Thickness = 1
                    d.BoxOutline.Transparency = outlineOpacity
                    d.BoxOutline.Visible = settings.box and settings.boxOutline and settings.enabled and Visual.ESP.outline.Enabled
                end

                if d.Name then
                    d.Name.Text = plr.Name
                    d.Name.Size = 9.5
                    d.Name.Position = Vector2.new(headPos.X, y - 22)
                    d.Name.Visible = settings.name and settings.enabled
                end

                if d.Distance then
                    local dist = math.floor((root.Position - camPos).Magnitude)
                    d.Distance.Text = dist .. "m"
                    d.Distance.Size = 9.5
                    d.Distance.Position = Vector2.new(headPos.X, y + height + 6)
                    d.Distance.Visible = settings.distance and settings.enabled
                end

                if d.HealthBg and d.HealthBar and d.HealthText then
                    local barX = x - (settings.healthBarLeftOffset or 10)
                    local barY = y
                    local barWidth = 6
                    local barHeight = height
                    
                    d.HealthBg.Position = Vector2.new(barX, barY)
                    d.HealthBg.Size = Vector2.new(barWidth, barHeight)
                    d.HealthBg.Visible = settings.healthbar and settings.enabled
                    
                    if settings.healthbar and settings.enabled then
                        local HEALTH_STRIPES = 24
                        local palette=healthPalette
                        local paletteChanged=d.HealthPalette~=palette
                        local hpPerc = math.clamp(hum.Health / math.max(hum.MaxHealth,1), 0, 1)
                        
                        for i = 1, HEALTH_STRIPES do
                            local stripe = d["HealthStripe"..i]
                            if stripe then
                                local start=math.max((i-1)/HEALTH_STRIPES,1-hpPerc)
                                local finish=i/HEALTH_STRIPES
                                if paletteChanged then stripe.Color=palette[i]end
                                stripe.Position=Vector2.new(barX+1,barY+barHeight*start)
                                stripe.Size=Vector2.new(barWidth-2,math.max(0,finish-start)*barHeight+.35)
                                stripe.Visible=finish>1-hpPerc

                            end
                        end
                        
                        d.HealthPalette=palette
                        d.HealthBar.Visible=false;d.HealthMask.Visible=false
                        d.HealthText.Text = tostring(math.floor(hum.Health))
                        d.HealthText.Size = 14
                        d.HealthText.Position = Vector2.new(x - (settings.healthBarLeftOffset or 10) - 14, y + height / 2)
                        d.HealthText.Visible = true
                    else
                        for i = 1, 24 do
                            if d["HealthStripe"..i] then
                                d["HealthStripe"..i].Visible = false
                            end
                        end
                        d.HealthText.Visible = false
                    end
                end

                if d.Bones then
                    local segments=settings.bones and Visual.GetSkeletonSegments(char)or {}
                    for i,line in ipairs(d.Bones)do
                        local outline=d.BoneOutlines[i]
                        local visible=false
                        if segments[i]then
                            local a,frontA=Camera:WorldToViewportPoint(segments[i][1])
                            local b,frontB=Camera:WorldToViewportPoint(segments[i][2])
                            if frontA and frontB and a.Z>0 and b.Z>0 then
                                local from,to=Vector2.new(a.X,a.Y),Vector2.new(b.X,b.Y)
                                line.From=from;line.To=to;line.Color=Visual.AdvancedESP.colorMap[settings.boneColorName]or Color3.new(1,1,1)
                                if outline then outline.From=from;outline.To=to end
                                visible=true
                            end
                        end
                        line.Visible=visible;if outline then outline.Visible=visible and Visual.ESP.outline.Enabled;outline.Color=outlineColor;outline.Transparency=outlineOpacity end
                    end
                end

                if d.Tracer then
                    local rootPos2D = Vector2.new(headPos.X, headPos.Y)
                    d.Tracer.From = screenCenter
                    d.Tracer.To = rootPos2D
                    d.Tracer.Color = Visual.AdvancedESP.colorMap[settings.tracerColorName] or Visual.AdvancedESP.colorMap.White
                    d.Tracer.Visible = settings.tracers and settings.enabled
                end
            else
                Visual.HideAdvancedESP(plr)
            end
        else
            Visual.HideAdvancedESP(plr)
        end
    end
end

function Visual.StartAdvancedESP()
    if Visual.AdvancedESP.connections.renderStepped then
        Visual.AdvancedESP.connections.renderStepped:Disconnect()
        Visual.AdvancedESP.connections.renderStepped = nil
    end
    
    Visual.AdvancedESP.connections.playerAdded = Liquidation.Services.Players.PlayerAdded:Connect(function(plr)
        if plr ~= Liquidation.Player then
            Visual.SetupPlayerAdvancedESP(plr)
        end
    end)
    
    Visual.AdvancedESP.connections.playerRemoving = Liquidation.Services.Players.PlayerRemoving:Connect(function(plr)
        Visual.DestroyAdvancedESP(plr)
        if Visual.AdvancedESP.playerConnections[plr] then
            for _, conn in pairs(Visual.AdvancedESP.playerConnections[plr]) do
                pcall(function() conn:Disconnect() end)
            end
            Visual.AdvancedESP.playerConnections[plr] = nil
        end
    end)
    
    for _, plr in pairs(Liquidation.Services.Players:GetPlayers()) do
        if plr ~= Liquidation.Player then
            Visual.SetupPlayerAdvancedESP(plr)
        end
    end
    
    local elapsed=0
    Visual.AdvancedESP.connections.renderStepped = Liquidation.Services.RunService.RenderStepped:Connect(function(dt)
        elapsed+=dt;if elapsed<1/40 then return end;elapsed=0
        Liquidation.Camera=workspace.CurrentCamera or Liquidation.Camera
        Visual.UpdateAdvancedESP()
    end)
end

function Visual.StopAdvancedESP()
    for _, connection in pairs(Visual.AdvancedESP.connections) do
        pcall(function() connection:Disconnect() end)
    end
    Visual.AdvancedESP.connections = {}
    
    for plr, _ in pairs(Visual.AdvancedESP.espObjects) do
        Visual.HideAdvancedESP(plr)
    end
    
    for plr, connections in pairs(Visual.AdvancedESP.playerConnections) do
        for _, conn in pairs(connections) do
            pcall(function() conn:Disconnect() end)
        end
    end
    Visual.AdvancedESP.playerConnections = {}
end

function Visual.ToggleNoShadow(enabled)
    Visual.Effects.noShadowEnabled = enabled
    if enabled then
        for _, light in ipairs(Liquidation.Services.Lighting:GetDescendants()) do 
            if light:IsA("Light") then 
                light.Shadows = false 
            end 
        end
        Liquidation.Services.Lighting.GlobalShadows = false
    else
        for _, light in ipairs(Liquidation.Services.Lighting:GetDescendants()) do 
            if light:IsA("Light") then 
                light.Shadows = true 
            end 
        end
        Liquidation.Services.Lighting.GlobalShadows = true
    end
end

function Visual.ToggleNoFog(enabled)
    Visual.Effects.noFogEnabled = enabled
    Liquidation.States.noFogEnabled = enabled
    Liquidation.safeDisconnect(Visual.Connections.NoFog)
    Visual.Connections.NoFog = nil
    local lighting = Liquidation.Services.Lighting
    if not enabled then
        local saved = Visual.Effects.fogSnapshot
        if saved then
            lighting.FogStart, lighting.FogEnd = saved.Start, saved.Finish
            for object, properties in pairs(saved.Atmospheres) do
                if object.Parent then for key, value in pairs(properties) do object[key] = value end end
            end
        end
        Visual.Effects.fogSnapshot = nil
        return
    end
    local saved = Visual.Effects.fogSnapshot or {Start = lighting.FogStart, Finish = lighting.FogEnd, Atmospheres = {}}
    Visual.Effects.fogSnapshot = saved
    local function apply()
        lighting.FogStart, lighting.FogEnd = 0, 1000000
        for _, object in ipairs(lighting:GetChildren()) do
            if object:IsA("Atmosphere") then
                if not saved.Atmospheres[object] then saved.Atmospheres[object] = {Density = object.Density, Haze = object.Haze, Glare = object.Glare} end
                object.Density, object.Haze, object.Glare = 0, 0, 0
            end
        end
    end
    apply()
    local elapsed = 0
    Visual.Connections.NoFog = Liquidation.Services.RunService.Heartbeat:Connect(function(dt)
        elapsed += dt
        if elapsed >= 0.25 then elapsed = 0; apply() end
    end)
end

function Visual.ToggleFullBright(enabled)
    Visual.Effects.fullbrightEnabled = enabled
    Liquidation.States.fullbrightEnabled = enabled
    
    if enabled then
        Liquidation.Services.Lighting.GlobalShadows = false
        Liquidation.Services.Lighting.FogEnd = 100000
        Liquidation.Services.Lighting.Brightness = 2
        Liquidation.Services.Lighting.ClockTime = 14
    else
        Liquidation.Services.Lighting.GlobalShadows = true
        Liquidation.Services.Lighting.FogEnd = 1000
        Liquidation.Services.Lighting.Brightness = 1
    end
end

function Visual.ToggleTimeChanger(enabled)
    Visual.Effects.timeChangerEnabled = enabled

    if enabled then
        if not Visual.Effects.originalClockTime then
            Visual.Effects.originalClockTime = Liquidation.Services.Lighting.ClockTime;
        end;
        Liquidation.Services.Lighting.ClockTime = Visual.Effects.currentTimeValue or 14;
    else
        if Visual.Effects.originalClockTime then
            Liquidation.Services.Lighting.ClockTime = Visual.Effects.originalClockTime;
        end;
    end;
end;

function Visual.SetTime(TimeVal)
    Visual.Effects.currentTimeValue = TimeVal;
    if Visual.Effects.timeChangerEnabled then
        Liquidation.Services.Lighting.ClockTime = TimeVal;
    end;
end;

Visual.KillerAttackRadius = (function()
    local enabled, folder, radius = false, nil, 4
    local connections, records = {}, {}
    local players, run = Liquidation.Services.Players, Liquidation.Services.RunService
    local nextRoster = 0
    local color = Color3.fromRGB(255,55,55)
    local function clear(character)
        local record=records[character]
        if record then record.Model:Destroy();records[character]=nil end
    end
    local function line(parent)
        local part=Instance.new('Part')
        part.Name='Dash';part.Anchored=true;part.CanCollide=false;part.CanTouch=false;part.CanQuery=false;part.CastShadow=false
        part.Material=Enum.Material.Neon;part.Color=color;part.Transparency=.18;part.Size=Vector3.new(.055,.055,.1);part.Parent=parent
        return part
    end
    local function segments()
        local result={}
        local count,half=14,math.rad(65)
        for i=0,count-1 do
            local a=-half+2*half*i/count
            local b=a+2*half/count*.66
            result[#result+1]={Vector3.new(math.sin(a),0,math.cos(a)),Vector3.new(math.sin(b),0,math.cos(b))}
        end
        for _,sign in ipairs({-1,1})do
            local edge=Vector3.new(math.sin(half)*sign,0,math.cos(half))
            for i=0,3 do result[#result+1]={edge*(i/4),edge*((i+.62)/4)}end
        end
        return result
    end
    local shape=segments()
    local function add(character)
        if records[character]or not character or character==players.LocalPlayer.Character or not character:IsDescendantOf(workspace)then return end
        local root=character:FindFirstChild('HumanoidRootPart')
        local hum=character:FindFirstChildOfClass('Humanoid')
        if not root or not hum or hum.Health<=0 then return end
        local model=Instance.new('Folder');model.Name='KillerRadius';model.Parent=folder
        local parts={};for i=1,#shape do parts[i]=line(model)end
        records[character]={Model=model,Root=root,Humanoid=hum,Parts=parts,GroundAt=0}
    end
    local function roster()
        local current={}
        for _,p in ipairs(players:GetPlayers())do
            local c=p.Character
            if c and(c:HasTag('Killer')or p.Team and p.Team.Name:lower():find('killer',1,true))then current[c]=true;add(c)end
        end
        for c in pairs(records)do if not current[c]then clear(c)end end
    end
    local function update()
        if not enabled then return end
        local now=os.clock()
        if now>=nextRoster then nextRoster=now+.2;roster()end
        for character,record in pairs(records)do
            local root,hum=record.Root,record.Humanoid
            if not root.Parent or not character.Parent or hum.Health<=0 then clear(character)
            else
                local position=root.Position
                if now>=record.GroundAt then
                    record.GroundAt=now+.08
                    local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Exclude;params.RespectCanCollide=true
                    local excluded={folder};for _,p in ipairs(players:GetPlayers())do if p.Character then excluded[#excluded+1]=p.Character end end
                    params.FilterDescendantsInstances=excluded
                    local hit=workspace:Raycast(position+Vector3.new(0,1,0),Vector3.new(0,-16,0),params)
                    record.GroundY=hit and hit.Position.Y+.075 or position.Y-hum.HipHeight-root.Size.Y*.5+.075
                end
                local look=root.CFrame.LookVector;local forward=Vector3.new(look.X,0,look.Z)
                forward=forward.Magnitude>.001 and forward.Unit or Vector3.new(0,0,-1)
                local right=Vector3.new(-forward.Z,0,forward.X)
                local center=Vector3.new(position.X,record.GroundY,position.Z)
                for i,pair in ipairs(shape)do
                    local a=center+(right*pair[1].X+forward*pair[1].Z)*radius
                    local b=center+(right*pair[2].X+forward*pair[2].Z)*radius
                    local part=record.Parts[i]
                    part.Size=Vector3.new(.055,.055,(b-a).Magnitude)
                    part.CFrame=CFrame.lookAt((a+b)*.5,b)
                end
            end
        end
    end
    local function Disable()
        enabled=false;Liquidation.States.KillerAttackRadiusEnabled=false
        for _,connection in ipairs(connections)do connection:Disconnect()end;table.clear(connections)
        for character in pairs(records)do clear(character)end
        if folder then folder:Destroy();folder=nil end
    end
    local function Enable()
        if enabled then return end
        local modules=Liquidation.Services.ReplicatedStorage:FindFirstChild('Modules')
        local config=modules and modules:FindFirstChild('NetConfig')
        if config then
            local ok,value=pcall(require,config);local n=ok and type(value)=='table'and tonumber(value.PLAYER_HIT_RADIUS)
            if n and n==n and n>0 and n<=100 then radius=n end
        end
        folder=Instance.new('Folder');folder.Name='LiquidationKillerAttackRadius';folder.Parent=workspace
        enabled=true;nextRoster=0;Liquidation.States.KillerAttackRadiusEnabled=true
        connections[#connections+1]=run.RenderStepped:Connect(update)
        update()
    end
    local function SetColor(value)
        if typeof(value)~='Color3'then return false end
        color=value
        for _,record in pairs(records)do
            for _,part in ipairs(record.Parts)do part.Color=value end
        end
        return true
    end
    return {Enable=Enable,Disable=Disable,IsEnabled=function()return enabled end,GetRadius=function()return radius end,
        GetColor=function()return color end,SetColor=SetColor}
end)()

Visual.ItemSkinchanger = (function()
    local api, choices, cache, applied, connections, characterConnections = {}, {}, {}, {}, {}, {}
    local player = Liquidation.Player
    local players = Liquidation.Services.Players
    local rs = Liquidation.Services.ReplicatedStorage or game:GetService('ReplicatedStorage')
    local enabled, generation, clock = false, 0, 0
    local status, statusCallback = 'Select an item and skin.', nil
    local reapplyQueued = false
    local watchedTools, observationQueued = {}, {}
    local function catalog()return rs:FindFirstChild('Items')end
    local function skinFolder(item)
        local items = catalog()
        local entry = items and items:FindFirstChild(item or '')
        return entry and entry:FindFirstChild('Skins')
    end
    local function setStatus(value)
        if status == value then return end
        status = value
        if statusCallback then statusCallback(value)end
    end
    local function disconnect(list)
        for _, connection in ipairs(list)do Liquidation.safeDisconnect(connection)end
        table.clear(list)
    end
    local function valid(item, skin)
        local folder = skinFolder(item)
        return folder and folder:FindFirstChild(skin)
    end
    local function identify(tool, owner)
        local items = catalog()
        if not items then return end
        local item = tool:GetAttribute('ItemName') or tool.Name
        if not items:FindFirstChild(item)then return end
        local skin = tool:GetAttribute('ItemSkin') or tool:GetAttribute('SkinName') or tool:GetAttribute('Skin')
        if type(skin) ~= 'string' and owner then skin = owner:GetAttribute('EquippedSkin_' .. item:gsub(' ', '_'))end
        skin = type(skin) == 'string' and skin ~= '' and skin or 'Default'
        if valid(item, skin)then return item, skin end
    end
    local function restore(tool)
        local record = applied[tool]
        if not record then return end
        applied[tool] = nil
        disconnect(record.Connections)
        if record.Model then record.Model:Destroy()end
        for part, value in pairs(record.Hidden)do
            if part.Parent then part.LocalTransparencyModifier = value end
        end
    end
    local function clearApplied()
        for tool in pairs(applied)do restore(tool)end
    end
    local function partsOf(model)
        local result = {}
        if model:IsA('BasePart')then result[1] = model end
        for _, object in ipairs(model:GetDescendants())do
            if object:IsA('BasePart')then result[#result + 1] = object end
        end
        return result
    end
    local function snapshot(source)
        local parts = partsOf(source)
        if #parts == 0 or #parts > 96 then return end
        local handle = source:FindFirstChild('Handle', true) or (source:IsA('Model')and source.PrimaryPart) or parts[1]
        if not handle or not handle:IsA('BasePart')then return end
        local model = Instance.new('Model')
        model.Name = 'SkinVisual'
        local ok = pcall(function()
            for _, original in ipairs(parts)do
                if original:FindFirstAncestor('LiquidationItemSkin')then continue end
                local part = original:Clone()
                if not part then error('Unavailable appearance')end
                for _, object in ipairs(part:GetDescendants())do
                    if not (object:IsA('DataModelMesh')or object:IsA('Decal')or object:IsA('Texture')or object:IsA('SurfaceAppearance'))then object:Destroy()end
                end
                part.LocalTransparencyModifier = 0
                part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery, part.Massless, part.CastShadow = true, false, false, false, true, false
                part.CFrame = handle.CFrame:ToObjectSpace(original.CFrame)
                part.Parent = model
            end
        end)
        if not ok or #model:GetChildren() == 0 then model:Destroy();return end
        return model
    end
    local function trimCache()
        local count = 0
        for _, skins in pairs(cache)do for _ in pairs(skins)do count += 1 end end
        while count > 16 do
            local oldest, oldestItem, oldestSkin
            for item, skins in pairs(cache)do for skin, entry in pairs(skins)do
                if choices[item] ~= skin and (not oldest or entry.Used < oldest.Used)then oldest, oldestItem, oldestSkin = entry, item, skin end
            end end
            if not oldest then break end
            oldest.Model:Destroy()
            cache[oldestItem][oldestSkin] = nil
            count -= 1
        end
    end
    local function apply(tool)
        if not enabled or not tool:IsA('Tool')then return end
        if not tool:IsDescendantOf(player) and not (player.Character and tool:IsDescendantOf(player.Character))then restore(tool);return end
        local items = catalog()
        local item = tool:GetAttribute('ItemName') or tool.Name
        if not items or not items:FindFirstChild(item)then return end
        local skin = choices[item]
        local existing = applied[tool]
        if not skin then restore(tool);return end
        local template = cache[item] and cache[item][skin]
        if not template then restore(tool);setStatus('Waiting for ' .. skin .. ' model to load.');return end
        if existing and existing.Skin == skin and existing.Template == template then return end
        local handle = tool:FindFirstChild('Handle')
        if not handle or not handle:IsA('BasePart')then setStatus('Equip ' .. item .. ' to apply its appearance.');return end
        restore(tool)
        local record = {Skin = skin, Template = template, Hidden = {}, Connections = {}}
        local model = template.Model:Clone()
        if not model then setStatus('Waiting for ' .. skin .. ' model to load.');return end
        model.Name = 'LiquidationItemSkin'
        record.Model = model
        local ok = pcall(function()
            for _, part in ipairs(model:GetChildren())do
                part.CFrame = handle.CFrame * part.CFrame
                part.Anchored = false
                local weld = Instance.new('WeldConstraint')
                weld.Part0, weld.Part1, weld.Parent = handle, part, part
            end
            for _, part in ipairs(partsOf(tool))do
                record.Hidden[part] = part.LocalTransparencyModifier
                part.LocalTransparencyModifier = 1
            end
            model.Parent = tool
        end)
        if not ok then
            model:Destroy()
            for part, value in pairs(record.Hidden)do if part.Parent then part.LocalTransparencyModifier = value end end
            setStatus('Could not apply this appearance.');return
        end
        applied[tool] = record
        clock += 1;template.Used = clock
        record.Connections[#record.Connections + 1] = tool.AncestryChanged:Connect(function()
            if not tool:IsDescendantOf(player) and not (player.Character and tool:IsDescendantOf(player.Character))then restore(tool)end
        end)
        setStatus('Applied ' .. skin .. ' locally.')
    end
    function api.RefreshAppearance()
        if not enabled then return end
        local found = false
        local backpack = player:FindFirstChildOfClass('Backpack')
        for _, container in ipairs({player.Character or false, backpack or false})do
            if container then for _, tool in ipairs(container:GetChildren())do
                if tool:IsA('Tool')then found = true;apply(tool)end
            end end
        end
        if not found then setStatus('Equip an item to apply its appearance.')end
    end
    local function queueApply()
        if reapplyQueued then return end
        reapplyQueued = true
        local token = generation
        task.defer(function()
            reapplyQueued = false
            if enabled and token == generation then api.RefreshAppearance()end
        end)
    end
    local function remember(source, item, skin)
        if not enabled or not valid(item, skin) or applied[source]then return end
        local existing = cache[item] and cache[item][skin]
        local sourceCount = #partsOf(source)
        if existing and sourceCount <= existing.SourceCount then return end
        local model = snapshot(source)
        if not model then return end
        clock += 1
        cache[item] = cache[item] or {}
        cache[item][skin] = {Model = model, Used = clock, SourceCount = sourceCount}
        if existing then existing.Model:Destroy()end
        trimCache()
        if choices[item] == skin then queueApply()end
    end
    local function observe(tool, owner)
        if not enabled or not tool:IsA('Tool')then return end
        if not watchedTools[tool]then
            local record = {Owner = owner, Connections = {}}
            watchedTools[tool] = record
            record.Connections[#record.Connections + 1] = tool.DescendantAdded:Connect(function(object)
                if object:IsA('BasePart')and not object:FindFirstAncestor('LiquidationItemSkin')then observe(tool, owner)end
            end)
            record.Connections[#record.Connections + 1] = tool.AncestryChanged:Connect(function()
                if not tool.Parent then disconnect(record.Connections);watchedTools[tool] = nil;restore(tool)end
            end)
        end
        if observationQueued[tool]then return end
        observationQueued[tool] = true
        local token = generation
        task.delay(.15, function()
            observationQueued[tool] = nil
            if not enabled or token ~= generation or not tool.Parent then return end
            local item, skin = identify(tool, owner)
            if item then remember(tool, item, skin)end
            if owner == player then apply(tool)end
        end)
    end
    local function watchContainer(container, owner, list)
        list[#list + 1] = container.ChildAdded:Connect(function(object)observe(object, owner)end)
        for _, object in ipairs(container:GetChildren())do observe(object, owner)end
    end
    local function watchPlayer(owner)
        if characterConnections[owner]then return end
        local record = {Connections = {}, Character = {}}
        characterConnections[owner] = record
        local function bind(character)
            disconnect(record.Character)
            watchContainer(character, owner, record.Character)
        end
        record.Connections[#record.Connections + 1] = owner.CharacterAdded:Connect(bind)
        record.Connections[#record.Connections + 1] = owner.CharacterRemoving:Connect(function()
            disconnect(record.Character)
            if owner == player then clearApplied()end
        end)
        record.Connections[#record.Connections + 1] = owner.AttributeChanged:Connect(function(name)
            if name:sub(1,13) == 'EquippedSkin_' and owner.Character then
                for _, object in ipairs(owner.Character:GetChildren())do observe(object, owner)end
            end
        end)
        if owner.Character then bind(owner.Character)end
    end
    local function unwatchPlayer(owner)
        local record = characterConnections[owner]
        if not record then return end
        disconnect(record.Connections);disconnect(record.Character)
        characterConnections[owner] = nil
        for tool, watched in pairs(watchedTools)do
            if watched.Owner == owner then disconnect(watched.Connections);watchedTools[tool] = nil end
        end
    end
    function api.GetItems()
        local result, items = {}, catalog()
        if items then for _, item in ipairs(items:GetChildren())do if item:FindFirstChild('Skins')then result[#result + 1] = item.Name end end end
        table.sort(result)
        return result
    end
    function api.GetSkins(item)
        local result, folder = {}, skinFolder(item)
        if folder then for _, skin in ipairs(folder:GetChildren())do
            if skin:IsA('Decal')or skin:IsA('Model')or skin:IsA('Tool')then result[#result + 1] = skin.Name end
        end end
        table.sort(result, function(a,b)if a == 'Default' then return b ~= 'Default' elseif b == 'Default' then return false else return a < b end end)
        return result
    end
    function api.GetChoice(item)return choices[item]end
    function api.Select(item, skin)
        if skin ~= nil and not valid(item, skin)then return false end
        if type(item) ~= 'string' or not skinFolder(item)then return false end
        choices[item] = skin
        if enabled then api.RefreshAppearance()end
        return true
    end
    function api.Scan()
        if not enabled then return end
        local items = catalog()
        if items then for _, item in ipairs(items:GetChildren())do
            local folder = item:FindFirstChild('Skins')
            if folder then for _, skin in ipairs(folder:GetChildren())do
                local source = (skin:IsA('Model')or skin:IsA('Tool'))and skin or skin:FindFirstChild('Model')or skin:FindFirstChild('Tool')
                if source then remember(source, item.Name, skin.Name)end
            end end
        end end
        for _, object in ipairs(rs:GetDescendants())do
            if object:IsA('Tool')then observe(object, nil)end
        end
        for _, owner in ipairs(players:GetPlayers())do
            watchPlayer(owner)
            if owner.Character then for _, object in ipairs(owner.Character:GetChildren())do observe(object, owner)end end
        end
        api.RefreshAppearance()
    end
    function api.Enable()
        if enabled then return end
        enabled = true;generation += 1
        connections[#connections + 1] = players.PlayerAdded:Connect(watchPlayer)
        connections[#connections + 1] = players.PlayerRemoving:Connect(unwatchPlayer)
        connections[#connections + 1] = rs.DescendantAdded:Connect(function(object)
            if object:IsA('Tool')then observe(object, nil)end
        end)
        connections[#connections + 1] = player.ChildAdded:Connect(function(object)
            if object:IsA('Backpack')then watchContainer(object, player, connections)end
        end)
        local backpack = player:FindFirstChildOfClass('Backpack')
        if backpack then watchContainer(backpack, player, connections)end
        api.Scan()
    end
    function api.Disable()
        enabled = false;generation += 1
        disconnect(connections)
        for owner in pairs(characterConnections)do unwatchPlayer(owner)end
        for tool, record in pairs(watchedTools)do disconnect(record.Connections);watchedTools[tool] = nil end
        table.clear(observationQueued)
        clearApplied()
        for _, skins in pairs(cache)do for _, entry in pairs(skins)do entry.Model:Destroy()end end
        table.clear(cache)
        setStatus('Original appearance restored.')
    end
    function api.SetStatusCallback(callback)
        statusCallback = callback
        if callback then callback(status)end
    end
    return api
end)()

Visual.VeilSpear=(function()
    local api={Enabled=false,Color=Color3.fromRGB(180,204,223)}
    local services=Liquidation.Services
    local players=services.Players
    local localPlayer=Liquidation.Player
    local rs=services.ReplicatedStorage
    local connections,flights,records={},{},{}
    local mathModule,worldModule,folder,overlay,lastPreview,elapsed
    local revision=0
    local SEGMENTS=48
    local LINE_WIDTH,NEAR_PLANE=2,.05
    local function vector(v)
        return typeof(v)=='Vector3'and v.X==v.X and v.Y==v.Y and v.Z==v.Z and v.Magnitude<1e7
    end
    local function role(player,kind)
        if player.Team and player.Team.Name:lower():find(kind,1,true)then return true end
        local character=player.Character
        return character and (character:HasTag(kind=='killer'and 'Killer'or 'Survivor')
            or kind=='killer'and not not character:GetAttribute('Veil'))or false
    end
    local function aiming(character)
        if not character then return false end
        local mode=character:GetAttribute('spearmode')
        return mode=='spearing'or mode=='charging'or mode==true
            or not not character:GetAttribute('Veil')
    end
    local function erase(key)
        local record=records[key]
        if record then
            for _,line in pairs(record.Lines)do line:Destroy()end
            if record.Label then record.Label:Destroy()end
            records[key]=nil
        end
    end
    local function clear()
        for key in pairs(records)do erase(key)end
        table.clear(flights);lastPreview=nil
        if folder then folder:Destroy();folder=nil end
        if overlay then overlay:Destroy();overlay=nil end
    end
    local function ensure(key,source,preview)
        local record=records[key]
        if record then return record end
        if not overlay or not overlay.Parent then
            local gui=localPlayer:FindFirstChildOfClass('PlayerGui')
            if not gui then return end
            overlay=Instance.new('ScreenGui');overlay.Name='LiquidationVeilTrajectoryOverlay'
            overlay.IgnoreGuiInset=true;overlay.ResetOnSpawn=false;overlay.DisplayOrder=20
            overlay.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;overlay.Parent=gui
        end
        if not folder then
            folder=Instance.new('Folder');folder.Name='LiquidationVeilTrajectories';folder.Parent=workspace
        end
        record={Lines={},Points={},Preview=preview};records[key]=record
        if preview then
            local head=source:FindFirstChild('Head')or source:FindFirstChild('HumanoidRootPart')
            if head then
                local label=Instance.new('BillboardGui');label.Name='VeilAimEstimate';label.Adornee=head
                label.Size=UDim2.fromOffset(240,20);label.StudsOffsetWorldSpace=Vector3.new(0,2,0)
                label.AlwaysOnTop=true;label.Parent=folder
                local text=Instance.new('TextLabel');text.Size=UDim2.fromScale(1,1);text.BackgroundTransparency=1
                text.Font=Enum.Font.RobotoMono;text.TextSize=11;text.TextColor3=api.Color
                text.TextStrokeTransparency=.3;text.Text='Veil aim: normal throw estimate';text.Parent=label
                record.Label=label
            end
        end
        return record
    end
    local function clip(a,b,view)
        local delta=b-a
        local first,last=0,1
        local function edge(p,q)
            if math.abs(p)<1e-8 then return q>=0 end
            local t=q/p
            if p<0 then if t>last then return false end;first=math.max(first,t)
            else if t<first then return false end;last=math.min(last,t)end
            return true
        end
        if edge(-delta.X,a.X)and edge(delta.X,view.X-a.X)
            and edge(-delta.Y,a.Y)and edge(delta.Y,view.Y-a.Y)then
            return a+delta*first,a+delta*last
        end
    end
    local function segment(record,index,a,b,camera)
        local line=record.Lines[index]
        local x,y=camera:WorldToViewportPoint(a),camera:WorldToViewportPoint(b)
        if x.Z<=NEAR_PLANE and y.Z<=NEAR_PLANE then if line then line.Visible=false end;return end
        if x.Z<=NEAR_PLANE then a=a+(b-a)*((NEAR_PLANE-x.Z)/(y.Z-x.Z));x=camera:WorldToViewportPoint(a)
        elseif y.Z<=NEAR_PLANE then b=a+(b-a)*((NEAR_PLANE-x.Z)/(y.Z-x.Z));y=camera:WorldToViewportPoint(b)end
        local start,finish=clip(Vector2.new(x.X,x.Y),Vector2.new(y.X,y.Y),camera.ViewportSize)
        if not start or (finish-start).Magnitude<.5 then if line then line.Visible=false end;return end
        if not line then
            line=Instance.new('Frame');line.Name='SpearTrajectory'
            line.AnchorPoint=Vector2.new(.5,.5);line.BorderSizePixel=0
            line.Active=false;line.ZIndex=2;line.Parent=overlay;record.Lines[index]=line
        end
        local delta=finish-start
        line.Size=UDim2.fromOffset(delta.Magnitude,LINE_WIDTH)
        line.Position=UDim2.fromOffset((start.X+finish.X)*.5,(start.Y+finish.Y)*.5)
        line.Rotation=math.deg(math.atan2(delta.Y,delta.X))
        line.BackgroundColor3=api.Color;line.BackgroundTransparency=record.Preview and .15 or 0
        line.Visible=true
    end
    local function render()
        local camera=workspace.CurrentCamera
        for _,record in pairs(records)do
            local count=0
            if camera and camera.ViewportSize.X>0 and camera.ViewportSize.Y>0 then
                for i=1,#record.Points-1 do
                    segment(record,i,record.Points[i],record.Points[i+1],camera);count=i
                end
            end
            for index,line in pairs(record.Lines)do if index>count then line.Visible=false end end
        end
    end
    local function draw(key,source,origin,velocity,age,preview)
        local record=ensure(key,source,preview)
        if not record then return end
        local now=os.clock()
        if preview and record.Origin and (record.Origin-origin).Magnitude<.025 and (record.Velocity-velocity).Magnitude<.025 and now<(record.RefreshAt or 0)then return end
        record.Origin=origin;record.Velocity=velocity;record.RefreshAt=now+.4
        local life=math.clamp(tonumber(mathModule.MaxLife)or 4,.1,8)
        local from=mathModule.position(origin,velocity,age)
        table.clear(record.Points);record.Points[1]=from
        local step=(life-age)/SEGMENTS
        for i=1,SEGMENTS do
            local to=mathModule.position(origin,velocity,age+step*i)
            local hit=worldModule.cast(from,to,source)
            if hit and vector(hit.Position)then to=hit.Position end
            if (to-from).Magnitude>.001 then record.Points[#record.Points+1]=to end
            if hit then break end
            from=to
        end
    end
    local function launch(kind,packet)
        if not api.Enabled or type(packet)~='table'or packet.Id==nil then return end
        if kind=='stop'then flights[packet.Id]=nil;erase(packet.Id);return end
        if kind~='launch'then return end
        local source=packet.Source
        if typeof(source)~='Instance'or not source:IsA('Model')or source==localPlayer.Character then return end
        if not vector(packet.Origin)or not vector(packet.Direction)or packet.Direction.Magnitude<.001 then return end
        if type(packet.Speed)~='number'or packet.Speed~=packet.Speed or packet.Speed<=0 or packet.Speed>1000 then return end
        if type(packet.LaunchTime)~='number'or packet.LaunchTime~=packet.LaunchTime then return end
        -- SpearState is the game's replicated launch notification; never send a request.
        local count=0;for _ in pairs(flights)do count+=1 end
        if count>=4 and not flights[packet.Id]then return end
        flights[packet.Id]={Source=source,Origin=packet.Origin,Velocity=packet.Direction*packet.Speed,LaunchTime=packet.LaunchTime}
    end
    local function update()
        if not role(localPlayer,'survivor')then clear();return end
        local own=localPlayer.Character
        local ownRoot=own and own:FindFirstChild('HumanoidRootPart')
        if not ownRoot then clear();return end
        local chosen,distance
        for _,player in ipairs(players:GetPlayers())do
            local character=player.Character
            local root=character and character:FindFirstChild('HumanoidRootPart')
            local hum=character and character:FindFirstChildOfClass('Humanoid')
            if player~=localPlayer and role(player,'killer')and root and hum and hum.Health>0 and aiming(character)then
                local d=(root.Position-ownRoot.Position).Magnitude
                if d<=300 and (not distance or d<distance)then chosen=character;distance=d end
            end
        end
        if chosen~=lastPreview then erase('preview');lastPreview=chosen end
        if chosen then
            local head=chosen:FindFirstChild('Head')or chosen:FindFirstChild('HumanoidRootPart')
            local look=chosen:GetAttribute('CamLook')
            if not vector(look)or look.Magnitude<=.01 then look=head.CFrame.LookVector end
            if vector(look)and look.Magnitude>.01 then
                look=look.Unit
                local origin=head.Position+look*(tonumber(mathModule.SpawnOffset)or 3)
                draw('preview',chosen,origin,look*mathModule.Speed,0,true)
            else erase('preview')end
        end
        local now=workspace:GetServerTimeNow()
        for id,flight in pairs(flights)do
            local age=math.max(0,now-flight.LaunchTime)
            if not flight.Source.Parent or age>=mathModule.MaxLife then
                flights[id]=nil;erase(id)
            else
                draw(id,flight.Source,flight.Origin,flight.Velocity,age,false)
            end
        end
    end
    function api.SetEnabled(value)
        revision+=1;local token=revision
        for _,connection in ipairs(connections)do connection:Disconnect()end
        table.clear(connections);clear();api.Enabled=false
        if value~=true then return end
        local modules=rs:FindFirstChild('Modules');local killers=modules and modules:FindFirstChild('Killers')
        local veil=killers and killers:FindFirstChild('Veil')
        if not veil then warn('[Veil Trajectory] Veil modules unavailable');return end
        local ok,mathValue=pcall(require,veil:FindFirstChild('SpearMath'))
        local worldOk,worldValue=pcall(require,veil:FindFirstChild('SpearWorld'))
        if token~=revision then return end
        if not ok or not worldOk or type(mathValue)~='table'or type(mathValue.position)~='function'or type(worldValue)~='table'or type(worldValue.cast)~='function'then
            warn('[Veil Trajectory] Projectile modules unavailable');return
        end
        mathModule,worldModule=mathValue,worldValue
        local remotes=rs:FindFirstChild('Remotes');local killerRemotes=remotes and remotes:FindFirstChild('Killers')
        local veilRemotes=killerRemotes and killerRemotes:FindFirstChild('Veil');local event=veilRemotes and veilRemotes:FindFirstChild('SpearState')
        api.Enabled=true;elapsed=0
        if event and event:IsA('RemoteEvent')then connections[#connections+1]=event.OnClientEvent:Connect(launch)end
        connections[#connections+1]=services.RunService.Heartbeat:Connect(function(dt)
            elapsed+=dt;if elapsed<.1 then return end;elapsed=0
            update()
        end)
        connections[#connections+1]=services.RunService.RenderStepped:Connect(render)
    end
    return api
end)()

Visual.PerkESP=(function()
    local api={Enabled=false,ShowNames=false}
    local players=Liquidation.Services.Players
    local localPlayer=Liquidation.Player
    local rs=Liquidation.Services.ReplicatedStorage or game:GetService('ReplicatedStorage')
    local run=Liquidation.Services.RunService
    local http=game:GetService('HttpService')
    local records,connections,catalog={},{},{}
    local elapsed=0
    local function disconnect(list)
        for _,c in ipairs(list)do Liquidation.safeDisconnect(c)end
        table.clear(list)
    end
    local function catalogFolder(folder)
        if not folder then return end
        for _,perk in ipairs(folder:GetChildren())do
            if perk:IsA('Folder')then
                local images={}
                for level=1,3 do
                    local icon=perk:FindFirstChild(tostring(level))
                    if icon and (icon:IsA('ImageLabel')or icon:IsA('ImageButton'))then images[level]=icon.Image end
                end
                if next(images)then catalog[perk.Name]=images end
            end
        end
    end
    local function loadCatalog()
        table.clear(catalog)
        catalogFolder(rs:FindFirstChild('Perks'))
        local killers=rs:FindFirstChild('Killers')
        if killers then for _,killer in ipairs(killers:GetChildren())do catalogFolder(killer:FindFirstChild('Perks'))end end
    end
    local function decode(value)
        if type(value)~='string'then return value end
        if value:sub(1,1)=='['or value:sub(1,1)=='{'then
            local ok,result=pcall(http.JSONDecode,http,value)
            if ok and type(result)=='table'then return result end
            return nil
        end
        return value
    end
    local function readPerks(owner,character)
        local list,found={},{}
        local function add(value,level)
            value=decode(value)
            local name=type(value)=='table'and (value.name or value.Name or value.perk or value.PerkName)or value
            if type(name)~='string'or not catalog[name]or found[name]or #list>=3 then return end
            if type(value)=='table'then level=value.level or value.Level or level end
            level=tonumber(level)
            local icon=catalog[name][level and math.clamp(math.floor(level),1,3)or 1]or catalog[name][1]or ''
            found[name]=true;list[#list+1]={Name=name,Level=level,Image=icon}
        end
        local function read(value)
            value=decode(value)
            if type(value)=='table'then
                if next(value)==nil then return true end
                if value[1]==nil and value.perk1==nil and value.Perk1==nil then return false end
                for i=1,3 do add(value[i]or value['perk'..i]or value['Perk'..i])end
                return true
            elseif type(value)=='string'and catalog[value]then add(value);return true end
            return false
        end
        local role=owner.Team and owner.Team.Name:lower()or ''
        local killer=role:find('killer',1,true)or character and character:HasTag('Killer')
        local keys=killer and {'EquippedKillerPerks','EquippedPerks','KillerPerks','Perks'}or {'EquippedSurvivorPerks','EquippedPerks','SurvivorPerks','Perks'}
        for _,source in ipairs({character,owner})do
            if source then
                for _,key in ipairs(keys)do if read(source:GetAttribute(key))then return list end end
                local hasSlots=false
                for i=1,3 do
                    local first,second=source:GetAttribute('Perk'..i),source:GetAttribute('EquippedPerk'..i)
                    hasSlots=hasSlots or first~=nil or second~=nil
                    add(first,source:GetAttribute('Perk'..i..'Level'))
                    add(second,source:GetAttribute('EquippedPerk'..i..'Level'))
                end
                if hasSlots then return list end
                for _,key in ipairs({'EquippedPerks','PerkSlots'})do
                    local folder=source:FindFirstChild(key)
                    if folder then for i=1,3 do
                        local slot=folder:FindFirstChild('Perk'..i)or folder:FindFirstChild('perk'..i)or folder:FindFirstChild(tostring(i))
                        if slot then
                            local value=slot:IsA('StringValue')and slot.Value or slot:GetAttribute('PerkName')or slot:GetAttribute('Name')
                            add(value,slot:GetAttribute('Level'))
                        end
                    end
                    return list
                    end
                end
            end
        end
        return list
    end
    local function remove(owner)
        local record=records[owner];if not record then return end
        disconnect(record.Connections);disconnect(record.CharacterConnections)
        if record.Gui then record.Gui:Destroy()end
        records[owner]=nil
    end
    local function hide(record)
        if record.Gui and record.Gui.Enabled then record.Gui.Enabled=false end
    end
    local function refresh(record)
        local owner=record.Player
        local character=owner.Character
        local root=character and character:FindFirstChild('HumanoidRootPart')
        local humanoid=character and character:FindFirstChildOfClass('Humanoid')
        local role=owner.Team and owner.Team.Name:lower()or ''
        local isRole=role:find('killer',1,true)or role:find('survivor',1,true)or character and (character:HasTag('Killer')or character:HasTag('Survivor'))
        if not character or not root or not humanoid or humanoid.Health<=0 or not isRole then hide(record);return end
        local now=os.clock()
        if record.Dirty or now>=(record.ReadAt or 0)then
            record.Perks=readPerks(owner,character);record.ReadAt=now+1;record.Dirty=false
        end
        local perks=record.Perks
        if not perks or #perks==0 then hide(record);return end
        if not record.Gui then
            local parent=localPlayer:FindFirstChildOfClass('PlayerGui')
            if not parent then return end
            local gui=Instance.new('BillboardGui');gui.Name='LiquidationPerks_'..owner.UserId
            gui.AlwaysOnTop=true;gui.LightInfluence=0;gui.MaxDistance=1000;gui.SizeOffset=Vector2.new(0,-.5);gui.Enabled=false
            record.Gui=gui;record.Rows={}
            for i=1,3 do
                local row=Instance.new('Frame');row.Name='Perk'..i;row.BackgroundTransparency=1;row.Parent=gui
                local icon=Instance.new('ImageLabel');icon.Name='Icon';icon.Size=UDim2.fromOffset(18,18);icon.BackgroundTransparency=1;icon.Parent=row
                local name=Instance.new('TextLabel');name.Name='PerkName';name.Position=UDim2.fromOffset(23,0);name.Size=UDim2.fromOffset(195,18)
                name.BackgroundTransparency=1;name.Font=Enum.Font.RobotoMono;name.TextSize=11;name.TextColor3=Color3.fromRGB(220,224,221)
                name.TextStrokeColor3=Color3.new(0,0,0);name.TextStrokeTransparency=.3;name.TextXAlignment=Enum.TextXAlignment.Left
                name.TextTruncate=Enum.TextTruncate.AtEnd;name.Parent=row
                record.Rows[i]={Frame=row,Icon=icon,Name=name}
            end
            gui.Parent=parent
        end
        local gui=record.Gui
        if gui.Adornee~=root then gui.Adornee=root end
        local signature=api.ShowNames and 'names' or 'icons'
        for _,perk in ipairs(perks)do signature..='|'..perk.Name..'|'..perk.Image end
        if signature~=record.Signature then
            gui.Size=UDim2.fromOffset(api.ShowNames and 220 or #perks*22,api.ShowNames and #perks*21 or 20)
            for i,row in ipairs(record.Rows)do
                local perk=perks[i];row.Frame.Visible=perk~=nil
                if perk then
                    row.Frame.Size=UDim2.fromOffset(api.ShowNames and 220 or 20,20)
                    row.Frame.Position=UDim2.fromOffset(api.ShowNames and 0 or (i-1)*22,api.ShowNames and (i-1)*21 or 0)
                    row.Icon.Image=perk.Image;row.Name.Text=perk.Name;row.Name.Visible=api.ShowNames
                end
            end
            record.Signature=signature
        end
        local foot=character:FindFirstChild('LeftFoot')or character:FindFirstChild('Left Leg')
        local down=foot and root.Position.Y-(foot.Position.Y-foot.Size.Y*.5)or humanoid.HipHeight+root.Size.Y*.5
        local offset=Vector3.new(0,-math.max(1,down)-.35,0)
        if gui.StudsOffsetWorldSpace~=offset then gui.StudsOffsetWorldSpace=offset end
        if not gui.Enabled then gui.Enabled=true end
    end
    local function add(owner)
        if owner==localPlayer or records[owner]then return end
        local record={Player=owner,Connections={},CharacterConnections={},Dirty=true}
        records[owner]=record
        local function dirty()record.Dirty=true end
        local function characterAdded(character)
            disconnect(record.CharacterConnections);hide(record);record.Perks=nil;record.Signature=nil;dirty()
            record.CharacterConnections[#record.CharacterConnections+1]=character.AttributeChanged:Connect(dirty)
            record.CharacterConnections[#record.CharacterConnections+1]=character.ChildAdded:Connect(dirty)
            record.CharacterConnections[#record.CharacterConnections+1]=character.ChildRemoved:Connect(dirty)
        end
        record.Connections[#record.Connections+1]=owner.AttributeChanged:Connect(dirty)
        record.Connections[#record.Connections+1]=owner.CharacterAdded:Connect(characterAdded)
        record.Connections[#record.Connections+1]=owner.CharacterRemoving:Connect(function()hide(record);record.Perks=nil;dirty()end)
        if owner.Character then characterAdded(owner.Character)end
        refresh(record)
    end
    function api.SetEnabled(value)
        api.Enabled=value==true
        disconnect(connections)
        if not api.Enabled then for owner in pairs(records)do remove(owner)end;return end
        loadCatalog()
        connections[#connections+1]=players.PlayerAdded:Connect(add)
        connections[#connections+1]=players.PlayerRemoving:Connect(remove)
        for _,owner in ipairs(players:GetPlayers())do add(owner)end
        elapsed=0
        connections[#connections+1]=run.Heartbeat:Connect(function(dt)
            elapsed+=dt;if elapsed<.2 then return end;elapsed=0
            for _,record in pairs(records)do refresh(record)end
        end)
    end
    function api.GetDiagnostics()
        local report={Version='v0.10',Players={},MatchResults={Present=false}}
        local function relevant(name)
            name=name:lower()
            return name:find('perk',1,true)or name:find('loadout',1,true)
        end
        local function snapshot(node)
            if not node then return {Present=false} end
            local result={Present=true,AttributeKeys={},PerkAttributes={},Nodes={}}
            local function attributes(target)
                local keys,values={},{}
                for key,value in pairs(target:GetAttributes())do
                    keys[#keys+1]=key
                    if relevant(key) then values[key]=tostring(value):sub(1,2048) end
                end
                table.sort(keys)
                return keys,values
            end
            result.AttributeKeys,result.PerkAttributes=attributes(node)
            local queue={{Node=node,Path='',Depth=0}};local index=1
            while index<=#queue and index<=512 do
                local current=queue[index];index+=1
                if current.Depth<4 then
                    for _,child in ipairs(current.Node:GetChildren())do
                        local path=current.Path..'/'..child.Name
                        if relevant(child.Name)or relevant(current.Path)then
                            if #result.Nodes<32 then
                                local keys,values=attributes(child)
                                local item={Path=path,Class=child.ClassName,AttributeKeys=keys,PerkAttributes=values}
                                if child:IsA('StringValue')then item.Value=child.Value:sub(1,2048)end
                                if child:IsA('ImageLabel')or child:IsA('ImageButton')then item.Image=child.Image end
                                result.Nodes[#result.Nodes+1]=item
                            end
                        end
                        if #queue<512 then queue[#queue+1]={Node=child,Path=path,Depth=current.Depth+1}end
                    end
                end
            end
            return result
        end
        local roster=rs:FindFirstChild('MatchResults')
        if roster then
            report.MatchResults={Present=true,Ready=roster:GetAttribute('Ready'),RoundId=roster:GetAttribute('RoundId'),EntryCount=#roster:GetChildren()}
        end
        for i,owner in ipairs(players:GetPlayers())do
            if i>16 then break end
            local entry=roster and roster:FindFirstChild(tostring(owner.UserId))
            report.Players[#report.Players+1]={
                Index=i,Self=owner==localPlayer,Team=owner.Team and owner.Team.Name or '',
                Player=snapshot(owner),Character=snapshot(owner.Character),
                MatchEntry=entry and {Perks=tostring(entry:GetAttribute('Perks')or ''):sub(1,2048),UserIdMatches=entry:GetAttribute('UserId')==owner.UserId}or {Present=false}
            }
        end
        return http:JSONEncode(report)
    end
    function api.SetShowNames(value)
        api.ShowNames=value==true
        if api.Enabled then for _,record in pairs(records)do refresh(record)end end
    end
    return api
end)()

function Visual.Cleanup()
    Visual.VeilSpear.SetEnabled(false)
    Visual.PerkESP.SetEnabled(false)
    Visual.ItemSkinchanger.Disable()
    Visual.ItemSkinchanger.SetStatusCallback(nil)
    Visual.KillerAttackRadius.Disable()
    Visual.ToggleNoFog(false)
    Visual.StopESP()
    Visual.StopAdvancedESP()
    for player in pairs(Visual.AdvancedESP.espObjects)do Visual.DestroyAdvancedESP(player)end
    table.clear(Visual.AdvancedESP.rigs)
    for _, connection in pairs(Visual.Connections) do Liquidation.safeDisconnect(connection) end
    table.clear(Visual.Connections)
end

--// Exports //--
Visual.Effects.currentTimeValue = 14;

return Visual;
