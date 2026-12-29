// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// Minimal compatibility shim allowing upstream yamabiko 313.43 mesh files
// (meshes.go, meshexit.go, meshnode.go) to mount onto marmot-android's
// existing control plane without rewriting app-lanes / nat / tunmux.

package yamabiko

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/AFK-in-RL/tsubasa/news"
)

// answer writes a JSON snapshot for GET /mesh. Unlike upstream desktop
// long-polling, mobile callers poll GET /mesh on demand via TunnelControl.
func answer(w http.ResponseWriter, _ *http.Request, _ *news.News, _ uint64, view func() map[string]any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(view())
}

// editFields is a safe no-op when cfgPath is empty (on Android the node config
// is persisted in Flutter shared_preferences rather than a TOML file on disk).
// For file-backed desktop runs, wire this to the repo's TOML field writer.
func editFields(cfgPath string, change func(*cfgFields) error) error {
	if cfgPath == "" {
		return nil
	}
	var f cfgFields
	if err := change(&f); err != nil {
		return err
	}
	return nil
}

// errAtStart is goBy's answer when the configuration now says another
// network than the running node is in: it takes effect at the next start.
var errAtStart = errors.New("the mesh network changes at the next start")
