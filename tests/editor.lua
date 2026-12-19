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
pawn.CharacterMovement = {MovementMode=1,CustomMovementMode=0,IsValid=function() return true end,
    SetMovementMode=function(self,n) self.MovementMode=n end}
pawn.collision=true
function pawn:GetActorEnableCollision() return self.collision end
function pawn:SetActorEnableCollision(b) self.collision=b end
local cage = actor({},map .. '.Map_Test:PersistentLevel.Cage')
world.GameState={CageReference=cage}
local exit = actor({},map .. '.Map_Test:PersistentLevel.Escape')
function FindAllOf(class) return class=='Actor' and {cage,exit} or {cage} end
local mesh = actor({},row[2])
function mesh:IsA(name) return name=='/Script/Engine.StaticMesh' end
local component = {StaticMesh=mesh,IsValid=mesh.IsValid}
function cage:GetComponentByClass() return component end
local clones = {}
function world:SpawnActor()
    local a = actor({},'clone' .. #clones)
    clones[#clones+1]=a
    a.StaticMeshComponent=a.RootComponent
    function a.StaticMeshComponent:SetStaticMesh(m) return m==mesh end
    function a.StaticMeshComponent:SetCollisionEnabled(n) self.collision=n end
    function a:K2_DestroyActor() self.dead=true end
    return a
end
pc.PlayerCameraManager={GetCameraLocation=function() return pawn.pos end,GetCameraRotation=function() return pawn.rot end}
UnrealVersion={IsBelow=function() return false end}
local function trace(_,_,_,_,_,_,_,_,hit)
    hit.HitObjectHandle={ReferenceObject={Get=function() return cage end}}
    hit.ImpactPoint={X=50,Y=10,Z=0}
    return true
end
package.loaded.UEHelpers={GetPlayerController=function() return pc end,
    GetKismetMathLibrary=function() return {GetForwardVector=function() return {X=1,Y=0,Z=0} end} end,
    GetKismetSystemLibrary=function() return {IsStandalone=function() return solo end,LineTraceSingle=trace} end}
local file = root .. 'Map_Test.json'
local probe = io.open(file,'rb'); assert(not probe,'Existing test layout')
dofile(root .. 'main.lua')
keys.F6(); keys.K(); keys.NUM_SIX(); assert(cage.pos.X==0)
solo=true; keys.F6(); keys.F(); keys.PAGE_UP(); keys.H()
assert(not pawn.collision and pawn.pos.Z==100 and pawn.CharacterMovement.MovementMode==5)
keys.F6(); assert(pawn.collision and pawn.CharacterMovement.MovementMode==1)
keys.F6(); keys.K(); keys.NUM_SIX(); keys.NUM_NINE(); keys.NUM_FIVE()
assert(cage.pos.X==25 and cage.rot.Yaw==15 and cage.scale.X==1.1)
keys.P(); keys.B(); assert(clones[1].pos.X==50 and clones[1].RootComponent.collision==3)
keys.BACKSPACE(); assert(clones[1].dead)
keys.P(); keys.B()
keys.X(); keys.NUM_SEVEN(); assert(exit.pos.Z==25)
keys.F5(); keys.BACKSPACE(); keys.K(); keys.BACKSPACE()
assert(exit.pos.Z==0 and cage.pos.X==0 and cage.RootComponent.Mobility==0)
pawn.pos.Z=0; keys.F9(); keys.F9()
assert(cage.pos.X==25 and exit.pos.Z==25 and pawn.pos.Z==100)
assert(clones[2].dead and clones[3].dead and not clones[4].dead)
keys.K(); keys.BACKSPACE(); assert(cage.pos.X==0)
assert(os.remove(file))
print('Editor regression passed')
