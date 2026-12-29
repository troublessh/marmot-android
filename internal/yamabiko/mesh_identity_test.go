// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/AFK-in-RL/tsubasa/mesh"
)

func TestPutAsideKeepingKey(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "mesh")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "key"), []byte("seed\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "network"), []byte("x\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := putAsideKeepingKey(dir); err != nil {
		t.Fatal(err)
	}
	key, err := os.ReadFile(filepath.Join(dir, "key"))
	if err != nil || string(key) != "seed\n" {
		t.Fatalf("key not kept: %q %v", key, err)
	}
	if mesh.Dir(dir).In() {
		t.Fatal("left network must not reload on restart")
	}
}
