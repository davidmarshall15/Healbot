-- Native rows must use the configured size even before ordinary textures have
-- caught up with a skin edit, or when an empty raid slot borrows their layout.
local function read(path)
    local f=assert(io.open(path,'rb')); local s=f:read('*a'); f:close()
    return s:gsub('\r\n','\n'):gsub('^\239\187\191','')
end
local prefix=assert(read('tests/native_buff_casters.lua'):match('^(.-)\nlocal function admits%('))
local fixture=assert(loadstring(prefix..'\nreturn fixture'))()
local d=fixture('PRIEST',4)
local e=d.env
local height,scale=40,1.25
local sizes={BSCALE={.7,.8,.9},DSCALE={.5,.6,.7}}
local doubles={BUFFDOUBLE={false,true,false},DEBUFFDOUBLE={false,false,true}}
local oldVar=e.hbv_Skins_GetIconVar
e.hbv_Skins_GetIconVar=function(key,frame,set)
    if sizes[key] then return sizes[key][set] end
    return oldVar(key,frame,set)
end
e.hbv_Skins_GetIconBoolean=function(key,_,set) return doubles[key] and doubles[key][set] or false end
e.hbv_Skins_GetFrameVar=function(section,key)
    if section=='HealBar' and key=='HEIGHT' then return height end
    if section=='Frame' and key=='SCALE' then return scale end
end
d.skin.limits={4,2,2}
d.skin.size=1 -- placeholder/stale texture size, not the configured icon size
local b=d.button()
local function buffRow(set)
    local found
    for _,row in ipairs(d.frames) do
        if row.parent==b and row.groups.hbcahot and row.hbcaOpacity.set==(set or 1) then found=row end
    end
    return assert(found)
end

-- Compare against the actual ordinary skin sizing functions, not a second
-- copy of their size formula in the test.
local legacy=assert(read('HealBot/HealBot_Skins.lua'):match('(local function SkinIconSet.-)\nlocal tmpHeightOffset'))
e.floor=math.floor
e.HealBot_Media_ResolveFont=function(...) return ... end
e.HealBot_Skins_UpdateIconGlowSize=function() end
setfenv(assert(loadstring(legacy)),e)()
local function expected(set,hot)
    e.bheight=math.ceil(height*scale)
    local region={SetSize=function(self,w) self.size=w end,SetTexCoord=function() end,SetFont=function() end}
    local ordinary={frame=1,gref={icon={region},iconf={region},txt={expire={region},count={region}}}}
    if hot then e.HealBot_Skins_UpdateBuffIcon(ordinary,1,set)
    else e.HealBot_Skins_UpdateDebuffIcon(ordinary,1,set) end
    return region.size
end
local function verify()
    for set=1,3 do
        local row=buffRow(set)
        assert(row.groups.hbcahot.icon.width==expected(set,true),'native buff size ignores skin set '..set)
        assert(row.groups.hbcahot.options.layout.elementWidth==expected(set,true),'flow size differs from icon')
    end
    local debuff
    for _,row in ipairs(d.frames) do
        if row.parent==b and row.groups.hbcadb and row.enabled then debuff=row end
    end
    assert(debuff.groups.hbcadb.icon.width==expected(1,false),'native debuff size ignores skin')
end
verify()
sizes.BSCALE[1]=.9
d.hook('hbv_Skins_SetIconVar',.9,'BSCALE',1,1)
verify() -- update must not wait for the ordinary texture reset
doubles.BUFFDOUBLE[1]=true
d.hook('hbv_Skins_SetIconVar',true,'BUFFDOUBLE',1,1)
sizes.DSCALE[1]=.8
d.hook('hbv_Skins_SetIconVar',.8,'DSCALE',1,1)
doubles.DEBUFFDOUBLE[1]=true
d.hook('hbv_Skins_SetIconVar',true,'DEBUFFDOUBLE',1,1)
verify()
local warmed=#d.frames
d.hook('HealBot_Skins_ResetSkin','bar',b)
assert(#d.frames==warmed,'unchanged size rebuilt native frames')
local frames=#d.frames
d.combat(true)
assert(#d.frames==frames,'combat handoff rebuilt native frames')
verify()
sizes.BSCALE[1]=.6
d.hook('hbv_Skins_SetIconVar',.6,'BSCALE',1,1)
assert(#d.frames==frames,'size edit allocated frames in combat')
d.combat(false)
verify()
-- Reserve rows take the same settings even while their donor texture is stale.
local reserve={unit='raid40',frame=1,healthBar=b.gref.Bar,GetFrameLevel=function() return 5 end}
e.HealBot_Forever_SkinArrivalAuras(reserve,b)
for _,item in ipairs(reserve.arrivalAuras) do
    if item.set then assert(item.container.groups.hbcahot.icon.width==expected(item.set,true),'reserve size mismatch') end
end
e.HealBot_CombatAuras_SetOption('size',20)
assert(buffRow().groups.hbcahot.icon.width==20,'manual size override lost')
e.HealBot_CombatAuras_SetOption('skinSize',true)
verify()
height,scale=55,.85
d.hook('HealBot_Skins_ResetSkin','bar',b)
verify()
print('PASS: native sizes match real skin sizing across three sets, double rows, stale textures, edits, combat deferral, reserves and manual overrides')
