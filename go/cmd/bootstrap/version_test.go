package main

import "testing"

func TestRootCommandExposesReleaseVersion(t *testing.T) {
	if rootCmd.Version != "0.0.3" {
		t.Fatalf("bootstrap version = %q, want 0.0.3", rootCmd.Version)
	}
}
