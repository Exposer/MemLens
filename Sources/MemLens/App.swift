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
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Prefs.minimizeToMenuBarKey: true, Prefs.showMenuBarKey: true])
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let nc = NotificationCenter.default
        // 主窗口出现时:恢复 Dock 图标,并接管最小化按钮
        observers.append(nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] n in
            guard let w = n.object as? NSWindow, Self.isMainWindow(w) else { return }
            Self.setDockIconVisible(true)
            self?.hookMinimizeButton(of: w)
        })
        // 关掉主窗口后只留在菜单栏
        observers.append(nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, Self.isMainWindow(w), Self.hidesToMenuBar else { return }
            Self.setDockIconVisible(false)
        })
    }

    /// 关掉主窗口后菜单栏图标继续工作
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// 在访达 / 启动台再次打开 MemLens 时,把隐藏的主窗口叫回来
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, let w = Self.mainWindow() {
            Self.show(w)
            return false
        }
        return true   // 窗口已关闭时交给 SwiftUI 重新创建
    }

    /// 开启「最小化到菜单栏」且菜单栏图标可见时才隐藏到菜单栏,否则会找不回窗口
    static var hidesToMenuBar: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: Prefs.minimizeToMenuBarKey) && d.bool(forKey: Prefs.showMenuBarKey)
    }

    static func isMainWindow(_ w: NSWindow) -> Bool {
        w.identifier?.rawValue.hasPrefix("main") == true
    }

    static func mainWindow() -> NSWindow? {
        NSApp.windows.first(where: isMainWindow)
    }

    static func setDockIconVisible(_ visible: Bool) {
        let policy: NSApplication.ActivationPolicy = visible ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    static func show(_ w: NSWindow) {
        setDockIconVisible(true)
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func hookMinimizeButton(of w: NSWindow) {
        guard let b = w.standardWindowButton(.miniaturizeButton), b.action != #selector(minimizeClicked(_:)) else { return }
        b.target = self
        b.action = #selector(minimizeClicked(_:))
    }

    /// 黄色按钮:隐藏到菜单栏(去掉 Dock 图标);关闭该选项时照常最小化到 Dock
    @objc private func minimizeClicked(_ sender: NSButton) {
        guard let w = sender.window else { return }
        if Self.hidesToMenuBar {
            w.orderOut(nil)
            Self.setDockIconVisible(false)
        } else {
            w.miniaturize(nil)
        }
    }
}

/// 从菜单栏打开主窗口:窗口只是被隐藏时直接显示,已关闭时让 SwiftUI 重新创建
@MainActor
func showMainWindow(_ openWindow: OpenWindowAction) {
    if let w = AppDelegate.mainWindow() {
        AppDelegate.show(w)
    } else {
        AppDelegate.setDockIconVisible(true)
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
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
                    showMainWindow(openWindow)
                }
                Button(tr("释放内存…", "Free Memory…")) {
                    monitor.releaseRequested = true
                    showMainWindow(openWindow)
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
