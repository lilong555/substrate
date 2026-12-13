# Copyright 2026 The Agent Substrate Authors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

from pathlib import Path
import collections, os,subprocess,concurrent.futures
traces=Path('traces')
traces.mkdir(exist_ok=True)
target=Path('internal/pluginsocket/pluginsocket_test.go')
original=target.read_bytes()
def run(*args):
    return subprocess.check_output(args,text=True).strip()
def build(lane):
    subprocess.run(['go','test','-race','-c','./internal/pluginsocket','-o',str(traces/lane)],check=True)
if run('git','hash-object',str(target))!='4c11f73906301f9331aa55d2c9b62f0f473f2962':
    raise RuntimeError('unexpected baseline test')
candidate=traces/'test.go'
subprocess.run(['curl','--fail','--retry','3','--location','--silent','--show-error','https://raw.githubusercontent.com/agent-substrate/substrate/1c1c6319b9c0d5d1272f0a94e6983d7dac146187/internal/pluginsocket/pluginsocket_test.go','-o',str(candidate)],check=True)
assert run('git','hash-object',str(candidate))=='c9a27b222328acf38fdef281ed09cf69e9cf180d'
fixed=candidate.read_bytes()
candidate.unlink()
cpus=sorted(os.sched_getaffinity(0))[:2]
print("CPUS",cpus,flush=True)
def sample(lane,worker,count):
    p=subprocess.run(['taskset','-c',','.join(map(str,cpus)),str(traces/lane),'-test.count='+str(count),'-test.run=^TestCallRidesThroughPluginRestart$','-test.v','-test.timeout=8m'],env={**os.environ,'GOMAXPROCS':'2'},stderr=subprocess.STDOUT,stdout=subprocess.PIPE,text=True)
    (traces/f'{lane}-{worker}.log').write_text(p.stdout)
    passed=p.stdout.count('--- PASS: TestCallRidesThroughPluginRestart')
    failed=p.stdout.count('--- FAIL: TestCallRidesThroughPluginRestart')
    matches=sum('CleanupSnapshot across a plugin restart' in x and 'Unavailable' in x and 'no such file or directory' in x for x in p.stdout.splitlines())
    eof=sum('CleanupSnapshot across a plugin restart' in x and 'Unavailable' in x and 'error reading from server: EOF' in x for x in p.stdout.splitlines())
    if 'WARNING: DATA RACE' in p.stdout or failed!=matches+eof or passed+failed!=count or p.returncode!=int(failed>0):
        print(p.stdout[-1900:],flush=True)
        raise RuntimeError('unexpected test outcome')
    return (passed,matches,eof)
def compare(prefix,count):
    for lane,contents in [('main',original),('2565',fixed)]:
        target.write_bytes(contents)
        build(prefix+lane)
    target.write_bytes(original)
    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
        tasks=[(prefix+arm,pool.submit(sample,prefix+arm,i,count)) for i in range(8) for arm in ['main','2565']]
        totals=collections.defaultdict(lambda:[0,0,0])
        for arm,f in tasks:
            ok,enoent,eof=f.result()
            totals[arm][0]+=ok
            totals[arm][1]+=enoent
            totals[arm][2]+=eof
    for arm,(passed,enoent,eof) in totals.items():
        print(f"RESULT arm={arm} pass={passed} ENOENT={enoent} EOF={eof} total={passed+enoent+eof}",flush=True)
        (traces/arm).unlink()
    return totals
natural=compare("native-",100)
# Separate diagnostic arm, deliberately widening gRPC's existing publication window.
src=Path('vendor/google.golang.org/grpc/balancer_wrapper.go')
v=src.read_text()
marker='ccb.cc.pickerWrapper.updatePicker(s.Picker)'
assert v.count(marker)==1
src.write_text(v.replace('"sync"','"sync"\n\t"time"',1).replace(marker,marker+'\n\tif s.ConnectivityState == connectivity.Ready { time.Sleep(5*time.Millisecond) }'))
try:
    diag=compare('delayed-ready-',10)
finally:
    src.write_text(v)
assert natural['native-2565']==[800,0,0] and diag['delayed-ready-2565']==[80,0,0]
assert diag['delayed-ready-main'][1]>0
