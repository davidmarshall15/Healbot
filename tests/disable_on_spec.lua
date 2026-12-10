-- Drive the installed event handlers and timer queues with no visible player frame.
local root=arg[1] or "HealBot"
local function source(name)
    local f=assert(io.open(root.."/"..name..".lua","rb"))
    local s=f:read("*a"):gsub("\r\n","\n")
    f:close()
    return s
end
local function section(s,first,last)
    local a=assert(s:find(first,1,true),first)
    local b=last and assert(s:find(last,a+#first,true),last) or #s+1
    return s:sub(a,b-1)
end
local core,events,options=source("HealBot"),source("HealBot_Events"),source("HealBot_Options")
local action,timers=source("HealBot_Action"),source("HealBot_Timers")
local function noop() end
local function eq(got,want,label)
    assert(got==want,label..": expected "..tostring(want)..", got "..tostring(got))
end
local function client(config,group,forever)
    local e=setmetatable({
        HEALBOT_GAME_VERSION=1, HEALBOT_CLIENT_VERSION=forever and 12 or 1, HEALBOT_FOREVER=forever,
        group=group, HealBot_Config=config, HealBot_Data={PLEVEL=60,PCLASSTRIM="SHAM"}, HealBot_luVars={},
        DUAL_SPEC_PRIMARY="Primary", DUAL_SPEC_SECONDARY="Secondary", HEALBOT_OPTIONS_DISABLEHEALBOTSPEC="Disable ",
        HealBot_TimeNow=1, HealBot_ServerTimeNow=1, HealBot_setLuVars=noop, HealBot_resetLuVars=noop,
        HealBot_Events_ResetReportedAuraGeneration=noop, HealBot_Events_SpellsChanged=noop,
        HealBot_issecretvalue=function() return false end, HealBot_Util_isMidnight=function() return forever end,
        HealBot_AddChat=noop, hbv_Skins_GetFrameBoolean=noop,
        HealBot_Panel_RaidUnitButton=noop, IsInRaid=noop, loads=0, transitions=0, registered={},
    },{__index=_G})
    local checkbox={GetChecked=function(self) return self.checked end,
        SetChecked=function(self,v) self.checked=v end, SetEnabled=function(self,v) self.enabled=v end,
        IsVisible=function() return true end}
    e.HealBot_Options_DisableHealBotSpec=checkbox
    e.HealBot_Options_SetText=function(_,text) checkbox.label=text end
    e.IsInGroup=function() return e.grouped end
    e.HealBot_FastFuncsUpdate=function()
        assert(not e.HealBot_Data.UILOCK,"changed frame state in combat")
        e.transitions=e.transitions+1
    end
    e.HealBot_Action_HidePanel=function() assert(not e.HealBot_Data.UILOCK) end
    e.HealBot={RegisterEvent=function(_,ev) e.registered[ev]=true end,RegisterUnitEvent=noop}
    e.C_SpecializationInfo=forever and {GetActiveSpecGroup=function() return e.group end} or nil
    local function load(s) setfenv(assert(loadstring(s)),e)() end
    load(section(action,"local foreverSpellGroup","function HealBot_Action_GetComboWithSpec_OLD"))
    e.HealBot_Options={IsVisible=function() return false end}
    e.HealBot_Spell_Loadouts={["Forever:1"]="primary",["Forever:2"]="secondary"}
    e.HealBot_Util_Deserialize=function(id)
        return {EnabledKeyCombo={Left=id=="primary" and "Healing Wave" or "Chain Heal"}}
    end
    e.HealBot_Config_SpellsDefaults={}
    e.sConcat={}
    e.HealBot_Action_Concat=function(n) return table.concat(e.sConcat,"",1,n) end
    e.HealBot_Action_ClearSpellCache=noop
    e.HealBot_Update_Skins=noop
    load(section(options,"function HealBot_Options_copyTable","function HealBot_Options_DeleteSkin_OnClick"))
    load(section(options,"local function ReadSpellLoadout","function HealBot_Options_hbProfile_saveGlobalCombo"))
    local loadProfile=e.HealBot_Options_LoadProfile
    e.HealBot_Options_LoadProfile=function() e.loads=e.loads+1; loadProfile() end
    load(section(options,"function HealBot_Options_DisableHealBot(disable)","function HealBot_Options_HealGroups_OnClick"))
    load(section(core,"local hbEventValid","function HealBot_Load()"))
    load(section(core,"function HealBot_Player_TalentsChanged","function HealBot_resetLuVars"))
    load(section(core,"function HealBot_GetTalentInfo","function HealBot_Timer_FramesRefresh"))
    load(section(events,"function HealBot_Events_PlayerTalentUpdate","function HealBot_Events_CheckMount"))
    load(section(events,"function HealBot_Events_PlayerEnteringWorld","function HealBot_Events_PlayerLeavingWorld"))
    load(section(core,"local hbEventFuncs="))
    load(timers)
    e.HealBot_Timers_InitExtraOptions=noop
    -- Run real scheduling, coalescing and combat gating; omit unrelated roster/aura work.
    local relevant={CheckTalentInfo=true, TalentsChanged=true, EnteringWorld=true, RegEvents=true,
        DisableCheck=true, DisableHealBot=true, EnableHealBot=true, LoadProfile=true}
    local set=e.HealBot_Timers_Set
    e.HealBot_Timers_Set=function(cat,t,...)
        if relevant[t] then set(cat,t,...) end
    end
    function e.drain()
        for i=1,24 do
            e.HealBot_TimeNow=e.HealBot_TimeNow+1
            e.HealBot_Timers_ProcDelayed()
            e.HealBot_Timers_ProcShortDelay()
            while e.HealBot_Timers_Proc() do end
        end
    end
    function e.fire(event)
        assert(e.registered[event],"not listening for "..event)
        e.HealBot_OnEvent(nil,event)
    end
    function e.click(value)
        checkbox.checked=value
        e.HealBot_Options_DisableHealBotSpec_OnClick(checkbox)
        e.drain()
    end
    e.HealBot_Register_Events()
    e.HealBot_Timers_Set("INIT","CheckTalentInfo")
    e.fire("PLAYER_ENTERING_WORLD")
    e.drain()
    return e,checkbox
end

local cfg={Spec="Shaman",CurrentSpec=1,Profile=1,DisableOnSpec={},DisabledNow=0}
local e,box=client(cfg,1,true)
eq(cfg.DisabledNow,0,"no disable setting")
e.click(true)
eq(cfg.DisabledNow,1,"primary disabled")
eq(e.HealBot_Config_Spells.EnabledKeyCombo.Left,"Healing Wave","disabled primary retains its binding")
e.group=2
e.fire("ACTIVE_TALENT_GROUP_CHANGED")
e.drain()
eq(cfg.DisabledNow,0,"secondary re-enabled without a frame or spec-name change")
eq(box.label,"Disable Secondary","visible option follows the switch")
eq(not not box.checked,false,"secondary is unchecked")
eq(e.HealBot_Action_GetSpellLoadoutID(),"Forever:2","existing binding key")
eq(e.HealBot_Config_Spells.EnabledKeyCombo.Left,"Chain Heal","secondary binding restored")
eq(e.HealBot_Spell_Loadouts["Forever:1"],"primary","primary saved loadout unchanged")
eq(e.HealBot_Spell_Loadouts["Forever:2"],"secondary","secondary saved loadout unchanged")
local loads,transitions=e.loads,e.transitions
e.fire("ACTIVE_TALENT_GROUP_CHANGED")
e.fire("PLAYER_TALENT_UPDATE")
e.drain()
eq(e.loads,loads,"duplicate notifications do not reload bindings")
eq(e.transitions,transitions,"duplicate notifications do not rebuild frames")

cfg.Profile=2 -- shared bindings must not make the disable setting shared
e.HealBot_Data.UILOCK=true
e.group=1
e.fire("ACTIVE_TALENT_GROUP_CHANGED")
e.drain()
eq(cfg.DisabledNow,0,"combat defers disabling")
e.HealBot_Data.UILOCK=false
e.drain()
eq(cfg.DisabledNow,1,"combat exit applies latest group")
eq(e.loads,loads,"non-character profile left alone")
for group=1,2 do
    e=client(cfg,group,true)
    eq(cfg.DisabledNow,2-group,"reload in group "..group)
    e.group=3-group
    e.fire("ACTIVE_TALENT_GROUP_CHANGED")
    e.drain()
    eq(cfg.DisabledNow,group-1,"switch after reload in group "..group)
end
e.group=2
e.fire("PLAYER_ENTERING_WORLD")
e.drain()
eq(cfg.DisabledNow,0,"zone entry resynchronizes group")
e.HealBot_Options_DisableHealBot(true)
e.drain()
eq(cfg.DisabledNow,1,"manual disable wins")
cfg.DisableSolo=true
e.grouped=true
e.HealBot_Options_DisableCheck()
e.drain()
eq(cfg.DisabledNow,0,"solo-only disable permits group play")
e.grouped=false
e.HealBot_Options_DisableCheck()
e.drain()
eq(cfg.DisabledNow,1,"solo-only disable still applies solo")

cfg.DisableSolo,cfg.DisableHealBot=false,false
cfg.DisableOnSpec={Shaman=true}
e,box=client(cfg,nil,true)
e.HealBot_Options_DisableCheck()
eq(box.enabled,false,"unknown group cannot overwrite legacy setting")
e.click(false)
eq(cfg.DisableOnSpec.Shaman,true,"legacy setting preserved")
e.group=2
e.fire("PLAYER_TALENT_UPDATE")
e.drain()
eq(cfg.DisabledNow,1,"old name setting inherited")
e.click(nil)
eq(cfg.DisabledNow,0,"explicit unchecked override wins over inherited true")
for _,bad in ipairs({0,3,"2",false}) do
    e.group=bad
    e.fire("PLAYER_TALENT_UPDATE")
    e.drain()
    eq(cfg.DisabledNow,0,"ignore invalid group "..tostring(bad))
end
e.C_SpecializationInfo=nil
e.fire("PLAYER_TALENT_UPDATE")
e.drain()
eq(cfg.DisabledNow,0,"unavailable API preserves last valid group")
eq(cfg.Spec,"Shaman","shared spec identity unchanged")
eq(cfg.CurrentSpec,1,"group index never replaces specialization index")

-- The legacy path still chooses the talent tree by points, not by group number.
cfg={Spec="Enhancement",CurrentSpec=2,LastLoadout=0,CurrentLoadout=0,Profile=2,
    DisableOnSpec={Restoration=true},DisabledNow=0}
e=client(cfg,1,false)
e.GetActiveTalentGroup=function() return 2 end
e.GetNumTalentTabs=function() return 3 end
e.GetTalentTabInfo=function(tab,_,_,group)
    eq(group,2,"legacy active group")
    return nil,nil,nil,nil,tab==3 and 51 or 0
end
e.HealBot_Init_retSpec=function(_,tab) eq(tab,3,"legacy tree"); return "Restoration" end
e.UnitLevel=function() return 60 end
e.HealBot_Action_UpdateLoadoutId=noop
e.HealBot_Panel_RaidUnitButtonCheck=noop
e.HealBot_UnitMana=noop
e.HealBot_GetTalentInfo({player=true,text={classtrim="SHAM"},mana={}})
e.drain()
eq(cfg.DisabledNow,1,"legacy name-based configuration unchanged")
print("Disable-on-spec regression tests passed")
