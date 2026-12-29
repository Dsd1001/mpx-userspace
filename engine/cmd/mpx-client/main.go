package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"os/signal"
	"runtime"
	"sync"

	"github.com/Dsd1001/mpx-userspace/engine/multipath"
)

type Relay struct {
	Host         string   `json:"host"`
	Port         int      `json:"port"`
	DownloadMbps *float64 `json:"download_mbps,omitempty"`
	UploadMbps   *float64 `json:"upload_mbps,omitempty"`
}
type Event struct {
	Entries            []EntryStatus `json:"entries,omitempty"`
	CapabilityRevision int           `json:"capability_revision,omitempty"`
	RetryAfterSeconds  int           `json:"retry_after_seconds,omitempty"`
	RetryAttempt       int           `json:"retry_attempt,omitempty"`
	multipath.SchedulerStats
	Kind                string                    `json:"kind"`
	Message             string                    `json:"message,omitempty"`
	Paths               int                       `json:"paths"`
	Connections         int64                     `json:"connections"`
	Sent                int64                     `json:"sent"`
	Received            int64                     `json:"received"`
	Mode                string                    `json:"mode,omitempty"`
	PathStats           []multipath.PathStats     `json:"path_stats,omitempty"`
	ReorderBytes        int                       `json:"reorder_bytes,omitempty"`
	ReorderPeak         int                       `json:"reorder_peak,omitempty"`
	PendingBytes        int                       `json:"pending_bytes,omitempty"`
	Retransmits         uint64                    `json:"retransmits,omitempty"`
	Dropped             uint64                    `json:"dropped,omitempty"`
	WindowWaits         uint64                    `json:"window_waits,omitempty"`
	ReceiveCredit       int                       `json:"receive_credit_bytes,omitempty"`
	ReceiveAllocated    int                       `json:"receive_allocated_bytes,omitempty"`
	WindowTarget        int                       `json:"max_stream_window_target,omitempty"`
	StreamAllowance     int                       `json:"stream_allowance_bytes,omitempty"`
	SessionRefillTarget int                       `json:"session_refill_target_bytes,omitempty"`
	ReceivePressure     int                       `json:"receive_pressure_percent,omitempty"`
	CreditRTTMS         float64                   `json:"credit_rtt_ms,omitempty"`
	CreditBaseRTTMS     float64                   `json:"credit_base_rtt_ms,omitempty"`
	DemandStreams       int                       `json:"active_demand_streams,omitempty"`
	BulkStreams         int                       `json:"active_bulk_streams,omitempty"`
	ReadyFrames         int                       `json:"ready_frames,omitempty"`
	Version             string                    `json:"version,omitempty"`
	SourceID            string                    `json:"source_id,omitempty"`
	WireProtocol        int                       `json:"wire_protocol,omitempty"`
	ResourceReason      string                    `json:"resource_reason,omitempty"`
	Resources           *multipath.ResourceStats  `json:"resources,omitempty"`
	Lifecycle           *multipath.LifecycleStats `json:"lifecycle,omitempty"`
}

var eventMu sync.Mutex

func emit(e Event) {
	e.CapabilityRevision = multipath.CapabilityRevision
	eventMu.Lock()
	defer eventMu.Unlock()
	json.NewEncoder(os.Stdout).Encode(e)
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), terminationSignals()...)
	defer stop()
	if err := run(ctx, os.Args[1:], os.Stdin); err != nil && !errors.Is(err, context.Canceled) {
		emit(Event{Kind: "error", Message: err.Error()})
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, in io.Reader) error {
	command := ""
	if len(args) > 0 {
		command, args = args[0], args[1:]
	}
	switch command {
	case "version":
		emit(Event{Kind: "ready", Version: multipath.Version, SourceID: multipath.SourceID, WireProtocol: multipath.WireProtocol, Message: "mpx-client " + multipath.Version + " MPX/4 Protocol Version 4 Stable (" + multipath.ProtocolRelease + ")"})
		return nil
	case "doctor":
		if err := ensureUserspaceFileLimit(); err != nil {
			return err
		}
		emit(Event{Kind: "ready", Message: userspaceEnvironmentMessage()})
		return nil
	}
	if len(args) > 1 && args[0] == "--config" {
		f, err := openConfig(args[1])
		if err != nil {
			return err
		}
		defer f.Close()
		in, args = f, args[2:]
	}
	d := json.NewDecoder(in)
	next := func() (json.RawMessage, error) {
		var raw json.RawMessage
		err := d.Decode(&raw)
		return raw, err
	}
	read := func() (TunnelConfig, error) {
		raw, err := next()
		if err != nil {
			return TunnelConfig{}, err
		}
		c, err := readTunnel(raw)
		if err != nil {
			return c, err
		}
		return c.selectEntries(args)
	}
	switch command {
	case "validate":
		if _, err := read(); err != nil {
			return err
		}
		emit(Event{Kind: "valid", Message: "隧道配置有效"})
		return nil
	case "run":
		c, err := read()
		if err != nil {
			return err
		}
		updates := make(chan TunnelConfig)
		// Every further document on standard input replaces the configuration.
		go func() {
			for {
				c, err := read()
				if err == nil {
					updates <- c
					continue
				}
				if errors.Is(err, io.EOF) || errors.Is(err, os.ErrClosed) {
					return
				}
				emit(Event{Kind: "config_rejected", Message: err.Error()})
				var syntax *json.SyntaxError
				if errors.As(err, &syntax) || errors.Is(err, io.ErrUnexpectedEOF) {
					return // the stream can no longer be followed
				}
			}
		}()
		return runTunnel(ctx, c, updates)
	}
	return errors.New("usage: mpx-client version | doctor | run [--config FILE] [entry...] | validate [--config FILE] [entry...] (without --config: JSON on stdin)")
}

// openConfig opens a configuration file. It holds the tunnel key, so nobody
// else may read it. Windows has no such permission bits.
func openConfig(path string) (*os.File, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	info, err := f.Stat()
	if err == nil && runtime.GOOS != "windows" && info.Mode().Perm()&0077 != 0 {
		err = errors.New("配置包含隧道密钥，权限需要是 0600：" + path)
	}
	if err != nil {
		f.Close()
		return nil, err
	}
	return f, nil
}
