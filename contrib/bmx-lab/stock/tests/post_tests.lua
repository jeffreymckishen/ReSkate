-- Cast against the finite face at the point of intersection. Its width
-- runs along the face, so a rotated post has a narrower projected span.
function T.run()
    local cases,checks,escaped=0,0,0
    local function check(ok,why) checks+=1;assert(ok,why) end
    local function scene(cx,angle,width,height,velocity)
        local yaw=math.rad(angle)
        local f=turned(.36-Geometry.com[3]+.009+cx*math.tan(yaw),angle)
        return function(a,b)
            local row=f(a,b)
            if row.status~="hit" or row.normal.y>.5 then return row end
            if row.position.y>height or math.abs(row.position.x-cx)>width*.5*math.cos(yaw) then return clear() end
            row.surface_velocity=velocity
            return row
        end
    end
    local function push(probe,slip)
        local casts,batches,ahead=0,0,0
        local w=harness(function(a,b,n,i)
            if i==1 then
                batches+=1;casts+=n
                if n==9 or n==17 or n==18 then ahead+=1 end
            end
            return probe(a,b)
        end)
        local pose=level()
        pose.velocity={slip,0,2.2}
        local out=w.step(pose)
        check(not out.stop_requested and #w.submits==1,"invalid ride")
        check(batches<=4 and casts*2+2<=64 and ahead==1,"ground query budget")
        w.ride:stop("done")
        return w.submits[1].force
    end
    local still=vector.create(0,0,0)
    for _,slip in {0,-.45,.45} do
        local open=push(flat,slip)
        local function run(x,yaw,width,height,velocity,stop)
            cases+=1
            local p=push(scene(x,yaw,width,height,velocity),slip)
            local braking=open.z-p.z
            local label=string.format("x %.3f yaw %d w %.3f slip %.2f brake %.0f",x,yaw,width,slip,braking)
            if stop then
                if braking<300 then
                    escaped+=1
                    if escaped<=6 then print("miss "..label) end
                end
                -- A turned face can also brake the tangential slip. Its net
                -- impulse must oppose travel and stay inside the friction cone.
                local angle=math.rad(yaw)
                local dx=p.x-open.x
                local normal=braking*math.cos(angle)-dx*math.sin(angle)
                local along=dx*math.cos(angle)+braking*math.sin(angle)
                check(dx*slip-braking*2.2<=.01 and dx*dx+braking*braking<=5401^2,label)
                check(normal>=-.01 and math.abs(along)<=.8*normal+.01,label)
            else
                check(math.abs(braking)<1,label)
            end
        end
        for _,side in {-1,1} do
            for _,offset in {.28/6,.14,5*.28/6} do
                for _,yaw in {-25,0,25} do
                    run(side*offset,yaw,.08,.7,still,true)
                    run(side*offset,yaw,.06,.7,still,true)
                end
                run(side*offset,0,.08,.7,vector.create(slip,0,2.2),false)
                run(side*offset,0,.08,.20,still,false)
            end
            run(side*.36,0,.08,.7,still,false)
        end
        for j=-26,26 do run(j*.01,0,.055,.7,still,true) end
    end
    check(escaped==0,tostring(escaped).." missed posts")
    return {cases=cases,assertions=checks,game_evidence=false}
end
return T
