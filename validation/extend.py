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
import shutil
base=Path("internal/e2e/upgrade")
p=base/"upgrade_test.go"
s=p.read_text()
def insert(anchor, extra):
    global s
    assert s.count(anchor)==1
    s=s.replace(anchor,extra+anchor)
insert("// One actor runs through the control plane steps",'''probeCrash(ctx,t,api,"new-worker-old-api",newActor("mixed",startRunning))
    ''')
insert("\n}\n\n// runStep runs one ate-setup step",'''
    probeCrash(ctx,t,api,"new-worker-new-api",newActor("upgraded",startRunning))
    for _,step:=range []string{stepSandboxConfig,stepAtenet,stepController,stepAPIServer}{
        rollbackComponent(ctx,t,api,actors,step)
    }
    waitForPoolRoll(ctx,t,api.get(),fixture.PoolNamespace,fixture.PoolName,newImage,time.Minute)
    probeCrash(ctx,t,api,"new-worker-rollback-api",newActor("reverted-api",startRunning))
    rollPool(ctx,t,api.get(),fixture.PoolNamespace,fixture.PoolName,installed.workerImage)
    rollbackComponent(ctx,t,api,actors,stepAtelet)
    rollbackComponent(ctx,t,api,actors,stepPodcert)
    reverted:=describeInstall(ctx,t,api.get(),fixture)
    if reverted.workerImage!=installed.workerImage || reverted.atelet!=installed.atelet {
        t.Fatalf("worker or atelet image differs from v1.1.0 after rollback: %s, %s",reverted.workerImage,reverted.atelet)
    }
    router = newRouter(ctx,t)
    for _,a := range append(actors,fresh) {
        verifyActor(ctx,t,api,router,k8s,a,installed.workerImage,false,false,preUpgradeBundleHash)
    }
    probeCrash(ctx,t,api,"old-worker-old-api",newActor("reverted-worker",startRunning))
    t.Logf("ROLLBACK_OK sandbox=%s actors=%d",installed.sandboxClass,len(actors)+1)
''')
p.write_text(s)
shutil.copy("validation/compat_test.go",base)
