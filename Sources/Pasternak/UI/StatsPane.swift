import Charts
import PasternakCore
import SwiftUI

/// Settings › Stats: copies and pastes per day, top apps and flows, collection and retention options.
struct StatsPane: View {
    let recorder: StatsRecorder?
    @AppStorage(Prefs.collectStats) private var collect = true
    @AppStorage(Prefs.statsKeepDays) private var keepDays = 365
    @State private var confirmReset = false
    @AppStorage("statsPeriod") private var period = 30

    private var summary: UsageSummary? { recorder?.summary(days: period) }
    /// Bars per day for a month, per week for a quarter, per month for a year.
    private var barUnit: Calendar.Component { period <= 30 ? .day : period <= 90 ? .weekOfYear : .month }

    var body: some View {
        Section {
            Toggle("Collect usage statistics", isOn: $collect)
            Picker("Keep statistics for", selection: $keepDays) {
                Text("30 days").tag(30)
                Text("90 days").tag(90)
                Text("1 year").tag(365)
                Text("Forever").tag(0)
            }
            .disabled(!collect)
            Text("Counts only: how many times you copy and paste, in which apps. Never what. Stored encrypted on this Mac; AI agents can read it over MCP while collection is on. Pastes are seen with Accessibility access; ignored apps are left out.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if let summary {
            Section {
                Picker("Period", selection: $period) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                .pickerStyle(.segmented)
                chart(summary)
                LabeledContent("Today", value: totals(summary.days.last))
                LabeledContent("Daily average", value: average(summary))
            }
            Section("Most used") {
                top("Copied from", summary.topSources)
                top("Pasted into", summary.topTargets)
                top("From → to", summary.topFlows)
            }
            Section {
                Button("Reset Statistics…", role: .destructive) { confirmReset = true }
                    .confirmationDialog("Delete all usage statistics?", isPresented: $confirmReset) {
                        Button("Delete", role: .destructive) { recorder?.reset() }
                    }
            }
        }
    }

    private func chart(_ summary: UsageSummary) -> some View {
        Chart {
            ForEach(summary.days, id: \.date) { day in
                BarMark(x: .value("Day", date(day.date), unit: barUnit), y: .value("Count", day.copies))
                    .foregroundStyle(by: .value("Kind", "Copies"))
                    .position(by: .value("Kind", "Copies"))
                BarMark(x: .value("Day", date(day.date), unit: barUnit), y: .value("Count", day.pastes))
                    .foregroundStyle(by: .value("Kind", "Pastes"))
                    .position(by: .value("Kind", "Pastes"))
            }
        }
        .chartXAxis {
            if period > 90 {
                AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated)) }
            } else {
                AxisMarks(values: .stride(by: .day, count: period > 30 ? 14 : period > 7 ? 7 : 1)) { AxisValueLabel(format: .dateTime.day().month()) }
            }
        }
        .frame(height: 140)
    }

    @ViewBuilder private func top(_ title: String, _ counts: [UsageSummary.Count]) -> some View {
        LabeledContent(title) {
            if counts.isEmpty {
                Text("—").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    ForEach(counts, id: \.name) { Text("\($0.name)  \($0.count)").monospacedDigit() }
                }
            }
        }
    }

    private func totals(_ day: UsageSummary.DayTotal?) -> String {
        "\(day?.copies ?? 0) copies · \(day?.pastes ?? 0) pastes"
    }

    private func average(_ summary: UsageSummary) -> String {
        let n = Double(max(summary.days.count, 1))
        let copies = Double(summary.days.map(\.copies).reduce(0, +)) / n
        let pastes = Double(summary.days.map(\.pastes).reduce(0, +)) / n
        return "\(copies.formatted(.number.precision(.fractionLength(0...1)))) copies · "
            + "\(pastes.formatted(.number.precision(.fractionLength(0...1)))) pastes"
    }

    /// "yyyy-MM-dd" → local midnight of that day.
    private func date(_ key: String) -> Date {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) ?? Date()
    }
}
