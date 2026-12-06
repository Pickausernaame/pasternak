import Foundation

/// Daily counts of copies (by source app), pastes (by target app) and flows "source → target".
/// Counts only: no contents and no times within the day.
public struct UsageStats: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable {
        public var copies: [String: Int] = [:]
        public var pastes: [String: Int] = [:]
        public var flows: [String: Int] = [:]
    }

    /// Keyed by local date, "yyyy-MM-dd".
    public var days: [String: Day] = [:]

    public init() {}

    public mutating func recordCopy(from app: String, at date: Date = Date(), calendar: Calendar = .current) {
        days[Self.key(date, calendar), default: Day()].copies[app, default: 0] += 1
    }

    /// `source` is where what's on the clipboard came from; nil when unknown (no flow is counted).
    public mutating func recordPaste(from source: String?, to app: String, at date: Date = Date(),
                                     calendar: Calendar = .current) {
        let key = Self.key(date, calendar)
        days[key, default: Day()].pastes[app, default: 0] += 1
        if let source { days[key]!.flows["\(source) → \(app)", default: 0] += 1 }
    }

    /// Keeps the last `keepingDays` days including today; nil keeps everything.
    public mutating func prune(keepingDays: Int?, now: Date = Date(), calendar: Calendar = .current) {
        guard let keepingDays, let first = calendar.date(byAdding: .day, value: -(keepingDays - 1), to: now) else { return }
        let oldest = Self.key(first, calendar)
        days = days.filter { $0.key >= oldest }
    }

    public func summary(days count: Int, now: Date = Date(), calendar: Calendar = .current) -> UsageSummary {
        let keys = (0..<max(1, count)).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: now).map { Self.key($0, calendar) }
        }
        let picked = keys.map { days[$0] ?? Day() }
        func top(_ path: KeyPath<Day, [String: Int]>) -> [UsageSummary.Count] {
            picked.reduce(into: [String: Int]()) { total, day in total.merge(day[keyPath: path], uniquingKeysWith: +) }
                .map { UsageSummary.Count(name: $0.key, count: $0.value) }
                .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
                .prefix(5).map { $0 }
        }
        return UsageSummary(
            days: zip(keys, picked).map { .init(date: $0, copies: $1.copies.values.reduce(0, +),
                                                pastes: $1.pastes.values.reduce(0, +)) },
            topSources: top(\.copies), topTargets: top(\.pastes), topFlows: top(\.flows))
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

public struct UsageSummary: Codable, Equatable, Sendable {
    public struct DayTotal: Codable, Equatable, Sendable {
        public var date: String
        public var copies: Int
        public var pastes: Int
    }
    public struct Count: Codable, Equatable, Sendable {
        public var name: String
        public var count: Int
        public init(name: String, count: Int) { self.name = name; self.count = count }
    }
    /// Oldest first; days without activity are included with zeros.
    public var days: [DayTotal]
    public var topSources: [Count]
    public var topTargets: [Count]
    public var topFlows: [Count]

    enum CodingKeys: String, CodingKey {
        case days, topSources = "top_sources", topTargets = "top_targets", topFlows = "top_flows"
    }
}

/// `stats.sealed`: the statistics, AES-GCM sealed with the history key.
public final class StatsPersistence: Sendable {
    private let url: URL
    private let keys: KeyProvider

    public init(directory: URL, keys: KeyProvider) {
        url = directory.appendingPathComponent("stats.sealed")
        self.keys = keys
    }

    /// Empty statistics when there is no file or it can't be read.
    public func load() -> UsageStats {
        guard let data = try? Data(contentsOf: url), let json = try? Sealing.open(data, with: keys),
              let stats = try? JSONDecoder().decode(UsageStats.self, from: json) else { return UsageStats() }
        return stats
    }

    public func save(_ stats: UsageStats) throws {
        try Sealing.writeAtomically(try Sealing.seal(try JSONEncoder().encode(stats), with: keys), to: url)
    }
}
