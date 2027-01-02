-- Percent outside bar: run the real text, combat-join, options and font code
-- against native stand-ins. Protected values may only reach native sinks.
local passed=0
local function check(value,label) assert(value,label); passed=passed+1 end
local function eq(actual,expected,label)
    assert(actual==expected,label..": expected "..tostring(expected)..", got "..tostring(actual))
    passed=passed+1
end
local function read(file)
    local f=assert(io.open(file,"rb")); local s=f:read("*a"):gsub("\r\n","\n"); f:close()
    return s
end
local hidden=setmetatable({},{__mode="k"})
local function forbidden() error("addon inspected protected health") end
local function secret(value)
    local v=setmetatable({},{__add=forbidden,__sub=forbidden,__mul=forbidden,__div=forbidden,
        __lt=forbidden,__le=forbidden,__concat=forbidden,__tostring=forbidden})
    hidden[v]=value
    return v
end
local function raw(v) if hidden[v]~=nil then return hidden[v] end return v end
local function isSecret(v) return hidden[v]~=nil end
local noop=function() end
local created=0
local function region()
    local r=setmetatable({point=false,font=false,shown=false,colour={1,1,1,1}},{__index=function() return noop end})
    function r:SetText(value) self.shown=value end
    function r:SetFormattedText(fmt,value) self.shown=string.format(fmt,raw(value)) end
    function r:SetTextColor(...) self.colour={...} end
    function r:GetTextColor() return unpack(self.colour) end
    function r:SetFont(...) self.font={...} end
    function r:ClearAllPoints() self.point=false end
    function r:SetPoint(...) assert(not self.point,"second anchor"); self.point={...} end
    function r:CreateFontString() created=created+1; return region() end
    return r
end

local text=read("HealBot/HealBot_Text.lua")
local drawing=assert(text:match("(local function HealBot_Text_UpdateHealthColour.-)\nlocal cText="))
local setHealth=assert(text:match("(function HealBot_Text_setHealthText%(button%).-\nend\n)"))
local bools,vars,aux,midnight={},{},{},true
local env
env=setmetatable({
    HealBot_issecretvalue=isSecret,
    HealBot_Util_isMidnight=function() return midnight end,
    HealBot_Unit_Status={DEAD=9,DC=11,RESERVED=12},
    HealBot_Text_TextHealthColours=function() return 0.1,0.2,0.3 end,
    HealBot_Action_BarColourAlpha=function(_,alpha) return alpha end,
    HealBot_Text_AggroFormat=function() return "" end,
    HealBot_Text_DoSetHealthText=noop,HealBot_Text_ConcatNameText=noop,
    HEALBOT_OPTIONS_TAB_STATETEXT="State",
    vTextChars={Nothing="",Space=" "},tagWithName={},hbTagsInUse={{}},
    HealBot_Media_UpdateFont=function(object,font,height,outline) object:SetFont(font,height,outline) end,
    hbv_Skins_GetFrameVar=function(cat,key) return vars[cat.."."..key] or 1 end,
    hbv_Skins_GetFrameBoolean=function(cat,key) return bools[cat.."."..key] or false end,
    hbv_Aux_GetBarVar=function(key,_,id) return aux[id] and aux[id][key] or 1 end,
},{__index=_G})
setfenv(assert(loadstring(drawing.."\n"..setHealth)),env)()

local function newButton(health,maximum,percent)
    local button={id=1,unit="party1",frame=1,framecol=1,isplayer=true,
        health={current=health,max=maximum,cpct=percent},range={current=1},
        status={enabled=true,current=1},text={healthcomplete="(inside)",name="",aggro="",tag="",namehealth=""},
        gref={Bar=region(),Top=region(),txt={}}}
    for _,key in ipairs({"text","text2","text3","text4","text5"}) do button.gref.txt[key]=region() end
    return button
end
local function update(button) button.text.healthupdate=true; env.HealBot_Text_UpdateText(button) end

-- Off is the default and must not cost a font string.
local button=newButton(500,1000,50)
update(button)
eq(created,0,"no text is created while the option is off")
eq(button.gref.txt.text2.shown,"(inside)","text in the bar untouched while off")

bools["BarText.HLTHPTCOUT"]=true
vars["BarTextCol.HCA"],vars["BarTextCol.HCOA"],vars["BarTextCol.HCDA"]=0.9,0.5,0.4
update(button)
local percent=button.gref.txt.percent
eq(percent.shown,"50%","percentage beside the bar")
eq(button.gref.txt.text2.shown,"(inside)","text in the bar untouched while on")
eq(table.concat(percent.colour,","),"0.1,0.2,0.3,0.9","colour of the health text")
button.range.current=0; update(button)
eq(percent.colour[4],0.5,"out of range opacity of the health text")
button.status.enabled=false; update(button)
eq(percent.colour[4],0.4,"disabled opacity of the health text")
button.status.enabled=true; button.range.current=1
eq(created,1,"the text is created once")
for _,values in ipairs({{secret(500),secret(1000),secret(50)},{500,1000,secret(50)},{secret(500),secret(1000),50}}) do
    button.health.current,button.health.max,button.health.cpct=unpack(values)
    percent:SetText("old"); update(button)
    eq(percent.shown,"50%","protected values reach the client unread")
end
button.health.current,button.health.max,button.health.cpct=0,1000,0
update(button)
eq(percent.shown,"","blank on the dead")
button.health.current,button.health.cpct=500,50
update(button); eq(percent.shown,"50%","back after a resurrection")
bools["BarText.HLTHPTCOUT"]=false
update(button); eq(percent.shown,"","blank once switched off")
bools["BarText.HLTHPTCOUT"]=true

-- Health text in the bar off: the percentage still shows and follows.
for _,modern in ipairs({true,false}) do
    midnight=modern; button.text.healthcomplete=""; button.health.cpct=40
    env.HealBot_Text_setHealthText(button)
    eq(percent.shown,"40%","shown with Show health on bar off")
    button.health.cpct=30; env.HealBot_Text_setHealthText(button)
    eq(percent.shown,"30%","follows with Show health on bar off")
end
-- Older clients: hide at full health, as the health text does there.
bools["BarText.HLTHMAXHIDE"]=true
button.health.current,button.health.cpct=1000,100; update(button)
eq(percent.shown,"","hidden at full health on older clients")
button.health.current,button.health.cpct=999,99; update(button)
eq(percent.shown,"99%","shown below full health")
midnight=true; bools["BarText.HLTHMAXHIDE"]=false

-- Layout: past the aux bars, outline, frame edge (5) and padding.
local function layout()
    env.HealBot_Text_LayoutPercentOutside(percent,button.gref.Bar,1)
    eq(percent.point[1],"LEFT","anchored by its left"); eq(percent.point[3],"RIGHT","to the bar's right")
    assert(percent.point[2]==button.gref.Bar)
    return percent.point[4]
end
vars["Frame.SCALE"],vars["BarCol.BOUT"],vars["Frame.PADDING"]=1,1,0
eq(layout(),7,"outline plus 6")
vars["Frame.PADDING"]=4; eq(layout(),11,"frame padding added")
aux[1]={USE=2,ANCHOR=4,DEPTH=5,OFFSET=1}; aux[2]={USE=2,ANCHOR=4,DEPTH=8,OFFSET=2}
aux[3]={USE=2,ANCHOR=3,DEPTH=50,OFFSET=1}; aux[4]={USE=1,ANCHOR=4,DEPTH=50,OFFSET=1}
eq(layout(),21,"widest right hand aux bar in use added")
vars["Frame.SCALE"]=1.5; eq(layout(),27,"bars scaled, frame edge and padding not")
vars["BarText.HFONT"],vars["BarText.HHEIGHT"],vars["BarText.HOUTLINE"]="Font",9,2
layout(); eq(table.concat(percent.font,","),"Font,14,2","scaled font of the health text")

-- A font that registers late reaches the percentage too.
local media=read("HealBot/Libs/LibMedia/HealBot_Media.lua")
local lateFont=assert(media:match("(local function HealBot_Media_UpdateUsedButtonText.-\nend\n)"))
env.ceil=math.ceil; env.HealBot_Globals={VehicleFontSizeReduction=1}
percent.font=false
setfenv(assert(loadstring(lateFont.."return HealBot_Media_UpdateUsedButtonText")),env)()(button)
eq(percent.font[1],"Font","late font applied")
button.gref.txt.percent=nil
setfenv(assert(loadstring(lateFont.."return HealBot_Media_UpdateUsedButtonText")),env)()(button)
eq(button.gref.txt.percent,nil,"late font creates nothing")

-- Test bars.
local test=newButton(1,1,1)
test.gref.txt.text2:SetTextColor(0.4,0.5,0.6,1)
env.HealBot_Text_UpdateTestText(test)
eq(test.gref.txt.percent.shown,"100%","test bars show the option")
eq(table.concat(test.gref.txt.percent.colour,","),"0.4,0.5,0.6,1","test bar colour")
bools["BarText.HLTHPTCOUT"]=false
env.HealBot_Text_UpdateTestText(test)
eq(test.gref.txt.percent.shown,"","test bars follow the option off")

-- Members who join during combat have their own bars.
local health,maximum,pct=secret(700),secret(1000),secret(70)
local joinBools={HLTHPTCOUT=true}
local joinEnv=setmetatable({
    HEALBOT_FOREVER=true,SlashCmdList={},hooksecurefunc=noop,CreateFrame=region,
    HealBot_Globals={OverrideColours={}},PowerBarColor={},HealBot_issecretvalue=isSecret,
    UnitExists=function() return true end,UnitClass=function() return "Priest","PRIEST" end,
    UnitGroupRolesAssigned=function() return "HEALER" end,UnitInRange=function() return true,true end,
    UnitName=function() return "Fixture" end,UnitPowerType=function() return 0,"MANA" end,
    HealBot_WoWAPI_UnitHealth=function() return health,maximum,0.7,pct,0,0.3,0.7 end,
    HealBot_Action_ClassColour=function() return 1,1,1 end,hbv_Skins_GetRoleCol=function() return 1,1,1 end,
    hbv_Skins_GetFrameVar=function() return 1 end,
    hbv_Skins_GetFrameBoolean=function(_,key) return joinBools[key] or false end,
    hbv_Aux_GetBarVar=function() return 1 end,hbv_Aux_GetBarBoolean=function() return false end,
},{__index=_G})
local paint=setfenv(assert(loadstring(read("HealBot/HealBot_ForeverPartyJoin.lua").."\nframe=1; return Paint")),joinEnv)()
local row={unit="party1",healthBar=region(),incomingBar=region(),background=region(),border=region(),
    nameText=region(),healthText=region(),percentText=region(),skinPower={}}
paint(row)
eq(row.percentText.shown,"70%","protected percentage on a combat join bar")
eq(row.healthText.shown,"","its health text stays off")
health,maximum,pct=0,1000,0; paint(row)
eq(row.percentText.shown,"","blank on a dead combat joiner")
health,pct=1000,100; paint(row)
eq(row.percentText.shown,"100%","full health shown")
joinBools.HLTHMAXHIDE=true; paint(row)
eq(row.percentText.shown,"","hidden at full health")
joinBools.HLTHMAXHIDE=false; joinBools.HLTHPTCOUT=false; paint(row)
eq(row.percentText.shown,"","off on combat join bars")

-- The checkbox, its handler, copying to other frames and its strings.
local options,xml=read("HealBot/HealBot_Options.lua"),read("HealBot/HealBot_Options.xml")
local stored,timers,visible,lVars=false,{},true,{Frame=3}
local handlerEnv={hb_lVars=lVars,
    hbv_Skins_GetFrameBoolean=function(cat,key,frame) assert(cat=="BarText" and key=="HLTHPTCOUT" and frame==3); return stored end,
    hbv_Skins_SetFrameVar=function(value,cat,key,frame) assert(cat=="BarText" and key=="HLTHPTCOUT" and frame==3); stored=value end,
    HealBot_Action_FrameIsVisible=function() return visible end,
    HealBot_Timers_Set=function(_,name) timers[#timers+1]=name end,
    HealBot_Options_HealthUpdateText=function() timers[#timers+1]="health" end}
setfenv(assert(loadstring(assert(options:match("(function HealBot_Options_HealthPercentOutside_OnClick.-\nend\n)")))),handlerEnv)()
local function click(value) handlerEnv.HealBot_Options_HealthPercentOutside_OnClick({GetChecked=function() return value end}) end
click(true); eq(stored,true,"checkbox stores the setting"); eq(timers[1],"health","live bars refresh")
click(true); eq(#timers,1,"no refresh without a change")
lVars.TestBarsOn=true; click(false); eq(stored,false,"checkbox clears the setting"); eq(timers[2],"UpdateTextButtons","test bars refresh")
visible=false; click(true); eq(stored,true,"stored for a hidden frame"); eq(#timers,2,"no refresh for a hidden frame")
local function has(source,needle,label) check(source:find(needle,1,true),label) end
has(xml,"<OnClick>HealBot_Options_HealthPercentOutside_OnClick(self)</OnClick>","checkbox runs the handler")
has(options,'hbv_Skins_SetFrameVar(hbv_Skins_GetFrameBoolean("BarText", "HLTHPTCOUT", f), "BarText", "HLTHPTCOUT", frame)',"copied to other frames")
has(options,'HealBot_Options_HealthPercentOutside:SetChecked(',"checkbox shows the setting")
has(read("HealBot/HealBot_Vars.lua"),'["HLTHPTCOUT"]=false',"off by default")
has(read("HealBot/Locale/HealBot_Localization.en.lua"),"HEALBOT_OPTIONS_HEALTHPTCOUTSIDE ","label text")
local _,tips=read("HealBot_Tips/Locale/HealBot_Localization.en.lua"):gsub('%["HEALBARSTXTPTCOUTSIDE"%]','')
eq(tips,2,"help title and text")
print("PASS: "..passed.." percent outside bar assertions (mock secret propagation)")
