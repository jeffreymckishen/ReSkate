"""Build and test a BMX release against a separately compiled stock ReSkate test host."""
from hashlib import sha256
from pathlib import Path
import tempfile
import subprocess
import zipfile
import re
import json
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT/'package'
TEST = ROOT/'out/Release/bmx_host_test.exe'
BASE = ROOT.parent/'BMX-0.1.0.zip'
def run_host(src, profile, *args):
    subprocess.run([str(TEST), str(src), str(profile), *args], check=True)

def main():
    manifest = json.loads((PACKAGE/'manifest.json').read_text('utf-8'))
    manifest_text = (ROOT/'sdk/Extension/Plugins/plugin_manifest.cpp').read_text('utf-8')
    registry = set(re.findall('"([a-z.0-9_]+)"', '\n'.join(l for l in manifest_text.splitlines() if l.lstrip().startswith('"'))))
    permissions = json.loads((PACKAGE/'reskate-plugin.json').read_text('utf-8'))['permissions']
    assert set(permissions) <= registry and len(permissions) == len(set(permissions)), set(permissions) - registry
    assert len(manifest["description"]) <= 250
    assert re.fullmatch(r'\d+\.\d+\.\d+',manifest['version_number'])
    assert manifest['name']=='BMX'
    assert struct.unpack('>II',(PACKAGE/'icon.png').read_bytes()[16:24]) == (256,256)
    target = ROOT / ('BMX-'+manifest['version_number']+'.zip')
    allfiles={p.relative_to(PACKAGE).as_posix():p for p in PACKAGE.rglob('*') if p.is_file()}
    with zipfile.ZipFile(BASE) as template:
        expected=set(template.namelist())|{'plugin/stock_follow.lua'}
        assert expected==set(allfiles), expected.symmetric_difference(allfiles)
        for key in expected:
            if not key.startswith('plugin/') and key not in ['manifest.json','reskate-plugin.json','README.md','CHANGELOG.md']:
                assert template.read(key)==allfiles[key].read_bytes(),key
    modules=sorted(p.stem for p in (PACKAGE/'plugin').glob('*.lua') if p.stem!='main')
    for name,p in allfiles.items():
        if not name.endswith('.lua'):continue
        text=p.read_text('utf-8')
        for req in re.findall(r'require\("\./([a-zA-Z_0-9]+)"\)',text):
            assert req in modules, (name,req)
        for banned in ['input.pulse"', 'input.pulse_', 'world.physics.reserve_follow"', 'world.physics.renew_follow"', 'world.physics.read_follow"', 'world.physics.publish_follow"']:
            assert banned not in text, (name,banned)
    with tempfile.TemporaryDirectory(prefix='stock-bmx-') as temp:
        tmp=Path(temp)
        current=tmp/'candidate.zip'
        with zipfile.ZipFile(current,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
            for name,p in sorted(allfiles.items()):
                info=zipfile.ZipInfo(name, date_time=(2026,12,14,0,0,0))
                info.compress_type=zipfile.ZIP_DEFLATED
                z.writestr(info,p.read_bytes())
        with zipfile.ZipFile(current) as z:
            assert z.testzip() is None
            z.extractall(tmp/'unpacked')
        run_host(tmp/'unpacked',tmp/'profile')
        # Trigger lazy code paths individually in the real VM as an additional loader test.
        entry=tmp/'unpacked/plugin/main.lua'
        entry.write_text('local modules = {'+','.join(json.dumps('./'+m) for m in modules)+'}\n'+'''
local at = 1
reskate.on("tick",function()
    if at <= #modules then
        local result = require(modules[at])
        assert(type(result) == "table",modules[at])
        at += 1
        if at > #modules then reskate.log("BMX imports passed") end
    end
end)
''',encoding='utf-8')
        result=subprocess.run([str(TEST),str(tmp/'unpacked'),str(tmp/'imports'),'imports'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        if result.returncode or 'BMX imports passed' not in result.stdout:
            raise RuntimeError(result.stdout)
        print('PASS all',len(modules),'lazy modules in stock host')
        target.write_bytes(current.read_bytes())
    print('PASS',len(allfiles),'files,',len(permissions),'public permissions',target,sha256(target.read_bytes()).hexdigest())

if __name__ == "__main__":
    main()
