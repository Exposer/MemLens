import SwiftUI
import AppKit

@main
struct MemLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var monitor = MemoryMonitor()
    @AppStorage(Prefs.showMenuBarKey) private var showMenuBar = true

    var body: some Scene {
        Window("MemLens", id: "main") {
            ContentView()
                .environmentObject(monitor)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1080, height: 780)

        Settings {
            SettingsView().environmentObject(monitor)
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarContent().environmentObject(monitor)
        } label: {
            MenuBarLabel(monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 关掉主窗口后菜单栏图标继续工作
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct MenuBarLabel: View {
    @ObservedObject var monitor: MemoryMonitor

    var body: some View {
        if let m = monitor.memory {
            Text("\(Int((m.usedFraction * 100).rounded()))%")
        } else {
            Image(systemName: "memorychip")
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var monitor: MemoryMonitor
    @Environment(\.openWindow) private var openWindow
    @State private var status: String?

    var body: some View {
        let top = ProcessGrouper.rows(from: monitor.processes, grouped: true, query: "")
            .sorted { $0.footprint > $1.footprint }
            .prefix(6)
        VStack(alignment: .leading, spacing: 10) {
            if let m = monitor.memory {
                HStack {
                    Text(tr("内存", "Memory")).font(.headline)
                    Spacer()
                    Text("\(fmtBytes(m.used)) / \(fmtBytes(m.total))").monospacedDigit()
                }
                MemoryBar(snapshot: m).frame(height: 10)
                PressureBadge(level: m.pressure, percent: m.pressurePercent)
            }
            Divider()
            Text(tr("占用最多", "Top users")).font(.caption).foregroundStyle(.secondary)
            ForEach(Array(top)) { r in
                HStack(spacing: 6) {
                    if let p = r.iconPath {
                        Image(nsImage: IconCache.shared.icon(for: p)).resizable().frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "terminal").frame(width: 14, height: 14).foregroundStyle(.secondary)
                    }
                    Text(r.name).lineLimit(1)
                    Spacer()
                    Text(r.memoryText).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            if let s = status {
                Text(s).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button(tr("打开 MemLens", "Open MemLens")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button(tr("释放内存…", "Free Memory…")) {
                    monitor.releaseRequested = true
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button(tr("清理缓存", "Purge")) {
                    status = tr("正在清理…", "Purging…")
                    monitor.purge { status = $0 }
                }
                Spacer()
                Button(tr("退出", "Quit")) { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
