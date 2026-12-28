-- Run from the repository root with Lua 5.1. WoW APIs are mocked.
-- Party tokens are renumbered when a member leaves. Bars must follow them
-- during combat, when the ordinary identity check is suspended.
local function read(path)
    local file=assert(io.open(path,"rb"))
    local source=file:read("*a"):gsub("\r\n","\n"):gsub("^\239\187\191","")
    file:close()
    return source
end
local function definition(source,name)
    return assert(source:match("\n(function "..name.."%(.-\nend)\n"),name)
end

local SECRET={}
local env=setmetatable({},{__index=function(_,key)
    if _G[key]~=nil then return _G[key] end
    if type(key)=="string" and key:match("^HealBot_") then return function() end end
end})
env._G=env
local roster,hidden,combat,pending,timers={},false,false,{},{}
local events
env.HEALBOT_FOREVER,env.HEALBOT_MIDNIGHT=true,true
env.UNKNOWN,env.UNKNOWNOBJECT,env.HEALBOT_WORDS_UNKNOWN="Unknown","Unknown","Unknown"
env.HealBot_issecretvalue=function(value) return value==SECRET end
env.HealBot_Unit_Status={CHECK=2,DEAD=18,DC=50,RESERVED=99}
env.HealBot_Data={PGUID="Player-1-SELF00000"}
env.HealBot_Util_isMidnight=function(inCombatOnly) return not inCombatOnly or combat end
env.InCombatLockdown=function() return combat end
env.UnitExists=function(unit) return roster[unit]~=nil end
local function field(unit,key) if roster[unit] then return hidden and SECRET or roster[unit][key] end end
env.UnitGUID=function(unit) return field(unit,"guid") end
env.UnitName=function(unit) return field(unit,"name") end
env.UnitClass=function(unit) return roster[unit].class,roster[unit].class end
env.UnitIsUnit=function() return false end
env.UnitIsPlayer=function() return true end
env.UnitGroupRolesAssigned=function(unit) return roster[unit] and roster[unit].role end
env.strsub=string.sub
env.hooksecurefunc=function(name,hook)
    local original=env[name]
    env[name]=function(...) original(...); hook(...) end
end
env.C_Timer={After=function(_,callback) pending[#pending+1]=callback end}
env.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,callback) events=callback end} end
env.HealBot_Timers_Set=function(_,name) timers[name]=true end
env.HealBot_Buttons,env.HealBot_Emerg_Button={},{}
env.HealBot_ClearGUIDQueue,env.HealBot_customTempUserName,env.HealBot_luVars={},{},{}
env.HealBot_TimeNow=1
env.hbPanel_dataRoles={}
env.hbv_Skins_GetFrameVar=function() return 1 end
env.hbv_IsUnitType=function() return false end
env.HealBot_Action_setState=function(button,state) button.status.current=state end
env.HealBot_Action_ClassColour=function() return 1,1,1 end
env.HealBot_Action_getGuidData=function() return false end
env.HealBot_Panel_RaidPetUnitButtonCheck=function() return true end
env.HealBot_Panel_SetupBars=function() end
local debugged
env.HealBot_AddDebug=function(message) debugged=message end

-- Exercise the shipped identity functions; only their painting leaves are mocked.
local core,panel=read("HealBot/HealBot.lua"),read("HealBot/HealBot_Panel.lua")
local parts={"local guName,uuUnitClassEN"}
for _,name in ipairs({"HealBot_QueueClearGUID","HealBot_UpdateUnitClear","HealBot_ClassNotKnown","HealBot_UpdateUnitNotExists",
    "HealBot_UpdateUnitGUIDChange","HealBot_UnitExists","HealBot_SetGuidData","HealBot_UnitClass","HealBot_GetUnitName"}) do
    parts[#parts+1]=definition(core,name)
end
for _,name in ipairs({"HealBot_Panel_UnitRole","HealBot_Panel_ForgetUnitRole"}) do parts[#parts+1]=definition(panel,name) end
setfenv(assert(loadstring(table.concat(parts,"\n"))),env)()
local repaints=0
env.HealBot_UpdateUnitExists=function(button)
    repaints=repaints+1
    button.shown=env.HealBot_GetUnitName(button)
    if button.status.current==99 then button.status.current=2 end
end
env.HealBot_Action_SetClassIconTexture=function(button) button.role=env.HealBot_Panel_UnitRole(button.unit) end

local function person(name,id,class,role)
    return {name=name,guid="Player-1-"..id.."0000000",class=class,role=role}
end
local tank=person("Tank","A","WARRIOR","TANK")
local mage=person("Mage","B","MAGE","DAMAGER")
local rogue=person("Rogue","C","ROGUE","DAMAGER")
local druid=person("Druid","D","DRUID","HEALER")
local newbie=person("Newbie","E","HUNTER","DAMAGER")
local function setup()
    hidden,repaints,debugged=false,0,nil
    roster={party1=tank,party2=mage,party3=rogue,party4=druid}
    for index=1,4 do
        local unit="party"..index
        local member=roster[unit]
        local button={id=index,frame=1,unit=unit,guid=member.guid,name=member.name,shown=member.name,role=member.role,alpha=1,
            status={active=true,events=true,current=2,classknown=true,unittype=12,dirarrowshown=0},
            health={},mana={},text={},range={},adaptive={},aura={buff={},debuff={}}}
        button.gref={txt={text={SetText=function(_,value) button.raw=value end}}}
        function button:SetAlpha(alpha) self.alpha=alpha end
        local forbidden=function() error("secure button changed in combat") end
        button.SetAttribute,button.Hide,button.Show,button.SetPoint=forbidden,forbidden,forbidden,forbidden
        env.HealBot_Buttons[index]=button
        env.HealBot_Emerg_Button[index]={SetAlpha=function() end}
        env.hbPanel_dataRoles[unit]=member.role
    end
end
local function mageLeaves() roster={party1=tank,party2=rogue,party3=druid} end
local function bar(index) return env.HealBot_Buttons[index] end
local function expect(index,name,role)
    assert(bar(index).shown==name,"bar "..index.." shows "..tostring(bar(index).shown)..", expected "..name)
    assert(bar(index).role==role,"bar "..index.." role "..tostring(bar(index).role)..", expected "..role)
    assert(bar(index).alpha==1,"occupied bar "..index.." is faded")
end

-- The ordinary check stays suspended in combat, which is why the module exists.
setup(); combat=true; mageLeaves()
for index=1,4 do env.HealBot_UnitExists(bar(index)) end
assert(bar(2).shown=="Mage","suspended identity check unexpectedly repainted")

setfenv(assert(loadstring(read("HealBot/HealBot_ForeverRoster.lua"))),env)()

local function engage() setup(); events(nil,"PLAYER_REGEN_DISABLED"); combat=true end
local function settle() while #pending>0 do table.remove(pending,1)() end end

engage(); events(nil,"GROUP_ROSTER_UPDATE"); events(nil,"UNIT_NAME_UPDATE"); settle()
assert(repaints==0,"unchanged roster was repainted")

mageLeaves(); events(nil,"GROUP_ROSTER_UPDATE"); settle()
expect(1,"Tank","TANK"); expect(2,"Rogue","DAMAGER"); expect(3,"Druid","HEALER")
assert(bar(4).alpha==0,"emptied bar remained visible")
assert(repaints==2,"only the two shifted bars should repaint")

roster.party4=newbie; events(nil,"GROUP_ROSTER_UPDATE"); settle()
expect(4,"Newbie","DAMAGER")

mageLeaves(); events(nil,"GROUP_ROSTER_UPDATE"); settle()
combat=false; events(nil,"PLAYER_REGEN_ENABLED")
assert(timers.RefreshPartyNextRecalcAll and bar(2).reset,"no full rebuild after combat")
assert(bar(4).alpha==0,"emptied bar reappeared before the layout was rebuilt")
env.HealBot_Panel_SetupBars()
assert(bar(4).alpha==1,"emptied bar kept its fade after the layout was rebuilt")
assert(not debugged,debugged)

setup(); mageLeaves(); events(nil,"GROUP_ROSTER_UPDATE"); settle()
assert(repaints==0 and bar(4).alpha==1,"roster module acted outside combat")

engage(); hidden=true; mageLeaves(); events(nil,"GROUP_ROSTER_UPDATE"); settle()
assert(bar(2).raw==SECRET and bar(2).text.nameonly=="party2","opaque identity kept the previous name")
assert(bar(4).alpha==0)

engage(); env.HealBot_UpdateUnitGUIDChange=function() error("paint failed") end
mageLeaves(); events(nil,"GROUP_ROSTER_UPDATE"); settle()
assert(debugged and bar(4).alpha==0,"one failed bar stopped the rest of the roster")

for _,toc in ipairs({"HealBot/HealBot.toc","HealBot/HealBot_Vanilla.toc"}) do
    assert(read(toc):find("HealBot_ForeverRoster.lua",1,true),toc.." does not load the roster module")
end
print("PASS: combat bars follow renumbered party members, names, roles, departures and rejoins; opaque identity and lockdown covered")
