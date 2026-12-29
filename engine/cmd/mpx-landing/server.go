package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"time"

	"github.com/Dsd1001/mpx-userspace/engine/multipath"
)

type namedRoute struct {
	Label string `json:"label,omitempty"`
	multipath.RouteStats
}

// landing runs the tunnel server.
type landing struct {
	srv      *multipath.Server
	listener net.Listener
	labels   map[string]string
	stopped  chan error
}

func (l *landing) start(ctx context.Context, c Config, out io.Writer) error {
	table := make([]multipath.Route, len(c.Routes))
	l.labels = map[string]string{}
	for i, r := range c.Routes {
		table[i] = multipath.Route{Name: r.Name, TCP: r.TCP, UDP: r.udp()}
		l.labels[r.Name] = r.Label
	}
	srv, err := multipath.NewTunnelServer(ctx, c.TransportKey, table, c.MaxSessions, multipath.SchedulerMode(c.SchedulerMode))
	if err != nil {
		return err
	}
	listener, err := multipath.PlainListen(ctx, c.Listen)
	if err != nil {
		srv.Close()
		return err
	}
	multipath.UseBBR(listener)
	l.srv, l.listener, l.stopped = srv, listener, make(chan error, 1)
	go func() { l.stopped <- srv.Serve(listener) }()
	mode, _ := multipath.ParseSchedulerMode(c.SchedulerMode)
	fmt.Fprintf(out, "MPX Landing %s：隧道监听 %s；Scheduler=%s\n", multipath.Version, listener.Addr(), mode)
	return nil
}

func (l *landing) close() {
	l.srv.Close()
	l.listener.Close()
}

func (l *landing) writeStatus(path string, started time.Time) error {
	status := struct {
		Version       string                   `json:"version"`
		SourceID      string                   `json:"source_id"`
		WireProtocol  int                      `json:"wire_protocol"`
		Admission     multipath.AdmissionStats `json:"admission"`
		Updated       string                   `json:"updated"`
		UptimeSeconds int64                    `json:"uptime_seconds"`
		Routes        []namedRoute             `json:"routes,omitempty"`
		Custom        multipath.RouteStats     `json:"custom"`
		TCP           []multipath.Stats        `json:"tcp"`
	}{Version: multipath.Version, SourceID: multipath.SourceID, WireProtocol: multipath.WireProtocol, Updated: time.Now().UTC().Format(time.RFC3339), UptimeSeconds: int64(time.Since(started).Seconds()),
		Admission: l.srv.AdmissionSnapshot(), Custom: l.srv.CustomSnapshot(), TCP: l.srv.Snapshots()}
	for _, r := range l.srv.RouteSnapshots() {
		status.Routes = append(status.Routes, namedRoute{l.labels[r.Name], r})
	}
	b, err := json.MarshalIndent(status, "", "  ")
	if err != nil {
		return err
	}
	return atomicFile(path, append(b, '\n'), 0600)
}

func runServer(ctx context.Context, c Config, statusFile string, out io.Writer) error {
	if err := c.validate(); err != nil {
		return err
	}
	l := &landing{}
	if err := l.start(ctx, c, out); err != nil {
		return err
	}
	defer l.close()
	if err := notifyReady(); err != nil {
		return err
	}
	started := time.Now()
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			l.close()
			<-l.stopped
			return nil
		case err := <-l.stopped:
			return err
		case <-ticker.C:
			if statusFile != "" {
				if err := l.writeStatus(statusFile, started); err != nil {
					fmt.Fprintf(out, "状态文件写入失败：%v\n", err)
				}
			}
		}
	}
}
