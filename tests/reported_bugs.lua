local passed=0
local function eq(a,b,label) assert(a==b,label); passed=passed+1 end
local function read(path)
    local f=assert(io.open(path,"rb"));local s=f:read("*a"):gsub("\r\n","\n");f:close();return s
end
local function extract(env,path,names)
    local s=read(path)
    for _,name in ipairs(names) do
        setfenv(assert(loadstring(assert(s:match("(function "..name.."%b().-\nend)"),name))),env)()
    end
end
local function forbidden() error("inspected secret or changed protected frame") end
local secret=setmetatable({}, {__lt=forbidden,__le=forbidden,__add=forbidden,__sub=forbidden,__tostring=forbidden})
local combat,exists=true,true
local currentName="First"
local powerType=1
local function region()
    return {SetText=function(self,v) self.text=v end,SetValue=function(self,v) self.value=v end}
end
local env=setmetatable({
    HEALBOT_FOREVER=true,
    InCombatLockdown=function() return combat end,
    UnitExists=function() return exists end,
    UnitName=function() return currentName end,
    HealBot_WoWAPI_UnitHealth=function() return secret,secret,secret,secret,secret,secret,secret end,
    HealBot_WoWAPI_UnitMana=function(_,t) eq(t,powerType,"current power type used");return secret,secret,secret,secret end,
    HealBot_Action_setButtonManaBarCol=function(b) b.mana.type=powerType end,
    HealBot_Aux_setPowerBars=function(b) b.renderedPower=b.mana.current end,
    HealBot_Text_DoSetHealthText=function(b) b.gref.txt.text2:SetText(b.health.current) end,
}, {__index=_G})
extract(env,"HealBot/HealBot_ForeverFrames.lua",{"HealBot_Forever_RefreshTarget"})
extract(env,"HealBot/HealBot.lua",{"HealBot_UnitHealth","HealBot_UnitMana"})
local b={unit="target",name="Old",text={},health={},mana={},status={current=99,isdead=true},
    gref={Bar=region(),txt={text=region(),text2=region()}},SetAttribute=forbidden,Show=forbidden,Hide=forbidden}
env.HealBot_Forever_RefreshTarget(b)
eq(b.gref.txt.text.text,"First","new target name replaces old cached name")
eq(b.gref.Bar.value,secret,"protected health renders despite previous dead/reserved state")
eq(b.renderedPower,secret,"protected power forwarded")
currentName="Second";powerType=0
env.HealBot_UnitHealth(b)
eq(b.name,"Second","health events retain fresh target name")
eq(b.mana.type,0,"target power type changes")
env.HealBot_UnitMana(b)
eq(b.gref.Bar.value,secret,"power event does not restore old target health")
currentName=secret;env.HealBot_Forever_RefreshTarget(b)
eq(b.gref.txt.text.text,secret,"protected name is only forwarded")
exists=false;env.HealBot_Forever_RefreshTarget(b)
eq(b.gref.txt.text.text,"","cleared target has no stale name")
eq(b.gref.Bar.value,0,"cleared target has no stale health")
eq(b.renderedPower,0,"cleared target has no stale resource")
exists=true;currentName="Third"
env.HealBot_Forever_RefreshTarget(b)
eq(b.name,"Third","target recovers after clearing")
b.unit="focus";env.HealBot_Forever_RefreshTarget(b)
eq(b.name,"Third","focus also refreshed")
b.unit="party1";currentName="Untouched";env.HealBot_Forever_RefreshTarget(b)
eq(b.name,"Third","party frames retain normal path")
b.unit="target";combat=false;env.HealBot_Forever_RefreshTarget(b)
eq(b.name,"Third","outside combat retains normal path")

-- Missing-buff warnings require a complete scan. A sealed entry or a failed
-- query cannot be treated as an absent aura, even just after combat ends.
local entries,scanError={},false
local a=setmetatable({
    C_UnitAuras={GetAuraDataByIndex=function(_,i) if scanError then error("unavailable") end;return entries[i] end},
    HealBot_issecretvalue=function(v) return rawequal(v,secret) end,
    HealBot_Aura_AuraDataIsUsable=function(v) return v.usable end,
    HealBot_Aura_UpdateUnitBuffsData=function() end,
    HealBot_Util_isMidnight=function() return combat end,
}, {__index=_G})
extract(a,"HealBot/Healbot_Aura.lua",{"HealBot_Aura_UpdateUnitBuffsV9Aura","HealBot_Aura_CheckGeneralBuff","HealBot_Aura_VisitKnownBuffs","HealBot_Aura_CustomBuffDisabled","HealBot_Aura_NativeBuffExclusions","HealBot_Aura_RefreshAfterCombat"})
local ab={unit="party1",aura={buff={}}}
entries={secret};a.HealBot_Aura_UpdateUnitBuffsV9Aura(ab,false,"HELPFUL")
eq(ab.aura.buff.scanIncomplete,true,"sealed aura marks incomplete scan")
a.HealBot_Aura_CheckGeneralBuff(ab) -- must return before reading missing buff tables
entries={{usable=false}};a.HealBot_Aura_UpdateUnitBuffsV9Aura(ab,false,"HELPFUL")
eq(ab.aura.buff.scanIncomplete,true,"sealed aura fields mark incomplete scan")
scanError=true;a.HealBot_Aura_UpdateUnitBuffsV9Aura(ab,false,"HELPFUL")
eq(ab.aura.buff.scanIncomplete,true,"API failure is not an empty scan")
scanError=false;entries={{usable=true}};a.HealBot_Aura_UpdateUnitBuffsV9Aura(ab,false,"HELPFUL")
eq(ab.aura.buff.scanIncomplete,false,"next complete scan recovers")
combat=true;a.HealBot_Aura_CheckGeneralBuff(ab)
combat=false;entries={};a.HealBot_Aura_UpdateUnitBuffsV9Aura(ab,false,"HELPFUL")
eq(ab.aura.buff.scanIncomplete,false,"genuinely empty readable scan is complete")
a.HealBot_Globals={IgnoreCustomBuff={[1]={ALL=true},[2]={Dungeon=true},[3]={Elsewhere=true}}}
a.hb_lVars={mapName="Dungeon"}
a.HealBot_AuraBuffCache={[4]={name="XP"}}
a.hbCustomBuffsDisabled={XP={ALL=true}}
local excluded=a.HealBot_Aura_NativeBuffExclusions()
eq(excluded[1],true,"globally ignored buff excluded")
eq(excluded[2],true,"zone-specific exclusion retained")
eq(excluded[3],nil,"another zone does not disable buff")
eq(excluded[4],true,"name-based cache exclusion retained")
local active={status={events=true},aura={buff={},debuff={}},event={}}
local inactive={status={events=false}}
a.HealBot_Buttons={active,inactive}
extract(a,"HealBot/HealBot_Events.lua",{"HealBot_Events_UnitBuff","HealBot_Events_UnitDebuff"})
a.HealBot_Aura_RefreshAfterCombat()
eq(active.aura.buff.update,true,"combat exit invalidates buff scan")
eq(active.aura.debuff.update,true,"combat exit invalidates debuff scan")
eq(active.event.buff,true,"buff refresh scheduled without UNIT_AURA")
eq(active.event.debuff,true,"debuff refresh scheduled without UNIT_AURA")
eq(inactive.aura,nil,"inactive buttons are untouched")

-- A complete scan of a hunter pet should skip Stamina and Spirit while still
-- checking other monitored buffs. Use localized names from the spell API.
do
    local fixture=assert(loadfile("tests/fixtures/public_helpful.lua"))()
    local e,make,put,_,secretClass=fixture("party",true)
    local classes={player="HUNTER",party1="HUNTER",party2="WARLOCK",raid3="HUNTER"}
    local divine,prayer="Göttlicher Willen","Gebet der Willenskraft"
    local fortitude,prayerOfFortitude="Machtwort: Seelenstärke","Gebet der Seelenstärke"
    local names={[14752]=divine,[27681]=prayer,[1243]=fortitude,[21562]=prayerOfFortitude}
    e.HBC_DIVINE_SPIRIT,e.HBC_PRAYER_OF_SPIRIT=14752,27681
    e.HBC_POWER_WORD_FORTITUDE,e.HEALBOT_POWER_WORD_FORTITUDE=1243,21562
    e.HealBot_WoWAPI_SpellName=function(id) return names[id] end
    e.HealBot_WoWAPI_SpellCooldown=function() return 0,0 end
    e.UnitClass=function(unit) return nil,classes[unit] end
    e.HealBot_Data.PLAYERGROUP=1
    local scope={Party=true,Raid=true}
    e.HealBot_Options_retBuffWatchTarget=function() return scope end
    local id=0
    local function scan(token)
        id=id+1
        local b=make(token,id)
        b.aura.buff.update=true
        b.group,b.level=1,60
        put({},false)
        e.HealBot_Aura_CheckUnitBuffs(b,false)
        return b.aura.buff.missingbuff,b.aura.buff.colbar
    end
    e.HealBot_Aura_SetBuffWatch(divine)
    eq(scan("partypet1"),false,"Forever hunter party pet has no missing Divine Spirit warning")
    eq(scan("raidpet3"),false,"Forever hunter raid pet has no missing Divine Spirit warning")
    eq(scan("pet"),false,"the hunter's own pet token is recognized")
    eq(scan("party1"),divine,"hunter player still gets a missing Divine Spirit warning")
    eq(scan("partypet2"),divine,"warlock pet behavior is unchanged")
    classes.party2=secretClass
    eq(scan("partypet2"),divine,"restricted owner class does not suppress the warning")
    scope={Party=true}
    eq(scan("partypet1"),false,"party-only scope also excludes the hunter pet")
    e.HealBot_Aura_ClearBuffWatch(divine)
    e.HealBot_Aura_SetBuffWatch(prayer)
    e.HealBot_Aura_SetBuffWatch("Thorns")
    eq(scan("partypet1"),"Thorns","skipping Prayer of Spirit preserves the next buff warning")
    eq(scan("party1"),prayer,"player still gets a missing Prayer of Spirit warning")

    e.HealBot_Aura_ClearBuffWatch()
    scope={Party=true,Raid=true}
    e.HealBot_Aura_SetBuffWatch(divine)
    e.HealBot_Aura_SetBuffWatch(fortitude)
    local missing,color=scan("partypet1")
    eq(missing,false,"Fortitude does not replace the suppressed Spirit warning")
    eq(color,0,"a missing stat buff must not color the hunter pet bar")
    eq(scan("pet"),false,"Fortitude is also skipped on the owner's pet")
    e.HealBot_Aura_SetBuffWatch("Thorns")
    eq(scan("partypet1"),"Thorns","skipping Spirit and Stamina preserves an eligible buff warning")
    e.HealBot_Aura_ClearBuffWatch("Thorns")
    e.HealBot_Aura_ClearBuffWatch(divine)
    eq(scan("party1"),fortitude,"hunter player still gets a missing Fortitude warning")
    classes.party2="WARLOCK"
    eq(scan("partypet2"),fortitude,"warlock pet still gets a missing Fortitude warning")
    e.HealBot_Aura_ClearBuffWatch(fortitude)
    e.HealBot_Aura_SetBuffWatch(prayerOfFortitude)
    eq(scan("raidpet3"),false,"Prayer of Fortitude is skipped on a hunter raid pet")
    e.HealBot_Aura_SetBuffWatch("Thorns")
    eq(scan("raidpet3"),"Thorns","skipping Prayer of Fortitude preserves other buff warnings")
    e.HealBot_Aura_ClearBuffWatch()

    local motw,gotw="Mark of the Wild","Gift of the Wild"
    local intellect,brilliance="Arcane Intellect","Arcane Brilliance"
    local kings,greaterKings="Blessing of Kings","Greater Blessing of Kings"
    names[1126],names[21849]=motw,gotw
    names[1459],names[23028]=intellect,brilliance
    names[20217],names[25898]=kings,greaterKings
    e.HEALBOT_MARK_OF_THE_WILD,e.HBC_GIFT_OF_THE_WILD=1126,21849
    e.HEALBOT_ARCANE_BRILLIANCE,e.HBC_ARCANE_BRILLIANCE=1459,23028
    e.HBC_BLESSING_OF_KINGS,e.HBC_GREATER_BLESSING_OF_KINGS=20217,25898

    e.HealBot_Aura_SetBuffWatch(motw)
    eq(scan("partypet1"),false,"Mark of the Wild is skipped on a hunter party pet")
    eq(scan("raidpet3"),false,"Mark of the Wild is skipped on a hunter raid pet")
    eq(scan("party1"),motw,"hunter player still gets a missing Mark of the Wild warning")
    eq(scan("partypet2"),motw,"warlock pet still gets a missing Mark of the Wild warning")
    e.HealBot_Aura_SetBuffWatch("Thorns")
    eq(scan("partypet1"),"Thorns","skipping Mark of the Wild preserves Thorns warnings on hunter pets")
    e.HealBot_Aura_ClearBuffWatch()

    e.HealBot_Aura_SetBuffWatch(gotw)
    eq(scan("partypet1"),false,"Gift of the Wild is skipped on a hunter party pet")
    e.HealBot_Aura_ClearBuffWatch()

    e.HealBot_Aura_SetBuffWatch(intellect)
    e.HealBot_Aura_SetBuffWatch(brilliance)
    eq(scan("partypet1"),false,"Arcane Intellect and Brilliance are skipped on a hunter party pet")
    e.HealBot_Aura_ClearBuffWatch()

    e.HealBot_Aura_SetBuffWatch(kings)
    e.HealBot_Aura_SetBuffWatch(greaterKings)
    eq(scan("partypet1"),false,"Blessing of Kings and Greater Blessing of Kings are skipped on a hunter party pet")
    e.HealBot_Aura_ClearBuffWatch()

    e.HEALBOT_FOREVER=false
    e.HealBot_Aura_SetBuffWatch(motw)
    eq(scan("partypet1"),motw,"other game versions retain their existing Mark of the Wild policy")
    e.HEALBOT_FOREVER=true
    e.HealBot_Aura_ClearBuffWatch()
    e.HealBot_Aura_SetBuffWatch(prayerOfFortitude)
    e.HEALBOT_FOREVER=false
    eq(scan("partypet1"),prayerOfFortitude,"other game versions retain their existing policy")
end

-- SmartCast uses current recipient level, not the previous slot occupant.
local level=60
local s=setmetatable({
    HEALBOT_GAME_VERSION=1,HealBot_Data={PCLASSTRIM="PRIE"},
    HBC_POWER_WORD_FORTITUDE=1,
    HealBot_Action_SmartCast=function() return "Fortitude" end,
    HealBot_Spells_KnownByName=function() return true end,
    HealBot_Spell_Names={Fortitude=1},
    UnitLevel=function() return level end,
    HealBot_issecretvalue=function(v) return rawequal(v,secret) end,
    HealBot_WoWAPI_SpellName=function() return "Fortitude" end,
    HealBot_Init_retRank=function(name,rank) return name..rank end,
}, {__index=_G})
extract(s,"HealBot/HealBot_Action.lua",{"HealBot_Action_UseSmartCast"})
local caster={attrs={},SetAttribute=function(self,k,v) self.attrs[k]=v end}
s.HealBot_Action_UseSmartCast(caster,{unit="party1",level=14})
eq(caster.attrs["spell-heal1"],"Fortitude6","stale level cannot downrank current high-level recipient")
level=14;s.HealBot_Action_UseSmartCast(caster,{unit="party1",level=60})
eq(caster.attrs["spell-heal1"],"Fortitude2","low-level recipient still receives suitable rank")
level=secret;s.HealBot_Action_UseSmartCast(caster,{unit="party1",level=14})
eq(caster.attrs["spell-heal1"],"Fortitude","unknown level does not reuse stale downrank")
print("PASS: "..passed.." reported bug assertions")
