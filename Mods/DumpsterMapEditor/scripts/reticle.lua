local hud = {}
local TEMPLATE = '/Game/UI/_MAIN/Analytics/UI_BenchmarkBlackout.UI_BenchmarkBlackout_C'
local OUTLINE = '/Game/Materials/mi_SelectionOutlineRed.mi_SelectionOutlineRed'
local function valid(o) return o and o:IsValid() end
local function asset(path)
    local obj = StaticFindObject(path)
    if not valid(obj) then obj = LoadAsset(path) end
    assert(valid(obj),'Missing asset: '..path)
    return obj
end
local function label(panel,x,y,center)
    local text = StaticConstructObject(StaticFindObject('/Script/UMG.TextBlock'),panel)
    assert(valid(text),'Cannot create editor label')
    text:SetVisibility(3)
    text:SetShadowOffset({X=1,Y=1})
    text:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1})
    local slot = panel:AddChildToCanvas(text)
    local middle = {X=0.5,Y=0.5}
    slot:SetAnchors({Minimum=middle,Maximum=middle})
    slot:SetAlignment(center and middle or {X=0,Y=0})
    slot:SetAutoSize(true)
    slot:SetPosition({X=x,Y=y})
    slot:SetZOrder(9999)
    return text
end
local function create(s)
    -- Only BlackoutFill is a bound variable; its parent is the full-screen canvas.
    -- Hide the fill before attaching our own instance to the viewport.
    local lib = StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
    local widget = lib:Create(s.pc,asset(TEMPLATE),s.pc)
    assert(valid(widget) and valid(widget.BlackoutFill),'Missing editor widget')
    local panel = widget.BlackoutFill:GetParent()
    assert(valid(panel),'Missing editor canvas')
    widget.BlackoutFill:SetVisibility(1)
    widget:SetVisibility(3)
    local cross = label(panel,0,0,true)
    cross:SetText(FText('+'))
    s.caption = label(panel,18,12,false)
    widget:AddToViewport(1000)
    s.widget,s.lastText = widget,nil
end
local function restore(s)
    if valid(s.highlight) then
        local current = s.highlight.OverlayMaterial
        if valid(current) and current:GetAddress()==s.outline:GetAddress() then
            s.highlight:SetOverlayMaterial(valid(s.previous) and s.previous or nil)
        end
    end
    s.highlight,s.previous,s.outline = nil,nil,nil
end
local function highlight(s)
    restore(s)
    if not valid(s.selected) then return end
    local mesh = s.component
    if not valid(mesh) or not mesh:IsA('/Script/Engine.MeshComponent') then
        mesh = s.selected:GetComponentByClass(StaticFindObject('/Script/Engine.MeshComponent'))
    end
    if not valid(mesh) then return end
    local material = asset(OUTLINE)
    local previous = mesh.OverlayMaterial
    mesh:SetOverlayMaterial(material)
    s.highlight,s.previous,s.outline = mesh,previous,material
end
function hud.selection(s)
    local ok,err = pcall(highlight,s)
    if not ok then print('[DumpsterMapEditor] Highlight: '..tostring(err)..'\n') end
end
function hud.clear(s)
    if valid(s.widget) then s.widget:RemoveFromParent() end
    s.widget,s.caption,s.lastText = nil,nil,nil
    restore(s)
end
local function name(actor,component)
    if not valid(actor) then return '-' end
    if valid(component) and component:IsA('/Script/Engine.StaticMeshComponent') and valid(component.StaticMesh) then
        return component.StaticMesh:GetFName():ToString()
    end
    return actor:GetFName():ToString()
end
function hud.update(s,trace)
    if not valid(s.widget) or not s.widget:IsInViewport() then create(s) end
    local actor,_,component = trace(true)
    local text = '瞄准：' .. name(actor,component) .. '\n选中：' .. name(s.selected,s.component)
    if text ~= s.lastText then
        s.caption:SetText(FText(text))
        s.lastText = text
    end
end
return hud
