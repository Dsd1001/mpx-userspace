package main

import (
	"bufio"
	"io"
	"strings"
	"testing"
)

func TestTunnelConfigRoundTripAndRejections(t *testing.T) {
	c, err := defaultConfig()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := decodeConfig(configBytes(c)); err != nil {
		t.Fatalf("without routes: %v", err)
	}
	c.Routes = []Route{{Name: "local", TCP: "127.0.0.1:8388", UDP: "127.0.0.1:8388"}}
	if got, err := decodeConfig(configBytes(c)); err != nil || got.Routes[0] != c.Routes[0] {
		t.Fatalf("round trip: %+v %v", got.Routes, err)
	}
	for name, mutate := range map[string]func(*Config){
		"duplicate":      func(c *Config) { c.Routes = append(c.Routes, c.Routes[0]) },
		"bad name":       func(c *Config) { c.Routes[0].Name = "Office 1" },
		"bare host":      func(c *Config) { c.Routes[0].TCP = "example" },
		"unspecified":    func(c *Config) { c.Routes[0].TCP = "0.0.0.0:443" },
		"bad UDP":        func(c *Config) { c.Routes[0].UDP = "127.0.0.1" },
		"loop":           func(c *Config) { c.Routes[0].TCP = "127.0.0.1:24001" },
		"too many":       func(c *Config) { c.MaxSessions = 65 },
		"privileged":     func(c *Config) { c.Listen = "0.0.0.0:443" },
		"earlier schema": func(c *Config) { c.SchemaVersion = 1 },
	} {
		b := c
		b.Routes = append([]Route(nil), c.Routes...)
		mutate(&b)
		if _, err := decodeConfig(configBytes(b)); err == nil {
			t.Errorf("%s accepted", name)
		}
	}
	if _, err := decodeConfig([]byte(`{"schema_version":1,"listen_tcp":"0.0.0.0:8849"}`)); err == nil || !strings.Contains(err.Error(), "schema_version=2") {
		t.Fatalf("foreign config error=%v", err)
	}
}

func TestConfigure(t *testing.T) {
	c, err := defaultConfig()
	if err != nil {
		t.Fatal(err)
	}
	configure := func(input string) (Config, error) {
		term := terminal{reader: bufio.NewReader(strings.NewReader(input)), out: io.Discard}
		return term.configure(c)
	}
	got, err := configure("0.0.0.0:8849\nprotect\n\n8\n")
	if err != nil || got.Listen != "0.0.0.0:8849" || got.SchedulerMode != "protect" || got.TransportKey != c.TransportKey || got.MaxSessions != 8 {
		t.Fatalf("configured %+v %v", got, err)
	}
	if got, err = configure("\n\nnew\n\n"); err != nil || got.TransportKey == c.TransportKey {
		t.Fatalf("new key: %v", err)
	}
	if _, err = configure("\n\nshort\n\n"); err == nil {
		t.Fatal("bad key accepted")
	}
}
