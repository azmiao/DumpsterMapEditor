local UE = require('UEHelpers')
local dir = assert(debug.getinfo(1, 'S').source:match('^@(.+[/\\])'))
local layout = dofile(dir .. 'layout.lua')
local flight = dofile(dir .. 'flight.lua')
local hud = dofile(dir .. 'reticle.lua')
local ITEM = '/Game/BP/PhysicsItems/BP_PhysicsItem.BP_PhysicsItem_C'
local session
local function valid(o) return o and o:IsValid() end
local function notice(text)
    print('[DumpsterMapEditor] ' .. text .. '\n')
    local pc = UE.GetPlayerController()
    if not valid(pc) then return end
    local alert = '/Game/UI/_MAIN/UI_ExterminatorEnterWarning.UI_ExterminatorEnterWarning_C'
    local class = StaticFindObject(alert)
    if not valid(class) then class = LoadAsset(alert) end
    local library = StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
    if valid(class) and valid(library) then
        local widget = library:Create(pc, class, pc)
        if valid(widget) then
            widget.AlertTextText = FText(text)
            widget:AddToViewport(100)
        end
    end
end
local function path(o) return o:GetFullName():match('^%S+ (.+)$') end
local function here(a)
    return valid(a) and valid(a:GetWorld()) and a:GetWorld():GetAddress() == session.world:GetAddress()
end
local function snapshot(a, kind, id)
    local p, r, s = a:K2_GetActorLocation(), a:K2_GetActorRotation(), a:GetActorScale3D()
    return {kind, id, p.X,p.Y,p.Z, r.Pitch,r.Yaw,r.Roll, s.X,s.Y,s.Z}
end
local function position(t) return {X=t[3],Y=t[4],Z=t[5]} end
local function rotation(t) return {Pitch=t[6],Yaw=t[7],Roll=t[8]} end
local function apply(a, t)
    local root = a.RootComponent
    assert(valid(root), 'No root component')
    if root.Mobility ~= 2 then root:SetMobility(2) end
    assert(a:K2_SetActorLocationAndRotation(position(t), rotation(t), false, {}, true), 'Move rejected')
    if t[1] ~= 'start' then a:SetActorScale3D({X=t[9],Y=t[10],Z=t[11]}) end
end
local function selectActor(a, component)
    assert(valid(a) and a:IsA('/Script/Engine.Actor') and here(a)
        and a:GetAddress() ~= session.pawn:GetAddress(), 'Select a level object')
    session.selected,session.component = a,component
    hud.selection(session)
    print('[DumpsterMapEditor] Selected ' .. a:GetFullName() .. '\n')
end
local function trace(optional)
    local cam = session.pc.PlayerCameraManager
    local p = cam:GetCameraLocation()
    local v = UE.GetKismetMathLibrary():GetForwardVector(cam:GetCameraRotation())
    local dest = {X=p.X+v.X*50000,Y=p.Y+v.Y*50000,Z=p.Z+v.Z*50000}
    local hit, color = {}, {R=0,G=0,B=0,A=0}
    if not UE.GetKismetSystemLibrary():LineTraceSingle(session.pawn,p,dest,0,false,{},0,hit,true,color,color,0) then
        if optional then return end
        error('Nothing hit')
    end
    local handle = hit.HitObjectHandle
    local target = (UnrealVersion:IsBelow(5,4) and handle.Actor or handle.ReferenceObject):Get()
    if optional and not valid(target) then return end
    assert(valid(target), 'Invalid hit object')
    if target:IsA('/Script/Engine.ActorComponent') then
        return target:GetOwner(), hit, target
    end
    return target, hit
end
local function itemID(actor)
    local id = actor.ItemDataID
    return type(id)=='string' and id or id:ToString()
end
local function spawnItem(t)
    local class = StaticFindObject(ITEM)
    if not valid(class) then class = LoadAsset(ITEM) end
    assert(valid(class),'Physics item class unavailable')
    local gameplay = UE.GetGameplayStatics()
    local transform = {
        Translation=position(t), Rotation={X=0,Y=0,Z=0,W=1}, Scale3D={X=1,Y=1,Z=1}
    }
    -- Configure the data table before the construction script and BeginPlay.
    local a = gameplay:BeginDeferredActorSpawnFromClass(session.pawn,class,transform,1,nil,1)
    assert(valid(a),'Item spawn failed: '..t[2])
    local ok,err = pcall(function()
        a.UseRandomItemDataID = false
        a.UseItemDataTable = true
        a.ItemDataID = t[2]
        gameplay:FinishSpawningActor(a,transform,1)
        assert(valid(a) and itemID(a)==t[2] and valid(a.StaticMesh) and valid(a.StaticMesh.StaticMesh),
            'Item initialization failed: '..t[2])
        apply(a,t)
    end)
    if not ok then
        if valid(a) then a:K2_DestroyActor() end
        error(err)
    end
    print('[DumpsterMapEditor] Spawned BP_PhysicsItem ID='..t[2]..'\n')
    return a
end
local function spawn(t)
    if t[1]=='item' then return spawnItem(t) end
    local mesh = StaticFindObject(t[2])
    if not valid(mesh) then mesh = LoadAsset(t[2]) end
    assert(valid(mesh) and mesh:IsA('/Script/Engine.StaticMesh'), 'Missing mesh: ' .. t[2])
    local a = session.world:SpawnActor(StaticFindObject('/Script/Engine.StaticMeshActor'),position(t),rotation(t))
    assert(valid(a), 'Spawn failed')
    local ok, err = pcall(function()
        local c = a.StaticMeshComponent
        c:SetMobility(2)
        assert(c:SetStaticMesh(mesh), 'Mesh rejected')
        c:SetCollisionEnabled(3)
        apply(a,t)
    end)
    if not ok then a:K2_DestroyActor(); error(err) end
    return a
end
local function selected()
    assert(here(session.selected), 'Select an object first')
    return session.selected
end
local function copy()
    local a = selected()
    local _, hit = trace()
    local t
    if path(a:GetClass()) == ITEM then
        local id = itemID(a)
        assert(id~='' and id~='None','No item data ID')
        t = snapshot(a,'item',id)
        local origin,extent = {},{}
        a:GetActorBounds(true,origin,extent,false)
        local n = hit.ImpactNormal
        local clearance = math.abs(n.X)*extent.X + math.abs(n.Y)*extent.Y + math.abs(n.Z)*extent.Z + 2
        t[3] = hit.ImpactPoint.X + n.X*clearance + t[3]-origin.X
        t[4] = hit.ImpactPoint.Y + n.Y*clearance + t[4]-origin.Y
        t[5] = hit.ImpactPoint.Z + n.Z*clearance + t[5]-origin.Z
    else
        local component = session.component
        if not valid(component) or not component:IsA('/Script/Engine.StaticMeshComponent') then
            component = a:GetComponentByClass(StaticFindObject('/Script/Engine.StaticMeshComponent'))
        end
        assert(valid(component) and valid(component.StaticMesh), 'Not a static mesh')
        t = snapshot(a,'mesh',path(component.StaticMesh))
        t[3],t[4],t[5] = hit.ImpactPoint.X,hit.ImpactPoint.Y,hit.ImpactPoint.Z
    end
    local clone = spawn(t)
    session.edits[clone:GetAddress()] = {actor=clone,row=t}
    selectActor(clone,t[1]=='item' and clone.StaticMesh or clone.StaticMeshComponent)
end
local function edit(change)
    local a = selected()
    local key = a:GetAddress()
    local e = session.edits[key]
    if not e then
        e = {actor=a,original=snapshot(a,'actor',path(a)),mobility=a.RootComponent.Mobility}
    end
    local t = e.row or e.original
    local nextRow = snapshot(a,t[1],t[2])
    change(nextRow)
    apply(a,nextRow)
    e.row = nextRow
    session.edits[key] = e
    notice(('XYZ %.0f %.0f %.0f | yaw %.0f | scale %.2f'):format(nextRow[3],nextRow[4],nextRow[5],nextRow[7],nextRow[9]))
end
local function undo(e)
    if not here(e.actor) then return end
    if e.original then
        apply(e.actor,e.original)
        e.actor.RootComponent:SetMobility(e.mobility)
    else e.actor:K2_DestroyActor() end
end
local function remove()
    local key = selected():GetAddress()
    local e = assert(session.edits[key], 'Original objects cannot be deleted')
    undo(e)
    session.edits[key],session.selected,session.component = nil,nil,nil
    hud.selection(session)
    notice('Edit removed')
end
local function save()
    local rows = {}
    for _,e in pairs(session.edits) do rows[#rows+1] = e.row end
    if session.start then rows[#rows+1] = session.start end
    local data = layout.encode(session.map,rows)
    local file = session.file
    local f = assert(io.open(file .. '.tmp','wb'))
    local ok,err = f:write(data)
    assert(f:close()); assert(ok,err)
    local old = io.open(file,'rb')
    if old then
        old:close(); os.remove(file .. '.bak'); assert(os.rename(file,file .. '.bak'))
    end
    local moved,msg = os.rename(file .. '.tmp',file)
    if not moved and old then os.rename(file .. '.bak',file) end
    assert(moved,msg)
    notice('Saved: ' .. #rows)
end
local function loadLayout()
    local f = assert(io.open(session.file,'rb'))
    local text = f:read(1048577); f:close()
    local rows = layout.decode(text,session.map)
    local nextEdits,rollback,start = {},{},nil
    local ok,err = pcall(function()
        for _,t in ipairs(rows) do
            if t[1] == 'start' then start = t
            elseif t[1] == 'mesh' or t[1] == 'item' then
                local a = spawn(t)
                local e = {actor=a,row=t}
                nextEdits[a:GetAddress()] = e
                rollback[#rollback+1] = e
            else
                assert(t[2]:sub(1,#session.map+1) == session.map .. '.', 'Wrong actor level')
                local a = StaticFindObject(t[2])
                assert(valid(a) and a:IsA('/Script/Engine.Actor') and here(a) and a:GetAddress() ~= session.pawn:GetAddress(), 'Missing actor: ' .. t[2])
                local key = a:GetAddress()
                local old = session.edits[key]
                assert(not old or old.original, 'Cannot target generated mesh')
                local restore = {actor=a,original=snapshot(a,'actor',t[2]),mobility=a.RootComponent.Mobility}
                rollback[#rollback+1] = restore
                nextEdits[key] = {actor=a,row=t,original=(old or restore).original,mobility=(old or restore).mobility}
                apply(a,t)
            end
        end
        if start then apply(session.pawn,start) end
    end)
    if not ok then
        for i=#rollback,1,-1 do pcall(undo,rollback[i]) end
        error(err)
    end
    for key,e in pairs(session.edits) do if not nextEdits[key] then undo(e) end end
    session.edits,session.start,session.selected,session.component = nextEdits,start,nil,nil
    hud.selection(session)
    notice('Loaded: ' .. #rows)
end
local function stopFlight()
    local camera = session.flight
    if valid(session.pc) then
        if valid(session.pawn) then session.pawn:EnableInput(session.pc) end
        if valid(session.pc.Pawn) then session.pc:SetViewTargetWithBlend(session.pc.Pawn,0,0,0,false) end
    end
    if valid(camera) then camera:K2_DestroyActor() end
    session.flight = nil
    notice('Flight off')
end
local function fly()
    if session.flight then return stopFlight() end
    local manager = session.pc.PlayerCameraManager
    local class = StaticFindObject('/Script/Engine.CameraActor')
    assert(valid(class), 'CameraActor unavailable')
    local camera = session.world:SpawnActor(class,manager:GetCameraLocation(),manager:GetCameraRotation())
    assert(valid(camera), 'Camera spawn failed')
    local ok,err = pcall(function()
        session.pc:SetViewTargetWithBlend(camera,0,0,0,false)
        session.pawn:DisableInput(session.pc)
    end)
    if not ok then
        camera:K2_DestroyActor()
        session.pc:SetViewTargetWithBlend(session.pawn,0,0,0,false)
        error(err)
    end
    session.flight = camera
    notice('Camera ON | WASD + mouse | Space up / Z down')
end
local function stopEditor(s)
    s.enabled = false
    if s.loop then CancelDelayedAction(s.loop); s.loop = nil end
    if s.flight then stopFlight() end
    hud.clear(s)
end
local function tick(s)
    if not valid(s.world) or not valid(s.pc) or not valid(s.pawn) or not valid(s.pc.Pawn)
        or s.pawn:GetAddress() ~= s.pc.Pawn:GetAddress() or not here(s.pawn)
        or not UE.GetKismetSystemLibrary():IsStandalone(s.pc) then
        stopEditor(s)
        return
    end
    local dt = math.min(0.1,UE.GetGameplayStatics():GetWorldDeltaSeconds(s.pc))
    if s.flight then
        local ok,err = pcall(flight.update,s,dt)
        if not ok then
            stopFlight()
            notice('Camera input: ' .. tostring(err))
        end
    end
    s.refresh = s.refresh-dt
    if s.refresh <= 0 then
        local ok,err = pcall(hud.update,s,trace)
        s.refresh = ok and 0.08 or 2
        if not ok and err ~= s.hudError then print('[DumpsterMapEditor] HUD: ' .. tostring(err) .. '\n') end
        s.hudError = err
    end
end
local function toggle()
    local pc = UE.GetPlayerController()
    assert(valid(pc) and valid(pc.Pawn) and UE.GetKismetSystemLibrary():IsStandalone(pc), 'Single player only')
    local world = pc:GetWorld()
    if session and session.enabled then
        stopEditor(session)
        notice('Editor OFF')
        return
    end
    if not session or not valid(session.world) or session.world:GetAddress() ~= world:GetAddress() then
        local map = path(world):match('^([^%.]+)')
        session = {world=world,map=map,file=dir .. map:match('[^/]+$') .. '.json',edits={}}
    end
    session.pc,session.pawn = pc,pc.Pawn
    session.enabled,session.refresh = true,0
    hud.selection(session)
    local s = session
    s.loop = LoopInGameThreadAfterFrames(1,function()
        if not s.enabled or s ~= session then return end
        local ok,err = pcall(tick,s)
        if not ok then
            print('[DumpsterMapEditor] Update: ' .. tostring(err) .. '\n')
            stopEditor(s)
        end
    end)
    notice('Editor ON | Ctrl+C select | Ctrl+V paste | Ctrl+F fly')
end
local function cycle(class, filter)
    local first,previous
    for _,a in ipairs(FindAllOf(class) or {}) do
        if here(a) and (not filter or filter(a)) then
            if previous then return selectActor(a) end
            first = first or a
            previous = valid(session.selected) and session.selected:GetAddress() == a:GetAddress()
        end
    end
    assert(first,'No ' .. class)
    selectActor(first)
end
local function bind(key,fn)
    RegisterKeyBind(key,{ModifierKey.CONTROL},function()
        ExecuteInGameThread(function()
            if fn ~= toggle and not (session and session.enabled and valid(session.world) and valid(session.pc)
                and here(session.pawn) and valid(session.pc.Pawn) and session.pc.Pawn:GetAddress() == session.pawn:GetAddress()
                and UE.GetKismetSystemLibrary():IsStandalone(session.pc)) then return end
            if session then session.refresh = 0 end
            local ok,err = pcall(fn)
            if not ok then pcall(notice,tostring(err)) end
        end)
    end)
end
bind(Key.F6,toggle)
bind(Key.F,fly)
bind(Key.C,function()
    local actor,_,component = trace()
    selectActor(actor,component)
end)
bind(Key.V,copy)
bind(Key.BACKSPACE,remove)
bind(Key.F5,save)
bind(Key.F9,loadLayout)
bind(Key.H,function() session.start=snapshot(session.pawn,'start','player'); notice('Start set') end)
bind(Key.J,function() session.start=nil; notice('Start cleared') end)
bind(Key.K,function() selectActor(session.world.GameState.CageReference) end)
bind(Key.E,function() cycle('BP_Exterminator_C') end)
bind(Key.R,function() cycle('BP_MinorAI_Rooster_C') end)
bind(Key.T,function() cycle('PlayerStart') end)
bind(Key.I,function() cycle('BP_InteractableActor_C') end)
bind(Key.X,function()
    cycle('Actor',function(a)
        local name = a:GetFullName():lower()
        return name:find('escape') or name:find('exit') or name:find('burrow') or name:find('hole')
    end)
end)
bind(Key.N,function()
    local p = session.pawn:K2_GetActorLocation()
    cycle('Actor',function(a)
        if not valid(a.RootComponent) or a:GetAddress() == session.pawn:GetAddress() then return false end
        local q = a:K2_GetActorLocation()
        return (p.X-q.X)^2+(p.Y-q.Y)^2+(p.Z-q.Z)^2 <= 300^2
    end)
end)
bind(Key.G,function()
    local _,hit = trace()
    edit(function(t) t[3],t[4],t[5] = hit.ImpactPoint.X,hit.ImpactPoint.Y,hit.ImpactPoint.Z end)
end)
for key,op in pairs({[Key.NUM_FOUR]={3,-25},[Key.NUM_SIX]={3,25},[Key.NUM_TWO]={4,-25},[Key.NUM_EIGHT]={4,25},
    [Key.NUM_ONE]={5,-25},[Key.NUM_SEVEN]={5,25},[Key.NUM_THREE]={7,-15},[Key.NUM_NINE]={7,15}}) do
    bind(key,function() edit(function(t) t[op[1]]=t[op[1]]+op[2] end) end)
end
for key,factor in pairs({[Key.NUM_ZERO]=1/1.1,[Key.NUM_FIVE]=1.1}) do
    bind(key,function() edit(function(t) for i=9,11 do t[i]=t[i]*factor end end) end)
end
