import CloudKit
import Foundation

/// Where the version of the tabs that all devices share is kept.
@MainActor
protocol TabStore: AnyObject {
    /// Everything that changed since the last call, or everything there is on the first.
    func fetch() async throws -> TabNews
    /// Refuses tabs that someone else changed since they were last fetched, and returns those.
    func save(_ tabs: [SyncedTab], deleting: [String]) async throws -> (stored: [SyncedTab], conflicts: [SyncedTab])
    /// Makes the next fetch start over.
    func reset()
}

struct TabNews {
    var tabs: [SyncedTab] = []
    var deleted: [String] = []
    var isComplete = false
}

/// The person's private iCloud storage, which only their own devices can read.
@MainActor
final class CloudStore: TabStore {
    struct NoAccount: Error {}

    private static let type = "Tab", field = "data", prefix = "tab-"

    private let container: CKContainer
    private var database: CKDatabase { container.privateCloudDatabase }
    private let zone = CKRecordZone(zoneName: "Tabs")
    private var token: CKServerChangeToken?
    /// The last version seen of each, which saving has to build on.
    private var records: [String: CKRecord] = [:]

    /// Nil in builds not signed for iCloud, where even asking for it crashes.
    init?() {
        let name = Bundle.main.object(forInfoDictionaryKey: "CloudContainer") as? String ?? ""
        guard !name.isEmpty else { return nil }
        container = CKContainer(identifier: name)
    }

    func reset() {
        token = nil
        records = [:]
    }

    func fetch() async throws -> TabNews {
        if token == nil, try await container.accountStatus() != .available { throw NoAccount() }
        var news = TabNews(isComplete: token == nil)
        var latest = token
        do {
            var hasMore = true
            while hasMore {
                let page = try await database.recordZoneChanges(inZoneWith: zone.zoneID, since: latest)
                for case .success(let change) in page.modificationResultsByID.values {
                    if let tab = read(change.record) { news.tabs.append(tab) }
                }
                for deletion in page.deletions {
                    guard let id = Self.video(deletion.recordID) else { continue }
                    records[id] = nil
                    news.deleted.append(id)
                }
                latest = page.changeToken
                hasMore = page.moreComing
            }
        } catch {
            switch Self.codes(error) {
            case let codes where !codes.isDisjoint(with: [.zoneNotFound, .userDeletedZone]):
                reset()
                _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
                return TabNews(isComplete: true)
            case let codes where codes.contains(.changeTokenExpired) && token != nil:
                reset()
                return try await fetch()
            default: throw error
            }
        }
        token = latest
        return news
    }

    func save(_ tabs: [SyncedTab], deleting: [String]) async throws -> (stored: [SyncedTab], conflicts: [SyncedTab]) {
        var stored: [SyncedTab] = [], conflicts: [SyncedTab] = []
        var problem: Error?
        // iCloud takes at most 400 changes at a time.
        for start in stride(from: 0, to: max(tabs.count, 1), by: 200) {
            let batch = Array(tabs[start..<min(start + 200, tabs.count)])
            let deletions = start == 0 ? deleting.prefix(200).map(recordID) : []
            if batch.isEmpty, deletions.isEmpty { continue }
            let byRecord = Dictionary(uniqueKeysWithValues: batch.map { (recordID($0.id), $0) })
            let changes: [CKRecord] = try batch.map { tab in
                let record = records[tab.id]?.copy() as? CKRecord
                    ?? CKRecord(recordType: Self.type, recordID: recordID(tab.id))
                record[Self.field] = try JSONEncoder().encode(tab)
                return record
            }
            let reply = try await database.modifyRecords(
                saving: changes, deleting: deletions, savePolicy: .ifServerRecordUnchanged, atomically: false)
            for (id, result) in reply.saveResults {
                guard let tab = byRecord[id] else { continue }
                switch result {
                case .success(let record):
                    records[tab.id] = record
                    stored.append(tab)
                case .failure(let error as CKError) where error.code == .serverRecordChanged:
                    if let record = error.serverRecord, let theirs = read(record) { conflicts.append(theirs) }
                case .failure(let error as CKError) where error.code == .unknownItem:
                    records[tab.id] = nil // Deleted since. The next try adds it anew.
                case .failure(let error): problem = error
                }
            }
        }
        for id in deleting { records[id] = nil }
        if stored.isEmpty, conflicts.isEmpty, let problem = problem { throw problem }
        return (stored, conflicts)
    }

    private func read(_ record: CKRecord) -> SyncedTab? {
        guard let id = Self.video(record.recordID), let data = record[Self.field] as? Data,
              let tab = try? JSONDecoder().decode(SyncedTab.self, from: data), tab.id == id else { return nil }
        records[id] = record
        return tab
    }

    private func recordID(_ video: String) -> CKRecord.ID {
        CKRecord.ID(recordName: Self.prefix + video.hex, zoneID: zone.zoneID)
    }

    private static func video(_ id: CKRecord.ID) -> String? {
        id.recordName.hasPrefix(prefix) ? String(hex: id.recordName.dropFirst(prefix.count)) : nil
    }

    /// Errors about one zone can come wrapped in one about the whole request.
    private static func codes(_ error: Error) -> Set<CKError.Code> {
        guard let error = error as? CKError else { return [] }
        let inner = (error.partialErrorsByItemID ?? [:]).values.compactMap { ($0 as? CKError)?.code }
        return Set(inner + [error.code])
    }
}

private extension String {
    /// Video IDs differ by case and can start with characters that iCloud does not allow in names.
    var hex: String { utf8.map { String(format: "%02x", $0) }.joined() }

    init?(hex: Substring) {
        let digits = Array(hex)
        guard digits.count % 2 == 0 else { return nil }
        let bytes = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
        guard bytes.count * 2 == digits.count else { return nil }
        self.init(bytes: bytes, encoding: .utf8)
    }
}

#if DEBUG
/// Stands in for iCloud in tests, which can then act as another device.
@MainActor
final class FolderStore: TabStore {
    private let folder: URL
    private var seen: [String: Data] = [:]
    private var hasFetched = false

    init(_ path: String) {
        folder = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }

    func reset() { (seen, hasFetched) = ([:], false) }

    func fetch() async throws -> TabNews {
        var news = TabNews(isComplete: !hasFetched)
        hasFetched = true
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let tab = try? JSONDecoder().decode(SyncedTab.self, from: data), seen[tab.id] != data else { continue }
            seen[tab.id] = data
            news.tabs.append(tab)
        }
        return news
    }

    func save(_ tabs: [SyncedTab], deleting: [String]) async throws -> (stored: [SyncedTab], conflicts: [SyncedTab]) {
        var stored: [SyncedTab] = [], conflicts: [SyncedTab] = []
        for tab in tabs {
            if let data = try? Data(contentsOf: file(tab.id)), data != seen[tab.id] {
                seen[tab.id] = data
                conflicts.append(try JSONDecoder().decode(SyncedTab.self, from: data))
                continue
            }
            let data = try JSONEncoder().encode(tab)
            try data.write(to: file(tab.id), options: .atomic)
            seen[tab.id] = data
            stored.append(tab)
        }
        for id in deleting { try? FileManager.default.removeItem(at: file(id)) }
        return (stored, conflicts)
    }
}
#endif
