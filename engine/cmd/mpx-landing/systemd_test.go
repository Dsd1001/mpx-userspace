package main

import (
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestConfigOnStandardInput(t *testing.T) {
	c, err := defaultConfig()
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "config")
	if err = os.WriteFile(path, configBytes(c), 0600); err != nil {
		t.Fatal(err)
	}
	stdin := os.Stdin
	defer func() { os.Stdin = stdin }()
	for mode, accepted := range map[os.FileMode]bool{0600: true, 0440: false} {
		if err = os.Chmod(path, mode); err != nil {
			t.Fatal(err)
		}
		if os.Stdin, err = os.Open(path); err != nil {
			t.Fatal(err)
		}
		if got, e := readConfig("-"); (e == nil) != accepted || accepted && got.TransportKey != c.TransportKey {
			t.Fatalf("%o: %v", mode, e)
		}
	}
}

func TestSystemdReadyNotification(t *testing.T) {
	directory, err := os.MkdirTemp("/tmp", "mpx-notify-")
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(directory)
	path := filepath.Join(directory, "notify")
	listener, err := net.ListenUnixgram("unixgram", &net.UnixAddr{Name: path, Net: "unixgram"})
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	t.Setenv("NOTIFY_SOCKET", path)
	if err = notifyReady(); err != nil {
		t.Fatal(err)
	}
	listener.SetReadDeadline(time.Now().Add(time.Second))
	buffer := make([]byte, 1024)
	n, _, err := listener.ReadFromUnix(buffer)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(buffer[:n]), "READY=1\n") {
		t.Fatal("missing readiness message")
	}
	t.Setenv("NOTIFY_SOCKET", "relative-invalid")
	if notifyReady() == nil {
		t.Fatal("invalid notification endpoint accepted")
	}
}
