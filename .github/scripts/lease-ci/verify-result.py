import json
import sys

target = "TestSandboxConfigEdit/replaced_template_on_disabled_version_falls_back_to_VOLUMES"
outcomes = []
with open(sys.argv[1]) as stream:
    for line in stream:
        event = json.loads(line)
        if event.get("Test") == target and event.get("Action") in ("pass", "fail", "skip"):
            outcomes.append(event["Action"])
if outcomes != ["pass"]:
    raise SystemExit(f"Expected the target regression to pass once, got {outcomes}")
print(f"Target regression passed: {target}")
