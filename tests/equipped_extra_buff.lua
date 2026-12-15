local f=assert(io.open('HealBot/HealBot.lua','rb'))
local source=f:read('*a'):gsub('\r\n','\n'); f:close()
local env=setmetatable({HealBot_ItemsInBags={[1]=true}}, {__index=_G})
setfenv(assert(loadstring(assert(source:match('(function HealBot_IsItemInBag%b().-\nend)')))),env)()
assert(env.HealBot_IsItemInBag(1))
assert(not env.HealBot_IsItemInBag(nil))
assert(not env.HealBot_IsItemInBag(2))
env.C_Item={IsEquippedItem=function(id) return id==2 end}
assert(env.HealBot_IsItemInBag(2))
assert(not env.HealBot_IsItemInBag(3))
env.C_Item=nil
env.IsEquippedItem=function(id) return id==2 end
assert(env.HealBot_IsItemInBag(2))
print('PASS: extra buffs recognize bag and equipped items with modern and legacy APIs')
