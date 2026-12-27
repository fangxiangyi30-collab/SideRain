import Foundation

struct Record: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var start: Date
    var end: Date
    var removed: Date?
    var previous: [Date] = []
    var icon: Data?
    var first: Date { previous.first ?? start }
    func remaining(_ date: Date) -> Double { end.timeIntervalSince(date) }
    func fraction(_ date: Date) -> Double {
        min(1, max(0, remaining(date) / max(1, end.timeIntervalSince(start))))
    }
    func level(_ date: Date) -> Int {
        let t = remaining(date)
        return t <= 0 ? 0 : t < 86400 ? 1 : t < 172800 ? 2 : 3
    }
    func counted(on day: Date) -> Bool {
        let c = Calendar.current
        let next = c.date(byAdding: .day, value: 1, to: c.startOfDay(for: day))!
        return first < next && (removed.map { $0 >= next } ?? true)
    }
    mutating func renew(_ time: Date) {
        previous.append(start)
        end = time.addingTimeInterval(end.timeIntervalSince(start))
        start = time
    }
}

struct Shared: Codable {
    let item: Record?
    let pinned: Bool
    init(_ records: [Record], preference: String) {
        let active = records.filter { $0.removed == nil }
        let choice = active.first { $0.id.uuidString == preference }
        item = choice ?? active.min { $0.end < $1.end }
        pinned = choice != nil
    }
    #if os(iOS)
    static var location: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:"group.app.siderain.personal")?.appendingPathComponent("widget.json")
    }
    #endif
}
