local f=assert(io.open('HealBot/HealBot_CombatAuras.lua','rb'))
local source=f:read('*a'):gsub('\r\n','\n'); f:close()
local code=assert(source:match('(local function HBCA_SetRowIconOpacity%b().-\nend)'))
local env=setmetatable({HealBot_issecretvalue=function() return false end,
    hbv_Skins_GetIconBoolean=function() return false end}, {__index=_G})
local update=setfenv(assert(loadstring(code..'\nreturn HBCA_SetRowIconOpacity')),env)()
local writes=0
local good={SetAlpha=function(_,a) assert(a==.5); writes=writes+1 end}
local forbidden={IsForbidden=function() return true end,SetAlpha=function() error('forbidden') end}
local rejected={SetAlpha=function() error('client denied access') end}
local row={hbcaOpacity={icons={[good]=true,[forbidden]=true,[rejected]=true},alpha=1}}
update(row,{status={alpha=.5}})
assert(writes==1)
assert(not row.hbcaOpacity.icons[forbidden] and not row.hbcaOpacity.icons[rejected])
update(row,{status={alpha=.5}})
assert(writes==1)
print('PASS: forbidden aura children cannot abort opacity refresh or produce repeated errors')
