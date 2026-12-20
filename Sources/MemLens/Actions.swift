import Foundation
import AppKit
import Darwin

enum KillResult {
    case ok
    case protected([String])     // 系统关键进程,拒绝操作
    case needsAdmin([pid_t])     // 属于 root / 其他用户,需要管理员权限
}

enum ProcessKiller {
    /// 结束这些进程会让系统崩溃或注销,一律不允许
    static let protectedNames: Set<String> = ["kernel_task", "launchd", "WindowServer", "loginwindow", "logind", "opendirectoryd"]

    static func isProtected(pid: pid_t, name: String) -> Bool {
        pid <= 1 || pid == getpid() || protectedNames.contains(name)
    }

    static func protectedNames(in rows: [Row], lookup: [pid_t: ProcInfo]) -> [String] {
        var names: [String] = []
        for r in rows {
            for pid in r.pids {
                let n = lookup[pid]?.name ?? r.name
                if isProtected(pid: pid, name: n) { names.append(n) }
            }
        }
        return names
    }

    /// 「释放内存」只会提供、也只会退出这些应用:不含受保护进程、自己和访达(退出后会被系统立刻重启,毫无意义)
    static let finderPath = "/System/Library/CoreServices/Finder.app"

    static func isQuitCandidate(_ row: Row, lookup: [pid_t: ProcInfo]) -> Bool {
        row.isRegularApp && row.appPID != nil && row.path != finderPath
            && protectedNames(in: [row], lookup: lookup).isEmpty
    }

    /// 退出 / 强制退出。应用优先走 NSRunningApplication(让它有机会保存),其余发信号。
    static func quit(_ rows: [Row], force: Bool, lookup: [pid_t: ProcInfo]) -> KillResult {
        let blocked = protectedNames(in: rows, lookup: lookup)
        if !blocked.isEmpty { return .protected(blocked) }

        var denied: [pid_t] = []
        var signaled = Set<pid_t>()
        for r in rows {
            var handledByApp = false
            if let ap = r.appPID, let app = NSRunningApplication(processIdentifier: ap) {
                handledByApp = force ? app.forceTerminate() : app.terminate()
            }
            // 正常退出应用时,Helper 会跟着主进程一起退出,不必逐个发信号
            if handledByApp && !force { continue }
            for pid in r.pids where (pid != r.appPID || !handledByApp) && signaled.insert(pid).inserted {
                // 确认之后 PID 可能已被复用;再核对一次,避免误伤关键进程
                if pid <= 1 || pid == getpid() { continue }
                if let live = liveName(pid), protectedNames.contains(live) { continue }
                if kill(pid, force ? SIGKILL : SIGTERM) != 0 && errno == EPERM { denied.append(pid) }
            }
        }
        return denied.isEmpty ? .ok : .needsAdmin(denied)
    }

    /// 发信号前再读一次当前进程名;进程已退出时返回 nil
    private static func liveName(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 256)
        let n = proc_name(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : nil
    }

    /// 进程的启动时间,格式与 `ps -o lstart=` 相同。PID 被复用后启动时间会变。
    static func startTime(of pid: pid_t) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-p", String(pid), "-o", "lstart="]
        p.environment = ["LC_ALL": "C", "PATH": "/bin:/usr/bin"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let s = String(decoding: data, as: UTF8.self)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return s.isEmpty ? nil : s
    }

    static func adminKill(_ pids: [pid_t], force: Bool, completion: @escaping (Bool, String) -> Void) {
        let safe = pids.filter { pid in
            guard pid > 1, pid != getpid() else { return false }
            if let live = liveName(pid), protectedNames.contains(live) { return false }
            return true
        }
        guard !safe.isEmpty else {
            completion(false, tr("没有可结束的进程", "No processes to end"))
            return
        }
        // 在弹出管理员密码框之前记下每个进程的启动时间。密码框可能停留很久,
        // 期间原进程退出后 PID 可能被别的进程复用,不能只按 PID 结束。
        let sig = force ? "-9" : "-15"
        let checks = safe.compactMap { pid -> String? in
            guard let started = startTime(of: pid) else { return nil }
            let quoted = started.replacingOccurrences(of: "'", with: "")
            return "now=$(LC_ALL=C /bin/ps -p \(pid) -o lstart= 2>/dev/null | /usr/bin/tr -s '[:space:]' ' ' | /usr/bin/sed 's/^ //; s/ $//'); if [ \"$now\" = '\(quoted)' ]; then /bin/kill \(sig) \(pid) 2>/dev/null; fi;"
        }
        guard !checks.isEmpty else {
            completion(true, "")
            return
        }
        // 逐个处理并忽略已经退出的进程,避免其中一个消失就让整批报错
        AdminRunner.run(checks.joined(separator: " ") + " true", completion: completion)
    }
}

/// 用系统的授权对话框以管理员身份执行一条命令(osascript … with administrator privileges)
enum AdminRunner {
    static func run(_ shell: String, completion: @escaping (Bool, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\")
                               .replacingOccurrences(of: "\"", with: "\\\"")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges"]
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            var ok = false
            var msg = ""
            do {
                try p.run()
                let data = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                ok = p.terminationStatus == 0
                msg = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if msg.contains("-128") { msg = tr("已取消", "Cancelled") }
            } catch {
                msg = error.localizedDescription
            }
            DispatchQueue.main.async { completion(ok, msg) }
        }
    }
}

enum RowTools {
    static func reveal(_ row: Row) {
        let p = row.iconPath ?? row.path
        guard !p.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)])
    }

    static func copyPIDs(_ rows: [Row]) {
        let s = rows.flatMap(\.pids).map(String.init).joined(separator: " ")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

/// 应用图标缓存(只在主线程用)
final class IconCache {
    static let shared = IconCache()
    private var cache: [String: NSImage] = [:]

    func icon(for path: String) -> NSImage {
        if let i = cache[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        i.size = NSSize(width: 32, height: 32)
        cache[path] = i
        return i
    }
}
