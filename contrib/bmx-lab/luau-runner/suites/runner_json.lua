-- reskate.json.encode as the plugin Host has it, and copy(), the value a Host JSON round trip such as
-- reskate.storage gives back, for suites the Luau runner runs without the Host. Both accept exactly
-- what to_json in Extension/Plugins/plugin_api.cpp accepts: a list is keys 1 to n and nothing else,
-- any other table needs string keys, numbers are finite, a vector becomes [x, y, z], tables nest at
-- most 32 deep, and functions, userdata, threads and buffers are refused. Tables are read raw, as
-- lua_next and lua_objlen read them. encode writes RapidJSON's compact text: object keys in byte order,
-- a whole number up to 2^53 as an integer, any other number and every vector part as RapidJSON writes a
-- double. Its digits are the shortest that read back exactly, which RapidJSON's Grisu2 matches nearly
-- always; a suite that needs the Host's exact bytes still needs the Host.
local Json={}

local MAX_DEPTH=32
local INTEGER_LIMIT=9007199254740992
local ESCAPES={['"']='\\"',["\\"]="\\\\",["\b"]="\\b",["\f"]="\\f",["\n"]="\\n",["\r"]="\\r",["\t"]="\\t"}

local function refuse(message) error(message,0) end

local function finite(value)
    if value~=value or value==math.huge or value==-math.huge then refuse("JSON has no NaN or infinity") end
end

-- RapidJSON's Prettify of the shortest digits: plain up to 21 integer digits, 0.00ddd down to
-- 10^-6, otherwise d.ddde<exponent>; whole doubles keep ".0".
local function double_text(value)
    finite(value)
    if value==0 then return 1/value<0 and "-0.0" or "0.0" end
    local sign=value<0 and "-" or ""
    local magnitude=math.abs(value)
    local mantissa,exponent
    for precision=0,16 do
        local text=string.format("%."..precision.."e",magnitude)
        if tonumber(text)==magnitude then
            mantissa,exponent=string.match(text,"^([%d%.]+)e([-+]%d+)$")
            break
        end
    end
    local digits=string.gsub((string.gsub(mantissa,"%.","")),"0+$","")
    local count=#digits
    local point=tonumber(exponent)+1 -- the value is 0.<digits> x 10^point
    local text
    if point>=count and point<=21 then text=digits..string.rep("0",point-count)..".0"
    elseif point>0 and point<=21 then text=string.sub(digits,1,point).."."..string.sub(digits,point+1)
    elseif point>-6 and point<=0 then text="0."..string.rep("0",-point)..digits
    elseif count==1 then text=digits.."e"..(point-1)
    else text=string.sub(digits,1,1).."."..string.sub(digits,2).."e"..(point-1) end
    return sign..text
end

local function number_text(value)
    finite(value)
    if value==math.floor(value) and math.abs(value)<=INTEGER_LIMIT then return string.format("%d",value) end
    return double_text(value)
end

local function string_text(value)
    if utf8.len(value)==nil then refuse("Cannot encode JSON string as UTF-8") end
    local escaped=string.gsub(value,'[\0-\31"\\]',function(c) return ESCAPES[c] or string.format("\\u%04X",string.byte(c)) end)
    return '"'..escaped..'"'
end

-- "list" and its length, or "object" once every key is a string, exactly as to_json decides.
local function shape(value)
    local length=rawlen(value)
    local list,count=length>0,0
    for key in next,value do
        count+=1
        if type(key)~="number" or key~=math.floor(key) or key<1 or key>length then list=false end
    end
    if list and count==length then return "list",length end
    for key in next,value do
        if type(key)~="string" then refuse("only a list (keys 1 to n) or a table with string keys can be turned into JSON") end
    end
    return "object"
end

local function write(value,depth,out)
    if depth>MAX_DEPTH then refuse("tables nested deeper than 32 cannot be turned into JSON") end
    local kind=type(value)
    if kind=="nil" then table.insert(out,"null")
    elseif kind=="boolean" then table.insert(out,value and "true" or "false")
    elseif kind=="number" then table.insert(out,number_text(value))
    elseif kind=="string" then table.insert(out,string_text(value))
    elseif kind=="vector" then
        table.insert(out,"["..double_text(value.x)..","..double_text(value.y)..","..double_text(value.z).."]")
    elseif kind=="table" then
        local form,length=shape(value)
        if form=="list" then
            table.insert(out,"[")
            for index=1,length do
                if index>1 then table.insert(out,",") end
                write(rawget(value,index),depth+1,out)
            end
            table.insert(out,"]")
        else
            local keys={}
            for key in next,value do table.insert(keys,key) end
            table.sort(keys)
            table.insert(out,"{")
            for index,key in keys do
                if index>1 then table.insert(out,",") end
                table.insert(out,string_text(key)..":")
                write(rawget(value,key),depth+1,out)
            end
            table.insert(out,"}")
        end
    else refuse("a "..kind.." cannot be turned into JSON") end
end

local function copy(value,depth)
    if depth>MAX_DEPTH then refuse("tables nested deeper than 32 cannot be turned into JSON") end
    local kind=type(value)
    if kind=="nil" or kind=="boolean" or kind=="string" then return value end
    if kind=="number" then
        finite(value)
        -- A whole number travels as an integer, so negative zero comes back as zero.
        if value==math.floor(value) and math.abs(value)<=INTEGER_LIMIT then return value+0 end
        return value
    end
    if kind=="vector" then
        finite(value.x) finite(value.y) finite(value.z)
        return {value.x,value.y,value.z}
    end
    if kind~="table" then refuse("a "..kind.." cannot be turned into JSON") end
    local form,length=shape(value)
    local out={}
    if form=="list" then
        for index=1,length do out[index]=copy(rawget(value,index),depth+1) end
    else
        for key,item in next,value do out[key]=copy(item,depth+1) end
    end
    return out
end

function Json.encode(value)
    local out={}
    write(value,0,out)
    return table.concat(out)
end

function Json.copy(value) return copy(value,0) end

return table.freeze(Json)
