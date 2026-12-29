# MPX Userspace

Joins several relays into one encrypted tunnel between your computer and your own exit server. Everything is filled in by hand: there is no configuration server, account or panel.

[中文](README.zh-CN.md)

```text
application ─ local port ─ client ═╦═ relay 1 ═╦═ mpx-landing (exit) ─ the address you entered
                                   ╠═ relay 2 ═╣
                                   ╚═ relay … ═╝   (up to 8)
```

- One download can use the bandwidth of all relays. When one slows down or fails, its data moves to the others.
- It works in user space and does not need kernel MPTCP. Relays only forward TCP: they run no extra software and never have the key.
- TCP and UDP.
- Clients: macOS 13 or later, Windows 10/11 (amd64), Linux command line. Exit: Linux with systemd (amd64, arm64).

It is not a system proxy and does not take over the computer's network. Each *landing* is a port on `127.0.0.1`; an application that connects to it reaches the landing's address through the exit.

The apps and the exit program are in Chinese.

## Getting started

1. **Exit server**: run this line and press Enter at both questions. It shows the port and the key. Run `bash install.sh` again to see them, update or uninstall.

   ```sh
   curl -fsSLO https://github.com/Dsd1001/mpx-userspace/releases/latest/download/install.sh && bash install.sh
   ```

2. **Relays**: forward one TCP port unchanged to the exit's listening port.
3. **Computer**: open MPX Userspace, enter the key and the IPv4 address and port of every relay under 设置 (settings), and save.
4. Add a landing on the first page: local port, target address, target port. The exit makes the connection, so `127.0.0.1` is the exit server itself.
5. Press 启动 (start).

To set up another computer, export the configuration in the settings and import it there. The file contains the key.

There is a step-by-step [tutorial](docs/TUTORIAL.zh-CN.md) for beginners, and a [guide](docs/GUIDE.zh-CN.md) that covers the Linux client, relay examples, congestion control, upgrades and troubleshooting (both in Chinese).

## Security

- Whoever has the key can reach, through the exit, every address the exit can reach, including its private network and its own local services. Do not share it or put it on a relay.
- The key is kept in the Keychain on macOS, encrypted with DPAPI on Windows, and in a file with mode `0600` on Linux. It is not written to logs.

## More

- [Building from source](docs/BUILDING.md)
- [Protocol implementation](docs/PROTOCOL.md) · [Scheduler modes](docs/SCHEDULER-MODES.md) · [MPX/4 protocol](https://github.com/Dsd1001/MPX-4)

Some of the engine's performance work (batched sending, scans of pending data, peer frame limits) is by [@nemomafu](https://github.com/nemomafu).

Licence: [BSD 3-Clause](LICENSE)
