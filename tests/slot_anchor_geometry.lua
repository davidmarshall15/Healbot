local function read(path)
    local f=assert(io.open(path,'rb')); local s=f:read('*a'); f:close()
    return s:gsub('\r\n','\n'):gsub('^\239\187\191','')
end
local prefix=assert(read('tests/native_buff_casters.lua'):match('^(.-)\nlocal function admits%('))
prefix=prefix:gsub('        function f:AddAuraGroup',[[
        function f:AddAuraSlot(key,filter,options)
            options.maxFrameCount=1
            return self:AddAuraGroup(key,filter,options)
        end
        function f:AddAuraGroup]],1)
local fixture=assert(loadstring(prefix..'\nreturn fixture'))()
local function offset(point,w,h)
    return (point:find('LEFT') and -w/2 or point:find('RIGHT') and w/2 or 0),
        (point:find('BOTTOM') and -h/2 or point:find('TOP') and h/2 or 0)
end
for _,source in ipairs({'name','bar','button'}) do
    local d=fixture('PRIEST',4); local e=d.env
    e.HealBot_Forever_GetDebuffTypes=function() return {},'' end
    e.HealBot_Forever_WatchesWeakenedSoul=function() return true end
    e.HealBot_Timers_Set=function() end
    d.globals.CombatAurasNativeWeakenedSoul=true
    d.globals.CombatAurasSize=18
    local b=d.button()
    b.gref.icon[1]:SetSize(13,13)
    b.gref.icon[51]:SetSize(22,22)
    b.gref.icon[51]:SetPoint('BOTTOMLEFT',b,'BOTTOMLEFT',3,-4)
    local relative=b.gref.Bar
    if source=='name' then
        b.gref.txt.text={}
        relative=b.gref.txt.text
    elseif source=='button' then
        b.gref.Bar=nil
        relative=b
        d.globals.CombatAurasMatchSkinSize=false
    end
    d.hook('HealBot_Skins_ResetSkin','bar',b)
    local container
    for _,f in ipairs(d.frames) do if f.groups.hbcaweakenedSoul then container=f end end
    assert(container,'slot was not constructed')
    local anchor=container.point
    assert(anchor[1]=='BOTTOM' and anchor[2]==relative and anchor[3]=='TOP' and anchor[4]==0 and anchor[5]==1,
        source..': slot did not follow the intended anchor')
    local icon=container.groups.hbcaweakenedSoul.icon
    local cw,ch=icon:GetWidth(),icon:GetHeight()
    local expectedSize=source=='button' and 18 or 13
    assert(cw==expectedSize and ch==expectedSize,source..': wrong icon size')
    -- The name/bar/button top is fixed at an arbitrary world position.
    local anchorX,anchorY=503+anchor[4],227+anchor[5]
    local expectedX,expectedY=503,228+ch/2
    for _,size in ipairs({0,1,16,40}) do
        -- Native flow can resize a slot-only container independently of icons.
        container:SetSize(size,size)
        local ax,ay=offset(container.point[1],size,size)
        local centerX,centerY=anchorX-ax,anchorY-ay
        local rx,ry=offset(icon.point[3],size,size)
        local ix,iy=offset(icon.point[1],cw,ch)
        local actualX=centerX+rx+(icon.point[4] or 0)-ix
        local actualY=centerY+ry+(icon.point[5] or 0)-iy
        assert(actualX==expectedX and actualY==expectedY,source..': native container resize moved the icon')
    end
end
print('PASS: Weakened Soul name/bar/button anchors, buff/manual sizes, and stable icon geometry through native container layouts')
