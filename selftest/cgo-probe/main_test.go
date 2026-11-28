package probe

import "testing"

func TestProbeAnswer(t *testing.T) {
	if got := Answer(); got == "" {
		t.Fatal("empty answer")
	}
}
