"""Characterize the BMX 0.2.0 archive with one wheel unsupported after a catch.
The inputs are constructed. No game process or native score is involved.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys
import zipfile
sys.path.insert(0, str(Path(__file__).resolve().parent))
from receipts_runner import FIXTURES, runner_path

root = Path(__file__).resolve().parents[1]
runner = runner_path()
archive = root / "BMX-0.2.0.zip"
fixture = FIXTURES / "measured_landing_tests.lua"
prefix = fixture.read_text(encoding="utf-8-sig").split("function Tests.run()", 1)[0]
prefix = prefix.replace('cleanup_disposition="none",', '')
case = """
function Tests.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    -- Repeat the same caught trick. Vary only which wheel sees clear air
    -- after contact and how long the controller keeps that wheel up.
    for wheel=1,2 do
        for _,ticks in ipairs({0,12,24,28,36,60}) do
            cases+=1
            local f=fixture()
            local decided=false
            for i=0,70 do
                local frame,contact,proofs=f:at(i,(i==1 or i==2) and .2 or 0,0)
                if i>=3 and i<3+ticks then
                    contact.samples[wheel].contact={status="clear"}
                    contact.decoded.rays[wheel]={status="clear"}
                end
                if i==4 then check(f.score:observe(frame,proofs.applied_successors[1].receipt),"applied") end
                local result=f.producer:step(frame,contact,proofs)
                if i==2 then check(result.accepting_catches and f.score:queue(frame,f:catch(frame)),"caught") end
                if result.landed then
                    local ok,why=f.score:land(frame,result.quality)
                    local points=f.score:view().banked_total
                    local label=(wheel==1 and "front" or "rear").." up "..ticks.." ticks"
                    local settle=(ticks+4)*H<=.5
                    check(ok==settle,label.." unexpected score decision "..tostring(why).." / "..tostring(result.issue))
                    check(points==(settle and 300 or 0),label.." points "..tostring(points))
                    if settle then
                        check(result.quality.qualified and i==7+ticks,label.." expected five settled samples")
                    else
                        check(result.issue=="landing_settle_window_expired" and why=="landing_quality_unavailable",label.." reason")
                    end
                    decided=true
                    break
                end
            end
            check(decided,"missing decision")
        end
    end
    return {cases=cases,assertions=n,native_actions=0,game_evidence=false}
end
return table.freeze(Tests)
"""
with TemporaryDirectory(prefix="bmx-landing-probe-") as tmp, zipfile.ZipFile(archive) as z:
    target = Path(tmp)
    for name in z.namelist():
        p = Path(name)
        if p.parent.as_posix() == "plugin" and p.suffix == ".lua":
            (target / p.name).write_bytes(z.read(name))
    (target / "landing_probe.lua").write_text(prefix + case, encoding="utf-8")
    result = subprocess.run([str(runner), tmp, "landing_probe"], capture_output=True, text=True)
    if result.returncode:
        sys.exit(result.stderr + result.stdout)
    print(result.stdout.strip())
    print("Both wheel positions tested at 60 Hz with the same caught barspin")
    print("300 points at 0, 12 or 24 ticks of single-wheel contact")
    print("0 points at 28, 36 or 60 ticks (landing_settle_window_expired -> landing_quality_unavailable)")
