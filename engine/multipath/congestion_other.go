//go:build !linux

package multipath

import "net"

func useBBR(net.Conn) {}

// UseBBR has an effect only on Linux.
func UseBBR(net.Listener) {}
