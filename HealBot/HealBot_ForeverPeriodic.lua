if not HEALBOT_FOREVER then return end
local _, class=UnitClass("player")
if class~="PRIEST" then return end

local buttons={}
local buttonsByUnit={}
local casts={}
local renews={}
local shieldCasts={}
local unresolvedShield
local shieldLockouts={}
local shieldNameOnly={}
local shieldClick
local shieldSlots={}
local shieldRoster=0
local shieldRanks={[17]=true,[592]=true,[600]=true,[3747]=true,[6065]=true,
    [6066]=true,[10898]=true,[10899]=true,[10900]=true,[10901]=true,[25217]=true,[25218]=true}
local lockoutDuration=15
local renewedHopeCasts={}
local renewedHopeHeals={
    [2061]=true,[9472]=true,[9473]=true,[9474]=true,[10915]=true,[10916]=true,[10917]=true, -- Flash Heal
    [2050]=true,[2052]=true,[2053]=true, -- Lesser Heal
    [2054]=true,[2055]=true,[6063]=true,[6064]=true, -- Heal
    [2060]=true,[10963]=true,[10964]=true,[10965]=true,[25314]=true, -- Greater Heal
}
local mendingByUnit={}
local mendingAmount, mendingUntil
local mendingBase={[401859]=172,[1240826]=298,[1240827]=413}
local mendingAuras={[401863]=true,[401877]=true,[1240848]=true,[1240849]=true,[41635]=true}
local channel, pendingPenance
local channelStarts=0
local clickedButton, clickedAt
local secret=HealBot_issecretvalue
local enabled=false
local installed=false
local sent, detected, drawn=0,0,0
local detail="waiting for a cast"
local renewBase={[139]=45,[6074]=75,[6075]=125,[6076]=160,[6077]=205,[6078]=270,
    [10927]=370,[10928]=510,[10929]=670,[25315]=830}
local penanceBase={[402174]=134,[1240720]=200,[1240721]=268,[1316995]=425}
-- Forever uses separate spell records for the cast and its channel.
local penanceChannel={[402261]=true,[402277]=true,[1240732]=true,[1240734]=true,
    [1240733]=true,[1240736]=true,[1316992]=true,[1316994]=true}

local function Disable()
    enabled=false
    for button in pairs(buttons) do
        if button.foreverPeriodic then button.foreverPeriodic:Hide() end
    end
    wipe(casts)
    wipe(renews)
    wipe(shieldCasts)
    wipe(renewedHopeCasts)
    unresolvedShield=nil
    wipe(shieldLockouts)
    wipe(shieldNameOnly)
    shieldClick=nil
    wipe(shieldSlots)
    wipe(mendingByUnit)
    mendingAmount,mendingUntil=nil,nil
    channel=nil
    pendingPenance=nil
    clickedButton=nil
end

local function Safe(callback,...)
    if not enabled then return end
    local ok, err=pcall(callback,...)
    if not ok then
        Disable()
        print("HealBot Penance/Renew disabled: "..tostring(err))
    end
end

local function PublicString(value)
    return not secret(value) and type(value)=="string" and value~=""
end

local function UnitIdentity(button)
    local unit=button.unit
    local guid=UnitGUID(unit)
    if PublicString(guid) then return guid end
    if PublicString(button.guid) and button.guid~="nil" then return button.guid end
    local name, realm=UnitFullName(unit)
    if PublicString(name) and not secret(realm) then
        return "name:"..name.."-"..(realm or "")
    end
    if unit=="player" or unit:match("^party%d+$") or unit:match("^raid%d+$") then
        return "unit:"..unit
    end
end

local function MatchesName(button, name)
    local short, realm=UnitFullName(button.unit)
    if PublicString(short) then
        if short==name or (PublicString(realm) and short.."-"..realm==name) then return true end
    end
    return PublicString(button.name) and button.name==name
end

local function ResolveTarget(name)
    local click=clickedButton
    if click and (not buttons[click] or GetTime()-clickedAt>0.5) then click=nil end
    if PublicString(name) then
        local unit=HealBot_Panel_RaidUnitName(name)
        if not unit then unit=HealBot_Panel_RaidUnitName(name:match("^[^-]+") or name) end
        local guid
        for button in pairs(buttons) do
            if button.unit==unit or MatchesName(button,name) then
                local candidate=UnitIdentity(button)
                if not candidate or (guid and candidate~=guid) then
                    return click and MatchesName(click,name) and UnitIdentity(click) or nil
                end
                guid=candidate
            end
        end
        if guid then return guid end
    end
    if click then return UnitIdentity(click) end
end

local function Estimate(spellID)
    local name=C_Spell.GetSpellName(spellID)
    local readableName=PublicString(name)
    local isRenew=renewBase[spellID] or (readableName and name==C_Spell.GetSpellName(139))
    local isPenance=penanceBase[spellID] or (readableName and name==C_Spell.GetSpellName(402174))
    if not isRenew and not isPenance then return end
    local description=C_Spell.GetSpellDescription(spellID)
    if not PublicString(description) then description="" end
    if isRenew then
        local total, duration=description:match("([%d,]+) damage over (%d+) sec")
        if not total then
            total, duration=description:match("([%d%s]+) points de vie en (%d+)")
        end
        if total then
            duration=tonumber(duration)
            local ticks=math.floor(duration/3)
            if ticks>0 then return "renew", tonumber((total:gsub("%D","")))/ticks, ticks end
        end
        if renewBase[spellID] then return "renew",renewBase[spellID]/5,5 end
    else
        local tick=description:match("([%d,]+) healing to an ally")
            or description:match("([%d%s]+) points de vie à un allié")
        if tick then return "penance", tonumber((tick:gsub("%D",""))), 2 end
        if penanceBase[spellID] then return "penance",penanceBase[spellID],2 end
    end
end

local function Remaining(effect, now, interval, horizon)
    if not effect then return 0 end
    local passed=math.max(0,math.floor((now-effect.start)/interval+0.001))
    local within=math.floor((now-effect.start+horizon)/interval+0.001)
    return math.max(0,math.min(effect.ticks,within)-passed)*effect.amount
end

local function Update(button)
    if not enabled then return end
    local periodic=button.foreverPeriodic
    local guid=button.status.events and button.status.enabled and button.frame<10
        and button.status.current<HealBot_Unit_Status.DEAD and UnitIdentity(button)
    local amount=0
    if guid and hbv_Skins_GetFrameVar("BarIACol","IC",button.frame)>1 then
        local now=GetTime()
        amount=Remaining(renews[guid],now,3,6)
        if mendingAmount and now<mendingUntil and mendingByUnit[button.unit] then
            amount=amount+mendingAmount
        end
        if channel and channel.target==guid then amount=amount+Remaining(channel,now,1,2) end
    end
    if amount<=0 then
        if periodic then periodic:Hide() end
        return
    end

    local health=button.gref.Bar
    if not periodic then
        -- Clip estimates at full health and place them under native incoming heals.
        local clip=CreateFrame("Frame",nil,button)
        clip:SetAllPoints(health)
        clip:SetClipsChildren(true)
        periodic=CreateFrame("StatusBar",nil,clip)
        periodic:EnableMouse(false)
        button.foreverPeriodic=periodic
    end
    local clip=periodic:GetParent()
    local level=math.max(0,button.gref.InHeal:GetFrameLevel()-1)
    if clip:GetFrameLevel()~=level then clip:SetFrameLevel(level) end
    HealBot_Forever_PositionPrediction(button,periodic,health:GetStatusBarTexture(),level)
    periodic:SetMinMaxValues(0,UnitHealthMax(button.unit))
    periodic:SetValue(amount)
    local alpha=hbv_Skins_GetFrameVar("BarIACol","IA",button.frame)*button.status.alpha
    if button.range.current<=0 then alpha=alpha/3 end
    -- Use the RGB selected by HealBot's incoming-heal renderer for this bar.
    local r,g,b=button.health.inhealr,button.health.inhealg,button.health.inhealb
    periodic:SetStatusBarColor(r,g,b,HealBot_Action_BarColourAlpha(button,alpha,2))
    periodic:Show()
    drawn=drawn+1
    detail="rendered "..math.floor(amount+0.5).." estimated healing"
end

local function Refresh(guid)
    for button in pairs(buttons) do
        if UnitIdentity(button)==guid then Safe(Update,button) end
    end
end

local function Schedule(effect, interval, isRenew)
    for tick=1,effect.ticks do
        C_Timer.After(tick*interval+0.02,function()
            if isRenew then
                if renews[effect.target]~=effect then return end
            elseif channel~=effect then
                return
            end
            if tick==effect.ticks then
                if isRenew then renews[effect.target]=nil else channel=nil end
            end
            Refresh(effect.target)
        end)
    end
    Refresh(effect.target)
end

local function EndChannel(castGUID)
    if channel and channel.castGUID==castGUID then
        local target=channel.target
        channel=nil
        Refresh(target)
    end
end

local function RefreshMendingUnit(unit,refreshExisting)
    if not mendingAmount or not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return end
    local index=1
    local hasMending=false
    local spellName=C_Spell.GetSpellName(401859)
    while GetTime()<mendingUntil do
        local ok,aura=pcall(C_UnitAuras.GetAuraDataByIndex,unit,index,"HELPFUL|PLAYER")
        if not ok or secret(aura) or not aura then break end
        if type(aura)=="table" and (not canaccesstable or canaccesstable(aura)) then
            local id, name=aura.spellId,aura.name
            if (not secret(id) and (mendingAuras[id] or mendingBase[id]))
                or (PublicString(spellName) and PublicString(name) and spellName==name) then
                hasMending=true
                break
            end
        end
        index=index+1
    end
    if hasMending==not not mendingByUnit[unit] and not (refreshExisting and hasMending) then return end
    mendingByUnit[unit]=hasMending or nil
    local subscribed=buttonsByUnit[unit]
    if subscribed then
        for button in pairs(subscribed) do Safe(Update,button) end
    end
end

local function TrackButton(button,track)
    local previous=buttons[button]
    local unit=track and (PublicString(button.unit) and button.unit or true) or nil
    if previous==unit then return end
    if type(previous)=="string" then
        local old=buttonsByUnit[previous]
        old[button]=nil
        if not next(old) then buttonsByUnit[previous],mendingByUnit[previous]=nil,nil end
    end
    buttons[button]=unit
    if type(unit)=="string" then
        local subscribed=buttonsByUnit[unit] or {}
        buttonsByUnit[unit]=subscribed
        subscribed[button]=true
        if enabled and mendingAmount then Safe(RefreshMendingUnit,unit,true) end
    end
    if track and previous and button.foreverPeriodic then Safe(Update,button) end
end

local function StartMending(spellID)
    local bonus=GetSpellBonusHealing and GetSpellBonusHealing()
    if secret(bonus) or type(bonus)~="number" then bonus=0 end
    mendingAmount=mendingBase[spellID]+bonus*0.429
    mendingUntil=GetTime()+180
    for unit in pairs(buttonsByUnit) do RefreshMendingUnit(unit,true) end
    local expiry=mendingUntil
    C_Timer.After(180,function()
        if mendingUntil~=expiry then return end
        mendingAmount,mendingUntil=nil,nil
        for unit in pairs(mendingByUnit) do
            mendingByUnit[unit]=nil
            for button in pairs(buttonsByUnit[unit]) do Safe(Update,button) end
        end
    end)
end

local function ShieldSpell(spellID)
    if secret(spellID) or type(spellID)~="number" then return false end
    if shieldRanks[spellID] then return true end
    local name=C_Spell.GetSpellName(spellID)
    local shieldName=C_Spell.GetSpellName(17)
    return PublicString(name) and PublicString(shieldName) and name==shieldName
end

-- A cast can outlive the frame or raid slot that received it. Use only the
-- current unit's public identity for the lockout used by debuff coloring.
local function ShieldGUID(unit)
    local ok,guid=pcall(UnitGUID,unit)
    if ok and PublicString(guid) and guid~="nil" then return guid end
end

local function ShieldUsesSurnames()
    if not RegionalUniqueNamesEnabled then return false end
    local ok,value=pcall(RegionalUniqueNamesEnabled)
    return ok and not secret(value) and value==true
end

local function ShieldUnitName(unit,withCastNames)
    local named,short,realm=pcall(UnitFullName,unit)
    if not named or not PublicString(short) then return end
    if secret(realm) then return nil,short end
    -- Forever exposes given name and surname separately. The spell event can
    -- use their space-separated display name. Keep the existing identity key
    -- and obtain any realm-qualified display form from this specific unit.
    local display,qualified
    if withCastNames and PublicString(realm) and not short:find(" ",1,true) and ShieldUsesSurnames() then
        display=short.." "..realm
        if GetUnitName then
            local ok,unitName=pcall(GetUnitName,unit,true)
            if ok and PublicString(unitName) then
                local who,server=unitName:match("^([^-]+)%-(.+)$")
                if who==display then qualified=who.."-"..server:gsub("%s","") end
            end
        end
    end
    if not realm or realm=="" then
        local found,home=pcall(GetNormalizedRealmName)
        if found and PublicString(home) then realm=home else realm=nil end
    end
    local full=PublicString(realm) and short.."-"..realm:gsub("%s","") or nil
    local player,isPlayer=pcall(UnitIsPlayer,unit)
    local nameKey=full and player and not secret(isPlayer) and isPlayer and "name:"..full or nil
    return nameKey,short,full,display,qualified
end

local function NormalizeShieldCastName(name)
    local character,realm=name:match("^([^-]+)%-(.+)$")
    if realm then return character.."-"..realm:gsub("%s","") end
    return name
end

local function ShieldClickNameMatches(click,name)
    if not PublicString(name) then return true end
    name=NormalizeShieldCastName(name)
    return name==click.short or name==click.full or name==click.display or name==click.qualified
end

local function ShieldMatches(target,guid,name)
    if target.guid and guid then return target.guid==guid end
    return name~=nil and target.name==name
end

local function ResolveShieldTarget(name)
    if not PublicString(name) then return end
    name=NormalizeShieldCastName(name)
    local target
    for unit in pairs(buttonsByUnit) do
        local key,short,full,display,qualified=ShieldUnitName(unit,true)
        if name==short or name==full or name==display or name==qualified then
            local guid=ShieldGUID(unit)
            if not (guid or key) or (target and not ShieldMatches(target,guid,key)) then return end
            if not target then target={guid=guid,name=key}
            else target.guid,target.name=target.guid or guid,target.name or key end
        end
    end
    return target
end

local function CaptureShieldClick(frame,mouseButton,button)
    if not HealBot_Action_ForeverClickedSpell then return end
    local rank=HealBot_Action_ForeverClickedSpell(frame,mouseButton,button)
    if not rank or not shieldRanks[rank] then return end
    local unit=button.unit
    if not PublicString(unit) then return end
    local guid=ShieldGUID(unit)
    local name,short,full,display,qualified=ShieldUnitName(unit,true)
    local slot=unit=="player" or unit:match("^party%d+$") or unit:match("^raid%d+$")
    if not guid and not name and not slot then return end
    shieldClick={guid=guid,name=name,short=short,full=full,display=display,qualified=qualified,rank=rank,clicked=GetTime(),
        frame=frame,unit=unit,group=buttonsByUnit[unit],roster=shieldRoster,slot=slot and unit or nil}
    local counts=HealBot_Forever_ShieldPerf
    if counts then counts.directClick=counts.directClick+1 end
end

-- A synchronous SENT can be delivered during the secure click. The physical
-- button remains its source until its normal or emergency PostClick begins.
function HealBot_Forever_EndShieldClick(frame)
    if shieldClick and shieldClick.frame==frame then shieldClick.frame=nil end
end

local function CurrentShieldSlot(target,unit,guid,name)
    if not target or target.slot~=unit or target.roster~=shieldRoster or target.group~=buttonsByUnit[unit]
        or target.guid and guid and target.guid~=guid or target.name and name and target.name~=name then return false end
    if UnitIsConnected then
        local connected=UnitIsConnected(unit)
        if secret(connected) or not connected then return false end
    end
    return true
end

local function ShieldRecord(button)
    local unit=button.unit
    if not PublicString(unit) or not (next(shieldLockouts) or shieldSlots[unit]) then return end
    local guid=ShieldGUID(unit)
    local record=shieldLockouts[guid]
    local name
    if not record and (not guid or next(shieldNameOnly)) then
        name=ShieldUnitName(unit)
        local byName=guid and shieldNameOnly or shieldLockouts
        record=byName[name]
    end
    if not record and CurrentShieldSlot(shieldSlots[unit],unit,guid,name) then record=shieldSlots[unit] end
    return record
end

function HealBot_Forever_GetShieldLockout(button)
    local record=ShieldRecord(button)
    if record and not record.absent and GetTime()<record.start+record.duration then
        return record.start,record.duration,record.submitted
    end
end

-- A complete, public harmful scan can establish that Divine Grace, Renewed
-- Hope or another removal has already ended this particular application.
function HealBot_Forever_ConfirmShieldAbsent(button,start,removedFirstSeen)
    local pending=unresolvedShield
    if pending and (not removedFirstSeen or pending.sentAt<=removedFirstSeen) then
        local guid=ShieldGUID(button.unit)
        local name=not guid and ShieldUnitName(button.unit) or nil
        if guid or name then
            pending.absence=pending.absence or {}
            pending.absence[guid or name]=GetTime()
            if pending.application and ShieldMatches(pending,guid,name) then unresolvedShield=nil end
        end
    end
    if start then
        local record=ShieldRecord(button)
        if record and record.start==start and (removedFirstSeen and record.submitted<=removedFirstSeen
            or not removedFirstSeen and record.corroborated) then
            record.absent=true
        end
    end
end

local function QueueShieldUnit(subscribed)
    if not subscribed then return end
    for button in pairs(subscribed) do
        if button.event and button.aura and button.aura.debuff then
            button.aura.debuff.update=true
            HealBot_Events_UnitDebuff(button)
        end
    end
end

local function RefreshShieldLockouts(target)
    if not target.guid and not target.name then
        if CurrentShieldSlot(target,target.slot) then QueueShieldUnit(target.group) end
        return
    end
    for unit,subscribed in pairs(buttonsByUnit) do
        local guid=ShieldGUID(unit)
        local name
        if target.name and not (target.guid and guid) then name=ShieldUnitName(unit) end
        if ShieldMatches(target,guid,name) or CurrentShieldSlot(target,unit,guid,name) then
            QueueShieldUnit(subscribed)
        end
    end
end

local function RemoveShieldCast(cast)
    local removed=false
    if cast.guid and shieldLockouts[cast.guid]==cast then shieldLockouts[cast.guid]=nil; removed=true end
    if cast.name and shieldLockouts[cast.name]==cast then shieldLockouts[cast.name]=nil; removed=true end
    if cast.name and shieldNameOnly[cast.name]==cast then shieldNameOnly[cast.name]=nil end
    if cast.slot and shieldSlots[cast.slot]==cast then shieldSlots[cast.slot]=nil; removed=true end
    return removed
end

local function ScheduleShieldExpiration(cast)
    local duration=cast.duration
    C_Timer.After(math.max(0,cast.start+duration-GetTime()),function()
        if cast.duration==duration and RemoveShieldCast(cast) then RefreshShieldLockouts(cast) end
    end)
end

local function StoreShieldCast(cast,start)
    cast.start,cast.duration=start,lockoutDuration
    if cast.slot and CurrentShieldSlot(cast,cast.slot) then shieldSlots[cast.slot]=cast end
    if cast.guid then shieldLockouts[cast.guid]=cast end
    if cast.name then
        shieldLockouts[cast.name]=cast
        shieldNameOnly[cast.name]=not cast.guid and cast or nil
    end
    RefreshShieldLockouts(cast)
    ScheduleShieldExpiration(cast)
end

local function FinishObservedShield(cast)
    if unresolvedShield~=cast or not cast.succeeded or not cast.application or cast.ambiguous then return end
    unresolvedShield=nil
    cast.corroborated=true
    local counts=HealBot_Forever_ShieldPerf
    if counts then counts.auraMatched=counts.auraMatched+1 end
    StoreShieldCast(cast,cast.application)
end

local function ReadableTable(value)
    return not secret(value) and type(value)=="table" and (not canaccesstable or canaccesstable(value))
end

local function RenewedHopeRank()
    local specs,traits=C_SpecializationInfo,C_Traits
    if not specs or not specs.GetActiveSpecGroup or not specs.GetCombatConfigIDForSpecGroup
        or not traits or not traits.GetNodeInfo then return end
    local group=specs.GetActiveSpecGroup()
    if secret(group) or (group~=1 and group~=2) then return end
    local config=specs.GetCombatConfigIDForSpecGroup(group)
    if secret(config) or type(config)~="number" or config<1 then return end
    -- Forever's committed Renewed Hope trait (spell 425280) has one entry and
    -- applies one second of reduction per rank. Ignore allocations in progress.
    if not traits.ConfigHasStagedChanges then return end
    local staged=traits.ConfigHasStagedChanges(config)
    if secret(staged) or staged~=false then return end
    local node=traits.GetNodeInfo(config,105835)
    if not ReadableTable(node) or not ReadableTable(node.activeEntry) then return end
    local entry,rank=node.activeEntry.entryID,node.activeEntry.rank
    if secret(entry) or entry~=130564 or secret(rank) or type(rank)~="number"
        or rank%1~=0 or rank<1 or rank>5 then return end
    return rank,config
end

local function ShieldForTarget(target)
    return shieldLockouts[target.guid] or (target.guid and shieldNameOnly or shieldLockouts)[target.name]
end

local function TrackRenewedHope(event,first,second,third)
    if event=="UNIT_SPELLCAST_SENT" then
        if secret(third) or not renewedHopeHeals[third] or not PublicString(first) or not PublicString(second) then return end
        if renewedHopeCasts[second] or not next(shieldLockouts) then return end
        local target=ResolveShieldTarget(first)
        local shield=target and ShieldForTarget(target)
        if not shield or shield.absent or GetTime()>=shield.start+shield.duration then return end
        local ok,rank,config=pcall(RenewedHopeRank)
        if not ok or not rank then return end
        local heal={shield=shield,target=target,spell=third,rank=rank,config=config}
        renewedHopeCasts[second]=heal
        C_Timer.After(5,function()
            if renewedHopeCasts[second]==heal then renewedHopeCasts[second]=nil end
        end)
        return
    end
    if not PublicString(first) then return end
    local heal=renewedHopeCasts[first]
    if not heal or heal.finished then return end
    if event~="UNIT_SPELLCAST_SUCCEEDED" and event~="UNIT_SPELLCAST_FAILED"
        and event~="UNIT_SPELLCAST_FAILED_QUIET" and event~="UNIT_SPELLCAST_INTERRUPTED" then return end
    heal.finished=true
    local shield=heal.shield
    local now=GetTime()
    if event~="UNIT_SPELLCAST_SUCCEEDED" or secret(second) or second~=heal.spell
        or ShieldForTarget(heal.target)~=shield or shield.absent or now>=shield.start+shield.duration then return end
    local ok,rank,config=pcall(RenewedHopeRank)
    if not ok or rank~=heal.rank or config~=heal.config then return end
    -- This record only supplies the fallback. Public and native aura timers
    -- already show the game's updated expiration. A successful Penance cast
    -- does not identify which of its separate healing ticks landed.
    shield.duration=math.max(0,shield.duration-rank)
    if now>=shield.start+shield.duration then
        RemoveShieldCast(shield)
    else
        ScheduleShieldExpiration(shield)
    end
    RefreshShieldLockouts(shield)
end

local function MatchOwnedShield(cast,unit,aura,freshAddition)
    if not ReadableTable(aura) or secret(aura.spellId) or aura.spellId~=cast.spellID
        or secret(aura.sourceUnit) or aura.sourceUnit~="player"
        or secret(aura.isHelpful) or aura.isHelpful~=true then return end
    local duration,expiry,rate=aura.duration,aura.expirationTime,aura.timeMod
    local visibleDuration=not secret(duration) and type(duration)=="number"
    local visibleExpiry=not secret(expiry) and type(expiry)=="number"
    if visibleDuration and not (duration>0) or visibleExpiry and not (expiry>GetTime())
        or not secret(rate) and rate and rate~=1 then return end
    local start
    if visibleDuration and visibleExpiry then
        start=expiry-duration
        if secret(rate) and not freshAddition or not (start>=cast.sentAt-0.05 and start<=GetTime()+0.05) then return end
    elseif freshAddition and not secret(aura.auraInstanceID) and type(aura.auraInstanceID)=="number" then
        -- An incremental add identifies a new instance even when its clock
        -- is hidden. Bound the estimate from SENT; later delivery cannot extend it.
        start=cast.sentAt
    else return end
    local name,short,full,display,qualified=ShieldUnitName(unit,cast.sentName~=nil)
    if cast.sentName and cast.sentName~=short and cast.sentName~=full and cast.sentName~=display and cast.sentName~=qualified then return end
    local guid=ShieldGUID(unit)
    if not guid and not name then return end
    local absent=cast.absence and (cast.absence[guid] or cast.absence[name])
    if absent and absent>=start then return end
    if cast.application and not ShieldMatches(cast,guid,name) then cast.ambiguous=true; return end
    cast.guid,cast.name,cast.application=guid,name,start
    FinishObservedShield(cast)
end

local function ObservePendingShield(unit,info)
    local cast=unresolvedShield
    if GetTime()>cast.sentAt+1.5 then unresolvedShield=nil; return end
    local hint=cast.harmfulHint
    if hint and unit==hint.slot then
        local guid=ShieldGUID(unit)
        local name=hint.name and not (guid and hint.guid) and ShieldUnitName(unit) or nil
        if not CurrentShieldSlot(hint,unit,guid,name) then
            cast.harmfulHint=nil
        else
            cast.hintReads=(cast.hintReads or 0)+1
            if HealBot_Events_ObserveOwnShieldDebuff(unit,buttonsByUnit[unit]) or cast.hintReads>=2 then
                cast.harmfulHint=nil
            end
        end
    end
    if ReadableTable(info) then
        if ReadableTable(info.addedAuras) then
            local removed,updated=info.removedAuraInstanceIDs,info.updatedAuraInstanceIDs
            local fresh=not secret(info.isFullUpdate) and info.isFullUpdate==false
                and not secret(removed) and (removed==nil or ReadableTable(removed) and not next(removed))
                and not secret(updated) and (updated==nil or ReadableTable(updated) and not next(updated))
            for _,aura in ipairs(info.addedAuras) do MatchOwnedShield(cast,unit,aura,fresh) end
        end
        if not unresolvedShield or (not secret(info.isFullUpdate) and info.isFullUpdate==false
            and not (ReadableTable(info.updatedAuraInstanceIDs) and #info.updatedAuraInstanceIDs>0)) then return end
    end
    if C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID then
        -- A full update or replaced shield need not include its aura data.
        -- Bound those exact queries during a burst of unrelated unit updates.
        cast.lookups=cast.lookups or {}
        local count=cast.lookups[unit] or 0
        if count>=2 then return end
        cast.lookups[unit]=count+1
        local ok,aura=pcall(C_UnitAuras.GetUnitAuraBySpellID,unit,cast.spellID)
        if ok then MatchOwnedShield(cast,unit,aura) end
    end
end

local function ShieldClickRejection(click,spellID,name)
    if not click then return "clickAbsent" end
    if click.roster~=shieldRoster or click.group~=buttonsByUnit[click.unit] then return "clickInvalidated" end
    if not ShieldClickNameMatches(click,name) then return "clickNameMismatch" end
    if click.rank~=spellID then
        -- Some casts are reported under their base spell. Accept that spelling
        -- only inside this actual action when the client's rank map agrees.
        if not click.frame or not C_Spell or not C_Spell.GetBaseSpell then return "clickRankMismatch" end
        local ok,base=pcall(C_Spell.GetBaseSpell,click.rank)
        if not ok or secret(base) or base~=spellID then return "clickRankMismatch" end
    end
    if click.frame or click.clicked==GetTime() then return end
    -- Queued casts may be sent later. Require a fully qualified, exact public
    -- target from the click in that case; time or current mouseover alone can
    -- also describe a failed click followed by somebody else's hotkey target.
    if PublicString(name) and GetTime()-click.clicked<=1 then
        local normalized=NormalizeShieldCastName(name)
        if normalized==click.qualified or normalized==click.full or normalized==click.display then return end
    end
    return "clickLate"
end

local function TrackShieldCast(event,first,second,third)
    local counts=HealBot_Forever_ShieldPerf
    local click
    if event=="UNIT_SPELLCAST_SENT" then
        click,shieldClick=shieldClick,nil
        if PublicString(second) then shieldCasts[second]=nil end
    elseif event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_FAILED_QUIET" or event=="UNIT_SPELLCAST_INTERRUPTED" then
        -- A delayed failure for an already submitted cast can arrive during
        -- a fresh click. Only an unassigned failure can cancel that input.
        if shieldClick and not (PublicString(first) and shieldCasts[first])
            and (secret(second) or not second or second==shieldClick.rank) then shieldClick=nil end
    end
    if event=="UNIT_SPELLCAST_SENT" and ShieldSpell(third) then
        unresolvedShield=nil
        if counts then counts.sent=counts.sent+1 end
        if PublicString(second) then
            local cast=ResolveShieldTarget(first)
            if not cast and counts then
                counts.targetMissing=counts.targetMissing+1
                if secret(first) then counts.nameHidden=counts.nameHidden+1
                elseif PublicString(first) then counts.publicNameMiss=counts.publicNameMiss+1 end
            end
            local rejection=ShieldClickRejection(click,third,first)
            if not rejection then
                if not cast then
                    click.recovered=true
                    cast=click
                elseif ShieldMatches(cast,click.guid,click.name) then
                    click.guid,click.name=cast.guid or click.guid,cast.name or click.name
                    cast=click
                end
            elseif not cast and counts then
                counts[rejection]=counts[rejection]+1
            end
            if not cast then
                if shieldRanks[third] then
                    cast={sentAt=GetTime(),sentName=PublicString(first) and NormalizeShieldCastName(first) or nil}
                    if rejection=="clickLate" and click.slot and cast.sentAt-click.clicked<=1
                        and HealBot_Events_ObserveOwnShieldDebuff then
                        -- This only chooses a place to look. Painting still
                        -- requires a verified aura on that specific unit.
                        cast.harmfulHint=click
                    end
                    unresolvedShield=cast
                end
            end
            if cast then
                cast.spellID=third
                cast.submitted=cast.sentAt or GetTime()
                shieldCasts[second]=cast
                C_Timer.After(5,function()
                    if shieldCasts[second]==cast then shieldCasts[second]=nil end
                    if unresolvedShield==cast then unresolvedShield=nil end
                end)
            end
        elseif counts then
            counts.castKeyMissing=counts.castKeyMissing+1
        end
        clickedButton=nil
        return true
    end
    local cast=PublicString(first) and shieldCasts[first]
    if not cast then
        if counts and event=="UNIT_SPELLCAST_SUCCEEDED" and not secret(second) and shieldRanks[second] then counts.unpaired=counts.unpaired+1 end
        return false
    end
    if event=="UNIT_SPELLCAST_SUCCEEDED" then
        shieldCasts[first]=nil
        if counts then
            if secret(second) or second~=cast.spellID then counts.rankMismatch=counts.rankMismatch+1
            elseif cast.sentAt then counts.unpaired=counts.unpaired+1
            else
                counts.matched=counts.matched+1
                if cast.recovered then counts.clickMatched=counts.clickMatched+1 end
            end
        end
        if not secret(second) and second==cast.spellID then
            if not cast.sentAt then StoreShieldCast(cast,GetTime())
            elseif unresolvedShield==cast and GetTime()<=cast.sentAt+1.5 then
                cast.succeeded=true
                FinishObservedShield(cast)
            end
        elseif unresolvedShield==cast then
            unresolvedShield=nil
        end
        return true
    elseif event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_INTERRUPTED" or event=="UNIT_SPELLCAST_FAILED_QUIET" then
        if unresolvedShield==cast then unresolvedShield=nil end
        shieldCasts[first]=nil
        return true
    end
    return false
end

local function OnEvent(_,event,_,first,second,third)
    if TrackShieldCast(event,first,second,third) then return end
    TrackRenewedHope(event,first,second,third)
    if event=="UNIT_SPELLCAST_SUCCEEDED" and not secret(second) and mendingBase[second] then
        StartMending(second)
        return
    end
    if event=="UNIT_SPELLCAST_SENT" then
        pendingPenance=nil
        local target, castGUID, spellID=first,second,third
        sent=sent+1
        if not PublicString(castGUID) or secret(spellID) or type(spellID)~="number" then
            detail="spell or cast ID unavailable"
            return
        end
        local kind, amount, ticks=Estimate(spellID)
        if not kind or not amount then
            detail="no estimate for spell "..spellID
            return
        end
        detected=detected+1
        local guid=ResolveTarget(target)
        clickedButton=nil
        if not guid then
            detail=kind..": could not identify target"
            return
        end
        detail=kind..": waiting for confirmation"
        local cast={kind=kind,amount=amount,ticks=ticks,target=guid,castGUID=castGUID}
        casts[castGUID]=cast
        if kind=="penance" then
            cast.sentAt=GetTime()
            pendingPenance=cast
        end
        C_Timer.After(5,function() if casts[castGUID]==cast then casts[castGUID]=nil end end)
        return
    end
    local castGUID=PublicString(first) and first or nil
    local cast=castGUID and casts[castGUID]
    if event=="UNIT_SPELLCAST_CHANNEL_START" then
        channelStarts=channelStarts+1
        local spellID=second
        if not cast and pendingPenance and GetTime()-pendingPenance.sentAt<=1.5
            and not secret(spellID) and type(spellID)=="number" and (penanceChannel[spellID] or Estimate(spellID)=="penance") then
            cast=pendingPenance
        end
        if not cast or cast.kind~="penance" then
            if pendingPenance then detail="Penance channel could not be matched to its cast" end
            return
        end
        pendingPenance=nil
        casts[cast.castGUID]=nil
        if channel then EndChannel(channel.castGUID) end
        detail="penance confirmed; waiting for a visible heal bar"
        cast.castGUID=castGUID
        cast.start=GetTime()
        channel=cast
        Schedule(cast,1,false)
    elseif event=="UNIT_SPELLCAST_CHANNEL_STOP" then
        if channel then EndChannel(channel.castGUID) end
    elseif not castGUID then
        return
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" and cast and cast.kind=="renew" then
        casts[castGUID]=nil
        detail="renew confirmed; waiting for a visible heal bar"
        cast.start=GetTime()
        renews[cast.target]=cast
        Schedule(cast,3,true)
    elseif event=="UNIT_SPELLCAST_INTERRUPTED" or event=="UNIT_SPELLCAST_FAILED" then
        if pendingPenance==cast then pendingPenance=nil end
        casts[castGUID]=nil
        EndChannel(castGUID)
    end
end

local function Install()
    local events=CreateFrame("Frame")
    events:RegisterEvent("UNIT_SPELLCAST_SENT")
    for _, event in ipairs({"UNIT_SPELLCAST_SUCCEEDED","UNIT_SPELLCAST_CHANNEL_START",
        "UNIT_SPELLCAST_CHANNEL_STOP","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_FAILED"}) do
        events:RegisterUnitEvent(event,"player")
    end
    pcall(events.RegisterUnitEvent,events,"UNIT_SPELLCAST_FAILED_QUIET","player")
    events:RegisterEvent("GROUP_ROSTER_UPDATE")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("UNIT_AURA")
    events:SetScript("OnEvent",function(_,event,unit,...)
        if event=="UNIT_AURA" then
            if enabled and unresolvedShield and PublicString(unit) and buttonsByUnit[unit] then
                Safe(ObservePendingShield,unit,...)
            end
            if enabled and mendingAmount and not secret(unit) and buttonsByUnit[unit] then
                Safe(RefreshMendingUnit,unit)
            end
            return
        end
        if event=="PLAYER_ENTERING_WORLD" or event=="GROUP_ROSTER_UPDATE" then
            shieldClick=nil
            shieldRoster=shieldRoster+1
            for unit in pairs(shieldSlots) do
                shieldSlots[unit]=nil
                QueueShieldUnit(buttonsByUnit[unit])
            end
        end
        if event=="PLAYER_ENTERING_WORLD" then
            unresolvedShield=nil
            wipe(renewedHopeCasts)
            return
        end
        if event=="GROUP_ROSTER_UPDATE" then
            for unit in pairs(mendingByUnit) do Safe(RefreshMendingUnit,unit) end
            for target in pairs(renews) do
                if target:match("^unit:") then renews[target]=nil; Refresh(target) end
            end
            for id, cast in pairs(casts) do
                if cast.target:match("^unit:") then casts[id]=nil end
            end
            if pendingPenance and pendingPenance.target:match("^unit:") then pendingPenance=nil end
            if channel and channel.target:match("^unit:") then EndChannel(channel.castGUID) end
            return
        end
        if not secret(unit) and unit=="player" then Safe(OnEvent,nil,event,unit,...) end
    end)

    hooksecurefunc("HealBot_Action_ButtonPreClick",function(frame,mouseButton,button)
        shieldClick=nil
        if enabled and button and button.frame and button.frame<10 and button.status.events then
            TrackButton(button,true)
            clickedButton,clickedAt=button,GetTime()
            CaptureShieldClick(frame,mouseButton,button)
        end
    end)
    hooksecurefunc("HealBot_Action_RegisterUnitEvents",function(button)
        TrackButton(button,button.frame<10)
    end)
    hooksecurefunc("HealBot_Action_UnregisterUnitEvents",function(button)
        TrackButton(button,false)
        if button.foreverPeriodic then button.foreverPeriodic:Hide() end
    end)
    hooksecurefunc("HealBot_Action_ResetrCallsUnit",function(button)
        if buttons[button] then TrackButton(button,button.frame<10) end
    end)
    hooksecurefunc("HealBot_Action_UpdateHealthButton",function(button)
        if button.foreverPeriodic then Safe(Update,button) end
    end)
    hooksecurefunc("HealBot_Skins_ResetSkin",function(kind,button)
        if kind=="bar" and button.foreverPeriodic then Safe(Update,button) end
    end)
    for _, button in pairs(HealBot_Buttons or {}) do
        if button.frame and button.frame<10 and button.status.events then TrackButton(button,true) end
    end
    installed=true
end

SLASH_HBPERIODIC1="/hbperiodic"
SlashCmdList.HBPERIODIC=function(msg)
    if msg=="status" then
        print("HealBot Penance/Renew: "..(enabled and "on" or "off")..
              ", casts="..sent..", recognized="..detected..", channels="..channelStarts..", draws="..drawn.."; "..detail)
    elseif enabled then
        Disable()
        print("HealBot Penance/Renew disabled.")
    else
        enabled=true
        if not installed then Safe(Install) end
        if enabled then print("HealBot Penance/Renew enabled for this session.") end
    end
end

enabled=true
Safe(Install)
