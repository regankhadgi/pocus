import CloudKit
import Foundation

@MainActor
protocol TimerStorage {
    func load() async throws -> TimerData
    func save(_ snapshot: TimerSnapshot, session: FocusSession?) async throws -> TimerData
}

@MainActor
final class LocalTimerStorage: TimerStorage {
    private let fileURL: URL
    private var data: TimerData?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func load() async throws -> TimerData {
        try read()
    }

    func save(_ snapshot: TimerSnapshot, session: FocusSession?) async throws -> TimerData {
        var next = try read()
        next.apply(snapshot, session: session)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: fileURL, options: .atomic)
        data = next
        return next
    }

    private func read() throws -> TimerData {
        if let data { return data }
        let loaded: TimerData
        do {
            loaded = try JSONDecoder().decode(TimerData.self, from: Data(contentsOf: fileURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            loaded = TimerData()
        }
        data = loaded
        return loaded
    }
}

@MainActor
final class CloudTimerStorage: TimerStorage {
    private let database: CKDatabase
    private let zoneID = CKRecordZone.ID(zoneName: "PocusTimer", ownerName: CKCurrentUserDefaultName)
    private var timerID: CKRecord.ID { CKRecord.ID(recordName: "shared-timer", zoneID: zoneID) }
    private var timerRecord: CKRecord?
    private var sessionRecords: [CKRecord.ID: FocusSession] = [:]
    private var token: CKServerChangeToken?

    init(containerIdentifier: String) {
        database = CKContainer(identifier: containerIdentifier).privateCloudDatabase
    }

    func load() async throws -> TimerData {
        do {
            try await fetchChanges()
        } catch let error as CKError {
            switch error.code {
            case .zoneNotFound, .userDeletedZone:
                clearCache()
                _ = try await database.save(CKRecordZone(zoneID: zoneID))
                try await fetchChanges()
            case .changeTokenExpired:
                clearCache()
                try await fetchChanges()
            case .notAuthenticated:
                clearCache()
                throw error
            default:
                throw error
            }
        }
        return try currentData()
    }

    func save(_ snapshot: TimerSnapshot, session: FocusSession?) async throws -> TimerData {
        // The fetched record carries the change tag used for CloudKit's compare-and-save.
        let timer = timerRecord?.copy() as? CKRecord ?? CKRecord(recordType: "TimerState", recordID: timerID)
        timer["payload"] = try JSONEncoder().encode(snapshot) as NSData
        var records = [timer]
        if let session {
            let record = CKRecord(recordType: "FocusSession",
                                  recordID: CKRecord.ID(recordName: session.id.uuidString, zoneID: zoneID))
            record["payload"] = try JSONEncoder().encode(session) as NSData
            records.append(record)
        }
        // Completing a focus session and advancing its timer must succeed together.
        let result = try await database.modifyRecords(saving: records, deleting: [],
                                                     savePolicy: .ifServerRecordUnchanged, atomically: true)
        let saved = try records.map { record in
            guard let result = result.saveResults[record.recordID] else {
                throw StorageError.incompleteSave
            }
            return try result.get()
        }
        timerRecord = saved[0]
        if let session, let record = saved.dropFirst().first {
            sessionRecords[record.recordID] = session
        }
        return try currentData()
    }

    private func clearCache() {
        token = nil
        timerRecord = nil
        sessionRecords.removeAll()
    }

    private func fetchChanges() async throws {
        var nextToken = token
        var nextTimer = timerRecord
        var nextSessions = sessionRecords
        var moreComing: Bool
        repeat {
            let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: nextToken,
                                                            desiredKeys: ["payload"], resultsLimit: nil)
            for (id, change) in page.modificationResultsByID {
                let record = try change.get().record
                if id == timerID {
                    _ = try decode(TimerSnapshot.self, from: record)
                    nextTimer = record
                } else if record.recordType == "FocusSession" {
                    nextSessions[id] = try decode(FocusSession.self, from: record)
                }
            }
            for deletion in page.deletions {
                if deletion.recordID == timerID { nextTimer = nil }
                nextSessions.removeValue(forKey: deletion.recordID)
            }
            nextToken = page.changeToken
            moreComing = page.moreComing
        } while moreComing

        token = nextToken
        timerRecord = nextTimer
        sessionRecords = nextSessions
    }

    private func currentData() throws -> TimerData {
        let snapshot = try timerRecord.map { try decode(TimerSnapshot.self, from: $0) } ?? TimerSnapshot()
        let history = sessionRecords.values.sorted { $0.finishedAt > $1.finishedAt }
        return TimerData(snapshot: snapshot, history: history)
    }

    private func decode<T: Decodable>(_ type: T.Type, from record: CKRecord) throws -> T {
        guard let payload = record["payload"] as? Data else { throw StorageError.missingPayload }
        return try JSONDecoder().decode(type, from: payload)
    }

    private enum StorageError: Error {
        case missingPayload
        case incompleteSave
    }
}
