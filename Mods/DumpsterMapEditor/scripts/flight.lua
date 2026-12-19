local flight = {}
local keys = {}
for _,name in ipairs({'W','A','S','D','SpaceBar','LeftAlt','RightAlt','MouseX','MouseY'}) do
    keys[name] = {KeyName=FName(name)}
end

local function pressed(pc,key)
    return pc:IsInputKeyDown(keys[key]) and 1 or 0
end

function flight.update(s,dt)
    local pc,camera = s.pc,s.flight
    local up = pressed(pc,'SpaceBar')-math.max(pressed(pc,'LeftAlt'),pressed(pc,'RightAlt'))
    local forward = pressed(pc,'W')-pressed(pc,'S')
    local right = pressed(pc,'D')-pressed(pc,'A')
    local dx = pc:GetInputAnalogKeyState(keys.MouseX)
    local dy = pc:GetInputAnalogKeyState(keys.MouseY)
    if forward==0 and right==0 and up==0 and dx==0 and dy==0 then return end
    local p,r = camera:K2_GetActorLocation(),camera:K2_GetActorRotation()
    local yaw = r.Yaw + dx*0.15
    local pitch = math.max(-89,math.min(89,r.Pitch+dy*0.15))
    local angle = math.rad(yaw)
    local c,sn = math.cos(angle),math.sin(angle)
    local step = 650*dt/math.sqrt(math.max(1,forward^2+right^2+up^2))
    local dest = {X=p.X+step*(c*forward-sn*right),Y=p.Y+step*(sn*forward+c*right),Z=p.Z+step*up}
    assert(camera:K2_SetActorLocationAndRotation(dest,{Pitch=pitch,Yaw=yaw,Roll=0},false,{},true),'Camera move rejected')
end
return flight
