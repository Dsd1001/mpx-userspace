import Foundation

struct ProfileError: LocalizedError {
    var text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

enum SchedulerPolicy: String, CaseIterable, Identifiable {
    case auto, aggregate, protect, weighted
    var id: String { rawValue }
    var title: String {
        switch self { case .auto: return "Auto"; case .aggregate: return "Aggregate"; case .protect: return "Protect"; case .weighted: return "Weighted" }
    }
}

struct PathMetric: Decodable, Identifiable {
    var id: Int
    var address: String
    var connected: Bool
    var sent: UInt64
    var received: UInt64
    var rtt_ms: Double
    var goodput_bps: Double
    var configured_rate_bps: Double? = nil
    var outstanding_bytes: Int
    var queue_bytes: Int
    var errors: UInt64
    var last_error: String?
    var role: String? = nil
    var role_reason: String? = nil
    var measured_delivery_bps: Double? = nil
    var valid_delivery_samples: Int? = nil
    var delivery_samples: Int? = nil
    var scheduler_probe_count: UInt64? = nil
    var scheduler_probe_payload_bytes: UInt64? = nil
    var scheduler_probe_debt_peak: Int? = nil
    var scheduler_data_acks: Int? = nil
    var budget_bytes: Int? = nil
    var dial_attempts: UInt64? = nil
    var carrier_connections: UInt64? = nil
    var connected_at: String? = nil
    var disconnected_at: String? = nil
    var control_outstanding_bytes: Int? = nil
    var control_queue_bytes: Int? = nil
}
struct ResourceMetric: Decodable {
    var capability_revision: Int?
    var credit_accounting: String?
    var session_tx_unconsumed_bytes: Int?
    var session_tx_growth_bytes: Int?
    var closing_streams: Int?
    var occupied_stream_slots: Int?
    var receive_page_count: Int?
    var idle_actual_data_bytes: Int?
    var stream_window_entitlement_bytes: UInt64?
    var bootstrap_credit_bytes: Int?
    var bootstrap_credit_limit_bytes: Int?
    var growth_credit_bytes: Int?
    var growth_credit_limit_bytes: Int?
    var data_pending_frames: Int?
    var data_pending_frame_limit: Int?
    var data_pending_bytes: Int?
    var ready_data_bytes: Int?
    var queue_admission_limit_bytes: Int?
    var queue_admission_waiters: Int?
    var control_pending_frames: Int?
    var control_pending_frame_limit: Int?
    var control_pending_bytes: Int?
    var window_blocked_writers: Int?
    var open_receive_credit_waits: UInt64?
    var opened_streams: UInt64?
    var closed_streams: UInt64?
    var local_connections: Int?
    var lifecycle_opening: Int?
    var lifecycle_open_bidirectional: Int?
    var lifecycle_half_closed: Int?
    var lifecycle_wait_local_final_ack: Int?
    var lifecycle_wait_peer_final: Int?
    var lifecycle_both_final_wait_close: Int?
    var lifecycle_wait_final_consumed: Int?
    var lifecycle_closing_other: Int?
    var data_idle_over_30s: Int?
    var data_idle_over_1m: Int?
    var data_idle_over_5m: Int?
    var data_idle_over_10m: Int?
    var oldest_stream_age_seconds: Int?
    var oldest_data_idle_seconds: Int?
    var idle_streams: Int?
    var small_streams: Int?
    var bulk_streams: Int?
    var idle_irrevocable_growth_bytes: Int?

    var active_streams: Int
    var stream_limit: Int
    var pending_frames: Int
    var pending_frame_limit: Int
    var pending_bytes: Int
    var pending_byte_limit: Int
    var receive_credit_bytes: Int
    var receive_credit_limit_bytes: Int
    var receive_allocated_bytes: Int
    var receive_allocated_limit_bytes: Int
    var admission_reserve_bytes: Int
    var waiting_opens: Int
    var waits: [String: UInt64]
    var rejections: [String: UInt64]
    var first_limit_at: String?
    var last_limit_at: String?
    var last_reason: String?
}
struct TransportEventMetric: Decodable {
    var sequence: UInt64
    var at: String
    var kind: String
    var reason: String?
    var path: Int?
    var stream: UInt64?
}
struct LifecycleMetric: Decodable {
    var session_tag: String
    var created_at: String
    var closed: Bool
    var closed_at: String?
    var close_reason: String?
    var event_sequence: UInt64
    var events: [TransportEventMetric]?
}
// What the engine reports for one local entry.
struct EntryStatus: Decodable {
    var route: String
    var name: String
    var listen_port: Int
    var connections: Int
    var udp_flows: Int?
    var sent: Int64
    var received: Int64
    var opened: UInt64
    var failed: UInt64?
    var last_error: String?
}
struct EngineEvent: Decodable {
    var entries: [EntryStatus]?
    var retry_after_seconds: Int?
    var retry_attempt: Int?
    var configured_scheduler_mode: String?
    var effective_scheduler_mode: String?
    var mode_switches: UInt64?
    var last_mode_reason: String?
    var kind: String
    var message: String?
    var paths: Int?
    var connections: Int?
    var sent: Int64?
    var received: Int64?
    var mode: String?
    var path_stats: [PathMetric]?
    var reorder_bytes: Int?
    var reorder_peak: Int?
    var pending_bytes: Int?
    var retransmits: UInt64?
    var dropped: UInt64?
    var window_waits: UInt64?
    var receive_credit_bytes: Int?
    var receive_allocated_bytes: Int?
    var max_stream_window_target: Int?
    var stream_allowance_bytes: Int?
    var session_refill_target_bytes: Int?
    var receive_pressure_percent: Int?
    var credit_rtt_ms: Double?
    var credit_base_rtt_ms: Double?
    var active_demand_streams: Int?
    var active_bulk_streams: Int?
    var resource_reason: String?
    var resources: ResourceMetric?
    var lifecycle: LifecycleMetric?
}

// What the engine reads and what a configuration file holds. The engine is the
// authority on whether it is valid.
struct TunnelConfig: Codable, Equatable {
    struct Relay: Codable, Equatable {
        var host: String
        var port: Int
        var download_mbps: Double?
        var upload_mbps: Double?
    }
    struct Tunnel: Codable, Equatable {
        var transport_key: String
        var scheduler_mode: String?
        var relays: [Relay]
    }
    // One local port and the address the tunnel exit connects to.
    struct Entry: Codable, Equatable, Identifiable {
        var route: String?
        var name: String?
        var listen_port: Int
        var address: String
        var id: String { route ?? "local-\(listen_port)" }
        var target: (host: String, port: String)? {
            guard let colon = address.lastIndex(of: ":") else { return nil }
            return (address[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "[]")), String(address[address.index(after: colon)...]))
        }
        var label: String { (name ?? "").isEmpty ? address : name! }
        static func newRoute() -> String { "local-" + UUID().uuidString.prefix(8).lowercased() }
    }
    var schema_version = 4
    var kind = "tunnel"
    var tunnel: Tunnel
    var local: [Entry]

    // Also counts the landings that only the exit knows by name. They have no
    // address, so they cannot be used here.
    static func parse(_ data: Data) throws -> (config: TunnelConfig, named: Int) {
        struct Named: Decodable { var route: String? }
        struct Landings: Decodable { var entries: [Named]? }
        struct File: Decodable { var schema_version: Int?; var kind: String?; var tunnel: Tunnel?; var local: [Entry]?; var landings: Landings? }
        guard data.count <= 256 * 1024, (try? JSONSerialization.jsonObject(with: data)) != nil else { throw ProfileError("配置不是有效的 JSON") }
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.schema_version == 4, file.kind == "tunnel" else { throw ProfileError("这不是隧道配置文件") }
        guard let tunnel = file.tunnel else { throw ProfileError("隧道配置内容不完整") }
        return (TunnelConfig(tunnel: tunnel, local: file.local ?? []), file.landings?.entries?.count ?? 0)
    }

    // One line, because the engine reads a stream of documents.
    func engineInput(disabled: Set<String> = []) throws -> Data {
        var copy = self
        copy.local.removeAll { disabled.contains($0.id) }
        return try JSONEncoder().encode(copy) + Data([10])
    }
}
