import ServiceManagement
import SwiftUI
import WidgetKit

final class UsageModel: ObservableObject {
    @Published var snapshot = UsageStore.load()
    @Published var now = Date()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var lastError: String?
    private var timer: Timer?
    private var fetchTimer: Timer?

    init() {
        if !UserDefaults.standard.bool(forKey: "didSetLoginItem") {
            UserDefaults.standard.set(true, forKey: "didSetLoginItem")
            setLaunchAtLogin(true)
        }
        NSLog("ClaudeUsage login item enabled: %d", SMAppService.mainApp.status == .enabled ? 1 : 0)
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.reload()
        }
        fetchTimer = Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { [weak self] _ in
            self?.fetch()
        }
        fetch()
    }

    /// Asks Anthropic for fresh numbers, then redraws the menu bar item and the desktop widget.
    func fetch() {
        Task { @MainActor in
            let failure = await UsageFetcher.refresh()
            self.lastError = failure?.message
            self.reload()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func reload() {
        snapshot = UsageStore.load()
        now = Date()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("login item change failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func percentText(_ window: UsageWindow?) -> String {
        window.map { "\(Int($0.percent(at: now).rounded()))%" } ?? "–"
    }

    var title: String {
        guard let snapshot else { return "Claude –" }
        return "5h \(percentText(snapshot.fiveHour)) · 주 \(percentText(snapshot.sevenDay))"
    }

    /// Claude's brand orange (#D97757).
    static let claudeOrange = NSColor(srgbRed: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255, alpha: 1)

    private static let nameAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.menuFont(ofSize: 0),
        .foregroundColor: NSColor.labelColor,
    ]

    /// Width of the name column, so the bars of every row start at the same place.
    var nameColumnWidth: CGFloat {
        let names = ["5시간", "주간"] + (snapshot?.scoped.map(\.name) ?? [])
        return names.map { ($0 as NSString).size(withAttributes: UsageModel.nameAttributes).width }.max() ?? 0
    }

    /// The name and a coloured bar for one row of the menu, drawn as one picture so the name comes first.
    func menuBar(_ name: String, _ window: UsageWindow?) -> NSImage {
        let percent = window?.percent(at: now) ?? 0
        let nameWidth = ceil(nameColumnWidth) + 10
        let barWidth: CGFloat = 180
        let size = NSSize(width: nameWidth + barWidth, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            let label = name as NSString
            let textHeight = label.size(withAttributes: UsageModel.nameAttributes).height
            label.draw(at: NSPoint(x: 0, y: (size.height - textHeight) / 2), withAttributes: UsageModel.nameAttributes)
            let track = NSRect(x: nameWidth, y: 3, width: barWidth, height: 12)
            NSColor.labelColor.withAlphaComponent(0.15).setFill()
            NSBezierPath(roundedRect: track, xRadius: 6, yRadius: 6).fill()
            if percent > 0 {
                UsageModel.claudeOrange.setFill()
                let fill = NSRect(x: track.minX, y: track.minY, width: max(12, track.width * percent / 100), height: 12)
                NSBezierPath(roundedRect: fill, xRadius: 6, yRadius: 6).fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    func rowText(_ window: UsageWindow?) -> String {
        "\(percentText(window))   \(resetText(window))"
    }

    func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }

    /// One wide bar for the menu bar: the 5-hour limit only.
    var barImage: NSImage {
        let percent = snapshot?.fiveHour?.percent(at: now)
        let size = NSSize(width: 100, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            let track = NSRect(x: 0, y: 4, width: 62, height: 10)
            NSColor.labelColor.withAlphaComponent(0.25).setFill()
            NSBezierPath(roundedRect: track, xRadius: 5, yRadius: 5).fill()
            if let percent, percent > 0 {
                let color: NSColor = percent < 50 ? .systemGreen : (percent < 75 ? .systemYellow : .systemRed)
                color.setFill()
                let fill = NSRect(x: track.minX, y: track.minY, width: max(10, track.width * percent / 100), height: track.height)
                NSBezierPath(roundedRect: fill, xRadius: 5, yRadius: 5).fill()
            }
            let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            let label = (percent.map { "\(Int($0.rounded()))%" } ?? "–") as NSString
            label.draw(at: NSPoint(x: 67, y: (18 - label.size(withAttributes: attrs).height) / 2), withAttributes: attrs)
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Opens Settings > Usage in the Claude desktop app, or on claude.ai when the app is not installed.
    func openUsageSettings() {
        let web = URL(string: "https://claude.ai/settings/usage")!
        let deepLink = URL(string: "claude://claude.ai/settings/usage")!
        guard NSWorkspace.shared.urlForApplication(toOpen: deepLink) != nil else {
            NSWorkspace.shared.open(web)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(deepLink, configuration: configuration) { _, error in
            if error != nil { NSWorkspace.shared.open(web) }
        }
    }

    func resetText(_ window: UsageWindow?) -> String {
        guard let window, let reset = window.resetsAt else { return "" }
        if window.hasReset(at: now) { return "초기화됨" }
        return "\(shortDate(reset)) / \(remainingText(until: reset))"
    }

    func remainingText(until reset: Date) -> String {
        let minutes = max(0, Int((reset.timeIntervalSince(now) / 60).rounded(.up)))
        let days = minutes / (24 * 60)
        let hours = minutes % (24 * 60) / 60
        let mins = minutes % 60
        if days > 0 { return "\(days)일 \(hours)시간" }
        if hours > 0 { return "\(hours)시간 \(mins)분" }
        return "\(mins)분"
    }
}

@main
struct ClaudeUsageApp: App {
    @StateObject private var model = UsageModel()

    /// One limit as a menu row. A button, so the menu draws it in full colour; pressing it opens the usage page.
    private func usageRow(_ name: String, _ window: UsageWindow?) -> some View {
        Button {
            model.openUsageSettings()
        } label: {
            Label {
                Text(model.rowText(window))
            } icon: {
                Image(nsImage: model.menuBar(name, window))
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            if let snapshot = model.snapshot {
                usageRow("5시간", snapshot.fiveHour)
                usageRow("주간", snapshot.sevenDay)
                ForEach(snapshot.scoped, id: \.name) { item in
                    usageRow(item.name, item.window)
                }
                if let updated = snapshot.updatedAt {
                    Text("\(model.shortDate(updated)) 기준")
                }
            } else {
                Text("아직 기록이 없습니다. Claude Code를 한 번 사용하면 채워집니다.")
            }
            if let error = model.lastError {
                Text("⚠︎ \(error)")
            }
            Divider()
            Button("Claude 설정에서 사용량 열기") { model.openUsageSettings() }
            Button("지금 새로 고침") { model.fetch() }
            Toggle("로그인할 때 자동 실행", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            Button("종료") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(nsImage: model.barImage)
        }
    }
}
