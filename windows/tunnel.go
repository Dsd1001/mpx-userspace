package main

import (
	"bytes"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"slices"
	"strconv"
	"strings"

	"github.com/wailsapp/wails/v2/pkg/runtime"
)

// tunnelConfig is what the engine reads and what a configuration file holds.
// The engine is the authority on whether it is valid.
type tunnelConfig struct {
	SchemaVersion int            `json:"schema_version"`
	Kind          string         `json:"kind"`
	Tunnel        tunnelSettings `json:"tunnel"`
	Local         []landingEntry `json:"local"`
}

// tunnelSettings is stored encrypted, because it has the key.
type tunnelSettings struct {
	TransportKey  string  `json:"transport_key"`
	SchedulerMode string  `json:"scheduler_mode"`
	Relays        []Relay `json:"relays"`
}

// landingEntry is one local port and the address the tunnel exit connects to.
type landingEntry struct {
	Route      string `json:"route,omitempty"`
	Name       string `json:"name,omitempty"`
	ListenPort int    `json:"listen_port"`
	Address    string `json:"address"`
}

func (e landingEntry) label() string {
	if e.Name != "" {
		return e.Name
	}
	return e.Address
}

func newTunnelConfig(t tunnelSettings, landings []landingEntry) tunnelConfig {
	return tunnelConfig{SchemaVersion: 4, Kind: "tunnel", Tunnel: t, Local: append([]landingEntry{}, landings...)}
}

// parseTunnel also counts the landings that only the exit knows by name. They
// have no address, so they cannot be used here.
func parseTunnel(data []byte) (c tunnelConfig, named int, err error) {
	var file struct {
		tunnelConfig
		Landings struct {
			Entries []json.RawMessage `json:"entries"`
		} `json:"landings"`
	}
	data = bytes.TrimPrefix(data, []byte("\xef\xbb\xbf"))
	if json.Unmarshal(data, &file) != nil {
		return c, 0, errors.New("配置不是有效的 JSON")
	}
	if file.SchemaVersion != 4 || file.Kind != "tunnel" {
		return c, 0, errors.New("这不是隧道配置文件")
	}
	return newTunnelConfig(file.Tunnel, file.Local), len(file.Landings.Entries), nil
}

func newRoute() (string, error) {
	id := make([]byte, 4)
	_, err := rand.Read(id)
	return "local-" + hex.EncodeToString(id), err
}

func enabledLandings(entries []landingEntry, disabled []string) []landingEntry {
	out := []landingEntry{}
	for _, e := range entries {
		if !slices.Contains(disabled, e.Route) {
			out = append(out, e)
		}
	}
	return out
}

func checkTunnel(c tunnelConfig) error {
	data, err := json.Marshal(c)
	if err != nil {
		return err
	}
	_, err = runEngineOneShot("validate", data)
	return err
}

func (a *App) engineInputLocked() ([]byte, error) {
	if a.tunnel == nil {
		return nil, errors.New("请先在设置里填写隧道")
	}
	return json.Marshal(newTunnelConfig(*a.tunnel, enabledLandings(a.settings.Landings, a.settings.DisabledRoutes)))
}

// storeLocked saves a checked configuration and hands it to a running engine.
// Landings change without touching the tunnel; a changed tunnel reconnects once.
func (a *App) storeLocked(t *tunnelSettings, landings []landingEntry) error {
	next := a.settings
	next.TunnelCipher = ""
	if t != nil {
		raw, err := json.Marshal(t)
		if err != nil {
			return err
		}
		if next.TunnelCipher, err = protectString(string(raw)); err != nil {
			return err
		}
	}
	next.Landings = landings
	// Forget choices about landings that no longer exist.
	next.DisabledRoutes = slices.DeleteFunc(slices.Clone(next.DisabledRoutes), func(r string) bool { return !hasRoute(landings, r) })
	if err := saveSettings(next); err != nil {
		return err
	}
	a.settings, a.tunnel = next, t
	a.refreshTunnelViewLocked()
	go a.emitState()
	return a.pushConfigLocked()
}

func (a *App) pushConfigLocked() error {
	if a.engineInput == nil || a.tunnel == nil {
		return nil
	}
	data, err := a.engineInputLocked()
	if err != nil {
		return err
	}
	if _, err = a.engineInput.Write(append(data, '\n')); err != nil {
		return fmt.Errorf("新配置未能送达 Engine，请重启转发: %w", err)
	}
	return nil
}

func (a *App) loadTunnelLocked() {
	text, err := unprotectString(a.settings.TunnelCipher)
	if err != nil {
		a.appendLogLocked("已保存的隧道无法解密：" + err.Error())
		return
	}
	var t tunnelSettings
	if text != "" && json.Unmarshal([]byte(text), &t) == nil {
		a.tunnel = &t
	}
}

// refreshTunnelViewLocked shows everything but the key.
func (a *App) refreshTunnelViewLocked() {
	v := TunnelView{Relays: []Relay{}, Landings: []EntryView{}}
	if t := a.tunnel; t != nil {
		v.Configured, v.SchedulerMode, v.Relays = true, t.SchedulerMode, append(v.Relays, t.Relays...)
	}
	for _, e := range a.settings.Landings {
		v.Landings = append(v.Landings, EntryView{Route: e.Route, Name: e.label(), ListenPort: e.ListenPort, Address: e.Address, Enabled: !slices.Contains(a.settings.DisabledRoutes, e.Route)})
	}
	a.state.Tunnel = v
}

// SaveTunnel stores the tunnel. An empty key keeps the stored one.
func (a *App) SaveTunnel(key, mode string, relays []Relay) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	t := tunnelSettings{TransportKey: strings.ToLower(strings.TrimSpace(key)), SchedulerMode: mode, Relays: relays}
	if t.TransportKey == "" && a.tunnel != nil {
		t.TransportKey = a.tunnel.TransportKey
	}
	if t.TransportKey == "" {
		return errors.New("请填写隧道密钥")
	}
	for i := range t.Relays {
		t.Relays[i].Host = strings.TrimSpace(t.Relays[i].Host)
	}
	if err := checkTunnel(newTunnelConfig(t, a.settings.Landings)); err != nil {
		return err
	}
	if err := a.storeLocked(&t, a.settings.Landings); err != nil {
		return err
	}
	a.state.Problem = ""
	a.appendLogLocked("隧道已保存")
	return nil
}

// ImportTunnel takes the tunnel from a configuration file and adds its landings.
// It returns what was done.
func (a *App) ImportTunnel(text string) (string, error) {
	c, named, err := parseTunnel([]byte(text))
	if err != nil {
		return "", err
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	landings, added, skipped := slices.Clone(a.settings.Landings), 0, 0
	for _, e := range c.Local {
		if slices.ContainsFunc(landings, func(o landingEntry) bool { return o.ListenPort == e.ListenPort }) {
			skipped++
			continue
		}
		if e.Route, err = newRoute(); err != nil {
			return "", err
		}
		landings = append(landings, e)
		added++
	}
	if err = checkTunnel(newTunnelConfig(c.Tunnel, landings)); err != nil {
		return "", err
	}
	if err = a.storeLocked(&c.Tunnel, landings); err != nil {
		return "", err
	}
	done := fmt.Sprintf("已导入隧道和 %d 个落地", added)
	if skipped > 0 {
		done += fmt.Sprintf("；%d 个本地端口已被使用，未导入", skipped)
	}
	if named > 0 {
		done += fmt.Sprintf("；%d 个落地没有目标地址，请手动添加", named)
	}
	a.state.Problem = ""
	a.appendLogLocked(done)
	return done, nil
}

// ExportTunnel writes everything, with the key, to a file the user chooses.
func (a *App) ExportTunnel() (bool, error) {
	a.mu.Lock()
	if a.tunnel == nil {
		a.mu.Unlock()
		return false, errors.New("还没有隧道")
	}
	c, ctx := newTunnelConfig(*a.tunnel, a.settings.Landings), a.ctx
	a.mu.Unlock()
	for i := range c.Local {
		c.Local[i].Route = ""
	}
	data, err := json.MarshalIndent(c, "", "  ")
	if err != nil {
		return false, err
	}
	path, err := runtime.SaveFileDialog(ctx, runtime.SaveDialogOptions{Title: "导出配置（包含隧道密钥）", DefaultFilename: "mpx-tunnel.json", Filters: []runtime.FileFilter{{DisplayName: "JSON", Pattern: "*.json"}}})
	if err != nil || path == "" {
		return false, err
	}
	return true, os.WriteFile(path, append(data, '\n'), 0600)
}

// ClearTunnel forgets the tunnel; the landings stay.
func (a *App) ClearTunnel() error {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.state.Running || a.state.Busy {
		return errors.New("请先停止转发")
	}
	return a.storeLocked(nil, a.settings.Landings)
}

func hasRoute(entries []landingEntry, route string) bool {
	return slices.ContainsFunc(entries, func(e landingEntry) bool { return e.Route == route })
}

// SetLandingEnabled opens or closes one local port.
func (a *App) SetLandingEnabled(route string, enabled bool) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	if !hasRoute(a.settings.Landings, route) {
		return errors.New("这个落地已不存在")
	}
	next := slices.DeleteFunc(slices.Clone(a.settings.DisabledRoutes), func(r string) bool { return r == route })
	if !enabled {
		next = append(next, route)
	}
	a.settings.DisabledRoutes = next
	return a.storeLocked(a.tunnel, a.settings.Landings)
}

// SaveLanding adds a landing, or changes the one with the given route.
func (a *App) SaveLanding(route, name string, port int, host string, targetPort int) error {
	if port < 1024 || port > 65535 {
		return errors.New("本地端口需要在 1024-65535 之间")
	}
	if targetPort < 1 || targetPort > 65535 {
		return errors.New("目标端口需要在 1-65535 之间")
	}
	host = strings.Trim(strings.TrimSpace(host), "[]")
	if host == "" {
		return errors.New("请填写目标地址")
	}
	entry := landingEntry{Route: route, Name: strings.TrimSpace(name), ListenPort: port, Address: net.JoinHostPort(host, strconv.Itoa(targetPort))}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.tunnel == nil {
		return errors.New("请先在设置里填写隧道")
	}
	next := slices.Clone(a.settings.Landings)
	for _, e := range next {
		if e.Route != route && e.ListenPort == port {
			return fmt.Errorf("本地端口 %d 已被「%s」使用", port, e.label())
		}
	}
	if i := slices.IndexFunc(next, func(e landingEntry) bool { return e.Route == route }); i >= 0 {
		next[i] = entry
	} else {
		var err error
		if entry.Route, err = newRoute(); err != nil {
			return err
		}
		next = append(next, entry)
	}
	if err := checkTunnel(newTunnelConfig(*a.tunnel, next)); err != nil {
		return err
	}
	return a.storeLocked(a.tunnel, next)
}

func (a *App) RemoveLanding(route string) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.storeLocked(a.tunnel, slices.DeleteFunc(slices.Clone(a.settings.Landings), func(e landingEntry) bool { return e.Route == route }))
}
