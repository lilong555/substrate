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
p=Path("cmd/ateapi/internal/controlapi/workflow_suspend_test.go")
s=p.read_text()
for old,new in [('impl := newServiceImpl(persistence, nil)','impl := newServiceImpl(persistence, testGates)'),('svc := &RPCService{impl: impl, actorWorkflow: w}','svc := &RPCService{gates: testGates, impl: impl, actorWorkflow: w}')]:
    assert s.count(old)==1
    s=s.replace(old,new)
p.write_text(s)
