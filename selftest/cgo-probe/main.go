// Package probe is the cgo-cflags plumbing fixture: it needs no cgo
// itself. The caller passes cgo-cflags and the boundary command asserts
// the value arrived as CGO_CFLAGS inside the lane.
package probe

// Answer is the fixture's only behavior; the proof is environmental.
func Answer() string { return "cgo-cflags reached this lane" }
