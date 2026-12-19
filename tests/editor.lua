local root = 'Mods/DumpsterMapEditor/scripts/'
local layout = dofile(root .. 'layout.lua')
local map = '/Game/Map_Test'
local row = {'mesh','/Game/Props/Wall.Wall',-1.25,0,1e-6,0,90,0,1,1,1}
local json = layout.encode(map,{row,row})
local rows = layout.decode(json,map)
assert(#rows == 2 and rows[1][3] == -1.25 and rows[2][5] == 1e-6)
assert(not pcall(layout.decode,json,'/Game/Other'))
assert(not pcall(layout.decode,json .. 'return true',map))
assert(not pcall(layout.decode,json:gsub('90','1e999'),map))
assert(not pcall(layout.decode,json:sub(1,-3),map))
assert(#layout.decode(layout.encode(map,{}),map) == 0)

local keys,objects = {},{}
local frame,input
function LoopInGameThreadAfterFrames(_,callback) frame=callback; return 1 end
function CancelDelayedAction() frame=nil end
function FName(name) return name end
function FText(text) return text end
Key = setmetatable({},{__index=function(_,k) return k end})
ModifierKey = {CONTROL=1}
function RegisterKeyBind(k,mods,fn) keys[k]=fn end
function ExecuteInGameThread(fn) fn() end
function StaticFindObject(id) return objects[id] end
function LoadAsset(id) return objects[id] end
local world,pc,solo = {},{},false
local function actor(a,id)
    objects[id]=a
    function a:GetFullName() return 'Actor ' .. id end
    function a:GetClass() return self.class or self end
    function a:GetComponentByClass() return self.StaticMesh or self.StaticMeshComponent end
    function a:GetFName() return {ToString=function() return id end} end
    function a:IsValid() return not self.dead end
    function a:IsA(name) return name == '/Script/Engine.Actor' end
    function a:GetWorld() return world end
    function a:GetAddress() return id end
    a.RootComponent = {Mobility=0,IsValid=a.IsValid,SetMobility=function(self,n) self.Mobility=n end}
    a.pos,a.rot,a.scale = {X=0,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0},{X=1,Y=1,Z=1}
    function a:K2_GetActorLocation() return self.pos end
    function a:K2_GetActorRotation() return self.rot end
    function a:GetActorScale3D() return self.scale end
    function a:SetActorScale3D(s) self.scale=s end
    function a:K2_SetActorLocationAndRotation(p,r) self.pos,self.rot=p,r; return true end
    return a
end
actor(world,map .. '.Map_Test'); actor(pc,'controller')
local pawn = actor({},'pawn'); pc.Pawn=pawn
local cameraClass = actor({},'/Script/Engine.CameraActor')
function pc:SetViewTargetWithBlend(target) self.target=target end
function pc:IsInputKeyDown(key) return input[key.KeyName]==true end
function pc:GetInputAnalogKeyState(key) return input[key.KeyName] or 0 end
function pawn:DisableInput() self.disabled=true end
function pawn:EnableInput() self.disabled=false end
local cage = actor({},map .. '.Map_Test:PersistentLevel.Cage')
world.GameState={CageReference=cage}
local exit = actor({},map .. '.Map_Test:PersistentLevel.Escape')
local panel = actor({},'panel')
local template = actor({},'/Game/UI/_MAIN/Analytics/UI_BenchmarkBlackout.UI_BenchmarkBlackout_C')
local outline = actor({},'/Game/Materials/mi_SelectionOutlineRed.mi_SelectionOutlineRed')
local overlay
local lib = actor({},'/Script/UMG.Default__WidgetBlueprintLibrary')
function lib:Create(_,class)
    if class ~= template then return end
    overlay = actor({},'editor')
    local fill = actor({},'fill')
    overlay.BlackoutFill = fill
    function fill:GetParent() return panel end
    function fill:SetVisibility(v) self.visibility=v end
    function overlay:SetVisibility(v) self.visibility=v end
    function overlay:AddToViewport() assert(fill.visibility==1 and self.visibility==3); self.shown=true end
    function overlay:IsInViewport() return self.shown end
    function overlay:RemoveFromParent() self.shown=false end
    return overlay
end
local labels={}
function StaticConstructObject()
    local text={IsValid=pawn.IsValid}
    function text:SetText(value) self.text=value end
    function text:RemoveFromParent() self.dead=true end
    function text:SetVisibility(v) self.visibility=v end
    function text:SetShadowOffset(v) self.offset=v end
    function text:SetShadowColorAndOpacity(v) self.shadow=v end
    return text
end
function panel:AddChildToCanvas(text)
    labels[#labels+1]=text
    return setmetatable({},{__index=function(_,k) return function(_,value) text[k]=value end end})
end
function FindAllOf(class)
    assert(class~='CanvasPanel','No HUD canvas in this level')
    return class=='Actor' and {cage,exit} or {cage}
end
local mesh = actor({},row[2])
function mesh:IsA(name) return name=='/Script/Engine.StaticMesh' end
local component = {StaticMesh=mesh,IsValid=mesh.IsValid}
function component:IsA(name) return name=='/Script/Engine.ActorComponent' or name=='/Script/Engine.StaticMeshComponent' or name=='/Script/Engine.MeshComponent' end
function component:SetOverlayMaterial(material) self.OverlayMaterial=material end
local source=cage
function component:GetOwner() return source end
local previous=actor({},'previous')
component.OverlayMaterial=previous
local itemClass=actor({},'/Game/BP/PhysicsItems/BP_PhysicsItem.BP_PhysicsItem_C')
local items={}
local gameplay={GetWorldDeltaSeconds=function() return 0.1 end}
local function item(id)
    local a=actor({},id)
    a.class=itemClass
    function a:GetActorBounds(_,origin,extent)
        origin.X,origin.Y,origin.Z=self.pos.X,self.pos.Y,self.pos.Z
        extent.X,extent.Y,extent.Z=4,5,6
    end
    function a:K2_DestroyActor() self.dead=true end
    return a
end
function gameplay:BeginDeferredActorSpawnFromClass(_,class)
    assert(class==itemClass)
    local a=item('item'..#items)
    items[#items+1]=a
    return a
end
function gameplay:FinishSpawningActor(a)
    assert(a.ItemDataID=='Food_Apple' and a.UseItemDataTable and not a.UseRandomItemDataID)
    a.StaticMesh=setmetatable({},{__index=component})
end
local clones = {}
function world:SpawnActor(class)
    if class==cameraClass then
        local camera=actor({},'camera')
        function camera:K2_DestroyActor() self.dead=true end
        return camera
    end
    local a = actor({},'clone' .. #clones)
    clones[#clones+1]=a
    a.StaticMeshComponent=a.RootComponent
    a.StaticMeshComponent.IsA=component.IsA
    a.StaticMeshComponent.SetOverlayMaterial=component.SetOverlayMaterial
    function a.StaticMeshComponent:SetStaticMesh(m) return m==mesh end
    function a.StaticMeshComponent:SetCollisionEnabled(n) self.collision=n end
    function a:K2_DestroyActor() self.dead=true end
    return a
end
pc.PlayerCameraManager={GetCameraLocation=function() return pawn.pos end,GetCameraRotation=function() return pawn.rot end}
UnrealVersion={IsBelow=function() return false end}
local function trace(_,_,_,_,_,_,_,_,hit)
    hit.HitObjectHandle={ReferenceObject={Get=function() return component end}}
    hit.ImpactPoint={X=50,Y=10,Z=0}
    hit.ImpactNormal={X=0,Y=0,Z=1}
    return true
end
package.loaded.UEHelpers={GetPlayerController=function() return pc end,
    GetGameplayStatics=function() return gameplay end,
    GetKismetMathLibrary=function() return {GetForwardVector=function() return {X=1,Y=0,Z=0} end} end,
    GetKismetSystemLibrary=function() return {IsStandalone=function() return solo end,LineTraceSingle=trace} end}
local file = root .. 'Map_Test.json'
local probe = io.open(file,'rb'); assert(not probe,'Existing test layout')
dofile(root .. 'main.lua')
keys.F6(); keys.K(); keys.NUM_SIX(); assert(cage.pos.X==0)
solo=true; keys.F6(); keys.F()
local camera = pc.target
input={W=true}; frame()
assert(camera.pos.X==65 and pawn.disabled)
assert(labels[1].text=='+' and labels[1].SetAnchors.Minimum.X==0.5 and labels[1].SetAnchors.Minimum.Y==0.5)
assert(labels[2].text=='瞄准：'..row[2]..'\n选中：-')
input={S=true}; frame()
input={A=true}; frame(); assert(camera.pos.Y==-65)
input={D=true}; frame(); assert(camera.pos.X==0 and camera.pos.Y==0)
input={SpaceBar=true,MouseX=100,MouseY=-100}; frame()
assert(camera.pos.Z==65 and camera.rot.Yaw==15 and camera.rot.Pitch==-15)
input={LeftControl=true}; frame(); keys.C(); frame(); frame()
assert(camera.pos.Z==65 and labels[2].text=='瞄准：'..row[2]..'\n选中：'..row[2])
assert(component.OverlayMaterial==outline and overlay.shown)
input={RightControl=true}; frame(); frame(); assert(camera.pos.Z==65)
input={LeftAlt=true}; frame(); assert(camera.pos.Z==65)
input={RightAlt=true}; frame(); assert(camera.pos.Z==65)
input={Z=true}; frame()
assert(camera.pos.Z==0 and pawn.pos.Z==0 and pawn.pos.X==0)
keys.F6(); assert(camera.dead and pc.target==pawn and not pawn.disabled)
assert(not frame and not overlay.shown and component.OverlayMaterial==previous)
keys.F6(); keys.F(); keys.F(); assert(pc.target==pawn)
pawn.pos.Z=100; keys.H(); keys.F6()
keys.F6(); keys.K(); keys.NUM_SIX(); keys.NUM_NINE(); keys.NUM_FIVE()
assert(cage.pos.X==25 and cage.rot.Yaw==15 and cage.scale.X==1.1)
keys.C(); keys.NUM_SIX(); assert(cage.pos.X==50); keys.NUM_FOUR()
keys.V(); assert(clones[1].pos.X==50 and clones[1].RootComponent.collision==3)
keys.BACKSPACE(); assert(clones[1].dead)
keys.C(); keys.V()
source=item('apple')
source.ItemDataID={ToString=function() return 'Food_Apple' end}
keys.C(); keys.V()
assert(items[1].pos.Z==8 and items[1].StaticMesh.OverlayMaterial==outline and component.OverlayMaterial==previous)
keys.V(); assert(items[2].ItemDataID=='Food_Apple')
keys.X(); frame()
assert(labels[#labels].text:find('选中：'..exit:GetAddress(),1,true))
keys.NUM_SEVEN(); assert(exit.pos.Z==25)
keys.F5(); keys.BACKSPACE(); keys.K(); keys.BACKSPACE()
assert(exit.pos.Z==0 and cage.pos.X==0 and cage.RootComponent.Mobility==0)
pawn.pos.Z=0; keys.F9(); keys.F9()
assert(cage.pos.X==25 and exit.pos.Z==25 and pawn.pos.Z==100)
assert(clones[2].dead and clones[3].dead and not clones[4].dead)
assert(items[1].dead and items[2].dead and items[3].dead and items[4].dead)
assert(not items[5].dead and items[6].ItemDataID=='Food_Apple' and items[6].pos.Z==8)
keys.K(); keys.BACKSPACE(); assert(cage.pos.X==0)
assert(os.remove(file))
print('Editor regression passed')
