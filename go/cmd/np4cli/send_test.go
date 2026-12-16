package main

import (
	"context"
	"strings"
	"testing"

	"Np4Protocol/go/pkg/np4"

	"github.com/spf13/cobra"
)

// TestSendPublishesKeysBeforeMixSend pins the one-shot CLI contract: a mix
// send must publish/advertise the sender's key first, otherwise a persistent
// identity used only via `np4cli send` is never discoverable and every
// message stays unverified at the receiver. A direct-only node must therefore
// fail at key publication (with the DHT error), never fall through to Send.
func TestSendPublishesKeysBeforeMixSend(t *testing.T) {
	node, err := np4.NewNode(0)
	if err != nil {
		t.Fatal(err)
	}
	defer node.Close()
	target, err := np4.NewNode(0)
	if err != nil {
		t.Fatal(err)
	}
	defer target.Close()

	sendInsecure = false
	sendAddr = ""
	cmd := &cobra.Command{}
	cmd.SetContext(context.WithValue(context.Background(), nodeKey{}, node))
	err = sendCmd.RunE(cmd, []string{target.ID().String(), "hello"})
	if err == nil {
		t.Fatal("direct-only node accepted a mix send")
	}
	if !strings.Contains(err.Error(), "publish sender keys") {
		t.Fatalf("send did not publish sender keys before mix send: %v", err)
	}
}
