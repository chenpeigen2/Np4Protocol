package p2p

import (
	"context"
	"encoding/base32"
	"errors"
	"fmt"
	"strings"
	"time"

	"Np4Protocol/go/pkg/pathsel"

	ds "github.com/ipfs/go-datastore"
	dht "github.com/libp2p/go-libp2p-kad-dht"
	"github.com/libp2p/go-libp2p-kad-dht/records"
	record "github.com/libp2p/go-libp2p-record"
	"github.com/libp2p/go-libp2p/core/discovery"
	"github.com/libp2p/go-libp2p/core/host"
	"github.com/libp2p/go-libp2p/core/peer"
	"github.com/libp2p/go-libp2p/p2p/discovery/mdns"
	drouting "github.com/libp2p/go-libp2p/p2p/discovery/routing"
	dutil "github.com/libp2p/go-libp2p/p2p/discovery/util"
)

// PeerFoundHandler is called when a peer is discovered.
type PeerFoundHandler func(peer.AddrInfo)

// discoveryNotifee implements mdns.Notifee.
type discoveryNotifee struct {
	h       host.Host
	found   chan peer.ID
	handler PeerFoundHandler
}

func (n *discoveryNotifee) HandlePeerFound(pi peer.AddrInfo) {
	if n.handler != nil {
		n.handler(pi)
	}
	if n.found != nil {
		select {
		case n.found <- pi.ID:
		default:
		}
	}
}

// StartMDNS starts mDNS peer discovery on the given host.
func StartMDNS(h host.Host, serviceTag string, notifee *discoveryNotifee) error {
	s := mdns.NewMdnsService(h, serviceTag, notifee)
	return s.Start()
}

// np4Validator enforces the record↔peer binding for /np4/ecdh/* records.
//
// The DHT never verifies record signatures (see routing.go/handlers.go in
// go-libp2p-kad-dht — Validate is the only integrity checkpoint), so this
// binding is the ONLY defense against key poisoning: an attacker cannot
// publish their own key under a victim's peer ID without finding a public
// key that hashes to the victim's ID.
//
// Admission (optional) gates WHO may publish at all: when set, only peer IDs
// it accepts are stored. This is the single-server allowlist choke point —
// a node that cannot publish its key is invisible to the directory and
// unusable as relay or destination.
//
// The stored value is the node's ed25519 public key (libp2p-marshaled), same
// convention as /pk records. Senders convert it to X25519 locally.
//
// Note: NamespacedValidator passes the FULL key through to inner validators
// (it only uses the first segment for dispatch), so `key` here is
// "/np4/ecdh/<base32(peer-multihash)>". We take everything after the last
// '/' — base32's alphabet never contains '/'.
type np4Validator struct {
	Admission func(peer.ID) bool
}

func (v np4Validator) Validate(key string, value []byte) error {
	raw, err := base32.StdEncoding.DecodeString(key[strings.LastIndexByte(key, '/')+1:])
	if err != nil {
		return fmt.Errorf("np4: key is not valid base32: %w", err)
	}
	// Full record verification: framing, master-key peer-ID binding (the
	// anti-poisoning defense), and the master's signature over the current
	// subkey. Only verifiable bindings consume admission — a forged record
	// dies here regardless of the list.
	if _, err := pathsel.ParseRotationRecord(peer.ID(raw), value); err != nil {
		return err
	}
	if v.Admission != nil && !v.Admission(peer.ID(raw)) {
		return fmt.Errorf("np4: peer %s is not admitted to this network", peer.ID(raw))
	}
	return nil
}

func (v np4Validator) Select(key string, values [][]byte) (int, error) {
	if len(values) == 0 {
		return 0, errors.New("np4: no values to select")
	}
	raw, err := base32.StdEncoding.DecodeString(key[strings.LastIndexByte(key, '/')+1:])
	if err != nil {
		return 0, fmt.Errorf("np4: key is not valid base32: %w", err)
	}
	pid := peer.ID(raw)
	best := -1
	var bestBucket int64
	for i, value := range values {
		_, bucket, err := pathsel.ParseRotationRecordInfo(pid, value)
		if err != nil {
			continue // malformed/forged values cannot shadow a valid record
		}
		if best < 0 || bucket > bestBucket {
			best, bestBucket = i, bucket
		}
	}
	if best < 0 {
		return 0, errors.New("np4: no valid rotation record to select")
	}
	return best, nil
}

// providerRecordValidity bounds how long rendezvous provider records live on
// the DHT. kad-dht ignores discovery.TTL for provider records (it is only an
// advisory return value) and defaults to 48h — without this, killed nodes
// haunt peer/relay lists for two days. Our republish loops run at half-TTL,
// so live nodes stay fresh while dead ones vanish within ~5 minutes.
const providerRecordValidity = 5 * time.Minute

// StartDHT creates a DHT instance, registers the np4 record validator (which
// enforces the record↔peer binding — the DHT does not verify signatures, so
// this check is the only defense against key poisoning), sets server mode so
// this node stores+serves records, and bootstraps.
//
// admission, when non-nil, additionally restricts which peer IDs may publish
// np4 records on this DHT (single-server allowlist admission). nil allows all.
//
// The np4 validator is injected into the DHT's namespaced validator map AFTER
// construction. The Amino-locked default DHT validates its config to require
// exactly the /pk and /ipns namespaces during dht.New, so we let those
// defaults populate normally and then add "np4" to the (already-exposed)
// record.NamespacedValidator map before any PutValue/GetValue runs.
func StartDHT(ctx context.Context, h host.Host, bootstrapPeers []peer.AddrInfo, admission func(peer.ID) bool) (*dht.IpfsDHT, error) {
	kademliaDHT, err := dht.New(ctx, h,
		dht.BootstrapPeers(bootstrapPeers...),
		dht.Mode(dht.ModeServer),
		// Bound the record store: kad-dht's default is an unbounded in-memory
		// map, and the /kad stream bypasses the onion ingress limiter —
		// without a cap, record flooding exhausts every ModeServer node's
		// memory in open-admission mode.
		dht.Datastore(newBoundedDatastore(ds.NewMapDatastore())),
		dht.ProviderManagerOpts(records.ProvideValidity(providerRecordValidity)),
	)
	if err != nil {
		return nil, err
	}
	if nsVal, ok := kademliaDHT.Validator.(record.NamespacedValidator); ok {
		nsVal["np4"] = np4Validator{Admission: admission}
	}
	if err := kademliaDHT.Bootstrap(ctx); err != nil {
		return nil, err
	}
	return kademliaDHT, nil
}

// AdvertiseRendezvous advertises this host at the given rendezvous string.
func AdvertiseRendezvous(ctx context.Context, kademliaDHT *dht.IpfsDHT, rendezvous string) {
	routingDiscovery := drouting.NewRoutingDiscovery(kademliaDHT)
	dutil.Advertise(ctx, routingDiscovery, rendezvous)
}

// AdvertiseRendezvousTTL advertises under rendezvous with an explicit record
// TTL and keeps republishing, so a node's discovery record dies shortly after
// its process does — dead nodes drop out of discovery within ~TTL instead of
// the DHT's multi-hour default.
//
// A fresh node has an empty routing table and Advertise fails until a first
// peer joins, so the loop retries fast until the first success, then settles
// into a half-TTL republish cadence (records never come within half a TTL of
// expiring while the process is alive).
func AdvertiseRendezvousTTL(ctx context.Context, kademliaDHT *dht.IpfsDHT, rendezvous string, ttl time.Duration) {
	rd := drouting.NewRoutingDiscovery(kademliaDHT)
	go func() {
		delay := 2 * time.Second
		for {
			attemptCtx, cancel := context.WithTimeout(ctx, ttl)
			_, err := rd.Advertise(attemptCtx, rendezvous, discovery.TTL(ttl))
			cancel()
			if err == nil {
				delay = ttl / 2
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(delay):
			}
		}
	}()
}

// AdvertiseRendezvousSync synchronously advertises and waits for the first advertisement to complete.
func AdvertiseRendezvousSync(ctx context.Context, kademliaDHT *dht.IpfsDHT, rendezvous string) error {
	routingDiscovery := drouting.NewRoutingDiscovery(kademliaDHT)
	_, err := routingDiscovery.Advertise(ctx, rendezvous)
	return err
}

// FindPeers discovers peers at the given rendezvous string.
func FindPeers(ctx context.Context, kademliaDHT *dht.IpfsDHT, rendezvous string) (<-chan peer.AddrInfo, error) {
	routingDiscovery := drouting.NewRoutingDiscovery(kademliaDHT)
	return routingDiscovery.FindPeers(ctx, rendezvous)
}
