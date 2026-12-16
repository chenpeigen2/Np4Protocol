package np4

import (
	"bytes"
	"fmt"
	"testing"
	"time"

	"Np4Protocol/go/pkg/identity"
	"Np4Protocol/go/pkg/pathsel"

	"github.com/libp2p/go-libp2p/core/peer"
)

// TestMergeContactsRetainsKnownKeysOnEmptyRefresh pins the verification-cache
// availability property: a transient empty/bounded discovery miss must not
// wipe contacts whose keys were already verified, or a known sender silently
// degrades to "unverified" until discovery happens to see them again.
func TestMergeContactsRetainsKnownKeysOnEmptyRefresh(t *testing.T) {
	now := time.Now()
	pid := testPeerID(t, "known")
	n := &Node{
		contacts:    make(map[peer.ID][]byte),
		contactSeen: make(map[peer.ID]time.Time),
	}
	first := bytes.Repeat([]byte{0x11}, 32)
	n.mergeContacts([]pathsel.PeerInfo{{ID: pid, ECDHPub: first}}, now)

	// Transient empty discovery result: previously verified key survives.
	n.mergeContacts(nil, now.Add(defaultContactRefresh))
	n.contactMu.RLock()
	got := append([]byte(nil), n.contacts[pid]...)
	n.contactMu.RUnlock()
	if !bytes.Equal(got, first) {
		t.Fatalf("known contact key lost after empty refresh: got %x", got)
	}

	// A fresh verified record always replaces the cached key (rotation).
	second := bytes.Repeat([]byte{0x22}, 32)
	n.mergeContacts([]pathsel.PeerInfo{{ID: pid, ECDHPub: second}}, now.Add(time.Minute))
	n.contactMu.RLock()
	got = append([]byte(nil), n.contacts[pid]...)
	n.contactMu.RUnlock()
	if !bytes.Equal(got, second) {
		t.Fatalf("rotated contact key not updated: got %x", got)
	}

	// Untouched for longer than the key-retention window: pruned.
	n.mergeContacts(nil, now.Add(time.Minute+identity.RetentionWindow+time.Minute))
	n.contactMu.RLock()
	_, stillThere := n.contacts[pid]
	n.contactMu.RUnlock()
	if stillThere {
		t.Fatal("stale contact key survived past the retention window")
	}
}

// TestMergeContactsCapsCache bounds the verification map even under an
// open-admission identity churn: the oldest-seen entries are evicted first.
func TestMergeContactsCapsCache(t *testing.T) {
	const wantCap = 4096
	now := time.Now()
	n := &Node{
		contacts:    make(map[peer.ID][]byte),
		contactSeen: make(map[peer.ID]time.Time),
	}
	for i := 0; i < wantCap+10; i++ {
		pid := peer.ID(fmt.Sprintf("peer-%05d", i))
		n.contacts[pid] = []byte{0x01}
		n.contactSeen[pid] = now.Add(time.Duration(i) * time.Second)
	}
	n.mergeContacts(nil, now.Add(time.Duration(wantCap+10)*time.Second))
	n.contactMu.RLock()
	defer n.contactMu.RUnlock()
	if len(n.contacts) > wantCap {
		t.Fatalf("contact cache grew to %d, want <= %d", len(n.contacts), wantCap)
	}
	if _, ok := n.contacts[peer.ID(fmt.Sprintf("peer-%05d", wantCap+9))]; !ok {
		t.Fatal("newest contact was evicted while enforcing the cap")
	}
	if _, ok := n.contacts[peer.ID("peer-00000")]; ok {
		t.Fatal("oldest contact survived while enforcing the cap")
	}
}
