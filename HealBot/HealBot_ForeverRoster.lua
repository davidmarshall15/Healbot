if not HEALBOT_FOREVER then return end

-- Party and raid tokens are renumbered when somebody leaves. The secure bars
-- keep their token through lockdown, so their clicks follow the new occupant
-- while the ordinary identity check (HealBot_UnitExists) is suspended. Repaint
-- those bars in place and fade the ones whose token has emptied. Nothing here
-- moves, shows, hides or rebinds a secure button.
local secret=HealBot_issecretvalue
local RESERVED=HealBot_Unit_Status["RESERVED"]
local faded={}      -- bars whose occupant left during this fight
local touched={}    -- bars to rebuild once lockdown ends
local names={}      -- last public name painted on each bar
local rescanQueued=false

local function IsRosterUnit(unit)
    if secret(unit) or type(unit)~="string" then return false end
    return (unit:match("^party%d+$") or unit:match("^raid%d+$")
        or unit:match("^partypet%d+$") or unit:match("^raidpet%d+$"))~=nil
end

local function PublicText(value)
    if not secret(value) and type(value)=="string" and value~="" then return value end
end

local function FullName(unit)
    local name,realm=UnitName(unit)
    name=PublicText(name)
    if not name or name==UNKNOWNOBJECT or name==UNKNOWN then return end
    return name.."-"..(PublicText(realm) or "")
end

local function Try(func,...)
    local ok,err=pcall(func,...)
    if not ok then HealBot_AddDebug("Combat roster refresh: "..tostring(err),"Roster",true) end
end

local function SetFaded(button,fade)
    local alpha=fade and 0 or 1
    button:SetAlpha(alpha)
    local emergency=HealBot_Emerg_Button[button.id]
    if emergency then emergency:SetAlpha(alpha) end
    faded[button]=fade or nil
end

-- Without a public GUID or name on both sides the occupant cannot be compared.
-- Only a roster event is then treated as evidence that it changed.
local function OccupantChanged(button,unit,rosterEvent)
    if faded[button] or button.status.current>=RESERVED then return true end
    local guid,previous=PublicText(UnitGUID(unit)),PublicText(button.guid)
    if guid and previous and previous~=unit then return guid~=previous end
    local name=FullName(unit)
    if name and names[button] then return name~=names[button] end
    return rosterEvent
end

local function RepaintOccupant(button,unit)
    touched[button]=true
    if faded[button] then SetFaded(button,false) end
    HealBot_Panel_ForgetUnitRole(unit)
    local name=UnitName(unit)
    -- HealBot_Text_setNameText retains the last public name when the current
    -- one is opaque. Never leave the previous occupant's name on the bar.
    if secret(name) then button.text.nameonly=unit end
    Try(HealBot_UpdateUnitGUIDChange,button)
    Try(HealBot_Action_SetClassIconTexture,button)
    if secret(name) then button.gref.txt.text:SetText(name) end
end

function HealBot_Forever_RefreshCombatRoster(rosterEvent)
    if not InCombatLockdown() then return end
    for _,button in pairs(HealBot_Buttons) do
        local unit=button.unit
        if button.frame and button.frame<10 and button.status and button.status.active
            and button.status.events and IsRosterUnit(unit) then
            if UnitExists(unit) then
                if OccupantChanged(button,unit,rosterEvent) then RepaintOccupant(button,unit) end
                names[button]=FullName(unit)
            elseif not faded[button] then
                touched[button]=true
                names[button]=nil
                Try(HealBot_UpdateUnitNotExists,button)
                SetFaded(button,true)
            end
        end
    end
end

local function RestoreFaded()
    for button in pairs(faded) do SetFaded(button,false) end
end

-- The rebuilt layout has released or reassigned every emptied bar by now.
hooksecurefunc("HealBot_Panel_SetupBars",function()
    if not InCombatLockdown() then RestoreFaded() end
end)

local events=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","GROUP_ROSTER_UPDATE","UNIT_NAME_UPDATE","UNIT_PET"}) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent",function(_,event)
    if event=="PLAYER_REGEN_DISABLED" then
        RestoreFaded()
        for button in pairs(touched) do touched[button]=nil end
        for button in pairs(names) do names[button]=nil end
        for _,button in pairs(HealBot_Buttons) do
            if IsRosterUnit(button.unit) and UnitExists(button.unit) then names[button]=FullName(button.unit) end
        end
    elseif event=="PLAYER_REGEN_ENABLED" then
        if next(touched) then
            for button in pairs(touched) do
                button.reset=true
                touched[button]=nil
            end
            HealBot_Timers_Set("OOCNT","RefreshPartyNextRecalcAll")
        end
    elseif InCombatLockdown() then
        local rosterEvent=event=="GROUP_ROSTER_UPDATE"
        HealBot_Forever_RefreshCombatRoster(rosterEvent)
        -- Tokens and names can settle shortly after the roster event.
        if rosterEvent and not rescanQueued then
            rescanQueued=true
            C_Timer.After(0.5,function()
                rescanQueued=false
                HealBot_Forever_RefreshCombatRoster(false)
            end)
        end
    end
end)
