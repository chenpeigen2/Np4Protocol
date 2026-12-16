package np4

import (
	"context"
	"encoding/binary"
	"errors"
	"net"
	"testing"
	"time"

	"Np4Protocol/go/pkg/onion"

	"github.com/libp2p/go-libp2p/core/peer"
)

// TestOnionRejectsOverlongFrameBeforeBody pins the exact-wire read budget: a
// peer that prefixes more than WireSize must be rejected from the 4-byte
// header alone. The handler must not allocate/block waiting for the body —
// otherwise a 1-byte-over frame pins a handler goroutine and buffer.
func TestOnionRejectsOverlongFrameBeforeBody(t *testing.T) {
	receiver, err := NewNode(0)
	if err != nil {
		t.Fatal(err)
	}
	defer receiver.Close()
	sender, err := NewNode(0)
	if err != nil {
		t.Fatal(err)
	}
	defer sender.Close()

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := sender.Connect(peer.AddrInfo{ID: receiver.ID(), Addrs: receiver.Host().Addrs()}); err != nil {
		t.Fatalf("connect: %v", err)
	}
	s, err := sender.Host().NewStream(ctx, receiver.ID(), ProtocolOnion)
	if err != nil {
		t.Fatalf("open stream: %v", err)
	}
	defer s.Close()

	var hdr [4]byte
	binary.BigEndian.PutUint32(hdr[:], onion.WireSize+1)
	if _, err := s.Write(hdr[:]); err != nil {
		t.Fatalf("write header: %v", err)
	}
	// Deliberately do NOT write the body or close the write side.
	if err := s.SetReadDeadline(time.Now().Add(2 * time.Second)); err != nil {
		t.Fatalf("set deadline: %v", err)
	}
	var one [1]byte
	_, readErr := s.Read(one[:])
	if readErr == nil {
		t.Fatal("handler accepted an over-wire frame")
	}
	var netErr net.Error
	if errors.As(readErr, &netErr) && netErr.Timeout() {
		t.Fatal("handler is still blocked waiting for the oversized body (cap is not WireSize)")
	}
}
