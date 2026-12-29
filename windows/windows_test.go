//go:build windows

package main

import (
	"encoding/base64"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func testApp() *App {
	return &App{tunnel: &tunnelSettings{TransportKey: strings.Repeat("11", 32), SchedulerMode: "auto", Relays: []Relay{{Host: "192.0.2.1", Port: 8849}}},
		settings: diskSettings{Landings: []landingEntry{{Route: "a", Name: "A", ListenPort: 1081, Address: "192.0.2.9:22"}, {Route: "b", ListenPort: 1082, Address: "nas.example.com:80"}}}}
}

func TestParseTunnel(t *testing.T) {
	for _, text := range []string{"", "[]", `{"schema_version":1}`, `{"schema_version":4,"kind":"landings"}`} {
		if _, _, err := parseTunnel([]byte(text)); err == nil {
			t.Errorf("%q accepted", text)
		}
	}
	c, named, err := parseTunnel([]byte("\xef\xbb\xbf" + `{"schema_version":4,"kind":"tunnel","tunnel":{"transport_key":"k","relays":[{"host":"192.0.2.1","port":1}]},"landings":{"entries":[{"route":"x","listen_port":1}]},"local":[{"listen_port":1090,"address":"192.0.2.9:22"}]}`))
	if err != nil || named != 1 || c.Tunnel.TransportKey != "k" || len(c.Tunnel.Relays) != 1 || len(c.Local) != 1 {
		t.Fatalf("%+v %d %v", c, named, err)
	}
}

func TestEngineInputLeavesOutDisabledLandings(t *testing.T) {
	a := testApp()
	a.settings.DisabledRoutes = []string{"a", "gone"}
	raw, err := a.engineInputLocked()
	if err != nil {
		t.Fatal(err)
	}
	var sent tunnelConfig
	if json.Unmarshal(raw, &sent) != nil || len(sent.Local) != 1 || sent.Local[0].Route != "b" || len(a.settings.Landings) != 2 {
		t.Fatalf("%s", raw)
	}
}

func TestTunnelViewHasNoKey(t *testing.T) {
	a := testApp()
	a.refreshTunnelViewLocked()
	raw, _ := json.Marshal(a.state)
	if strings.Contains(string(raw), a.tunnel.TransportKey) || len(a.state.Tunnel.Relays) != 1 || a.state.Tunnel.Landings[1].Name != "nas.example.com:80" {
		t.Fatalf("%s", raw)
	}
}

// The whole way through a real engine: save, change, import, reload, clear.
func TestTunnelStorage(t *testing.T) {
	engine := filepath.Join(t.TempDir(), "engine.exe")
	build := exec.Command("go", "build", "-o", engine, "./cmd/mpx-client")
	build.Dir = "../engine"
	if out, err := build.CombinedOutput(); err != nil {
		t.Fatalf("%v %s", err, out)
	}
	t.Setenv("MPX_ENGINE", engine)
	t.Setenv("AppData", t.TempDir())
	key := strings.Repeat("22", 32)
	a := NewApp()
	if a.SaveLanding("", "", 1081, "192.0.2.9", 22) == nil || a.SaveTunnel("", "auto", []Relay{{Host: "192.0.2.1", Port: 8849}}) == nil {
		t.Fatal("accepted without a key")
	}
	for _, bad := range [][]Relay{nil, {{Host: "relay", Port: 1}}, {{Host: "192.0.2.1", Port: 0}}} {
		if a.SaveTunnel(key, "auto", bad) == nil {
			t.Fatalf("%+v accepted", bad)
		}
	}
	if a.SaveTunnel(key, "weighted", []Relay{{Host: "192.0.2.1", Port: 8849}}) == nil {
		t.Fatal("weighted without rates accepted")
	}
	if err := a.SaveTunnel(key, "auto", []Relay{{Host: " 192.0.2.1 ", Port: 8849}}); err != nil {
		t.Fatal(err)
	}
	if err := a.SaveTunnel("", "protect", []Relay{{Host: "192.0.2.2", Port: 8849}}); err != nil || a.tunnel.TransportKey != key {
		t.Fatalf("the stored key was lost: %v", err)
	}
	if err := a.SaveLanding("", "NAS", 1081, "nas.example.com", 443); err != nil {
		t.Fatal(err)
	}
	if a.SaveLanding("", "", 1081, "192.0.2.9", 22) == nil || a.SaveLanding("", "", 1082, "nas", 22) == nil {
		t.Fatal("bad landing accepted")
	}
	if err := a.SetLandingEnabled(a.settings.Landings[0].Route, false); err != nil {
		t.Fatal(err)
	}
	done, err := a.ImportTunnel(`{"schema_version":4,"kind":"tunnel","tunnel":{"transport_key":"` + strings.Repeat("33", 32) + `","scheduler_mode":"auto","relays":[{"host":"192.0.2.3","port":1}]},"local":[{"listen_port":1081,"address":"192.0.2.9:22"},{"listen_port":1082,"address":"192.0.2.9:22"}]}`)
	if err != nil || len(a.settings.Landings) != 2 || !strings.Contains(done, "1 个落地") {
		t.Fatalf("%q %v", done, err)
	}
	b := NewApp()
	if b.tunnel == nil || b.tunnel.Relays[0].Host != "192.0.2.3" || len(b.settings.Landings) != 2 || b.state.Tunnel.Landings[0].Enabled {
		t.Fatalf("reloaded %+v", b.state.Tunnel)
	}
	path, _ := settingsPath()
	if raw, _ := os.ReadFile(path); len(raw) == 0 || strings.Contains(string(raw), strings.Repeat("33", 32)) || strings.Contains(string(raw), "192.0.2.3") {
		t.Fatal("the tunnel is stored in plain text")
	}
	if err := b.ClearTunnel(); err != nil || b.state.Tunnel.Configured || len(b.settings.Landings) != 2 {
		t.Fatalf("clear: %v", err)
	}
}

func TestMeasuredRates(t *testing.T) {
	last := EngineEvent{Kind: "listening", Received: 1000, PathStats: []PathMetric{{ID: 1, Received: 1000}, {ID: 2, Received: 900}}}
	next := EngineEvent{Kind: "stats", Received: 5000, PathStats: []PathMetric{{ID: 1, Received: 5000}, {ID: 2, Received: 10}, {ID: 3, Received: 7}}}
	next.measure(last, 2*time.Second)
	if next.DownRate != 2000 || next.PathStats[0].DownRate != 2000 || next.PathStats[1].DownRate != 0 || next.PathStats[2].DownRate != 0 {
		t.Fatalf("%+v", next)
	}
}

func TestAutostartCommandQuotesExecutablePath(t *testing.T) {
	path := `C:\Program Files\MPX Userspace\MPX-Userspace.exe`
	got := autostartCommand(path)
	want := `"` + path + `" --background`
	if got != want {
		t.Fatalf("autostartCommand=%q want %q", got, want)
	}
	if strings.Contains(got, `\"`) {
		t.Fatalf("autostart command contains literal backslash-quote: %q", got)
	}
}

func TestDPAPIRoundTrip(t *testing.T) {
	secret := "transport-key-should-not-be-plaintext"
	ciphertext, err := protectString(secret)
	if err != nil {
		t.Fatal(err)
	}
	if ciphertext == "" || strings.Contains(ciphertext, secret) {
		t.Fatalf("unexpected DPAPI ciphertext %q", ciphertext)
	}
	plaintext, err := unprotectString(ciphertext)
	if err != nil {
		t.Fatal(err)
	}
	if plaintext != secret {
		t.Fatalf("round trip = %q, want %q", plaintext, secret)
	}
}

func TestVersionComparison(t *testing.T) {
	for _, tc := range []struct {
		a, b string
		want int
	}{
		{"1.1.2", "1.1.1", 1}, {"1.1.1", "1.1.1", 0}, {"1.0.9", "1.1.0", -1}, {"v2.0.0", "1.9.9", 1},
	} {
		got := compareVersions(tc.a, tc.b)
		if (got < 0 && tc.want >= 0) || (got > 0 && tc.want <= 0) || (got == 0 && tc.want != 0) {
			t.Fatalf("compareVersions(%q,%q)=%d want sign %d", tc.a, tc.b, got, tc.want)
		}
	}
}

func TestUpdateManifestValidation(t *testing.T) {
	sig := base64.StdEncoding.EncodeToString(make([]byte, 64))
	good := windowsUpdateManifest{Version: "9.9.9", URL: "https://example.com/update.exe", SHA256: strings.Repeat("a", 64), Size: 123, Signature: sig}
	if err := validateUpdateManifest(good); err != nil {
		t.Fatal(err)
	}
	good.URL = "http://example.com/update.exe"
	if err := validateUpdateManifest(good); err == nil {
		t.Fatal("HTTP update URL accepted")
	}
}
