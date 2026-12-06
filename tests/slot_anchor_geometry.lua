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
do
    local d=fixture('PRIEST',4)
    local e,g=d.env,d.globals
    e.HealBot_Forever_GetDebuffTypes=function() return {},'' end
    e.HealBot_Forever_WatchesWeakenedSoul=function() return true end
    e.HealBot_Timers_Set=function() end
    g.CustomDebuffsIconSet={[6788]=1}
    g.CombatAurasDebuffs=1
    d.names[6788]='Weakened Soul'
    local b=d.button()
    b.gref.txt.text={}
    b.gref.Top={GetFrameLevel=function() return 35 end}
    b.gref.icon[51]:SetSize(22,22)
    b.gref.icon[51]:SetPoint('BOTTOMLEFT',b,'BOTTOMLEFT',3,-4)
    b.gref.icon[57]:SetSize(19,19)
    b.gref.icon[57]:SetPoint('TOPRIGHT',b.gref.Bar,'BOTTOMRIGHT',-5,8)
    local function slot()
        for i=#d.frames,1,-1 do
            if d.frames[i].groups.hbcaweakenedSoul then return d.frames[i] end
        end
    end
    local slash=e.SlashCmdList.HBCOMBATAURAS
    slash('ws native')
    local above=assert(slot())
    assert(above.point[2]==b.gref.txt.text and g.CombatAurasWeakenedSoulPosition=='name')

    d.combat(true)
    local frames=#d.frames
    slash('ws pos debuff')
    assert(g.CombatAurasWeakenedSoulPosition=='debuff' and #d.frames==frames and slot()==above,
        'the combat change must save without moving or rebuilding the native slot')
    d.combat(false)
    local main=assert(slot())
    assert(main~=above and not above.enabled)
    assert(main.point[1]=='BOTTOMLEFT' and main.point[2]==b and main.point[3]=='BOTTOMLEFT')
    assert(main.point[4]==3 and main.point[5]==-4,
        'the native slot should use the first skin position')
    assert(main.groups.hbcaweakenedSoul.icon:GetWidth()==22)
    assert(main.level==36,'native aura must be above the unit text frame')
    assert(not main.shown,'out of combat the legacy icon should own the display')
    local offset,first=e.HealBot_Forever_GetWeakenedSoulDebuffSlots(b,1)
    assert(offset==0 and first,'the legacy icon should be pinned to the same first slot')
    d.combat(true)
    assert(main.shown and e.HealBot_Forever_GetWeakenedSoulDebuffSlots(b,1)==1,
        'ordinary debuffs must leave the first slot open when the native icon owns it')
    d.combat(false)

    g.CustomDebuffsIconSet={[6788]=nil,['Weakened Soul']=2}
    d.hook('HealBot_Aura_ConfigDebuffs')
    local custom=assert(slot())
    assert(custom.point[1]=='TOPRIGHT' and custom.point[2]==b.gref.Bar and custom.point[3]=='BOTTOMRIGHT')
    assert(custom.point[4]==-5 and custom.point[5]==8 and custom.groups.hbcaweakenedSoul.icon:GetWidth()==19,
        'the native slot should use the assigned set when it has its own anchor')

    g.CustomDebuffsIconSet[99]=2
    d.skin.double=true
    d.hook('HealBot_Aura_ConfigDebuffs')
    local double=assert(slot())
    assert(double.point[4]==-5 and double.point[5]==8,
        'double rows should keep the Weakened Soul icon at their first anchor')
    assert(double.groups.hbcaweakenedSoul.icon.point[1]==double.point[1])
    assert(e.HealBot_Forever_GetWeakenedSoulDebuffSlots(b,2,true)==2,
        'a double row needs to leave both positions in the first column open')

    d.skin.double=false
    b.gref.icon[57]:SetPoint('BOTTOMLEFT',b,'BOTTOMLEFT',3,-4)
    b.gref.icon[59]:SetPoint('BOTTOMLEFT',b,'BOTTOMLEFT',3,-4)
    b.gref.icon[59]:SetSize(26,26)
    g.CustomDebuffsIconSet[99]=3
    d.hook('HealBot_Skins_ResetSkin','bar',b)
    local shared=assert(slot())
    assert(shared.point[4]==3 and shared.groups.hbcaweakenedSoul.icon:GetWidth()==19,
        'sharing an anchor must not move the Weakened Soul icon')
    assert(e.HealBot_Forever_GetWeakenedSoulDebuffSlots(b,1,true)==1
        and e.HealBot_Forever_GetWeakenedSoulDebuffSlots(b,3,true)==1,
        'other debuff sets at the same anchor must leave the first slot open')

    slash('ws pos invalid')
    assert(slot()==shared and g.CombatAurasWeakenedSoulPosition=='debuff')
    assert(e.HealBot_Forever_SetWeakenedSoulPosition('name'))
    assert(slot()~=shared and slot().point[2]==b.gref.txt.text)
end
for _,double in ipairs({false,true}) do
    local d=fixture('DRUID',4)
    local e,g=d.env,d.globals
    e.HealBot_Forever_GetDebuffTypes=function() return {Magic=true},'Magic' end
    e.HealBot_Forever_WatchesWeakenedSoul=function() return true end
    e.HealBot_Timers_Set=function() end
    e.HealBot_DebuffSlowUpdate=function() end
    local get=e.hbv_Skins_GetIconVar
    e.hbv_Skins_GetIconVar=function(key,frame,set)
        if key=='MAXDICONS' and set==1 then return 4 end
        return get(key,frame,set)
    end
    g.CombatAurasNativeWeakenedSoul=true
    g.CombatAurasWeakenedSoulPosition='debuff'
    g.CombatAurasDebuffs=4
    d.skin.double=double
    local b=d.button()
    b.gref.icon[51]:SetSize(22,22)
    b.gref.icon[51]:SetPoint('BOTTOMLEFT',b,'BOTTOMLEFT',3,-4)
    d.hook('HealBot_Skins_ResetSkin','bar',b)
    local shifted,slot
    for _,f in ipairs(d.frames) do
        if f.groups.hbcadb and f.point[4]==3+(22+1) then shifted=f end
        if f.groups.hbcaweakenedSoul then slot=f end
    end
    local reserved=double and 2 or 1
    assert(shifted and slot and shifted.groups.hbcadb.options.maxFrameCount==4-reserved)
    assert(not shifted.shown and not slot.shown)
    d.combat(true)
    assert(shifted.shown and slot.shown and slot.point[4]==3)
    b.aura={debuff={scanUnit=b.unit,scanCombat=true}}
    local offset,available=e.HealBot_CombatAuras_GetMixedDebuffSlots(b,4,1,reserved)
    assert(offset==3 and available==1 and shifted.groups.hbcadb.options.maxFrameCount==3-reserved)
    b.icon={debuff={weakenedSoulSet=1,count={1,0,0}}}
    b.aura.debuff.publicShield=true
    d.hook('HealBot_Aura_CheckUnitDebuffs',b)
    assert(shifted.shown and not slot.shown,'readable Weakened Soul must keep the protected row shifted')
end
print('PASS: Weakened Soul name/bar/button anchors, buff/manual sizes, skin placement and collision spacing, deferred switching, and stable container geometry')
