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

import json, os, subprocess, sys
assert os.environ.get('GITHUB_REPOSITORY')=='lilong555/substrate'
assert subprocess.check_output(['kubectl','config','current-context'],text=True).strip()=='kind-kind'
name='deployment/atenet-router'
base=['kubectl','-n','ate-system']
obj=json.loads(subprocess.check_output(base+['get',name,'-o','json']))
i,router=next((i,c) for i,c in enumerate(obj['spec']['template']['spec']['containers']) if c['name']=='atenet-router')
old=router['args']
args=[a for a in old if not a.startswith(('--preview=','--ingress-cache-ttl='))]
phase=sys.argv[1]
assert phase in ('off','2s','5s')
args+=['--preview=IngressCache','--ingress-cache-ttl='+phase] if phase!='off' else ['--preview=']
loc=f'/spec/template/spec/containers/{i}/args'
patch=[{'op':'test','path':loc,'value':old},{'op':'replace','path':loc,'value':args}]
subprocess.run(base+['patch',name,'--type=json','-p',json.dumps(patch)],check=True)
subprocess.run(base+['rollout','status',name,'--timeout=5m'],check=True)
