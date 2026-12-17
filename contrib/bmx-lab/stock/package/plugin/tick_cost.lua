-- What the mod's own tick costs, and how long the stages of a Mount take, for the log of any PC. main.lua times the
-- sections of its tick handler: begin() first, lap(1) after the Entry's step, lap(2) after the parked bike, lap(3)
-- after the Y button, lap(4) after the score line, lap(5) after the help read, and finish() last, after the Entry's
-- tick_done, so section 6 is tick_done and whatever main.lua does around it.
--
-- The clock is reskate.time.now, the SDK's steady clock in milliseconds (Extension/Plugins/plugin_runtime.cpp now_ms),
-- the clock the Entry's frame clock (bmx_playable_entry.lua frame) and Core already read. Luau's os.clock is in the
-- SDK's sandbox too (plugin_vm.cpp opens the standard libraries and nothing removes it), but every constructed suite
-- that runs main.lua fakes reskate.time.now and none fakes os.clock: with os.clock the numbers there, and whether the
-- early riding line below is written, would depend on how fast the PC running the suites is. A clock that is
-- missing, raises, goes backwards or is not finite costs only the numbers: that tick counts as unmeasured, and a
-- stage with no measured tick says so. A tick whose first read is no later than the last tick's first read is
-- unmeasured too (the clock went back or stood still between ticks, which a steady clock read a frame apart does
-- not do), and a stage time, a Mount's total or the survey-to-Spawn window that spans such a tick, or a tick with no
-- first read, is unmeasured rather than a difference of two readings either side of the fault. A jump back shorter
-- than the time between two ticks' first reads cannot be told from a tick, and is not caught. Nothing here raises
-- into the tick.
--
-- A riding tick allocates nothing here: the numbers live in tables made once in new(), sections are numbers and not
-- names, and a stage is found from the Entry's phase through a table made once. Strings are built only for a line.
--
-- The stage of a tick is the Entry's phase when its step began, which the Entry hands over (began): riding, mounting
-- (a step-off and every phase of a Mount up to riding), returning, and the rest (idle, on the skateboard, a parked
-- bike drawn, a stopped or refused Mount). The tick on which the stage changes belongs to the stage it began in, so
-- the tick that saw a ride end is a riding tick and the tick that saw riding begin is a mounting one.
--
-- Rides and Mounts begin and end where the Entry already notices its own phase and Core's change, for its lifecycle
-- line (lifecycle), so this adds no work to a tick for them. Each such change is dated by the clock read after the
-- Entry's step that logged it (lap 1), which is where that lifecycle line was written.
--
-- Per stage: ticks, the mean and the longest of the mod's own time a tick (begin to finish), the mean of each section,
-- and the worst mean over a 1 s window. The window is formed as the SDK forms its own (plugin_vm.cpp Plugin::tick):
-- each tick's time is added and counted, the window starts at its first tick's start, and the tick that begins 1000 ms
-- or more after that start closes it, counted in it, and the next window starts at that tick. It differs in that it
-- holds only the tick handler's time between begin() and finish(), not the SDK's own work round the call nor the
-- draw, action and menu callbacks the SDK also counts; that each stage has its own windows, begun afresh each time the
-- stage is entered, so a window holds only that stage's ticks, and a part window at a stage's end is not counted; and
-- that an unmeasured tick adds nothing to it, and one with no usable first read ends the window it falls in uncounted
-- (a window across a clock fault would hold more or less than 1 s). The SDK's limit is a time budget the plugin cannot read, so nothing here
-- names one or compares a number with it (README.md, "What the mod's ticks cost").
--
-- Lines, each one line of at most MAX_LINE characters with its "[BMX] " (cut there if ever longer), through the same reskate.log the Entry's trace uses:
-- - a ride's end (the Entry left riding for any reason, or the mod unloaded during it): the riding numbers of that ride;
-- - a Mount's end (riding began, or the Mount stopped or was refused after it was accepted): how long each of its
--   stages took and the survey-to-Spawn window, with the tick cost of its ticks and of the returning and rest ticks
--   since the last such line;
-- - and, only while a ride's 1 s window is worse than EARLY_MS and the worst of the ride so far, at most once every
--   EARLY_GAP_MS, the riding numbers so far. The SDK runs no unload handler of a plugin it has stopped for its tick
--   cost (plugin_vm.cpp: Plugin::stop only marks it stopped, and Plugin::unload calls the handlers only of a running
--   plugin before it closes the VM), so a ride on a PC too slow for the budget would otherwise end with no line at all.
--   EARLY_MS is only when to speak: on the developer's PC the trial profiler measured a riding tick of about 3.5 ms,
--   so a ride like those there writes nothing until it ends.
local TickCost={}
local SECTIONS=6
local RIDING,MOUNTING,RETURNING,REST=1,2,3,4
TickCost.SECTIONS=SECTIONS
TickCost.RIDING,TickCost.MOUNTING,TickCost.RETURNING,TickCost.REST=RIDING,MOUNTING,RETURNING,REST
TickCost.MAX_LINE=900
TickCost.EARLY_MS=4.5
TickCost.EARLY_GAP_MS=10000
local WINDOW_MS=1000
local SECTION_NAMES=table.freeze({"entry","parked","y","score","help","rest"})
local STAGE_OF=table.freeze({riding=RIDING,stepping_off=MOUNTING,preparing=MOUNTING,surveying=MOUNTING,
    awaiting_mount=MOUNTING,mounting=MOUNTING,returning=RETURNING})
-- The stages of a Mount, in the order they come. The Entry's own phases name the first four; while the Entry is
-- mounting, Core's phase (the facade's startup included) names the rest.
local STEP_OFF,PREPARING,SURVEY,WAITING,STARTUP,ARMED,CAPTURING,SPAWNING=1,2,3,4,5,6,7,8
local PARTS=8
local PART_NAMES=table.freeze({"step-off","preparing","survey","wait for Mount","startup","Core armed","capturing","spawning"})
local ENTRY_PART=table.freeze({stepping_off=STEP_OFF,preparing=PREPARING,surveying=SURVEY,awaiting_mount=WAITING})
local CORE_PART=table.freeze({startup=STARTUP,armed=ARMED,capturing=CAPTURING,spawning=SPAWNING})
local function finite(v) return type(v)=="number" and v==v and v>-math.huge and v<math.huge end
-- A number for a line: at most 9 digits before the point, so no number can make a line long.
local function num(v,places)
    if not finite(v) then return "?" end
    if v>999999999 then return ">999999999" end
    if v<-999999999 then return "<-999999999" end
    return string.format("%."..places.."f",v)
end
local function stats_new()
    return {ticks=0,measured=0,sum=0,longest=-1,sections=table.create(SECTIONS,0),
        wstart=nil,wsum=0,wmeasured=0,windows=0,worst=-1,last_window=-1}
end
local function stats_clear(s)
    s.ticks,s.measured,s.sum,s.longest=0,0,0,-1
    for i=1,SECTIONS do s.sections[i]=0 end
    s.wstart,s.wsum,s.wmeasured,s.windows,s.worst,s.last_window=nil,0,0,0,-1,-1
end
-- The numbers of one stage for a line. The section means come in SECTION_NAMES order; a line names that order once.
local SECTION_LEGEND="sections "..table.concat(SECTION_NAMES,"/")
local function stats_text(s)
    if s.ticks==0 then return "0 ticks" end
    if s.measured==0 then return string.format("%d ticks, unmeasured",s.ticks) end
    local head=s.measured==s.ticks and string.format("%d ticks",s.ticks)
        or string.format("%d ticks (%d measured)",s.ticks,s.measured)
    local parts={}
    for i=1,SECTIONS do parts[i]=num(s.sections[i]/s.measured,3) end
    return string.format("%s, mean %s ms, longest %s ms, worst 1 s %s, sections %s ms",head,num(s.sum/s.measured,3),
        num(s.longest,3),s.windows>0 and num(s.worst,3).." ms of "..string.format("%d",s.windows) or "none complete",
        table.concat(parts,"/"))
end
-- reskate is the SDK table (main.lua passes it); clock, given only by suites, replaces reskate.time.now. It is looked
-- up at each read, so a time API added or replaced after this is made is still read.
function TickCost.new(R,clock)
    local object={}
    local stats={stats_new(),stats_new(),stats_new(),stats_new()}
    local section=table.create(SECTIONS,0)
    local open,valid,t0,last,lap1=false,false,nil,nil,nil
    local tick_n=0
    -- The stage the last tick was given, and the one the Entry gave this tick (nil until it does).
    local stage,given=REST,nil
    -- Flags set during a tick, for finish(): the Entry's lifecycle line showed a ride or a Mount end, or riding begin.
    local ride_ended,ride_began,mount_ended=nil,false,nil
    -- A change of the Entry's or Core's phase logged in this tick's Entry step, dated at lap 1.
    local pending_part,pending_end=nil,nil
    -- The Mount under way: open, its current stage, when and at which tick that began, each stage's ms and ticks.
    local mount={open=false,part=nil,part_at=nil,part_tick=nil,part_faults=0,start_at=nil,start_tick=nil,start_faults=0,
        ms=table.create(PARTS,0),ticks=table.create(PARTS,0),seen=table.create(PARTS,false),
        unknown=table.create(PARTS,false),total_ms=nil,total_ticks=nil,outcome=nil}
    local survey_at,checked_at,survey_faults=nil,nil,0
    -- The last tick's first read, and how many ticks had no first read or one no later than that (faults): a date
    -- taken before a fault and one after it are not compared.
    local prev_begin,faults=nil,0
    local rides,mounts=0,0
    local riding_open=false
    local early_at=nil
    local function read()
        local fn=clock
        if fn==nil then
            local time=type(R)=="table" and R.time or nil
            fn=type(time)=="table" and time.now or nil
        end
        if type(fn)~="function" then return nil end
        local ok,v=pcall(fn)
        if ok and finite(v) and v>=0 then return v end
        return nil
    end
    local function write(line)
        if type(R)~="table" or type(R.log)~="function" then return end
        pcall(R.log,string.sub("[BMX] "..line,1,TickCost.MAX_LINE))
    end
    -- One measured or unmeasured tick into a stage's numbers, and its window.
    local function account(s,own)
        s.ticks+=1
        if own then
            s.measured+=1;s.sum+=own
            if own>s.longest then s.longest=own end
            for i=1,SECTIONS do s.sections[i]+=section[i] end
        end
        s.last_window=-1
        -- A tick with no first read breaks the window it falls in: that part window is not counted.
        if t0==nil then s.wstart,s.wsum,s.wmeasured=nil,0,0 return end
        if own then s.wsum+=own;s.wmeasured+=1 end
        if s.wstart==nil then s.wstart=t0
        elseif t0-s.wstart>=WINDOW_MS then
            if s.wmeasured>0 then
                local mean=s.wsum/s.wmeasured
                s.windows+=1;s.last_window=mean
                if mean>s.worst then s.worst=mean end
            end
            s.wstart,s.wsum,s.wmeasured=t0,0,0
        end
    end
    local function part_close(at)
        local p=mount.part
        if not p then return end
        if at and mount.part_at and at>=mount.part_at and faults==mount.part_faults then
            mount.ms[p]+=at-mount.part_at
        else mount.unknown[p]=true end
        mount.ticks[p]+=tick_n-mount.part_tick
    end
    local function part_enter(p,at)
        if mount.part==p then return end
        part_close(at)
        mount.part,mount.part_at,mount.part_tick,mount.part_faults=p,at,tick_n,faults
        mount.seen[p]=true
    end
    local function mount_reset()
        mount.open,mount.part,mount.part_at,mount.part_tick,mount.start_at,mount.start_tick=false,nil,nil,nil,nil,nil
        for i=1,PARTS do mount.ms[i],mount.ticks[i],mount.seen[i],mount.unknown[i]=0,0,false,false end
        mount.total_ms,mount.total_ticks,mount.outcome=nil,nil,nil
    end
    -- A logged change, now dated: at is lap 1's read, or nil when it could not be read.
    local function apply(at)
        local p,ending=pending_part,pending_end
        pending_part,pending_end=nil,nil
        if p then
            if not mount.open then
                mount_reset();mount.open=true;mount.start_at,mount.start_tick,mount.start_faults=at,tick_n,faults
            end
            part_enter(p,at)
        end
        if ending and mount.open then
            part_close(at)
            mount.part=nil
            mount.total_ms=at and mount.start_at and at>=mount.start_at and faults==mount.start_faults
                and at-mount.start_at or nil
            mount.total_ticks=tick_n-mount.start_tick
            mount.outcome=ending
            mount_ended=ending
        end
    end
    local function window_ms()
        if survey_at and checked_at then
            return checked_at>=survey_at and faults==survey_faults and num(checked_at-survey_at,0).." ms" or "unmeasured"
        end
        if survey_at then return "no Spawn check" end
        if checked_at then return "no survey read" end
        return "not reached"
    end
    local function mount_line()
        mounts+=1
        local parts={}
        for i=1,PARTS do
            local v
            if not mount.seen[i] then v="-"
            else v=(mount.unknown[i] and "?" or num(mount.ms[i],0)).."/"..string.format("%d",mount.ticks[i]) end
            parts[i]=PART_NAMES[i].." "..v
        end
        local outcome=mount.outcome=="riding" and "rode" or "stopped (entry="..tostring(mount.outcome)..")"
        write(string.format("Mount %d %s; ms/ticks from its first line: %s; total %s/%d; survey's rider read to Spawn's"
            .." last rider check %s. Tick cost (%s): mounting %s | since the last Mount line: returning %s | rest %s",
            mounts,outcome,table.concat(parts,", "),mount.total_ms and num(mount.total_ms,0) or "?",mount.total_ticks or 0,
            window_ms(),SECTION_LEGEND,stats_text(stats[MOUNTING]),stats_text(stats[RETURNING]),stats_text(stats[REST])))
        stats_clear(stats[MOUNTING]);stats_clear(stats[RETURNING]);stats_clear(stats[REST])
        survey_at,checked_at=nil,nil
        mount_reset()
    end
    local function riding_line(why)
        write(string.format("Tick cost, ride %d ended (%s; %s): riding %s",rides,why,SECTION_LEGEND,stats_text(stats[RIDING])))
        stats_clear(stats[RIDING])
        riding_open=false
    end
    function object:begin()
        tick_n+=1
        open=true;given=nil;lap1=nil
        for i=1,SECTIONS do section[i]=0 end
        t0=read()
        if t0~=nil then
            local before=prev_begin
            prev_begin=t0
            if before~=nil and t0<=before then t0=nil end
        end
        if t0==nil then faults+=1 end
        last=t0;valid=t0~=nil
    end
    function object:lap(i)
        if not open then return end
        local now=read()
        if valid and now and now>=last then section[i]=now-last;last=now else valid=false end
        if i==1 then
            lap1=now
            if pending_part or pending_end then apply(now and t0 and now>=t0 and now or nil) end
        end
    end
    -- The Entry, as its step begins: its phase then gives this tick's stage.
    function object:began(phase)
        given=type(phase)=="string" and STAGE_OF[phase] or REST
    end
    -- The Entry, where its lifecycle line changed: its phase and Core's as that line says them.
    function object:lifecycle(phase,core)
        if type(phase)~="string" then return end
        local p=ENTRY_PART[phase]
        if phase=="mounting" then
            p=type(core)=="string" and CORE_PART[core] or nil
            if not p then p=(mount.open and mount.part and mount.part>=STARTUP) and mount.part or STARTUP end
        end
        if p then pending_part,pending_end=p,nil
        else
            -- Any phase outside a Mount ends one under way; riding is the Mount's end that rode.
            if mount.open or pending_part then pending_end=phase end
            pending_part=nil
        end
        if phase=="riding" then
            if not riding_open then ride_began=true end
        elseif riding_open then ride_ended=phase end
        if not open then apply(nil) end
    end
    -- The Entry's clock when the survey read the rider (start_survey), and Spawn's clock when it last compared the
    -- rider with that read (bike_spawn.lua grade_actor). Both are reskate.time.now readings.
    function object:survey_read(at) if finite(at) then survey_at,checked_at,survey_faults=at,nil,faults end end
    function object:rider_checked(at) if finite(at) then checked_at=at end end
    function object:finish()
        if not open then return end
        open=false
        local now=read()
        if valid and now and now>=last then section[SECTIONS]=now-last else valid=false end
        if pending_part or pending_end then apply(nil) end
        local current=given or stage
        if current~=stage then
            -- A stage entered afresh starts its own windows; a part window left behind is not counted.
            local s=stats[current]
            s.wstart,s.wsum,s.wmeasured=nil,0,0
        end
        stage=current
        local own=valid and now-t0 or nil
        account(stats[stage],own)
        if stage==RIDING and riding_open then
            local s=stats[RIDING]
            if s.last_window>TickCost.EARLY_MS and s.last_window>=s.worst and t0
                and (early_at==nil or t0<early_at or t0-early_at>=TickCost.EARLY_GAP_MS) then
                early_at=t0
                write(string.format("Tick cost, ride %d so far: a 1 s window's mean %s ms is the worst of this ride and"
                    .." over %s ms (%s): riding %s",rides,num(s.last_window,3),num(TickCost.EARLY_MS,1),SECTION_LEGEND,stats_text(s)))
            end
        end
        if mount_ended then mount_ended=nil;mount_line() end
        if ride_ended then local why=ride_ended;ride_ended=nil;riding_line("entry="..why) end
        if ride_began then
            ride_began=false;riding_open=true;rides+=1;early_at=nil
            stats_clear(stats[RIDING])
        end
    end
    -- The mod's unload: a ride or a Mount under way ends here, so it is written as ended by the unload.
    function object:unload()
        if open then open=false end
        if pending_part or pending_end then apply(nil) end
        if mount.open then
            part_close(nil);mount.part=nil;mount.total_ticks=tick_n-(mount.start_tick or tick_n);mount.outcome="unloaded"
            mount_line()
        end
        if riding_open then riding_line("unloaded") end
    end
    return table.freeze(object)
end
return table.freeze(TickCost)
