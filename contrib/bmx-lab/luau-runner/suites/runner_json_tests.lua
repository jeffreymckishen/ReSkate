-- runner_json against what the Host's to_json and RapidJSON writer give for the same values, so the
-- suites that use it in place of reskate.json and reskate.storage see the Host's text and refusals.
local Json=require("./runner_json")
local suite={}

function suite.run()
    local cases,assertions=0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    for _,row in {
        {{},"{}"},{{1,2,3},"[1,2,3]"},{{b=1,a={true,false}},'{"a":[true,false],"b":1}'},
        {{["10"]=1,["9"]=2},'{"10":1,"9":2}'},{{x={y={}}},'{"x":{"y":{}}}'},
        {0,"0"},{-0.0,"0"},{-7,"-7"},{9007199254740992,"9007199254740992"},
        {0.1,"0.1"},{-2.5,"-2.5"},{123456.789,"123456.789"},{1e-6,"0.000001"},{1e-7,"1e-7"},{1.5e-7,"1.5e-7"},
        {1e20,"100000000000000000000.0"},{1e21,"1e21"},{1.5e300,"1.5e300"},{9007199254740994,"9007199254740994.0"},
        {vector.create(1,-2,0.5),"[1.0,-2.0,0.5]"},
        {"plain","\"plain\""},{"q\"b\\s/","\"q\\\"b\\\\s/\""},{"\n\t\1\31","\"\\n\\t\\u0001\\u001F\""},
    } do
        check(Json.encode(row[1])==row[2],"encode gives the Host's text "..row[2])
    end
    cases+=1
    for _,bad in {0/0,math.huge,{1,nil,3},{1,2,x=3},{[1.5]=1},print,newproxy(),{vector.create(0/0,0,0)},"\255"} do
        check(not pcall(Json.encode,bad),"encode refuses what the Host refuses: "..typeof(bad))
    end
    local deep={} local at=deep
    for _=1,32 do at.next={} at=at.next end
    check(pcall(Json.encode,deep),"32 levels of nesting encode")
    at.next={}
    check(not pcall(Json.encode,deep),"a 33rd level is refused")
    cases+=1
    local original={list={1,2},object={a=-0.0,v=vector.create(1,2,3)},empty={}}
    local copied=Json.copy(original)
    check(copied~=original and copied.list~=original.list and copied.list[2]==2,"copy is a new table tree")
    check(1/copied.object.a>0 and copied.object.v[1]==1 and copied.object.v[3]==3,"copy gives back zero for negative zero and a list for a vector")
    check(next(copied.empty)==nil,"an empty table comes back empty")
    check(not pcall(Json.copy,{f=print}) and not pcall(Json.copy,{0/0}),"copy refuses what storage refuses")
    cases+=1
    return {cases=cases,assertions=assertions,native_actions=0}
end

return suite
