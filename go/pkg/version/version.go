// Package version carries the release version shown by the CLI binaries.
// Release builds may override Version at link time:
//
//	-ldflags "-X Np4Protocol/go/pkg/version.Version=0.0.2"
package version

// Version is the current release version (without the leading "v").
var Version = "0.0.2"
