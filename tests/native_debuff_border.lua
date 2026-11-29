-- Run from the repository root with Lua 5.1 and mocked native AuraContainers.
local combat, monitoring, inRange=false, true, true
local hooks={}
local eventFrame
local created=0
local env=setmetatable({SlashCmdList={}}, {__index=_G})

local function widget()
    local f={points={},textures={},dispel={},shown=false}
    function f:SetPoint(...) self.points[#self.points+1]={...} end
    function f:SetAllPoints(anchor) self.anchor=anchor end
    function f:SetWidth(width) self.width=width end
    function f:SetHeight(height) self.height=height end
    function f:SetSize(width,height) self.width,self.height=width,height end
    function f:SetColorTexture(...) self.color={...} end
    function f:SetParent() end
    function f:SetDrawLayer() end
    function f:SetAlpha(alpha) self.alpha=alpha end
    function f:SetShown(shown) self.shown=shown end
    function f:Hide() self:SetShown(false) end
    function f:SetFrameLevel() end
    function f:GetFrameLevel() return 5 end
    function f:SetMouseClickEnabled(value) self.mouseClick=value end
    function f:SetMouseMotionEnabled(value) self.mouseMotion=value end
    function f:SetUnit(unit) self.unit=unit end
    function f:UpdateAllAuras() end
    function f:RegisterEvent(event) if event=="PLAYER_REGEN_ENABLED" then eventFrame=self end end
    function f:RegisterUnitEvent() end
    function f:SetScript(_,callback) self.onEvent=callback end
    function f:SetEnabled(enabled)
        assert(not combat,"AuraContainer changed during combat")
        self.enabled=enabled
    end
    function f:CreateTexture()
        local texture=widget()
        self.textures[#self.textures+1]=texture
        return texture
    end
    function f:AddDispelTypeTexture(texture,options)
        assert(not combat,"Dispel texture registered during combat")
        assert(not self.dispel[texture],"Dispel texture registered twice")
        self.dispel[texture]=options
    end
    function f:RemoveDispelTypeTexture(texture)
        assert(self.dispel[texture],"Missing old Dispel texture binding")
        self.dispel[texture]=nil
    end
    function f:AddAuraGroup(_,filter,options)
        self.filter,self.options=filter,options
        self.aura=widget()
        options.initializeFrame(self.aura)
    end
    return f
end

env.HEALBOT_FOREVER=true
env.InCombatLockdown=function() return combat end
env.HealBot_issecretvalue=function() return false end
env.CreateFrame=function()
    assert(not combat,"Native frame created during combat")
    created=created+1
    return widget()
end
env.hooksecurefunc=function(name,callback) hooks[name]=callback end
env.CreateColor=function(r,g,b) return {r=r,g=g,b=b} end
env.Enum={CustomAuraButtonDispelTypeTextureStyle={PreserveAsset=3}}
env.AuraContainerSortMethod={UnitFrameDebuff=2}
env.HealBot_Unit_Status={PLUGINBARCOL=15}
env.HealBot_Forever_GetDebuffTypes=function() return {Magic=true,Disease=true},"Magic,Disease" end
env.HealBot_Forever_DebuffsEnabled=function() return monitoring end
env.HealBot_Range_WarnInRange=function(_,_,range) return inRange and range==2 end
env.HealBot_Events_UnitDebuff=function() end
env.HealBot_Globals={CustomDebuffsShowBarCol={DEFAULT=4}}
env.HealBot_Config_Cures={CDCshownHB=true,WarnRange_Bar=2,CDCBarColour={
    Magic={R=0.8,G=0.05,B=0.01}, Disease={R=0.1,G=0.2,B=0.65},
}}

setfenv(assert(loadfile("HealBot/HealBot_ForeverFrames.lua")),env)()

local bar, fill=widget(), widget()
function bar:GetStatusBarTexture() return fill end
local button={unit="party1",frame=1,status={events=true,alpha=0.9,current=5},special={},
    gref={Bar=bar,Top=widget(),txt={}},aura={debuff={}}}
for _,key in ipairs({"text","text2","text3","text4","text5"}) do button.gref.txt[key]=widget() end

local function changeMode(mode)
    env.HealBot_Globals.CustomDebuffsShowBarCol.DEFAULT=mode
    hooks.HealBot_Options_CDCUpdateAll()
end

local function assertOutline(container, filter)
    assert(container.filter==filter and container.unit==button.unit)
    assert(container.options.maxFrameCount==1 and container.options.sortMethod==env.AuraContainerSortMethod.UnitFrameDebuff)
    assert(container.options.candidateFilters.includeDispelTypes.Magic and container.options.candidateFilters.includeDispelTypes.Disease)
    assert(not container.mouseClick and not container.mouseMotion and not container.aura.mouseClick and not container.aura.mouseMotion)
    assert(#container.aura.textures==4)
    local edges={}
    for _,texture in ipairs(container.aura.textures) do
        local options=assert(container.aura.dispel[texture])
        assert(options.style==env.Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset)
        assert(options.customDispelColorMap.Magic.r==env.HealBot_Config_Cures.CDCBarColour.Magic.R)
        assert(options.customDispelColorMap.Disease.b==env.HealBot_Config_Cures.CDCBarColour.Disease.B)
        local a,b=unpack(texture.points)
        assert(#texture.points==2 and a[2]==bar and b[2]==bar and a[1]==a[3] and b[1]==b[3])
        assert(not texture.anchor)
        edges[a[1].."-"..b[1]]=texture
    end
    assert(edges["TOPLEFT-TOPRIGHT"].height==2 and edges["BOTTOMLEFT-BOTTOMRIGHT"].height==2)
    assert(edges["TOPLEFT-BOTTOMLEFT"].width==2 and edges["TOPRIGHT-BOTTOMRIGHT"].width==2)
end

hooks.HealBot_Action_RegisterUnitEvents(button)
local fills=button.foreverDebuffs
assert(fills.all.shown and fills.all.aura.textures[1].anchor==fill)
assert(button.foreverDebuffHandoff==button.unit)
changeMode(3)
assert(button.foreverDebuffs==fills and fills.all.shown)

changeMode(5)
local outlines=button.foreverDebuffs
assert(outlines.all.shown and not button.foreverDebuffHandoff)
assert(not fills.all.shown and not fills.all.enabled and not fills.dispel.enabled)
assertOutline(outlines.all,"HARMFUL")
assertOutline(outlines.dispel,"HARMFUL|RAID")

local before=created
env.HealBot_Config_Cures.CDCBarColour.Magic.R=0.9
hooks.HealBot_SetCDCBarColours()
assert(created==before and button.foreverDebuffs==outlines)
assertOutline(outlines.all,"HARMFUL")
assertOutline(outlines.dispel,"HARMFUL|RAID")

combat=true
eventFrame.onEvent(nil,"PLAYER_REGEN_DISABLED")
env.HealBot_Config_Cures.IgnoreCannotDispell=true
env.HealBot_Forever_UpdateDebuffOverlay(button)
assert(not outlines.all.shown and outlines.dispel.shown)
inRange=false
env.HealBot_Forever_UpdateDebuffOverlay(button)
assert(not outlines.dispel.shown)
inRange=true
monitoring=false
env.HealBot_Forever_UpdateDebuffOverlay(button)
assert(not outlines.dispel.shown)
monitoring=true
button.aura.debuff={scanUnit=button.unit,scanCombat=true,id=6788}
hooks.HealBot_Aura_CheckUnitDebuffs(button)
assert(not outlines.dispel.shown,"Native border overlapped the readable warning")
button.aura.debuff.id=0
hooks.HealBot_Aura_CheckUnitDebuffs(button)
assert(outlines.dispel.shown,"Native border stayed hidden after the readable warning cleared")

changeMode(4)
assert(not outlines.dispel.shown and created==before)
changeMode(5)
assert(outlines.dispel.shown and created==before)
changeMode(4)
combat=false
eventFrame.onEvent(nil,"PLAYER_REGEN_ENABLED")
assert(not outlines.dispel.enabled)
assert(button.foreverDebuffs.dispel.aura.textures[1].anchor==fill and button.foreverDebuffs.dispel.shown)
assert(button.foreverDebuffHandoff==button.unit)
print("PASS: Forever native dispel borders preserve fill modes, palette, public warnings and combat-safe settings")
