local UE = require('UEHelpers')
local dir = assert(debug.getinfo(1, 'S').source:match('^@(.+[/\\])'))
local layout = dofile(dir .. 'layout.lua')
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
local function selectActor(a)
    assert(here(a) and a:GetAddress() ~= session.pawn:GetAddress(), 'Select a level object')
    session.selected = a
    notice(a:GetFullName())
end
local function trace()
    local cam = session.pc.PlayerCameraManager
    local p = cam:GetCameraLocation()
    local v = UE.GetKismetMathLibrary():GetForwardVector(cam:GetCameraRotation())
    local dest = {X=p.X+v.X*50000,Y=p.Y+v.Y*50000,Z=p.Z+v.Z*50000}
    local hit, color = {}, {R=0,G=0,B=0,A=0}
    assert(UE.GetKismetSystemLibrary():LineTraceSingle(session.pawn,p,dest,0,false,{},0,hit,true,color,color,0), 'Nothing hit')
    local handle = hit.HitObjectHandle
    return (UnrealVersion:IsBelow(5,4) and handle.Actor or handle.ReferenceObject):Get(), hit
end
local function spawn(t)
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
    local component = a:GetComponentByClass(StaticFindObject('/Script/Engine.StaticMeshComponent'))
    assert(valid(component) and valid(component.StaticMesh), 'Not a static mesh')
    local _, hit = trace()
    local t = snapshot(a,'mesh',path(component.StaticMesh))
    t[3],t[4],t[5] = hit.ImpactPoint.X,hit.ImpactPoint.Y,hit.ImpactPoint.Z
    local clone = spawn(t)
    session.edits[clone:GetAddress()] = {actor=clone,row=t}
    selectActor(clone)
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
    session.edits[key],session.selected = nil,nil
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
            elseif t[1] == 'mesh' then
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
    session.edits,session.start,session.selected = nextEdits,start,nil
    notice('Loaded: ' .. #rows)
end
local function fly()
    local m = session.pawn.CharacterMovement
    assert(valid(m), 'No character movement')
    if session.flight then
        m:SetMovementMode(session.flight.mode,session.flight.custom)
        session.pawn:SetActorEnableCollision(session.flight.collision)
        session.flight = nil
        notice('Flight off')
    else
        session.flight = {mode=m.MovementMode,custom=m.CustomMovementMode,collision=session.pawn:GetActorEnableCollision()}
        m:SetMovementMode(5,0)
        session.pawn:SetActorEnableCollision(false)
        notice('Flight on')
    end
end
local function toggle()
    local pc = UE.GetPlayerController()
    assert(valid(pc) and valid(pc.Pawn) and UE.GetKismetSystemLibrary():IsStandalone(pc), 'Single player only')
    local world = pc:GetWorld()
    if not session or not valid(session.world) or session.world:GetAddress() ~= world:GetAddress() then
        local map = path(world):match('^([^%.]+)')
        session = {world=world,map=map,file=dir .. map:match('[^/]+$') .. '.json',edits={}}
    end
    if session.flight and valid(session.pawn) then fly() end
    session.flight,session.pc,session.pawn = nil,pc,pc.Pawn
    session.enabled = not session.enabled
    notice(session.enabled and 'Editor ON | Ctrl+P pick | Ctrl+F fly' or 'Editor OFF')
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
    selectActor(assert(first,'No ' .. class))
end
local function bind(key,fn)
    RegisterKeyBind(key,{ModifierKey.CONTROL},function()
        ExecuteInGameThread(function()
            if fn ~= toggle and not (session and session.enabled and valid(session.world) and valid(session.pc)
                and here(session.pawn) and valid(session.pc.Pawn) and session.pc.Pawn:GetAddress() == session.pawn:GetAddress()
                and UE.GetKismetSystemLibrary():IsStandalone(session.pc)) then return end
            local ok,err = pcall(fn)
            if not ok then pcall(notice,tostring(err)) end
        end)
    end)
end
bind(Key.F6,toggle)
bind(Key.F,fly)
bind(Key.P,function() selectActor(trace()) end)
bind(Key.B,copy)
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
for key,delta in pairs({[Key.PAGE_UP]=100,[Key.PAGE_DOWN]=-100}) do
    bind(key,function()
        assert(session.flight,'Enable flight first')
        local t = snapshot(session.pawn,'start','player'); t[5]=t[5]+delta; apply(session.pawn,t)
    end)
end
for key,op in pairs({[Key.NUM_FOUR]={3,-25},[Key.NUM_SIX]={3,25},[Key.NUM_TWO]={4,-25},[Key.NUM_EIGHT]={4,25},
    [Key.NUM_ONE]={5,-25},[Key.NUM_SEVEN]={5,25},[Key.NUM_THREE]={7,-15},[Key.NUM_NINE]={7,15}}) do
    bind(key,function() edit(function(t) t[op[1]]=t[op[1]]+op[2] end) end)
end
for key,factor in pairs({[Key.NUM_ZERO]=1/1.1,[Key.NUM_FIVE]=1.1}) do
    bind(key,function() edit(function(t) for i=9,11 do t[i]=t[i]*factor end end) end)
end
