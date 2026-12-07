-- The class/role icon filters: "only show tanks" keeps main tanks, and
-- "only tanks and healers" keeps units whose assigned role is TANK or HEALER.
local passed=0
local function eq(actual,expected,label)
    assert(actual==expected,label..": expected "..tostring(expected)..", got "..tostring(actual))
    passed=passed+1
end
local file=assert(io.open(arg[1] or "HealBot/HealBot_Panel.lua","rb"))
local source=file:read("*a"):gsub("\r\n","\n")
file:close()
local chunk=assert(source:match("\n(function HealBot_Action_SetClassIconTexture%(button%).-\nend)\n"))

local opts,roles,mainTanks,shown={},{},{},nil
local env=setmetatable({
    HEALBOT_WORDS_UNKNOWN="UNKNOWN",
    HealBot_MainTanks=mainTanks,
    UnitExists=function() return true end,
    hbv_Skins_GetFrameBoolean=function(cat,key) return opts[key] or false end,
    HealBot_Panel_UnitRole=function(unit) return roles[unit] or "DAMAGER" end,
    HealBot_Media_retClassRoleIcon=function(role) return role~="UNKNOWN" end,
    HealBot_Panel_classEN=function(unit) return "CLASS-"..unit end,
    HealBot_Aura_ClassUpdate=function(button,value) shown=value end,
}, {__index=_G})
setfenv(assert(loadstring(chunk)),env)()
local set=env.HealBot_Action_SetClassIconTexture
local function icon(unit,o)
    for k in pairs(opts) do opts[k]=nil end
    for k,v in pairs(o) do opts[k]=v end
    shown=nil
    set({unit=unit,frame=1,isplayer=false})
    return shown
end
roles.tank,roles.healer,roles.dps="TANK","HEALER","DAMAGER"

eq(icon("dps",{SHOWCLASS=true,SHOWROLE=true}),"DAMAGER","no filter shows every role")
eq(icon("dps",{SHOWCLASS=true,SHOWROLE=true,SHOWTHONLY=true}),false,"tanks and healers hides damage dealers")
eq(icon("tank",{SHOWCLASS=true,SHOWROLE=true,SHOWTHONLY=true}),"TANK","tanks and healers keeps tanks")
eq(icon("healer",{SHOWCLASS=true,SHOWROLE=true,SHOWTHONLY=true}),"HEALER","tanks and healers keeps healers")
eq(icon("healer",{SHOWCLASS=true,SHOWROLE=true,SHOWMTONLY=true}),false,"only show tanks still hides healers")
mainTanks.dps="G-dps"
eq(icon("dps",{SHOWCLASS=true,SHOWROLE=true,SHOWTHONLY=true}),"DAMAGER","a main tank always shows")
mainTanks.dps=nil
eq(icon("healer",{SHOWCLASS=true,SHOWTHONLY=true}),"CLASS-healer","class icons follow the same filter")
eq(icon("dps",{SHOWCLASS=true,SHOWTHONLY=true}),false,"class icons hide damage dealers")
eq(icon("healer",{SHOWCLASS=true,SHOWMTONLY=true,SHOWTHONLY=true}),"CLASS-healer","both filters keep healers")

print("Role icon filter tests passed: "..passed)
