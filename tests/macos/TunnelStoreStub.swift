import Foundation

// Replaces TunnelStore.swift in the test build: the real Keychain is not touched.
enum TunnelStore {
    private static var stored: TunnelConfig.Tunnel?
    static func load() throws -> TunnelConfig.Tunnel? { stored }
    static func save(_ tunnel: TunnelConfig.Tunnel) throws { stored = tunnel }
    static func delete() throws { stored = nil }
}
