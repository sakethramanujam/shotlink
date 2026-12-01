import Foundation

struct ShotRecord: Codable, Sendable {
    let id: String
    let createdAt: Date
    let width: Int
    let height: Int
    var url: String?
}

/// Stores flattened PNGs and share history on disk:
///   ~/Library/Application Support/ShotLink/shots/<id>.png
///   ~/Library/Application Support/ShotLink/history.json
actor ShotStore {
    nonisolated let directory: URL
    private let shotsDirectory: URL
    private let historyURL: URL
    private var records: [ShotRecord] = []
    private let maxRecords = 100

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        directory = base.appendingPathComponent("ShotLink", isDirectory: true)
        shotsDirectory = directory.appendingPathComponent("shots", isDirectory: true)
        historyURL = directory.appendingPathComponent("history.json")

        let fm = FileManager.default
        try? fm.createDirectory(at: shotsDirectory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: historyURL),
           let decoded = try? JSONDecoder().decode([ShotRecord].self, from: data) {
            records = decoded
        }
    }

    @discardableResult
    func save(png: Data, width: Int, height: Int) throws -> ShotRecord {
        let id = makeID()
        try png.write(to: shotsDirectory.appendingPathComponent("\(id).png"))
        let record = ShotRecord(id: id, createdAt: Date(), width: width, height: height)
        records.insert(record, at: 0)
        trim()
        try persist()
        return record
    }

    func attachURL(_ url: URL, to id: String) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].url = url.absoluteString
        try? persist()
    }

    func data(for id: String) -> Data? {
        guard isValidID(id) else { return nil }
        return try? Data(contentsOf: shotsDirectory.appendingPathComponent("\(id).png"))
    }

    func history(limit: Int = 50) -> [ShotRecord] {
        Array(records.prefix(limit))
    }

    // MARK: - Private

    private func trim() {
        while records.count > maxRecords {
            let removed = records.removeLast()
            try? FileManager.default.removeItem(at: shotsDirectory.appendingPathComponent("\(removed.id).png"))
        }
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(records)
        try data.write(to: historyURL, options: .atomic)
    }

    private func makeID() -> String {
        let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789") // no ambiguous chars
        while true {
            let id = String((0..<6).map { _ in alphabet.randomElement()! })
            if !FileManager.default.fileExists(atPath: shotsDirectory.appendingPathComponent("\(id).png").path) {
                return id
            }
        }
    }

    private func isValidID(_ id: String) -> Bool {
        id.count == 6 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}
