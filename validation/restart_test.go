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

package pluginsocket

import (
	"context"
	"fmt"
	"go.ate.dev/substrate/api/objectstore/v1"
	"go.opentelemetry.io/contrib/instrumentation/google.golang.org/grpc/otelgrpc"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
	"sync/atomic"
	"testing"
	"time"
)

func TestRestartOriginal(t *testing.T) {
	for i := range 128 {
		t.Run(fmt.Sprint(i), func(t *testing.T) { t.Parallel(); TestCallRidesThroughPluginRestart(t) })
	}
}

type deliveryCount struct {
	objectstore.UnimplementedControlProviderServer
	got atomic.Int32
}

func (c *deliveryCount) CleanupSnapshot(context.Context, *objectstore.CleanupSnapshotRequest) (*objectstore.CleanupSnapshotResponse, error) {
	c.got.Add(1)
	return &objectstore.CleanupSnapshotResponse{}, nil
}

func TestRestartObservation(t *testing.T) {
	for _, ready := range []time.Duration{10 * time.Second, ReadyWait} {
		for i := range 128 {
			t.Run(fmt.Sprintf("%s/%d", ready, i), func(t *testing.T) {
				t.Parallel()
				ctl := new(deliveryCount)
				s := newSidecar(t, ctl)
				s.start()
				var start time.Time
				var dispatch, after string
				capture := func(ctx context.Context, method string, req, reply any, cc *grpc.ClientConn, invoker grpc.UnaryInvoker, callopts ...grpc.CallOption) error {
					if method != objectstore.ControlProvider_CleanupSnapshot_FullMethodName {
						return invoker(ctx, method, req, reply, cc, callopts...)
					}
					dispatch = fmt.Sprintf("%s@%d", cc.GetState(), time.Since(start).Microseconds())
					err := invoker(ctx, method, req, reply, cc, callopts...)
					after = fmt.Sprintf("%s@%d", cc.GetState(), time.Since(start).Microseconds())
					return err
				}
				opts := append([]grpc.DialOption{grpc.WithTransportCredentials(insecure.NewCredentials()), grpc.WithStatsHandler(otelgrpc.NewClientHandler())}, ReadyWaitOptions(ready)...)
				opts = append(opts, grpc.WithChainUnaryInterceptor(capture))
				cc, err := grpc.NewClient("unix://"+s.path, opts...)
				if err != nil {
					t.Fatal(err)
				}
				defer cc.Close()
				ctx, cancel := context.WithTimeout(t.Context(), ready+10*time.Second)
				defer cancel()
				if err := WaitReady(ctx, cc); err != nil {
					t.Fatal(err)
				}
				s.lose(cc)
				start = time.Now()
				initial := cc.GetState()
				restarted := make(chan time.Duration, 1)
				// Match the one-second plugin outage in the upstream reproducer.
				timer := time.AfterFunc(time.Second, func() { s.start(); restarted <- time.Since(start) })
				defer timer.Stop()
				_, err = objectstore.NewControlProviderClient(cc).CleanupSnapshot(ctx, cleanupReq)
				end := time.Since(start)
				up := <-restarted
				t.Logf("TIMELINE wait=%s initial=%s dispatch=%s after=%s return_us=%d listen_us=%d delivered=%d err=%v", ready, initial, dispatch, after, end.Microseconds(), up.Microseconds(), ctl.got.Load(), err)
				if err != nil || ctl.got.Load() != 1 {
					t.Errorf("call: %v, delivered %d", err, ctl.got.Load())
				}
			})
		}
	}
}
