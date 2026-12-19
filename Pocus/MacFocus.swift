#if os(macOS)
import Foundation
import Combine

@MainActor
final class MacFocus: ObservableObject {
    struct Shortcuts: Codable, Equatable {
        let start: String
        let end: String
    }

    @Published private(set) var shortcuts: Shortcuts?
    @Published private(set) var problem: String?

    private let defaults: UserDefaults
    private let run: (String) async throws -> Void
    private var active: Shortcuts?
    private var started = false
    private var runningFocus = false
    private var quitting = false
    private var task: Task<Void, Never>?

    init(defaults: UserDefaults = .standard,
         run: @escaping (String) async throws -> Void = FocusShortcuts.run) {
        self.defaults = defaults
        self.run = run
        shortcuts = Self.load("PocusMacFocusShortcuts", from: defaults)
        active = Self.load("PocusMacFocusCleanup", from: defaults)
    }

    func configure(_ shortcuts: Shortcuts?) {
        self.shortcuts = shortcuts
        save(shortcuts, key: "PocusMacFocusShortcuts")
        retry()
    }

    func update(timer: TimerState, at now: Date) {
        let focus = timer.phase == .focus && timer.deadline.map { $0 > now } == true
        guard focus != runningFocus || (active != nil && !focus && task == nil && problem == nil) else { return }
        runningFocus = focus
        retry()
    }

    func retry() {
        problem = nil
        schedule()
    }

    func prepareToQuit() -> Task<Void, Never>? {
        quitting = true
        guard active != nil || task != nil else { return nil }
        retry()
        return task
    }

    private var desired: Shortcuts? { runningFocus && !quitting ? shortcuts : nil }

    private func schedule() {
        guard task == nil, active != desired || (active != nil && !started) else { return }
        task = Task { [weak self] in await self?.reconcile() }
    }

    private func reconcile() async {
        defer { task = nil }
        while true {
            let target = desired
            if let active, active != target {
                do {
                    try await run(active.end)
                    self.active = nil
                    started = false
                    save(nil, key: "PocusMacFocusCleanup")
                } catch {
                    if target != desired { continue }
                    problem = "Couldn’t run “\(active.end)”. Check the shortcut in Shortcuts, then retry."
                    return
                }
            } else if let target, !started {
                // Keep the end shortcut available if Pocus quits before the start command returns.
                active = target
                save(target, key: "PocusMacFocusCleanup")
                do {
                    try await run(target.start)
                    started = true
                } catch {
                    if target != desired { continue }
                    problem = "Couldn’t run “\(target.start)”. Check the shortcut in Shortcuts, then retry."
                    return
                }
            } else {
                return
            }
        }
    }

    private static func load(_ key: String, from defaults: UserDefaults) -> Shortcuts? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Shortcuts.self, from: data)
    }

    private func save(_ shortcuts: Shortcuts?, key: String) {
        defaults.set(shortcuts.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

enum FocusShortcuts {
    static func list() async throws -> [String] {
        let output = try await execute(["list"], captureOutput: true)
        let names = output.split(whereSeparator: \.isNewline).map(String.init)
        let groups = Dictionary(grouping: names, by: \.localizedLowercase)
        return groups.values.filter { $0.count == 1 }.compactMap(\.first)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func run(_ name: String) async throws {
        _ = try await execute(["run", "--", name], captureOutput: false)
    }

    private static func execute(_ arguments: [String], captureOutput: Bool) async throws -> String {
        try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/shortcuts")
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice

            let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let output = directory.appending(path: "output")
            let handle: FileHandle
            if captureOutput {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                try Data().write(to: output)
                handle = try FileHandle(forWritingTo: output)
            } else {
                handle = .nullDevice
            }
            defer { if captureOutput { try? handle.close() } }
            process.standardOutput = handle
            try process.run()
            let clock = ContinuousClock()
            let timeout = clock.now.advanced(by: .seconds(6))
            while process.isRunning {
                guard clock.now < timeout else {
                    process.terminate()
                    throw Failure.timedOut
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            guard process.terminationStatus == 0 else { throw Failure.failed }
            return captureOutput ? try String(contentsOf: output, encoding: .utf8) : ""
        }.value
    }

    private enum Failure: Error { case timedOut, failed }
}
#endif
