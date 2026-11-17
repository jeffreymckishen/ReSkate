-- Game rides replayed through this mod's own presentation(). Each fixture beside this file is a window of a ride the
-- game recorded tick by tick with TRIAL_FIT (version 1: every input presentation() reads and what it published),
-- extracted from the trial's ReSkate.log by extract_fit.py and cut by cut_fixture.py (the trial tooling, kept in
-- scratch, not shipped) with the raw rays left out, as one module that needs nothing else: its decoder and replay
-- (TFX1), its ticks, the fed-back state at its first tick and what the game published. All three were recorded by
-- f95c455c's traced runtime on 2026-11-16:
--   kerb_cross_t103_fixture  trial t103, ride 1, n=2122 to 2170: the front rolled off a kerb's top 20 cm over the road,
--                            its ray found the top again for two ticks (held, n=2135 and 2136) and its hub swung into
--                            the face as it landed (held, n=2156 and 2157). The game drew nothing.
--   kerb_climb_t121_fixture  trial t121, ride 1, n=650 to 699: the front climbed a kerb, drawn up from n=654 (lift
--                            4.0, 7.9, 11.5 cm on its first three ticks) and down again to nothing at n=698.
--   kerb_stall_t112_fixture  trial t112, ride 1, n=2246 to 2364: the front crept over a kerb's lip with short taps of
--                            the pedal, stalled and rolled back, its hub within millimetres of the lip; its ray found
--                            the top every twelve ticks or so while its tyre never touched anything. f95c455c drew the
--                            bike popping up and down at n=2327, 2336 and 2343 (lift 4.0 cm at n=2327).
--   kerb_stall_t112_noprior_fixture  AN EDITED RECORDING: the stall's window with the front's six returns onto the top
--                            before the bike rolled back (18 rows, n=2256 to 2319) replaced by unheld hits on the
--                            road straight under the same hub, as the recorded road rows read; its header says how.
--                            Its front first comes back onto the top at n=2327, the bike rolling back at 9 mm/s. In
--                            all 21 recordings the first return after a tyre left a top came with the bike still
--                            rolling forward (0.03 to 0.32 m/s), so this order is not one the game has shown; fd7983bc
--                            drew it as f95c455c drew the stall, lift 4.0 cm at n=2327 and 8.75 cm at n=2329.
-- The stall's state at n=2246 is f95c455c's own replay of the ride up to there, which equals the game's on every
-- tick; the other two start at that replay's state too. The state is used whole: f95c455c's fit holds no field this
-- runtime added (eased, away, flick, all nil there, as this runtime keeps them at those ticks when it replays the whole
-- ride itself).
--
-- presentation() is a local of plugin/ride_runtime.lua; the test reaches it through ride_runtime_presentation.lua, a
-- test-only alias of plugin/ride_runtime.lua that the test plan lays out with one line added before its final return
-- (Ride.__presentation=presentation), as it lays out ride_runtime.lua's inert alias. Nothing that ships changes.
--
-- What it checks: no tick reads an input the recording does not hold (the fixture refuses it by name); the crossing
-- and the climb are drawn exactly as the game drew them (pitch, lift, shift and hold times bit for bit, and the
-- digests of the returned pose and ground; the returned motion's differs, as its fit carries the added fields); and
-- the stall draws nothing, so no lift or pitch appears and reverses within six ticks, and no tick changes the drawn
-- bike more than the climb's largest step, with the front held on the body at each tick f95c455c drew.
local Ride=require("./ride_runtime_presentation")
local present=Ride.__presentation
local T={}
-- The bike's wheelbase in the recorded geometry (hubs at z=+-0.4658): a drawn pitch moves the far hub about this
-- many metres a radian.
local WHEELBASE=0.9316
local function lift_of(r) return r.lift or 0 end
local function pitch_of(r) return (r.pitch or 0)*WHEELBASE end
-- The largest amount a value goes past both ends of a window of up to seven rows (rising and coming back, or
-- falling and coming back, within six ticks), and the largest one-tick change.
local function reversal(rows,of)
    local most,at=0,nil
    for a=1,#rows do
        for c=a+2,math.min(#rows,a+6) do
            local ua,uc=of(rows[a]),of(rows[c])
            local hi,lo=math.max(ua,uc),math.min(ua,uc)
            for m=a+1,c-1 do
                local e=math.max(of(rows[m])-hi,lo-of(rows[m]))
                if e>most then most,at=e,rows[m].n end
            end
        end
    end
    return most,at
end
local function step(rows,of)
    local most,at=0,nil
    for i=2,#rows do
        local d=math.abs(of(rows[i])-of(rows[i-1]))
        if d>most then most,at=d,rows[i].n end
    end
    return most,at
end
function T.run()
    local cases,assertions=0,0
    local function check(ok,message)
        assertions+=1
        if not ok then error(message,2) end
    end
    check(type(present)=="function","ride_runtime_presentation.lua exports presentation")
    local function replay(name)
        local F=require("./"..name)
        local published=F.published()
        local stats=F.replay(present,{recording=true})
        check(stats.refused==nil,name..": the replay read an input the recording does not hold: "..tostring(stats.refused))
        check(stats.rows~=nil and #stats.rows==#published and stats.seeded==0,
            name..": every tick replayed from the fixture's state ("..(stats.rows and #stats.rows or 0).." of "..#published..")")
        for i,row in ipairs(stats.rows) do
            check(row.n==published[i].n and row.result=="ok",name..": tick order and result at n="..published[i].n)
        end
        return F,published,stats.rows
    end
    local function as_recorded(name,F,published,rows)
        for i,row in ipairs(rows) do
            local o=published[i]
            check(F.TFX.same(row.pitch,o.pitch) and F.TFX.same(row.lift,o.lift) and F.TFX.same(row.shift,o.shift),
                string.format("%s n=%d: drawn %s %s %s, the game drew %s %s %s",name,o.n,tostring(row.pitch),
                    tostring(row.lift),tostring(row.shift),tostring(o.pitch),tostring(o.lift),tostring(o.shift)))
            check(F.TFX.same(row.hold1,o.hold1) and F.TFX.same(row.hold2,o.hold2),
                string.format("%s n=%d: held %s %s, the game held %s %s",name,o.n,tostring(row.hold1),tostring(row.hold2),
                    tostring(o.hold1),tostring(o.hold2)))
            check(row.dpose==o.dpose and row.dground==o.dground,name..": the returned pose and ground at n="..o.n.." are the game's")
        end
    end
    -- The crossing: held twice, drawn nothing, exactly as recorded.
    cases+=1
    do
        local name="kerb_cross_t103_fixture"
        local F,published,rows=replay(name)
        as_recorded(name,F,published,rows)
        local held=0
        for _,o in ipairs(published) do if o.hold1~=nil then held+=1 end end
        check(held==4,name..": the game held the front on four ticks (n=2135, 2136, 2156, 2157), not "..held)
    end
    -- The climb: drawn exactly as recorded; its largest one-tick change bounds the stall's.
    cases+=1
    local climb_lift,climb_pitch
    do
        local name="kerb_climb_t121_fixture"
        local F,published,rows=replay(name)
        as_recorded(name,F,published,rows)
        climb_lift,climb_pitch=step(published,lift_of),step(published,pitch_of)
        check(climb_lift>.035 and climb_pitch>.035,
            string.format("%s: the game drew the climb up in steps of %.4f m lift and %.4f m at the far hub",name,climb_lift,climb_pitch))
    end
    -- The stall: nothing drawn, the front held on the body each time its ray came back onto the top.
    cases+=1
    do
        local name="kerb_stall_t112_fixture"
        local F,published,rows=replay(name)
        local drew=0
        for i,row in ipairs(rows) do
            local o=published[i]
            check(row.pitch==0 and row.lift==nil and row.shift==nil,
                string.format("%s n=%d: the stalled bike is drawn where the body has it, not pitch %s lift %s shift %s",
                    name,o.n,tostring(row.pitch),tostring(row.lift),tostring(row.shift)))
            if o.pitch~=0 or o.lift~=nil or o.shift~=nil then drew+=1
            else check(row.dpose==o.dpose and row.dground==o.dground,name..": the returned pose and ground at n="..o.n.." are the game's where it drew nothing") end
        end
        check(drew>0,name..": f95c455c drew the stall in the game")
        local held={}
        for _,row in ipairs(rows) do held[row.n]=row.hold1 end
        for _,n in ipairs({2327,2336,2343}) do
            check(held[n]~=nil,string.format("%s n=%d: the front, its ray back on the top it left, is held on the body",name,n))
        end
        local longest=0
        for _,row in ipairs(rows) do if row.hold1 then longest=math.max(longest,row.hold1) end end
        -- t112's last hold runs 19 steps, n=2343 to 2361 (0.317 s): past a quarter second, within FIT_HOLD's 0.6.
        check(longest>.31 and longest<.32 and held[2361]~=nil and held[2362]==nil,
            string.format("%s: the longest hold, %.3f s, runs 19 steps to n=2361, within FIT_HOLD",name,longest))
        local lift_rev,lift_at=reversal(rows,lift_of)
        local pitch_rev,pitch_at=reversal(rows,pitch_of)
        check(lift_rev<=.01,string.format("%s: a lift of %.4f m appears and reverses within six ticks at n=%s",name,lift_rev,tostring(lift_at)))
        check(pitch_rev<=.01,string.format("%s: a pitch of %.4f m at the far hub appears and reverses within six ticks at n=%s",name,pitch_rev,tostring(pitch_at)))
        local lift_step,ls_at=step(rows,lift_of)
        local pitch_step,ps_at=step(rows,pitch_of)
        check(lift_step<=climb_lift and pitch_step<=climb_pitch,
            string.format("%s: one tick changes the drawn bike %.4f m lift (n=%s) and %.4f m at the far hub (n=%s), more than the climb's",
                name,lift_step,tostring(ls_at),pitch_step,tostring(ps_at)))
    end
    -- The stall, edited: no return onto the top before the bike rolls back, so no earlier hold. Its front is held on
    -- the body at its first return all the same, from what the wheel is (away from the top it left, still beside it),
    -- not from an earlier hold in the same creep.
    cases+=1
    do
        local name="kerb_stall_t112_noprior_fixture"
        local F=require("./"..name)
        check(#F.edited==18 and F.edited[1]==2256 and F.edited[#F.edited]==2319,name..": the 18 edited front rows are n=2256 to 2319")
        local away_at={}
        local stats=F.replay(present,{recording=true,on_tick=function(t,row,_,_,_,motion2)
            local f=motion2 and motion2.fit and motion2.fit[1]
            away_at[t.n]=f~=nil and f.away==true and f.left~=nil
        end})
        check(stats.refused==nil and stats.rows~=nil and #stats.rows==#F.published() and stats.seeded==0,
            name..": every tick replayed from the fixture's state: "..tostring(stats.refused))
        local rows=stats.rows
        for _,row in ipairs(rows) do
            check(row.result=="ok",name..": the result at n="..row.n)
            check(row.pitch==0 and row.lift==nil and row.shift==nil,
                string.format("%s n=%d: the stalled bike, first back on the top after it rolled back, is drawn where the body has it, not pitch %s lift %s shift %s",
                    name,row.n,tostring(row.pitch),tostring(row.lift),tostring(row.shift)))
            if row.n<2327 then check(row.hold1==nil,string.format("%s n=%d: no hold before n=2327 (held %s)",name,row.n,tostring(row.hold1))) end
        end
        local held={}
        for _,row in ipairs(rows) do held[row.n]=row.hold1 end
        check(away_at[2326]==true,name..": at n=2326 the front is away from the top it left, the top still remembered")
        for _,n in ipairs({2327,2336,2343}) do
            check(held[n]~=nil,string.format("%s n=%d: the front, its ray back on the top it left, is held on the body",name,n))
        end
    end
    return {cases=cases,assertions=assertions}
end
return T
