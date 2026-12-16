package np4

import (
	"context"
	"testing"
	"time"

	"Np4Protocol/go/pkg/mix"
)

// TestWaitFlushedWaitsForInFlightDispatch pins the one-shot send contract:
// clearing the mix buffer is not enough — the packet is only on the wire once
// its dispatch goroutine has finished sendToRelay. A caller (CLI) that exits
// when WaitFlushed returns must not kill an in-flight write.
func TestWaitFlushedWaitsForInFlightDispatch(t *testing.T) {
	n := &Node{dispatchSem: make(chan struct{}, 1)}
	n.mix = mix.NewMixEngine[pendingPacket](
		10, time.Hour, func([]*pendingPacket) {},
		mix.WithCapacity[pendingPacket](4),
	)

	done := make(chan struct{})
	n.dispatch(func() {
		time.Sleep(150 * time.Millisecond)
		close(done)
	})

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if err := n.WaitFlushed(ctx); err != nil {
		t.Fatalf("WaitFlushed: %v", err)
	}
	select {
	case <-done:
	default:
		t.Fatal("WaitFlushed returned while a send dispatch was still in flight")
	}
}
