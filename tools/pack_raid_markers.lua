-- Run from the repository root with Lua 5.1 when the target icon art changes.
-- The source TGAs use bottom-up RLE scanlines. Copy their packets verbatim.
local names={"Star","Circle","Diamond","Triangle","Moon","Square","Cross","Skull"}
local function rows(path)
    local file=assert(io.open(path,"rb"))
    local data=file:read("*a")
    file:close()
    assert(data:sub(1,18)==string.char(0,0,10)..string.rep("\0",9)..string.char(64,0,64,0,32,8),
           "Expected 64x64 BGRA RLE icon: "..path)
    local result,pos={},19
    for y=1,64 do
        local first,count=pos,0
        while count<64 do
            local tag=data:byte(pos)
            local n=tag%128+1
            pos=pos+1+(tag>=128 and 4 or 4*n)
            count=count+n
        end
        assert(count==64 and pos<=#data+1,"Invalid scanline in "..path)
        result[y]=data:sub(first,pos-1)
    end
    return result
end

local header=string.char(0,0,10)..string.rep("\0",9)..string.char(0,1,0,1,32,8)
local transparent=string.char(191,0,0,0,0) -- one run of 64 transparent pixels
for style=1,3 do
    local folder="HealBot/Images/target/"..style.."/"
    local icons={}
    for id,name in ipairs(names) do icons[id]=rows(folder..name..".tga") end
    -- Sheet 0 is the normal single-texture path. For a filtered frame each
    -- enabled sheet has only its original cell populated, at the same index.
    for sheet=0,8 do
        local out=assert(io.open(folder.."Markers"..sheet..".tga","wb"))
        out:write(header)
        for row=3,0,-1 do
            for y=1,64 do
                for col=1,4 do
                    local id=row*4+col
                    local icon=(sheet==0 or sheet==id) and icons[id]
                    out:write(icon and icon[y] or transparent)
                end
            end
        end
        out:write(string.rep("\0",8),"TRUEVISION-XFILE.\0")
        assert(out:close())
    end
end
