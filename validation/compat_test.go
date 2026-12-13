// Copyright 2026 The Agent Substrate Authors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package upgrade

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"go.ate.dev/substrate/api/ateapi/v1"
	"go.ate.dev/substrate/internal/e2e"
)

func probeCrash(ctx context.Context, t *testing.T, api *api, stage string, a *actor) {
	t.Helper()
	if !t.Run(stage, func(t *testing.T) {
		createActor(ctx, t, api, e2e.SubstrateCounterFixture(), a)
		act := resumeActor(ctx, t, api, newRouter(ctx, t), a)
		wa := act.GetStatus().GetWorkerAssignment()
		if wa.GetActorActivationUid() == "" || act.GetMetadata().GetUid() == "" {
			t.Fatal("missing actor or activation UID")
		}
		e2e.KillActorSandbox(ctx, t, api.get(), wa.GetWorkerNamespace(), wa.GetWorkerPod(), act.GetMetadata().GetUid())
		failed := waitForState(ctx, t, api, a, ateapi.ActorState_ACTOR_STATE_CRASHED, stateTimeout)
		if !strings.Contains(failed.GetStatus().GetCrash().GetMessage(), "exited") || failed.GetStatus().GetWorkerAssignment() != nil {
			t.Fatalf("expected worker exit report and released assignment: %v", failed.GetStatus())
		}
		t.Logf("REPORT_OK stage=%s activation=%s", stage, wa.GetActorActivationUid())
	}) {
		t.FailNow()
	}
}

func rollbackComponent(ctx context.Context, t *testing.T, api *api, actors []*actor, step string) {
	t.Helper()
	t.Logf("rollback %s", step)
	root := os.Getenv("GITHUB_WORKSPACE")
	args := []string{"run", "./cmd/ate-setup", "--config=" + filepath.Join(root, "old.yaml"), "--rollout-timeout=5m"}
	args = append(args, strings.Fields(step)...)
	cmd := exec.CommandContext(ctx, "go", args...)
	cmd.Dir = filepath.Join(root, "old")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
	if step == stepAPIServer {
		api.reconnect(ctx, t)
	}
	assertNoneCrashed(ctx, t, api, actors, "rollback "+step)
}
