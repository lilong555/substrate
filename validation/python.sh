#!/usr/bin/env bash
set -euo pipefail
python3 --version
git diff --exit-code HEAD^ HEAD -- benchmarking/automation/test_orchestrator.py
hack/verify/benchmarking-python.sh
git diff --exit-code
