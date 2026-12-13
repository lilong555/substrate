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

package functionaltest

import (
	"go.ate.dev/substrate/api/ateapi/v1"
	"go.ate.dev/substrate/cmd/ateapi/internal/functionaltest/harness"
	"go.ate.dev/substrate/internal/proto/ateletpb"
	"google.golang.org/protobuf/proto"
	"testing"
)

func TestObserveResumeAfterReplyLoss(t *testing.T) {
	for _, name := range []string{"same", "recreated"} {
		t.Run(name, func(t *testing.T) {
			h := harness.New(t)
			ctx := t.Context()
			space := h.CreateAtespace("team-a")
			pool := h.CreateWorkerPool("pool1", nil)
			node := h.Node("a")
			h.AddWorker(pool, node)
			create := func() *ateapi.ActorTemplate {
				tmpl := templateSpec(space, "observe")
				tmpl.WorkerSelector = &ateapi.Selector{MatchLabels: pool.Labels}
				tmpl.SnapshotConfig = &ateapi.SnapshotConfig{PreferredFidelity: ateapi.SnapshotFidelity_SNAPSHOT_FIDELITY_MEMORY, GoldenSnapshotConfig: &ateapi.GoldenSnapshotConfig{Mode: ateapi.GoldenSnapshotMode_GOLDEN_SNAPSHOT_MODE_DISABLED}}
				a, err := h.Control.CreateActorTemplate(ctx, &ateapi.CreateActorTemplateRequest{ActorTemplate: tmpl})
				if err != nil {
					t.Fatal(err)
				}
				return a
			}
			tmpl := create()
			saved := h.SuspendedActor(space, tmpl)
			snap := latestSnapshot(t, saved)
			if snap.GetFidelity() != ateapi.SnapshotFidelity_SNAPSHOT_FIDELITY_MEMORY || snap.GetActorTemplateUid() != tmpl.GetMetadata().GetUid() {
				t.Fatalf("unexpected checkpoint: %v", snap)
			}
			want := ateletpb.SnapshotFidelity_SNAPSHOT_FIDELITY_MEMORY
			if name == "recreated" {
				if err := harness.RetryAborted(ctx, func() error {
					_, err := h.Control.DeleteActorTemplate(ctx, &ateapi.DeleteActorTemplateRequest{ActorTemplate: saved.GetActorTemplate()})
					return err
				}); err != nil {
					t.Fatal(err)
				}
				if create().GetMetadata().GetUid() == tmpl.GetMetadata().GetUid() {
					t.Fatal("unchanged uid")
				}
				want = ateletpb.SnapshotFidelity_SNAPSHOT_FIDELITY_VOLUMES
			}
			rec := node.Atelet.RecordCalls()
			req := &ateapi.ResumeActorRequest{Actor: harness.ActorRef(saved)}
			first, err := h.ResumeActorWithRetries(ctx, req)
			if err != nil || !first.GetResumed() {
				t.Fatalf("resume: %v %v", first, err)
			}
			// The second caller has no result from the first request.
			observed := h.GetActor(req.Actor)
			retry, err := h.Control.ResumeActor(ctx, req)
			if err != nil || retry.GetResumed() || !proto.Equal(retry.GetActor(), observed) {
				t.Fatalf("retry: %v %v", retry, err)
			}
			restore := onlyCall[*ateletpb.RestoreRequest](t, rec)
			sent := restore.GetSnapshot()
			current := latestSnapshot(t, observed)
			if sent.GetSnapshotUuid() != snap.GetUuid() || sent.GetFidelity() != want || current.GetFidelity() != snap.GetFidelity() || current.GetUuid() != snap.GetUuid() || restore.GetActivationUid() == "" || restore.GetActivationUid() != observed.GetStatus().GetWorkerAssignment().GetActorActivationUid() {
				t.Fatalf("snapshot %v restore %v", current, restore)
			}
			t.Logf("RESUME template=%s snapshot=%s request=%s retry_resumed=%v restore_calls=1 same_activation=true", name, current.GetFidelity(), sent.GetFidelity(), retry.GetResumed())
		})
	}
}
