package np4

import (
	"testing"
	"time"

	"Np4Protocol/go/pkg/identity"
	"Np4Protocol/go/pkg/pathsel"
)

// TestCheckRecordFreshness pins the signed-record time window: a record from
// the current or previous bucket is usable, a far-future record is rejected,
// and a record older than the key retention window cannot be accepted — at
// that age the receiver has already destroyed the matching private subkey.
func TestCheckRecordFreshness(t *testing.T) {
	period := identity.RotationPeriod
	now := time.Unix(1000*int64(period/time.Second)+123, 0)
	current := int64(1000)
	maxAge := int64(identity.RetentionWindow / period)

	for _, tc := range []struct {
		name string
		age  int64
		ok   bool
	}{
		{"current bucket", 0, true},
		{"one bucket ahead (clock skew)", -1, true},
		{"two ahead", -2, false},
		{"oldest retained", maxAge, true},
		{"past retention", maxAge + 1, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			err := pathsel.CheckRotationRecordFreshness(current-tc.age, now, period)
			if tc.ok && err != nil {
				t.Fatalf("bucket accepted? got error: %v", err)
			}
			if !tc.ok && err == nil {
				t.Fatalf("bucket age %d accepted, want rejection", tc.age)
			}
		})
	}
}
