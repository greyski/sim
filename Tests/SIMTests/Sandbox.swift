import AppKit
import Foundation
import Testing
@testable import SIM

/// The parent of every suite. Its trait sets up the sandbox before any test runs, so
/// declare new suites inside `extension Sandboxed { ... }`.
@Suite(.sandboxed) enum Sandboxed {}

extension Sandboxed {
    /// Tests that create or order front real windows, or change shared state the
    /// snapshots show (like which buddies are online), run one at a time.
    @Suite(.serialized) enum Windows {}
}

/// Prepares the sandbox around a suite.
struct SandboxTrait: SuiteTrait, TestScoping {
    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        Sandbox.prepare()
        try await function()
    }
}

extension Trait where Self == SandboxTrait {
    static var sandboxed: Self { Self() }
}

/// Points the app at a throwaway folder of fixture chats so tests never touch real data.
enum Sandbox {
    /// Fixture buddies: session id, group, screen name, tint, title.
    static let buddies: [(id: String, group: String, name: String, tint: String, title: String)] = [
        ("00000000-0000-0000-0000-000000000001", "Coding", "SwiftKid2000", "indigo", "SwiftUI best practices"),
        ("00000000-0000-0000-0000-000000000002", "Coding", "ScriptGoblin", "forest", "Fix the build script"),
        ("00000000-0000-0000-0000-000000000003", "Home", "PackLeader77", "rust", "Three small dogs"),
        ("00000000-0000-0000-0000-000000000004", "Home", "GardenGnome42", "olive", "Tomato planting schedule"),
        ("00000000-0000-0000-0000-000000000005", "Money", "TaxMan4Life", "plum", "Quarterly tax forms"),
    ]

    private static let ready: Void = {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("sim-tests-\(UUID().uuidString)", isDirectory: true)
        setenv("SIM_SANDBOX", root.path, 1)
        guard Paths.sandbox == root, Paths.defaults != .standard else { fatalError("SIM_SANDBOX not applied; refusing to run against real data") }
        write(root)
    }()

    static func prepare() { _ = ready }

    private static func write(_ root: URL) {
        let fm = FileManager.default
        let projects = ClaudeBackend.home.appendingPathComponent("projects/-fixture", isDirectory: true)
        try! fm.createDirectory(at: projects, withIntermediateDirectories: true)
        try! fm.createDirectory(at: ClaudeBackend.home.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for (i, b) in buddies.enumerated() {
            let lines = [
                #"{"type":"user","cwd":"/tmp","message":{"role":"user","content":"Hello"}}"#,
                #"{"type":"ai-title","aiTitle":"\#(b.title)"}"#,
            ]
            let url = projects.appendingPathComponent("\(b.id).jsonl")
            try! (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            try! fm.setAttributes([.modificationDate: base.addingTimeInterval(Double(-i * 60))], ofItemAtPath: url.path)
        }
        func json(_ v: Any, _ name: String) {
            try! JSONSerialization.data(withJSONObject: v, options: [.sortedKeys])
                .write(to: Paths.appSupport.appendingPathComponent(name))
        }
        json(["groups": ["Coding", "Home", "Money"],
              "assign": Dictionary(uniqueKeysWithValues: buddies.map { ($0.id, $0.group) }),
              "manual": buddies.map(\.id)], "groups.json")
        json(Dictionary(uniqueKeysWithValues: buddies.map { ($0.id, $0.name) }), "screennames.json")
        json(["bySession": Dictionary(uniqueKeysWithValues: buddies.map { ($0.id, $0.tint) }), "recent": []], "tints.json")
        // Fixtures keep the robot, so icon fitting never changes the snapshots.
        json(Dictionary(uniqueKeysWithValues: buddies.map { ($0.id, "robot") }), "buddyicons-auto.json")
    }
}
