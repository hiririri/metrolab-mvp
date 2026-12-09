import Foundation

struct RideEntry: Codable, Identifiable {
    let ride: Ride
    var selectedIndex: Int?
    var userConfirmed: Bool
    var id: UUID { ride.id }
}

extension RideEntry {
    init(inferred ride: Ride, automatic: Bool) {
        self.init(ride: ride, selectedIndex: automatic && ride.confirmed && !ride.candidates.isEmpty ? 0 : nil,
                  userConfirmed: false)
    }
}

/// Owned by the recorder, which serializes capture and user edits on the main queue.
final class RideLedger {
    private let url: URL
    private(set) var entries: [RideEntry]

    init(url: URL) throws {
        self.url = url
        do {
            entries = try JSONDecoder().decode([RideEntry].self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            entries = []
        }
    }

    func upsert(_ entry: RideEntry) throws {
        var next = entries
        if let index = next.firstIndex(where: { $0.id == entry.id }) {
            next[index] = entry
        } else {
            next.append(entry)
        }
        try save(next)
    }

    func delete(id: UUID) throws {
        try save(entries.filter { $0.id != id })
    }

    private func save(_ next: [RideEntry]) throws {
        try JSONEncoder().encode(next).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        entries = next
    }
}
