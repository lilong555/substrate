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

import json,re
from collections import Counter
from pathlib import Path
results=Counter()
observations=Counter()
rows=[]
for line in Path("traces/probe.jsonl").read_text().splitlines():
    row=json.loads(line)
    case=row.get("Test","")
    msg=row.get("Output","")
    if row["Action"] in ("pass","fail","skip") and "/" in case:
        results[(case.rsplit("/",1)[0],row["Action"])]+=1
    if "TIMELINE wait=" in msg:
        trace=dict(re.findall(r'(\w+)=([^ ]+)',msg.strip()))
        observations[(trace["wait"],trace["initial"],trace["dispatch"].split("@")[0],trace["delivered"])]+=1
        rows.append(int(trace["return_us"]))
    if "FAIL" in msg or "Unavailable" in msg or "undefined:" in msg:print(msg.strip())
print("OUTCOMES",results)
print("STATES",observations)
if rows:
    rows.sort()
    print("LATENCY_US min/p50/p95/max",rows[0],rows[len(rows)//2],rows[(95*len(rows)-1)//100],rows[-1])
assert len(rows)==256 and results["TestRestartOriginal","pass"]+results["TestRestartOriginal","fail"]==128
