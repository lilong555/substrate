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
"""Check that the selected regression suites executed and record their results."""
import collections
import json
import os
from pathlib import Path
import sys

artifacts = Path(os.environ["ARTIFACTS"])
counts = collections.Counter()
passed = collections.Counter()
skipped = []
failed = []
for line in (artifacts / sys.argv[1]).read_text().splitlines():
    try:
        event = json.loads(line)
    except json.JSONDecodeError:
        continue
    action = event.get("Action")
    name = event.get("Test")
    if not name or action not in ("pass", "fail", "skip"):
        continue
    counts[action] += 1
    if action == "pass":
        passed[name] += 1
    elif action == "fail":
        failed.append(name)
    else:
        skipped.append(name)
summary = {"counts": dict(counts), "failed": failed, "skipped": skipped}
(artifacts / (sys.argv[1] + ".summary.json")).write_text(json.dumps(summary, indent=2) + "\n")
print(json.dumps(summary))
assert counts["pass"] > 0 and not failed, summary
if sys.argv[1] == "regressions.jsonl":
    if "3736" in os.environ["GITHUB_REF_NAME"]:
        required = ["TestCrashActorReportedByWorker", "TestReportActorCrashed_AfterRecovery", "TestReportActorCrashed_RetriedAfterRecovery", "TestReportActorCrashed_AfterRunRetry", "TestReportActorCrashed_AfterRestoreRetry", "TestWatchSandboxReportsItsExecutionAfterRestart", "TestWatchVMReportsItsExecutionAfterRestart", "TestReportCrashed"]
    else:
        required = ["TestDeleteActorTemplate", "TestDeleteActorTemplatePreservesUnrelatedResources", "TestDeleteActorTemplateResourcesChangedBeforeCleanup"]
    assert all(passed[name] == 3 for name in required), dict(passed)
    assert not skipped, skipped
