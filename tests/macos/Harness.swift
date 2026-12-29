import AppKit
import SwiftUI
import Foundation

// Drives the app's model against a local engine and Landing, then renders the
// views. Usage: harness OUTPUT_DIR INPUT_JSON
struct HarnessInput: Decodable { var key: String; var relays: [Int]; var web: Int; var ports: [Int] }

@main struct Harness {
    @MainActor static func wait(_ what: String, _ ok: () -> Bool) {
        for _ in 0..<150 {
            if ok() { return }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        let m = Model.shared
        fatalError("\(what): \(m.status) / \(m.problem ?? "") / \(m.draft.problem ?? "")\n\(m.logs.joined(separator: "\n"))")
    }
    @MainActor static func result(_ what: String, _ work: @escaping @MainActor () async throws -> Void) -> String? {
        var problem: String?, done = false
        Task { @MainActor in
            do { try await work() } catch { problem = error.localizedDescription }
            done = true
        }
        wait(what) { done }
        return problem
    }
    static func open(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0); defer { close(fd) }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = in_port_t(port).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } == 0
    }
    static func get(_ port: Int) -> String {
        let done = DispatchSemaphore(value: 0); var text = ""
        let direct = URLSessionConfiguration.ephemeral; direct.connectionProxyDictionary = [:]
        URLSession(configuration: direct).dataTask(with: URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!, timeoutInterval: 5)) { data, _, error in
            text = data.map { String(decoding: $0, as: UTF8.self) } ?? "\(String(describing: error))"; done.signal()
        }.resume()
        done.wait(); return text
    }
    @MainActor static func render(_ name: String, _ output: URL, adding: Bool = false, details: Bool = false, dark: Bool = false) throws {
        let host = NSHostingView(rootView: DesktopView(adding: adding, details: details))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let frame = NSRect(x: 0, y: 0, width: 860, height: 780)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host; host.frame = frame; host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        host.layoutSubtreeIfNeeded(); host.displayIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw ProfileError("no bitmap") }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
        window.contentView = nil
    }

    static func recoveryPolicy() {
        func recover(_ resident: Bool = true, _ wants: Bool = true, _ sleeping: Bool = false, _ quitting: Bool = false, _ stopped: Bool = false) -> Bool {
            BackgroundRecoveryPolicy.shouldRecover(backgroundResident: resident, wantsForwarding: wants, sleeping: sleeping, quitting: quitting, manualStopRequested: stopped)
        }
        precondition(recover() && !recover(false) && !recover(true, false) && !recover(true, true, true) && !recover(true, true, false, true) && !recover(true, true, false, false, true))
        precondition(BackgroundRecoveryPolicy.canRetry(attempt: 4) && !BackgroundRecoveryPolicy.canRetry(attempt: 5))
        precondition((-1...6).map { BackgroundRecoveryPolicy.retryDelay(attempt: $0) } == [1, 1, 2, 5, 10, 30, 30, 30])
    }

    @MainActor static func main() throws {
        setenv("MPX_UI_TEST", "1", 1)
        NSApplication.shared.setActivationPolicy(.prohibited)
        UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName)
        defer { UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName) }
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let input = try JSONDecoder().decode(HarnessInput.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
        recoveryPolicy()

        for bad in [#"{"schema_version":1}"#, #"{"schema_version":4,"kind":"landings"}"#, #"{"schema_version":4,"kind":"tunnel"}"#, "[]", ""] {
            do { _ = try TunnelConfig.parse(Data(bad.utf8)); fatalError("accepted \(bad)") } catch is ProfileError {}
        }
        let m = Model.shared, d = m.draft
        precondition(m.tunnel == nil)
        m.startForwarding(); precondition(m.problem != nil && !m.busy); m.problem = nil
        try render("empty", output)

        // The form refuses what the engine would not take, and keeps it typed.
        d.relays = [.init(host: "192.0.2.1", port: "24001")]
        precondition(result("no key") { try await m.saveTunnel() } != nil)
        d.key = "short"; precondition(result("bad key") { try await m.saveTunnel() } != nil && d.key == "short")
        d.key = " " + input.key.uppercased() + "\n"
        for (host, port, down) in [("relay", "24001", ""), ("192.0.2.1", "x", ""), ("192.0.2.1", "24001", "fast")] {
            d.relays = [.init(host: host, port: port, down: down)]
            precondition(result("bad relay") { try await m.saveTunnel() } != nil && m.tunnel == nil)
        }
        d.mode = .weighted; d.relays = [.init(host: "192.0.2.1", port: "24001")]
        precondition(result("weighted needs rates") { try await m.saveTunnel() } != nil)
        d.relays = input.relays.map { .init(host: "127.0.0.1", port: "\($0)", down: "94") } + [.init()]
        precondition(result("save") { try await m.saveTunnel() } == nil && m.tunnel!.relays.count == 8 && m.tunnel!.transport_key == input.key)
        precondition(d.key.isEmpty && d.relays.count == 8 && d.relays[0].down == "94")
        d.mode = .auto
        precondition(result("keep the key") { try await m.saveTunnel() } == nil && m.tunnel!.transport_key == input.key)
        // A row that is gone must not break its text field.
        let gone = d.relays[7].id, field = d.text(gone, \.host)
        d.relays.remove(at: 7); field.wrappedValue = "x"; precondition(field.wrappedValue.isEmpty)
        d.load(m.tunnel); precondition(d.relays.count == 8)

        let web = "\(input.web)", port1 = input.ports[0], port2 = input.ports[1]
        for (port, host, target) in [("80", "127.0.0.1", web), ("\(port1)", "nas", "80"), ("\(port1)", "", "80"), ("\(port1)", "192.0.2.1", "0")] {
            precondition(result("bad landing") { try await m.saveLanding(nil, name: "bad", port: port, host: host, targetPort: target) } != nil && m.landings.isEmpty)
        }
        precondition(result("landing") { try await m.saveLanding(nil, name: "家里 NAS", port: " \(port1) ", host: "127.0.0.1", targetPort: web) } == nil)
        m.startForwarding()
        wait("listening") { m.running && m.entryStatus.count == 1 && m.paths == 8 }
        precondition(get(port1) == "ok")
        precondition(result("landing while running") { try await m.saveLanding(nil, name: "", port: "\(port2)", host: "127.0.0.1", targetPort: web) } == nil)
        wait("second landing") { m.entryStatus.count == 2 && open(port2) }
        precondition(result("same port") { try await m.saveLanding(nil, name: "", port: "\(port2)", host: "127.0.0.1", targetPort: web) } != nil)
        let mine = m.landings[0], other = m.landings[1]
        precondition(mine.target! == ("127.0.0.1", web) && other.label == "127.0.0.1:\(web)")
        m.setEntryEnabled(mine.id, false); wait("off") { !open(port1) && open(port2) }
        m.setEntryEnabled(mine.id, true); wait("on") { open(port1) }
        precondition(result("change") { try await m.saveLanding(other.id, name: "", port: "\(port2)", host: "::1", targetPort: "443") } == nil && m.landings[1].label == "[::1]:443" && m.landings[1].target! == ("::1", "443"))
        precondition(result("domain") { try await m.saveLanding(other.id, name: "公司", port: "\(port2)", host: "office.example.com", targetPort: "8443") } == nil && m.landings.count == 2)

        // A changed tunnel reconnects once and goes on.
        d.mode = .weighted; precondition(result("new mode") { try await m.saveTunnel() } == nil)
        wait("reconnected") { m.running && m.paths == 8 && m.effectiveSchedulerMode == "weighted" && get(port1) == "ok" }

        wait("rates") { !m.pathRates.isEmpty && m.lineLimit(8) == 11_750_000 }
        m.receive(try JSONDecoder().decode(EngineEvent.self, from: Data(#"{"kind":"stats","received":0,"sent":0}"#.utf8)))
        usleep(1_000_000)
        m.receive(try JSONDecoder().decode(EngineEvent.self, from: Data(#"{"kind":"stats","received":50000000,"sent":0}"#.utf8)))
        precondition(m.rate.down > 30_000_000 && m.rate.down <= 50_000_000 && m.rate.up == 0)
        m.receive(try JSONDecoder().decode(EngineEvent.self, from: Data(#"{"kind":"listening"}"#.utf8)))
        precondition(m.rate == TransferRate())
        wait("stats again") { m.tcpPaths.count == 8 && m.resources != nil }
        try render("home", output)
        try render("home-adding", output, adding: true)
        try render("home-dark", output, dark: true)
        m.tab = 2; try render("lines", output, details: true)
        let line = String(decoding: try JSONSerialization.data(withJSONObject: ["kind": "stats", "paths": 7, "path_stats": (1...8).map { i in
            ["id": i, "address": "x", "connected": i != 4, "sent": 5_000_000 * i, "received": 300_000_000 + i, "rtt_ms": 12.4, "goodput_bps": 0, "outstanding_bytes": 0, "queue_bytes": 0, "errors": 0,
             "carrier_connections": i == 4 ? 3 : 1, "disconnected_at": i == 4 ? ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -200)).replacingOccurrences(of: "Z", with: ".123456789Z") : ""] as [String: Any] }]), as: UTF8.self)
        m.receive(try JSONDecoder().decode(EngineEvent.self, from: Data(line.utf8)))
        precondition(DeskFormat.since(m.tcpPaths[3].disconnected_at) == "3 分钟前断开")
        try render("lines-offline", output)

        // Export, import, and what is remembered.
        let file = output.appendingPathComponent("export.json")
        try m.exportTunnel(to: file)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        precondition(mode?.intValue == 0o600)
        let exported = try Data(contentsOf: file); try FileManager.default.removeItem(at: file)
        m.removeLanding(other.id); precondition(m.landings.count == 1)
        precondition(result("import") { try await m.importTunnel(exported) } == nil && m.landings.count == 2 && m.landings[1].name == "公司" && m.landings[1].id != other.id && d.notice!.contains("1 个落地"))
        precondition(result("import nothing") { try await m.importTunnel(Data("{}".utf8)) } != nil)
        wait("still running") { m.running && open(port1) }
        m.setEntryEnabled(m.landings[1].id, false)
        m.tunnel = nil; m.landings = []; m.loadConfiguration()
        precondition(m.landings.count == 2 && m.disabledRoutes.count == 1 && m.tunnel!.transport_key == input.key)
        m.tab = 3
        d.load(.init(transport_key: input.key, scheduler_mode: "weighted", relays: [.init(host: "192.0.2.10", port: 24001, download_mbps: 94), .init(host: "198.51.100.20", port: 24001, download_mbps: 94, upload_mbps: 30)]))
        try render("settings", output); d.load(m.tunnel)
        m.tab = 1; try render("log", output); m.tab = 0
        let preferences = UserDefaults.standard.persistentDomain(forName: ProcessInfo.processInfo.processName) ?? [:]
        precondition(!m.logs.contains { $0.contains(input.key) } && !"\(preferences)".contains(input.key))

        m.clearTunnel(); precondition(m.tunnel != nil) // not while it is in use
        m.stop(); wait("stop") { !m.running && !m.busy && !open(port1) }
        m.launch("doctor"); wait("doctor") { !m.busy }
        precondition(m.problem == nil && m.status == "引擎环境检查通过")
        m.clearTunnel(); precondition(m.tunnel == nil && m.landings.count == 2 && d.relays.count == 1)
        print("PASS")
    }
}
