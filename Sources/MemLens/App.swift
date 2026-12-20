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
                .background(MainWindowHook())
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
    static weak var shared: AppDelegate?
    /// SwiftUI 的 openWindow,主窗口被真正关闭后用它重新创建
    static var openMain: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        UserDefaults.standard.register(defaults: [Prefs.minimizeToMenuBarKey: true, Prefs.showMenuBarKey: true])
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let nc = NotificationCenter.default
        // 主窗口出现时:恢复 Dock 图标,并接管最小化按钮
        observers.append(nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] n in
            guard let w = n.object as? NSWindow, Self.isMainWindow(w) else { return }
            // 隐藏到菜单栏的窗口不可见。它若在隐藏过程中成为 key window,不能把 Dock 图标重新显示出来。
            if w.isVisible || !Self.hidesToMenuBar {
                Self.setDockIconVisible(true)
            }
            self?.hookMinimizeButton(of: w)
        })
        // 窗口可能在这之前就已经是 key window,补装一次
        if let w = Self.mainWindow() { hookMinimizeButton(of: w) }
        // 关掉主窗口后只留在菜单栏
        observers.append(nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, Self.isMainWindow(w), Self.hidesToMenuBar else { return }
            Self.setDockIconVisible(false)
        })
        // ⌘M 或「窗口 › 最小化」调用 performMiniaturize:。在它执行前改为隐藏到菜单栏。
        Self.installMiniaturizeHook()
        // 若窗口仍通过其他途径缩进 Dock,再隐藏到菜单栏。
        observers.append(nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, Self.isMainWindow(w), Self.hidesToMenuBar else { return }
            w.deminiaturize(nil)
            w.orderOut(nil)
            Self.setDockIconVisible(false)
        })
        // 在设置里关掉菜单栏图标时恢复 Dock 图标:否则窗口正隐藏着时,应用既没有窗口也没有菜单栏入口
        observers.append(nc.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            if !UserDefaults.standard.bool(forKey: Prefs.showMenuBarKey) {
                Self.setDockIconVisible(true)
            }
        })
    }

    /// 关掉主窗口后菜单栏图标继续工作
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// 点 Dock 图标或在访达 / 启动台再次打开 MemLens 时,把主窗口叫回来。
    /// 不看 hasVisibleWindows:菜单栏图标自己的窗口也算「可见」,它几乎总是 true。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.showMain()
        return false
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

    /// 显示主窗口:被隐藏 / 最小化时直接显示,已关闭时重新创建
    static func showMain() {
        if let w = mainWindow() {
            show(w)
        } else {
            setDockIconVisible(true)
            openMain?()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private static var originalPerformMiniaturize: IMP?

    /// 菜单和快捷键的最小化都经过 performMiniaturize:。窗口代理没有 windowShouldMiniaturize:,
    /// 所以在这里拦截,避免窗口先缩进 Dock。
    static func installMiniaturizeHook() {
        guard originalPerformMiniaturize == nil else { return }
        let selector = #selector(NSWindow.performMiniaturize(_:))
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        let original = method_getImplementation(method)
        originalPerformMiniaturize = original

        let block: @convention(block) (NSWindow, Any?) -> Void = { window, sender in
            if AppDelegate.isMainWindow(window), AppDelegate.hidesToMenuBar {
                window.orderOut(nil)
                AppDelegate.setDockIconVisible(false)
                return
            }
            typealias PerformMiniaturize = @convention(c) (NSWindow, Selector, Any?) -> Void
            unsafeBitCast(original, to: PerformMiniaturize.self)(window, selector, sender)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    func hookMinimizeButton(of w: NSWindow) {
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

/// 从菜单栏打开主窗口
@MainActor
func showMainWindow(_ openWindow: OpenWindowAction) {
    AppDelegate.openMain = { openWindow(id: "main") }
    AppDelegate.showMain()
}

/// 放在主窗口内容的背景里:窗口一出现就接管最小化按钮,并记下 openWindow 供 Dock 图标重新打开窗口
private struct MainWindowHook: NSViewRepresentable {
    @Environment(\.openWindow) private var openWindow

    func makeNSView(context: Context) -> NSView {
        let v = HookView()
        v.onWindow = { w in AppDelegate.shared?.hookMinimizeButton(of: w) }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let open = openWindow
        AppDelegate.openMain = { open(id: "main") }
    }

    final class HookView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let w = window { onWindow?(w) }
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var monitor: MemoryMonitor

    var body: some View {
        // 图标 + 百分比,隐藏到菜单栏后一眼能认出是 MemLens
        HStack(spacing: 3) {
            Image(systemName: "memorychip")
            if let m = monitor.memory {
                Text("\(Int((m.usedFraction * 100).rounded()))%").monospacedDigit()
            }
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var monitor: MemoryMonitor
    @Environment(\.openWindow) private var openWindow
    @State private var status: String?
    @State private var purging = false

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
                    purging = true
                    status = tr("正在清理…", "Purging…")
                    monitor.purge {
                        status = $0
                        purging = false
                    }
                }
                .disabled(purging)
                Spacer()
                Button(tr("退出", "Quit")) { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
