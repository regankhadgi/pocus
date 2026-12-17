import CloudKit
import SwiftUI

@MainActor
final class TimerController: ObservableObject {
    enum Connection: Equatable {
        case connecting
        case connected
        case unavailable(String)
    }

    @Published private(set) var data = TimerData() {
        didSet { updateFocusSound() }
    }
    @Published private(set) var focusSound = UserDefaults.standard.string(forKey: FocusSound.preferenceKey)
        .flatMap(FocusSound.init(rawValue:)) ?? .off
    @Published private(set) var connection = Connection.connecting
    @Published private(set) var isSaving = false
    @Published private(set) var commandError: String?

    let containerIdentifier: String?
    private let focusAudio = FocusSoundPlayer()
    private var storage: any TimerStorage
    private var refreshTask: Task<Void, Never>?
    private var accountGeneration = 0
    private var nextRequest = Date.distantPast

    convenience init() {
        let identifier = (Bundle.main.object(forInfoDictionaryKey: "PocusCloudContainer") as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
        self.init(containerIdentifier: identifier)
    }

    init(containerIdentifier: String?) {
        self.containerIdentifier = containerIdentifier
        if let containerIdentifier {
            storage = CloudTimerStorage(containerIdentifier: containerIdentifier)
        } else {
            let directory = URL.applicationSupportDirectory.appending(path: "Pocus", directoryHint: .isDirectory)
            storage = LocalTimerStorage(fileURL: directory.appending(path: "LocalTimer.json"))
        }
    }

    var canEdit: Bool { connection == .connected && !isSaving }

    func monitor() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: containerIdentifier == nil ? .milliseconds(350) : .seconds(3))
        }
    }

    func refresh() async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        guard !isSaving, Date.now >= nextRequest else { return }
        let generation = accountGeneration
        let activeStorage = storage
        let task = Task { await self.loadAndFinish(using: activeStorage, generation: generation) }
        refreshTask = task
        await task.value
        if accountGeneration == generation { refreshTask = nil }
    }

    func accountChanged() {
        guard let containerIdentifier else { return }
        accountGeneration += 1
        refreshTask?.cancel()
        refreshTask = nil
        storage = CloudTimerStorage(containerIdentifier: containerIdentifier)
        data = TimerData()
        connection = .connecting
        isSaving = false
        commandError = nil
        nextRequest = .distantPast
        Task { await refresh() }
    }

    func setFocusSound(_ sound: FocusSound) {
        guard focusSound != sound else { return }
        focusSound = sound
        UserDefaults.standard.set(sound.rawValue, forKey: FocusSound.preferenceKey)
        updateFocusSound()
    }

    private func updateFocusSound() {
        let timer = data.snapshot.timer
        focusAudio.update(sound: focusSound, until: timer.phase == .focus ? timer.deadline : nil)
    }

    func send(_ command: TimerCommand) {
        Task { await perform(command) }
    }

    @discardableResult
    func perform(_ command: TimerCommand) async -> Bool {
        await performEdit(.timer(command))
    }

    @discardableResult
    func clearHistory() async -> Bool {
        await performEdit(.clearHistory)
    }

    private enum Edit {
        case timer(TimerCommand)
        case clearHistory
    }

    private func performEdit(_ edit: Edit) async -> Bool {
        guard canEdit else { return false }
        isSaving = true
        commandError = nil
        let expected = data.snapshot
        let generation = accountGeneration
        defer { if accountGeneration == generation { isSaving = false } }
        await refreshTask?.value
        guard accountGeneration == generation, connection == .connected else { return false }
        guard expected == data.snapshot else {
            commandError = "The timer changed. Try again."
            return false
        }

        do {
            let saved: TimerData
            switch edit {
            case .timer(let command):
                var updated = expected
                command.apply(to: &updated, at: .now)
                guard updated != expected else { return true }
                saved = try await storage.save(updated, session: nil)
            case .clearHistory:
                saved = try await storage.clearHistory()
            }
            guard accountGeneration == generation else { return false }
            data = saved
            return true
        } catch {
            guard accountGeneration == generation else { return false }
            recordFailure(error)
            if Date.now >= nextRequest {
                await loadAndFinish(using: storage, generation: generation)
            }
            if accountGeneration == generation, connection == .connected {
                switch edit {
                case .timer:
                    commandError = "The timer was refreshed. Try again if your change didn’t apply."
                case .clearHistory:
                    commandError = "Focus history couldn’t be cleared. Try again."
                }
            }
            return false
        }
    }

    private func loadAndFinish(using storage: any TimerStorage, generation: Int) async {
        guard accountGeneration == generation, !Task.isCancelled else { return }
        do {
            let loaded = try await storage.load()
            guard accountGeneration == generation else { return }
            if data != loaded { data = loaded }
            var snapshot = loaded.snapshot
            let session = snapshot.timer.finishIfDue(at: .now)
            if snapshot != loaded.snapshot {
                let saved = try await storage.save(snapshot, session: session)
                guard accountGeneration == generation else { return }
                data = saved
            }
            setConnection(.connected)
        } catch {
            guard accountGeneration == generation else { return }
            recordFailure(error)
        }
    }

    private func recordFailure(_ error: Error) {
        guard containerIdentifier != nil else {
            setConnection(.unavailable("Local storage unavailable"))
            return
        }
        let cloudError = error as? CKError
        if let delay = cloudError?.retryAfterSeconds {
            nextRequest = .now.addingTimeInterval(delay)
        }
        if cloudError?.code == .notAuthenticated {
            if data != TimerData() { data = TimerData() }
            setConnection(.unavailable("Sign in to iCloud to sync"))
        } else {
            setConnection(.unavailable("iCloud reconnecting"))
        }
    }

    private func setConnection(_ value: Connection) {
        if connection != value { connection = value }
    }
}
