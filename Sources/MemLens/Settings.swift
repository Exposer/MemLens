import SwiftUI

/// 所有界面文字都走这里:tr("中文", "English")。
/// 语言设置 "auto" 跟随系统首选语言,"zh" / "en" 强制指定。
func tr(_ zh: String, _ en: String) -> String {
    switch LanguageCache.current {
    case "zh": return zh
    case "en": return en
    default: return systemPrefersChinese ? zh : en
    }
}

/// tr() 在每次刷新、每一行都会调用,系统语言和用户选择都缓存起来
private let systemPrefersChinese = (Locale.preferredLanguages.first ?? "en").hasPrefix("zh")

private enum LanguageCache {
    private static let lock = NSLock()
    private static var value = UserDefaults.standard.string(forKey: Prefs.langKey) ?? "auto"
    private static let observer: NSObjectProtocol = {
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            let next = UserDefaults.standard.string(forKey: Prefs.langKey) ?? "auto"
            lock.lock()
            value = next
            lock.unlock()
        }
    }()

    static var current: String {
        _ = observer
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

enum Prefs {
    static let langKey = "lang"
    static let intervalKey = "interval"
    static let useTopKey = "useTop"
    static let groupedKey = "grouped"
    static let showMenuBarKey = "showMenuBar"
    static let minimizeToMenuBarKey = "minimizeToMenuBar"
}

/// 字节数 → "3.42 GB" / "512 MB",按 1024 进位,和「活动监视器」一致。
func fmtBytes(_ b: UInt64) -> String {
    let d = Double(b)
    let gb = 1024.0 * 1024 * 1024
    let mb = 1024.0 * 1024
    if d >= gb { return String(format: "%.2f GB", d / gb) }
    if d >= mb {
        // 1023.5 MB 会四舍五入成 1024 MB,进到下一档
        if d / mb >= 1023.5 { return String(format: "%.2f GB", d / gb) }
        return String(format: "%.0f MB", d / mb)
    }
    if d >= 1024 {
        if d / 1024 >= 1023.5 { return String(format: "%.0f MB", d / mb) }
        return String(format: "%.0f KB", d / 1024)
    }
    return "\(b) B"
}

/// 带符号的变化量:"+1.20 GB" / "−300 MB"
func fmtDelta(_ before: UInt64, _ after: UInt64) -> String {
    if after >= before { return "+" + fmtBytes(after - before) }
    return "−" + fmtBytes(before - after)
}

struct SettingsView: View {
    @EnvironmentObject var monitor: MemoryMonitor
    @AppStorage(Prefs.langKey) private var lang = "auto"
    @AppStorage(Prefs.useTopKey) private var useTop = true
    @AppStorage(Prefs.showMenuBarKey) private var showMenuBar = true
    @AppStorage(Prefs.minimizeToMenuBarKey) private var minimizeToMenuBar = true

    var body: some View {
        Form {
            Picker(tr("刷新间隔", "Refresh interval"), selection: $monitor.interval) {
                Text(tr("1 秒", "1 s")).tag(1.0)
                Text(tr("2 秒", "2 s")).tag(2.0)
                Text(tr("5 秒", "5 s")).tag(5.0)
                Text(tr("10 秒", "10 s")).tag(10.0)
            }
            Picker(tr("语言", "Language"), selection: $lang) {
                Text(tr("跟随系统", "System")).tag("auto")
                Text("中文").tag("zh")
                Text("English").tag("en")
            }
            Toggle(tr("在菜单栏显示内存占用", "Show memory in the menu bar"), isOn: $showMenuBar)
            Toggle(tr("最小化或关闭窗口时隐藏到菜单栏(不占 Dock)", "Minimize or close to the menu bar (hide Dock icon)"),
                   isOn: $minimizeToMenuBar)
                .disabled(!showMenuBar)
            Toggle(tr("读取系统进程的内存(通过 top)", "Read system processes' memory (via top)"), isOn: $useTop)
            Text(tr("普通权限读不到 root 等其他用户进程的内存,开启后用系统自带的 top 补齐,数值与「活动监视器」一致。",
                    "Processes owned by root or other users can't be read directly; this fills them in with the built-in top tool, matching Activity Monitor."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 460)
    }
}
