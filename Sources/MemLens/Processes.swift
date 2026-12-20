import Foundation
import Darwin

/// NSWorkspace 里登记的应用(在主线程取好再交给后台扫描)
struct AppMeta {
    let name: String?
    let bundlePath: String?
    let regular: Bool   // 在 Dock 里显示的普通应用
}

struct ProcInfo: Hashable, Identifiable {
    enum Source: Hashable {
        case direct      // proc_pid_rusage 直接读到
        case top         // 来自 top(其他用户/系统进程)
        case unavailable // 读不到
    }

    let pid: pid_t
    let ppid: pid_t
    let uid: uid_t
    let user: String
    let name: String          // 可执行文件名
    let path: String          // 可执行文件完整路径(可能为空)
    let bundlePath: String?   // 所属 .app(最外层)
    let appName: String?      // 所属 .app 的显示名
    let isRunningApp: Bool    // 本身就是一个应用的主进程
    let isBundleMain: Bool    // 是最外层 .app 自己的主进程(而不是嵌在里面的 Helper.app)
    let isRegularApp: Bool
    var footprint: UInt64     // 内存(= 活动监视器的「内存」列,phys_footprint)
    var resident: UInt64      // 实际驻留(RSS,包含共享部分)
    var source: Source

    var id: pid_t { pid }
    var displayName: String { isRunningApp ? (appName ?? name) : name }
    /// 分组依据:同一个 .app 的所有进程(含 Helper)归为一组;否则按可执行文件归组
    var groupKey: String {
        if let b = bundlePath { return b }
        if !path.isEmpty { return path }
        return "pid:\(pid)"
    }
}

enum ProcessScanner {
    /// "/Applications/Google Chrome.app/Contents/Frameworks/…/Helper.app/Contents/MacOS/Helper"
    /// → "/Applications/Google Chrome.app"(取最外层的 .app)
    static func appBundlePath(fromExecutable path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// NSWorkspace 给的 bundle 路径也可能是嵌套的 Helper.app,同样归到最外层
    static func outermostBundle(_ bundlePath: String) -> String? {
        var p = bundlePath
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        guard p.hasSuffix(".app") else { return nil }
        return appBundlePath(fromExecutable: p + "/")
    }

    static func scan(apps: [pid_t: AppMeta], top: TopSampler?) -> [ProcInfo] {
        var result: [ProcInfo] = []
        // proc_pid_rusage 只能读当前用户自己的进程;其他用户先标记 unavailable,交给 top 补齐
        let mine = uid_t(geteuid())
        // 每次扫描复用同一个路径缓冲;用户名和 bundle 显示名也只在本次扫描内各查一次
        var pathBuffer = [CChar](repeating: 0, count: 4096)   // PROC_PIDPATHINFO_MAXSIZE
        var users: [uid_t: String] = [:]
        var bundleNames: [String: String] = [:]

        for kp in listKinfo() {
            let pid = kp.kp_proc.p_pid
            let uid = kp.kp_eproc.e_ucred.cr_uid
            let path = pidPath(pid, buffer: &pathBuffer)
            let comm = commName(kp)
            let name = path.isEmpty ? comm : (path as NSString).lastPathComponent
            let meta = apps[pid]
            let bundle = meta?.bundlePath.flatMap(outermostBundle)
                ?? (path.isEmpty ? nil : appBundlePath(fromExecutable: path))
            let isBundleMain = meta != nil && bundle != nil && meta?.bundlePath.flatMap(outermostBundle) == bundle
            let appName: String?
            if let n = meta?.name {
                appName = n
            } else if let b = bundle {
                if let n = bundleNames[b] {
                    appName = n
                } else {
                    let n = BundleNameCache.shared.name(for: b)
                    bundleNames[b] = n
                    appName = n
                }
            } else {
                appName = nil
            }
            let user: String
            if let u = users[uid] {
                user = u
            } else {
                let u = userName(uid)
                users[uid] = u
                user = u
            }

            var fp: UInt64 = 0, rs: UInt64 = 0
            var src = ProcInfo.Source.unavailable
            if uid == mine, let u = rusage(pid) { fp = u.footprint; rs = u.resident; src = .direct }

            result.append(ProcInfo(pid: pid, ppid: kp.kp_eproc.e_ppid, uid: uid, user: user,
                                   name: name.isEmpty ? "pid \(pid)" : name, path: path,
                                   bundlePath: bundle, appName: appName,
                                   isRunningApp: meta != nil, isBundleMain: isBundleMain, isRegularApp: meta?.regular ?? false,
                                   footprint: fp, resident: rs, source: src))
        }

        if let top, result.contains(where: { $0.source == .unavailable }) {
            let map = top.footprints(for: result.filter { $0.source == .unavailable }.map(\.pid))
            for i in result.indices where result[i].source == .unavailable {
                if let v = map[result[i].pid] {
                    result[i].footprint = v
                    result[i].source = .top
                }
            }
        }
        return result
    }

    // MARK: - 系统调用

    private static func listKinfo() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        let stride = MemoryLayout<kinfo_proc>.stride
        // 进程可能在查询和读取之间启动;遇到 ENOMEM 时重新取大小并重试。
        for _ in 0..<3 {
            var requiredSize = 0
            guard sysctl(&mib, UInt32(mib.count), nil, &requiredSize, nil, 0) == 0,
                  requiredSize > 0 else { return [] }

            let requiredCount = (requiredSize + stride - 1) / stride
            let capacity = requiredCount + max(32, requiredCount / 8)
            var procs = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
            var actualSize = procs.count * stride
            if sysctl(&mib, UInt32(mib.count), &procs, &actualSize, nil, 0) == 0 {
                return Array(procs.prefix(min(actualSize / stride, procs.count)))
            }
            guard errno == ENOMEM else { return [] }
        }
        return []
    }

    private static func commName(_ kp: kinfo_proc) -> String {
        withUnsafeBytes(of: kp.kp_proc.p_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static func pidPath(_ pid: pid_t, buffer: inout [CChar]) -> String {
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(cString: buffer) : ""
    }

    /// 只能读到当前用户自己的进程;root 等其他用户的进程会失败,由 top 补齐
    private static func rusage(_ pid: pid_t) -> (footprint: UInt64, resident: UInt64)? {
        var info = rusage_info_v4()
        let r = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard r == 0 else { return nil }
        return (info.ri_phys_footprint, info.ri_resident_size)
    }

    /// uid → 用户名。uid 到名字的映射基本不变,全局缓存,避免每次扫描对每个进程都查 getpwuid
    private static let userLock = NSLock()
    private static var userCache: [uid_t: String] = [:]

    private static func userName(_ uid: uid_t) -> String {
        userLock.lock(); defer { userLock.unlock() }
        if let n = userCache[uid] { return n }
        let n: String
        if let pw = getpwuid(uid), let s = pw.pointee.pw_name { n = String(cString: s) } else { n = String(uid) }
        userCache[uid] = n
        return n
    }

    /// 系统自带的 top 能读到所有进程的 MEM(与活动监视器同口径)
    fileprivate static func runTop() -> [pid_t: UInt64] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        // 不限制 -n:超过上限的进程会从结果里消失。日志模式本身会列出全部进程。
        p.arguments = ["-l", "1", "-stats", "pid,mem"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [:] }

        // top 偶发挂起时不能堵住扫描队列;超时就结束它,这一轮当作读不到。
        let handle = out.fileHandleForReading
        let box = TopOutputBox()
        DispatchQueue.global(qos: .utility).async {
            box.data = handle.readDataToEndOfFile()
            box.finished.signal()
        }
        if box.finished.wait(timeout: .now() + 8) == .timedOut {
            p.terminate()
            try? handle.close()
            _ = box.finished.wait(timeout: .now() + 1)
            if p.isRunning { p.waitUntilExit() }
            return [:]
        }
        p.waitUntilExit()
        return TopParser.parse(String(decoding: box.data, as: UTF8.self))
    }
}

/// top 的输出在后台读,扫描线程只等结果或超时
private final class TopOutputBox: @unchecked Sendable {
    var data = Data()
    let finished = DispatchSemaphore(value: 0)
}

/// 跑一次 top 要约 0.25 秒 CPU,每次刷新都跑太浪费。系统进程的内存变化慢,
/// 所以结果缓存一段时间;有新出现的系统进程时提前重跑。只在扫描队列上使用。
final class TopSampler {
    private let maxAge: TimeInterval
    private let minAge: TimeInterval
    private let sample: () -> [pid_t: UInt64]
    private let clock: () -> TimeInterval
    private var last: (time: TimeInterval, map: [pid_t: UInt64], asked: Set<pid_t>)?

    init(maxAge: TimeInterval = 10, minAge: TimeInterval = 3,
         sample: (() -> [pid_t: UInt64])? = nil,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.maxAge = maxAge
        self.minAge = minAge
        self.sample = sample ?? { ProcessScanner.runTop() }
        self.clock = clock
    }

    /// pidsNeeded:这次需要 top 补齐的 pid;缓存里缺了它们且缓存已超过 minAge 时提前重跑
    func footprints(for pidsNeeded: [pid_t] = []) -> [pid_t: UInt64] {
        let now = clock()
        if let l = last {
            let age = now - l.time
            // 上次就问过但 top 也没给出的 pid 不算「新」,免得为它反复重跑
            let missing = pidsNeeded.contains { l.map[$0] == nil && !l.asked.contains($0) }
            if age < maxAge && !(missing && age >= minAge) { return l.map }
        }
        let map = sample()
        // 空结果也缓存,避免 top 不可用时每次扫描都重新启动它。
        last = (now, map, Set(pidsNeeded))
        return map
    }

    func invalidate() { last = nil }
}

enum TopParser {
    /// "123M" "1.5G" "640K" "12B" "98M+" "3G-" → 字节
    static func parseSize(_ s: String) -> UInt64? {
        var t = s.trimmingCharacters(in: .whitespaces)
        while let last = t.last, last == "+" || last == "-" { t.removeLast() }
        guard let unit = t.last else { return nil }
        let mult: Double
        switch unit {
        case "B": mult = 1
        case "K": mult = 1024
        case "M": mult = 1024 * 1024
        case "G": mult = 1024 * 1024 * 1024
        case "T": mult = 1024 * 1024 * 1024 * 1024
        default:
            return unit.isNumber ? UInt64(t) : nil
        }
        t.removeLast()
        // top 会把 0 写成 "0B";去掉单位后是空串,按 0 处理
        if t.isEmpty { return 0 }
        guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
        let bytes = v * mult
        guard bytes.isFinite, bytes < Double(UInt64.max) else { return nil }
        return UInt64(bytes)
    }

    /// 解析 `top -l 1 -stats pid,mem` 的输出:跳过表头,从 "PID MEM" 那一行之后开始
    static func parse(_ output: String) -> [pid_t: UInt64] {
        var map: [pid_t: UInt64] = [:]
        var inTable = false
        for line in output.split(whereSeparator: \.isNewline) {
            let cols = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if !inTable {
                if cols.first == "PID" { inTable = true }
                continue
            }
            guard cols.count >= 2, let pid = pid_t(cols[0]),
                  let v = parseSize(String(cols[1])) else { continue }
            map[pid] = v
        }
        return map
    }
}

/// .app 路径 → 显示名(带本地化),缓存起来
final class BundleNameCache {
    static let shared = BundleNameCache()
    private var cache: [String: String] = [:]
    private let lock = NSLock()

    func name(for bundlePath: String) -> String {
        lock.lock(); defer { lock.unlock() }
        if let n = cache[bundlePath] { return n }
        let b = Bundle(path: bundlePath)
        let n = (b?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (b?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
        cache[bundlePath] = n
        return n
    }
}
