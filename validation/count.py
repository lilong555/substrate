from collections import Counter
import json
import sys

passed = Counter()
with open(sys.argv[1]) as stream:
    for line in stream:
        row = json.loads(line)
        if row['Action'] == 'pass' and row.get('Test'):
            passed[row['Test']] += 1
for test in (
    'TestReportActorCrashed_AfterRecovery',
    'TestReportActorCrashed_RetriedAfterRecovery',
    'TestReportActorCrashed_AfterRunRetry',
    'TestReportActorCrashed_AfterRestoreRetry',
    'TestWatchSandboxCrashWritesFinal',
    'TestWatchSandboxReportsItsExecutionAfterRestart',
    'TestWatchVMReportsItsExecutionAfterRestart',
):
    print(test, passed[test])
    assert passed[test] == 3
print('Passed test and subtest executions:', sum(passed.values()))
