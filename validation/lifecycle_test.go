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

package networking

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"go.ate.dev/substrate/api/ateapi/v1"
	"go.ate.dev/substrate/internal/e2e"
	"go.ate.dev/substrate/internal/preview"
	"go.ate.dev/substrate/internal/resources"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	"k8s.io/apimachinery/pkg/util/wait"
)

func TestRouteLifecycleProbe(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	c := e2e.GetClients()
	enabled := e2e.PreviewEnabled(preview.GateIngressCache)
	space, name, initial := createAndResumeSubstrateActor(t, ctx, "cache-check", e2e.SubstrateCounterFixture())
	ref := resources.ActorRef{Atespace: space, Name: name}
	object := &ateapi.ObjectRef{Atespace: space, Name: name}
	var routers []*e2e.RouterClient
	for range 8 {
		rc := mustRouterClient(t, ctx)
		defer rc.Close()
		routers = append(routers, rc)
		waitForRouteReady(t, "prewarm", func() (*http.Response, error) { return rc.Get(ctx, ref, "/readyz") })
	}
	f, err := os.Create(filepath.Join(os.Getenv("ARTIFACTS"), "samples.jsonl"))
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	report := func(record map[string]any) {
		b, err := json.Marshal(record)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := fmt.Fprintln(f, string(b)); err != nil {
			t.Fatal(err)
		}
		t.Logf("TURNOVER %s %s", os.Getenv("PHASE"), b)
	}
	measure := func() map[string]int {
		raw, err := e2e.ScrapeRouterEnvoyMetrics(ctx)
		if err != nil {
			t.Fatal(err)
		}
		m := map[string]int{"connect_timeout": 0, "connect_fail": 0}
		for _, k := range []string{"hit", "miss", "bypass", "replay", "marked_stale", "marked_spoiled", "eviction"} {
			m[k] = int(e2e.RouterCacheCounterValue(raw, "ate_ingress_cache_"+k))
		}
		for _, line := range strings.Split(raw, "\n") {
			fields := strings.Fields(line)
			if len(fields) >= 2 && strings.Contains(line, "actor_connect") {
				for _, metric := range []string{"connect_timeout", "connect_fail"} {
					if strings.HasPrefix(line, "envoy_cluster_upstream_cx_"+metric+"{") {
						v, e := strconv.Atoi(fields[len(fields)-1])
						if e != nil {
							t.Fatal(e)
						}
						m[metric] += v
					}
				}
			}
			if len(fields) < 2 || !strings.HasPrefix(fields[0], "envoy_http_ext_proc") || !strings.Contains(fields[0], "streams_started") {
				continue
			}
			n, err := strconv.ParseFloat(fields[len(fields)-1], 64)
			if err != nil {
				t.Fatalf("metric %q: %v", line, err)
			}
			m["ext_proc"] += int(n)
		}
		return m
	}
	delta := func(before map[string]int) map[string]int {
		m := measure()
		for key, v := range before {
			m[key] -= v
		}
		return m
	}
	for trial := 1; trial <= 3; trial++ {
		for _, mode := range []string{"get", "mixed"} {
			before := measure()
			type obs struct {
				ms   float64
				code int
				err  error
			}
			const requests = 100
			out := make(chan obs, len(routers)*requests)
			start := make(chan struct{})
			var wg sync.WaitGroup
			for id, rc := range routers {
				wg.Go(func() {
					<-start
					for i := range requests {
						begin := time.Now()
						var r *http.Response
						var err error
						if mode == "mixed" && (i+id)%4 == 0 {
							r, err = rc.PostJSON(ctx, ref, "/readyz", []byte("{}"))
						} else {
							r, err = rc.Get(ctx, ref, "/readyz")
						}
						code := 0
						if err == nil {
							code = r.StatusCode
							_, err = io.Copy(io.Discard, r.Body)
							r.Body.Close()
						}
						out <- obs{float64(time.Since(begin).Microseconds()) / 1000, code, err}
					}
				})
			}
			close(start)
			wg.Wait()
			close(out)
			counts := map[int]int{}
			var ms []float64
			for row := range out {
				counts[row.code]++
				if row.err != nil {
					t.Fatalf("router %s: %v", mode, row.err)
				}
				if row.code == 200 {
					ms = append(ms, row.ms)
				}
			}
			if len(ms) == 0 {
				t.Fatalf("no successes: %v", counts)
			}
			slices.Sort(ms)
			metrics := delta(before)
			report(map[string]any{"phase": mode, "trial": trial, "cache": enabled, "n": len(routers) * requests, "status": counts, "p95_ms": ms[(len(ms)*95-1)/100], "p99_ms": ms[(len(ms)*99-1)/100], "metrics": metrics})
			if counts[200] != len(routers)*requests {
				t.Errorf("steady state %v", counts)
			}
			lookups := metrics["hit"] + metrics["miss"] + metrics["bypass"]
			if enabled && (metrics["hit"] == 0 || lookups != len(routers)*requests || (mode == "mixed" && metrics["bypass"] != len(routers)*requests/4)) || !enabled && lookups != 0 {
				t.Errorf("gate %t %s counters %v", enabled, mode, metrics)
			}
		}
	}
	// Probe side effects serially. No application retry or concurrent writes.
	count := func(rc *e2e.RouterClient) ([3]int, int) {
		r, err := rc.Do(ctx, http.MethodPost, ref, "/", nil)
		if err != nil {
			t.Fatal(err)
		}
		defer r.Body.Close()
		b, err := io.ReadAll(r.Body)
		if err != nil {
			t.Fatal(err)
		}
		if r.StatusCode != 200 {
			return [3]int{}, r.StatusCode
		}
		var n [3]int
		if _, err := fmt.Sscanf(string(b), "preserved memory count: %d | preserved file counter: %d | preserved rootfs counter: %d", &n[0], &n[1], &n[2]); err != nil {
			t.Fatalf("bad counter: %q", b)
		}
		return n, r.StatusCode
	}
	n, code := count(routers[0])
	if code != 200 || n[0] < 1 || n[1] < 1 || n[2] < 1 {
		t.Fatalf("initial count %v HTTP %d", n, code)
	}
	last := initial.GetStatus().GetWorkerAssignment()
	for trial := 1; trial <= 4; trial++ {
		for _, rc := range routers {
			waitForRouteReady(t, "warm before suspend", func() (*http.Response, error) { return rc.Get(ctx, ref, "/readyz") })
		}
		before := measure()
		start := time.Now()
		if _, err := c.SubstrateAPI.SuspendActor(ctx, &ateapi.SuspendActorRequest{Actor: object}); err != nil {
			t.Fatal(err)
		}
		waitForActorState(t, ctx, c, space, name, ateapi.ActorState_ACTOR_STATE_SUSPENDED)
		force := trial == 4
		if force {
			uid := types.UID(last.GetWorkerPodUid())
			if uid == "" || last.GetWorkerNamespace() != e2e.SubstrateCounterFixture().PoolNamespace {
				t.Fatal("unexpected demo worker")
			}
			if err := c.K8s.CoreV1().Pods(last.GetWorkerNamespace()).Delete(ctx, last.GetWorkerPod(), metav1.DeleteOptions{Preconditions: &metav1.Preconditions{UID: &uid}}); err != nil {
				t.Fatal(err)
			}
			err := wait.PollUntilContextTimeout(ctx, 100*time.Millisecond, 2*time.Minute, true, func(ctx context.Context) (bool, error) {
				w, err := c.SubstrateAPI.GetWorker(ctx, &ateapi.GetWorkerRequest{Worker: last.GetWorker()})
				if status.Code(err) == codes.NotFound {
					return true, nil
				}
				if err != nil {
					return false, err
				}
				return w.GetStatus().GetState() == ateapi.WorkerState_WORKER_STATE_DRAINING, nil
			})
			if err != nil {
				t.Fatalf("worker departure: %v", err)
			}
		}
		resume := time.Now()
		var codesSeen []int
		var responseTimes []int64
		for _, rc := range routers {
			begin := time.Now()
			curr, code := count(rc)
			responseTimes = append(responseTimes, time.Since(begin).Milliseconds())
			codesSeen = append(codesSeen, code)
			if code != 200 {
				t.Errorf("cycle %d status %d", trial, code)
				continue
			}
			for j := range n {
				n[j]++
			}
			if n != curr {
				t.Fatalf("cycle %d: got counters %v want %v; statuses=%v", trial, curr, n, codesSeen)
			}
		}
		elapsed := time.Since(resume).Milliseconds()
		a, err := c.SubstrateAPI.GetActor(ctx, &ateapi.GetActorRequest{Actor: object})
		if err != nil {
			t.Fatal(err)
		}
		wa := a.GetStatus().GetWorkerAssignment()
		moved := wa.GetWorkerPodUid() != last.GetWorkerPodUid()
		report(map[string]any{"phase": "resume", "trial": trial, "cache": enabled, "forced_move": force, "moved": moved, "pre_request_ms": resume.Sub(start).Milliseconds(), "request_ms": responseTimes, "batch_ms": elapsed, "codes": codesSeen, "counters": n, "metrics": delta(before)})
		if wa.GetActorActivationUid() == "" || wa.GetActorActivationUid() == last.GetActorActivationUid() || wa.GetWorkerPodUid() == "" || force && !moved {
			t.Fatal("activation or worker did not rotate")
		}
		again, err := c.SubstrateAPI.ResumeActor(ctx, &ateapi.ResumeActorRequest{Actor: object})
		if err != nil || again.GetResumed() || again.GetActor().GetStatus().GetWorkerAssignment().GetActorActivationUid() != wa.GetActorActivationUid() {
			t.Fatalf("repeat resume: %v %v", again, err)
		}
		last = wa
	}
}
