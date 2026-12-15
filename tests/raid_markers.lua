-- Replay RAID_TARGET_UPDATE through the real selector, media and icon code.
-- Only the mock client can interpret the opaque indices below.
local function read(path)
    local file=assert(io.open(path,"rb"))
    local data=file:read("*a")
    file:close()
    return data
end
local function source(path) return (read("HealBot/"..path..".lua"):gsub("\r\n","\n")) end
local function func(src,name) return (assert(src:match("(function "..name.."%b().-\nend)"),name)) end
local aura,media,skins=source("Healbot_Aura"),source("Libs/LibMedia/HealBot_Media"),source("HealBot_Skins")
local code=table.concat({
    "local HealBot_UnitExtraIcons,targetTextures,targetSheets,currentSet={},{},{},{}",
    "local frameScale,bheight,iAnchors,ceil=1,40,{},math.ceil",
    func(skins,"HealBot_Skins_setIconAnchors"),func(skins,"PositionRaidTarget"),
    func(media,"HealBot_Media_setTargetIcons"),func(media,"HealBot_Media_retTargetIcon"),
    func(media,"HealBot_Media_retTargetSheet"),
    func(aura,"HealBot_Aura_InitUnitExtraIcons"),func(aura,"HealBot_Aura_UpdateExtraIcon"),
    func(aura,"HealBot_Aura_RemoveIcon"),func(aura,"HealBot_Aura_AddExtraIcon"),
    func(aura,"HealBot_Update_AllExtraIcons"),
    assert(aura:match("(local hbAuraWatchRaidTarget=.-)\nlocal cuPrevTexture")),
    assert(source("HealBot"):match("(local hbRaidTargetIconsChecked=.-)\nfunction HealBot_getDefaultSkin")),
    func(source("HealBot_Events"),"HealBot_Events_RaidTargetAll"),
    func(source("HealBot_Update"),"HealBot_Update_RaidTarget"),
},"\n")

-- Decode the packed artwork independently, in top-down display order.
local function decode(path,size)
    local data=read(path)
    local function word(i) return data:byte(i)+256*data:byte(i+1) end
    assert(data:byte(3)==10 and word(13)==size and word(15)==size and data:byte(17)==32 and data:byte(18)==8,path)
    local rows,pos={},19
    for y=size,1,-1 do
        local row=""
        while #row<size*4 do
            local tag=data:byte(pos)
            local count=tag%128+1
            local bytes=tag<128 and count*4 or 4
            local pixels=data:sub(pos+1,pos+bytes)
            row=row..(tag<128 and pixels or pixels:rep(count))
            pos=pos+bytes+1
        end
        assert(#row==size*4,path)
        rows[y]=row
    end
    return rows
end
local names={"Star","Circle","Diamond","Triangle","Moon","Square","Cross","Skull"}
local sheets={}
for set=1,3 do
    local dir="HealBot/Images/target/"..set.."/"
    local original={}
    for id,name in ipairs(names) do original[id]=decode(dir..name..".tga",64) end
    for sheet=0,8 do
        local file="Markers"..sheet..".tga"
        local rows=decode(dir..file,256)
        local prefix="Interface\\Addons\\HealBot\\Images\\target\\"..set.."\\"
        local cells={}
        sheets[prefix..file]=cells
        for id=1,16 do
            local x,y=(id-1)%4*256,math.floor((id-1)/4)*64
            local art=(sheet==0 or sheet==id) and original[id]
            for line=1,64 do
                local expected=art and art[line] or string.rep("\0",256)
                assert(rows[y+line]:sub(x+1,x+256)==expected,dir..file.." bad cell "..id)
            end
            if art then cells[id]=prefix..names[id]..".tga" end
        end
    end
end

local combat,style,zoom,always=false,1,.05,false
local marks,filters,opaque,absent={},{[1]={},[2]={}},{},{}
local function secret(id)
    local value={}
    opaque[value]=id
    return value
end
local created,reject=0,false
local function region()
    local r={visible=true,alpha=1}
    function r:Show() self.visible=true end
    function r:Hide() self.visible=false end
    function r:GetParent() return self.parent end
    function r:SetAllPoints(anchor) self.anchor=anchor end
    function r:ClearAllPoints() self.point=nil end
    function r:SetPoint(point,relative,other,x,y) self.point,self.relative,self.x=point,relative,x end
    function r:SetSize(w,h) assert(w==h); self.size=w end
    function r:GetWidth() return self.size or 18 end
    function r:SetClipsChildren(flag) self.clipping=flag end
    function r:SetAlpha(a) self.alpha=a end
    function r:SetTexCoord(l,r,t,b) self.zoom=l; assert(l==t and r==b and r==1-l) end
    function r:SetTexture(path) self.asset=path; return true end
    function r:SetSpriteSheetCell(value,rows,cols)
        assert(sheets[self.asset] and rows==4 and cols==4)
        if opaque[value] then
            if reject or opaque[value]==absent then error("client rejected cell") end
            if opaque[value]==0 then return end -- a no-op must not keep the previous mark
            self.cell=opaque[value]
        else
            self.cell=value
        end
    end
    return r
end
local function noop() end
local positions={TARGETONBAR=1,TARGETANCHOR=1,TARGETHOFFSET=0,TARGETVOFFSET=0,TARGETSCALE=.5,
                 CLASSONBAR=1,CLASSANCHOR=1,CLASSHOFFSET=1,CLASSVOFFSET=0,CLASSSCALE=.53}
local e=setmetatable({
    HEALBOT_FOREVER=true,HEALBOT_MIDNIGHT=true,HealBot_Unit_Status={RESERVED=99},HealBot_Update_luVars={},hb_lVars={},
    HealBot_Unit_Button={},HealBot_Private_Button={},HealBot_Extra_Button={},HealBot_Enemy_Button={},
    HealBot_UnitTarget_Button={},HealBot_PrivateTarget_Button={},HealBot_Pet_Button={},HealBot_Vehicle_Button={},
    HealBot_IconTarget_UpdateIcons=noop,HealBot_Timers_Set=noop,
    HealBot_issecretvalue=function(v) return opaque[v]~=nil end,
    GetRaidTargetIndex=function(unit) assert(unit~="missing"); return marks[unit] end,
    UnitExists=function(unit) return unit~="missing" end,
    InCombatLockdown=function() return combat end,
    hbv_Skins_GetVar=function() return style end,
    hbv_Skins_GetFrameVar=function(_,key) if key=="TARGETZOOM" then return zoom end; return positions[key] or .9 end,
    hbv_Skins_GetFrameBoolean=function(_,key,f)
        if key=="TARGETEN" then return always end
        return not filters[f] or filters[f][key]~=false
    end,
    HealBot_Action_BarColourAlpha=function(_,a) return a end,
    CreateFrame=function(_,_,parent)
        created=created+1
        assert(not combat)
        local f=region()
        f.EnableMouse=noop
        f.CreateTexture=region
        parent.layer=f
        return f
    end,
},{__index=_G})
setfenv(assert(loadstring(code)),e)()
local function button(id,unit)
    local anchor=region()
    anchor.alpha,anchor.parent=0,{}
    local b={id=id,unit=unit,frame=id,framecol=id,gref={icon={[92]=anchor}},
             status={current=1,alpha=.4},icon={extra={targeticon=0}}}
    e.HealBot_Aura_InitUnitExtraIcons(id)
    e.HealBot_Unit_Button[unit]=b
    return b
end
local player,party=button(1,"player"),button(2,"party1")
local function position(expected)
    e.PositionRaidTarget(player)
    local icon=player.gref.icon[92]
    assert(icon.point==expected and icon.x==positions.TARGETHOFFSET and icon.size==18)
end
position("RIGHT") -- role and marker would overlap on Blizzard Forever Raid 10
positions.TARGETHOFFSET=4; position("LEFT")
positions.TARGETHOFFSET=0; positions.CLASSANCHOR=3; position("LEFT")
positions.CLASSANCHOR=1; position("RIGHT")
local function check(b,expected)
    local anchor=b.gref.icon[92]
    local layer=anchor.parent.layer
    local asset=anchor.alpha>0 and anchor.asset or nil
    if layer and layer.visible then
        assert(layer.anchor==anchor and anchor.alpha==0 and b.icon.extra.targeticon==0)
        assert(layer.alpha==(always and .9 or b.status.alpha))
        assert(layer.clipping and layer.art.point=="CENTER" and layer.art.relative==layer)
        assert(math.abs(layer.art.size*(1-2*zoom)-anchor:GetWidth())<.0001)
        local draws=0
        for _,icon in ipairs(layer.icons) do
            if icon.visible then
                draws=draws+1
                local selected=sheets[icon.asset][icon.cell]
                if selected then
                    assert(not asset and icon.anchor==layer.art,"overlapping marker images")
                    asset=selected
                end
            end
        end
        if not filters[b.frame] or next(filters[b.frame])==nil then assert(draws==1) end
    end
    local wanted=expected and ("Interface\\Addons\\HealBot\\Images\\target\\"..style.."\\"..names[expected]..".tga")
    assert(asset==wanted,b.unit.." expected "..tostring(wanted)..", got "..tostring(asset))
end
local refresh=e.HealBot_Events_RaidTargetAll
e.HealBot_setRaidTargetChecked()
e.HealBot_Media_setTargetIcons()
refresh()
for set=1,3 do
    style=set
    e.HealBot_Media_setTargetIcons()
    for _,locked in ipairs({false,true}) do
        combat=locked
        for i=1,8 do
            marks.player,marks.party1=secret(i),secret(9-i)
            refresh(); check(player,i); check(party,9-i)
            marks.player=i
            refresh(); check(player,i); assert(player.icon.extra.targeticon==i)
        end
    end
end
filters[1].SKULL=false
e.HealBot_setRaidTargetChecked()
marks.player,marks.party1=secret(8),secret(8)
refresh(); check(player); check(party,8)
marks.player=8
refresh(); check(player)
for i=1,8 do
    filters[1]={[names[i]:upper()]=false}
    e.HealBot_setRaidTargetChecked()
    for id=1,8 do
        marks.player=secret(id)
        refresh(); check(player,id~=i and id or nil)
    end
end
filters[1]={}
e.HealBot_setRaidTargetChecked()
refresh(); check(player,8)
marks.player=secret(2)
refresh(); check(player,2)
always=true
e.HealBot_Update_AllExtraIcons(player,92); check(player,2)
zoom=.2
e.HealBot_Aura_PrepareRaidTarget(player,zoom); check(player,2)
e.HealBot_Aura_PrepareRaidTarget(party,zoom)
reject=true
refresh(); check(player); check(party)
reject=false
refresh(); check(player,2); check(party,8)
marks.player,marks.party1=secret(0),secret(absent)
refresh(); check(player); check(party)
marks.player,marks.party1=secret(3),nil
refresh(); check(player,3); check(party)
e.HealBot_Update_RaidTarget(); check(player)
refresh(); check(player,3)
player.unit="missing"
refresh(); check(player)
player.unit="player"
refresh(); check(player,3)
player.status.current=99
refresh(); check(player)
assert(created==4,"reallocated marker layers")
player.status.current=1
refresh(); check(player,3)
e.HealBot_Aura_RemoveIcon(player,92); check(player)
refresh(); check(player,3)
filters[1].SHOW=false
refresh(); check(player)
filters[1].SHOW=true
local late=button(3,"raid3")
marks.raid3=secret(7)
refresh(); check(late); assert(created==4,"created a layer during lockdown")
combat=false
refresh(); check(late,7); assert(created==6)
marks.raid3=nil
refresh(); check(late)
e.HEALBOT_MIDNIGHT=false
local classic=button(4,"raid4")
marks.raid4=4
refresh(); check(classic,4); assert(created==6)
print("PASS: 432 actual sprite cells, all raid marks, three skins, role placement, filters and cleanup")
