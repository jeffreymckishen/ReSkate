-- Use the existing measured_landing_tests fixture to challenge the one
-- permitted difference between a short wheel sample and a long ray.
function Tests.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    for _,wheel in ipairs({1,2}) do
        for _,mode in ipairs({"distant","untagged","near","too_short","too_long","moving_unknown",
                "no_normal","bad_normal","bad_velocity","unknown","false_support","no_receipt"}) do
            cases+=1
            local f=fixture()
            local label=tostring(wheel).." "..mode
            local prime=f.producer:step(f:at(0,0))
            check(prime.phase=="grounded",label.." needs prime")
            local raw,c,p=f:at(1,mode=="near" and .15 or 4)
            local sample={contact={status="clear"},short_probe_extra=.15}
            local ray=c.decoded.rays[wheel]
            c.samples[wheel]=sample
            if mode=="untagged" then sample.short_probe_extra=nil
            elseif mode=="too_short" then sample.short_probe_extra=.10
            elseif mode=="too_long" then sample.short_probe_extra=.8
            elseif mode=="moving_unknown" then ray.motion="unknown"
            elseif mode=="no_normal" then ray.normal_available=false
            elseif mode=="bad_normal" then ray.normal={0,.8,0}
            elseif mode=="bad_velocity" then ray.surface_velocity={0,0,0/0}
            elseif mode=="unknown" then ray.status="unavailable"
            elseif mode=="false_support" then c.grounded=true;c.support.grounded=true
            elseif mode=="no_receipt" then p.applied_successors={} end
            local result=f.producer:step(raw,c,p)
            check(not (result.quality and result.quality.qualified),label.." unwarranted landing")
            if mode=="distant" then
                check(not result.landed and result.phase=="airborne",label.." must remain airborne")
            else
                local reason=mode=="false_support" and "grounded_projection_changed"
                    or mode=="no_receipt" and "current_applied_successor_unavailable" or "contact_row_unavailable"
                check(result.phase=="unavailable" and result.issue==reason,label.." "..result.issue)
            end
        end
    end
    return {cases=cases,assertions=n,game_evidence=false,native_actions=0}
end
return table.freeze(Tests)
