import CryptoKit
import Foundation
import Testing
@testable import PasternakCore

private var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Nicosia")!
    return c
}

private func day(_ d: Int, hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
}

struct UsageStatsTests {
    @Test func countsCopiesPastesAndFlowsPerDay() {
        var stats = UsageStats()
        stats.recordCopy(from: "Safari", at: day(5), calendar: calendar)
        stats.recordCopy(from: "Safari", at: day(6, hour: 9), calendar: calendar)
        stats.recordCopy(from: "Xcode", at: day(6), calendar: calendar)
        stats.recordPaste(from: "Safari", to: "Xcode", at: day(6), calendar: calendar)
        stats.recordPaste(from: "Safari", to: "Xcode", at: day(6, hour: 23), calendar: calendar)
        stats.recordPaste(from: nil, to: "Notes", at: day(6), calendar: calendar)

        let s = stats.summary(days: 3, now: day(6), calendar: calendar)
        #expect(s.days.map(\.date) == ["2026-12-04", "2026-12-05", "2026-12-06"])  // empty days included
        #expect(s.days.map(\.copies) == [0, 1, 2])
        #expect(s.days.map(\.pastes) == [0, 0, 3])
        #expect(s.topSources.first == .init(name: "Safari", count: 2))
        #expect(s.topTargets.first == .init(name: "Xcode", count: 2))
        #expect(s.topFlows == [.init(name: "Safari → Xcode", count: 2)])  // unknown source: no flow
    }

    @Test func dropsDaysPastRetention() {
        var stats = UsageStats()
        stats.recordCopy(from: "Safari", at: day(1), calendar: calendar)
        stats.recordCopy(from: "Safari", at: day(6), calendar: calendar)
        var forever = stats
        forever.prune(keepingDays: nil, now: day(6), calendar: calendar)
        #expect(forever.days.count == 2)
        stats.prune(keepingDays: 3, now: day(6), calendar: calendar)
        #expect(Array(stats.days.keys) == ["2026-12-06"])
    }

    @Test func savesSealed() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = StatsPersistence(directory: dir, keys: StaticKeyProvider(SymmetricKey(size: .bits256)))
        var stats = UsageStats()
        stats.recordCopy(from: "Safari", at: day(6), calendar: calendar)
        try file.save(stats)
        #expect(file.load() == stats)
        let raw = try Data(contentsOf: dir.appendingPathComponent("stats.sealed"))
        #expect(raw.range(of: Data("Safari".utf8)) == nil)
    }
}
