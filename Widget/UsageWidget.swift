import SwiftUI
import WidgetKit

struct UsageEntry: TimelineEntry {
    let date: Date
    let snapshot: UsageSnapshot?
}

struct UsageProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(UsageEntry(date: Date(), snapshot: UsageStore.load() ?? (context.isPreview ? .placeholder : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let now = Date()
        let snapshot = UsageStore.load()
        let refresh = now.addingTimeInterval(5 * 60)
        var dates = [now]
        // Redraw at each reset that falls before the next refresh, so the bar drops to 0 on time.
        for reset in [snapshot?.fiveHour?.resetsAt, snapshot?.sevenDay?.resetsAt].compactMap({ $0 })
        where reset > now && reset < refresh {
            dates.append(reset)
        }
        let entries = dates.sorted().map { UsageEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

struct UsageRow: View {
    let title: String
    let window: UsageWindow?
    let now: Date
    let longReset: Bool

    private var percent: Double { window?.percent(at: now) ?? 0 }

    private var tint: Color {
        switch percent {
        case ..<50: return .green
        case ..<75: return .yellow
        default: return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(window == nil ? "–" : "\(Int(percent.rounded()))%")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
            }
            ProgressView(value: percent, total: 100)
                .progressViewStyle(.linear)
                .tint(tint)
            resetLabel
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private var resetLabel: some View {
        if let window, let reset = window.resetsAt {
            if window.hasReset(at: now) {
                Text("초기화됨")
            } else if longReset {
                Text("\(reset, format: .dateTime.month().day().weekday().hour().minute()) 초기화")
            } else {
                HStack(spacing: 2) {
                    Text(reset, style: .relative)
                    Text("뒤 초기화")
                }
            }
        } else {
            Text(" ")
        }
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                content(snapshot)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "hourglass")
                        .font(.title2)
                    Text("Claude Code를 한 번 사용하면 표시됩니다")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder private func content(_ snapshot: UsageSnapshot) -> some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
            HStack {
                Text("Claude 사용량")
                    .font(.caption.weight(.semibold))
                Spacer()
                if family != .systemSmall, let updated = snapshot.updatedAt {
                    Text("\(updated, format: .dateTime.hour().minute()) 기준")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            if family == .systemSmall {
                UsageRow(title: "5시간", window: snapshot.fiveHour, now: entry.date, longReset: false)
                UsageRow(title: "주간", window: snapshot.sevenDay, now: entry.date, longReset: true)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    UsageRow(title: "5시간 한도", window: snapshot.fiveHour, now: entry.date, longReset: false)
                    UsageRow(title: "주간 한도", window: snapshot.sevenDay, now: entry.date, longReset: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

@main
struct ClaudeUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClaudeUsageWidget", provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Claude 사용량")
        .description("5시간·주간 한도 사용률과 초기화 시각을 보여 줍니다.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
