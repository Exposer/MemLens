import Foundation
import Darwin

/// 表格里的一行:一个进程,或一个应用(含它的全部子进程)
struct Row: Identifiable, Hashable {
    let id: String
    let name: String
    let iconPath: String?     // .app 路径,用来取图标
    let path: String
    let pids: [pid_t]
    let appPID: pid_t?        // 能用 NSRunningApplication 优雅退出的主进程
    let footprint: UInt64
    let resident: UInt64
    let user: String
    let isRegularApp: Bool
    let estimatedCount: Int   // 数值来自 top 的进程数
    let unknownCount: Int     // 读不到的进程数
    var children: [Row]?

    var processCount: Int { pids.count }
    var sortPID: Int32 { pids.count == 1 ? pids[0] : (appPID ?? pids.min() ?? 0) }
    var isUnknown: Bool { unknownCount == pids.count }
    /// 多进程分组也显示一个代表 PID(应用主进程,否则最小 PID),避免整列都是「—」
    var pidText: String { pids.isEmpty ? "—" : String(sortPID) }
    var memoryText: String { isUnknown ? "—" : fmtBytes(footprint) }
    var residentText: String { resident == 0 ? "—" : fmtBytes(resident) }

    init(process p: ProcInfo) {
        id = "p:\(p.pid)"
        name = p.displayName
        iconPath = p.isRunningApp ? p.bundlePath : nil
        path = p.path
        pids = [p.pid]
        appPID = p.isRunningApp ? p.pid : nil
        footprint = p.footprint
        resident = p.resident
        user = p.user
        isRegularApp = p.isRegularApp
        estimatedCount = p.source == .top ? 1 : 0
        unknownCount = p.source == .unavailable ? 1 : 0
        children = nil
    }

    init(group key: String, members: [ProcInfo]) {
        // 主进程优先选最外层 .app 自己的进程,避免把登记在 NSWorkspace 里的 Helper.app 当成主应用
        let app = members.first(where: \.isBundleMain) ?? members.first(where: \.isRunningApp)
        let main = app ?? members.max(by: { $0.footprint < $1.footprint })!
        id = "g:\(key)"
        name = main.appName ?? main.name
        iconPath = main.bundlePath
        path = main.bundlePath ?? main.path
        pids = members.map(\.pid)
        appPID = app?.pid
        footprint = members.reduce(0) { $0 + $1.footprint }
        resident = members.reduce(0) { $0 + $1.resident }
        user = main.user
        isRegularApp = members.contains(where: { $0.isRegularApp })
        estimatedCount = members.filter { $0.source == .top }.count
        unknownCount = members.filter { $0.source == .unavailable }.count
        // 只有一个进程的应用不需要展开箭头
        children = members.count > 1 ? members.map(Row.init(process:)) : nil
    }
}

enum ProcessGrouper {
    static func rows(from procs: [ProcInfo], grouped: Bool, query: String) -> [Row] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty ? procs : procs.filter { p in
            p.name.lowercased().contains(q)
                || (p.appName?.lowercased().contains(q) ?? false)
                || String(p.pid).hasPrefix(q)
                || p.user.lowercased().contains(q)
                || p.path.lowercased().contains(q)
        }
        guard grouped else { return filtered.map(Row.init(process:)) }

        var buckets: [String: [ProcInfo]] = [:]
        var order: [String] = []
        for p in filtered {
            let k = p.groupKey
            if buckets[k] == nil { order.append(k) }
            buckets[k, default: []].append(p)
        }
        return order.map { k in
            let m = buckets[k]!
            return m.count == 1 && m[0].bundlePath == nil ? Row(process: m[0]) : Row(group: k, members: m)
        }
    }

    /// 递归排序(子进程也按同样规则排)
    static func sort(_ rows: [Row], by order: [KeyPathComparator<Row>]) -> [Row] {
        rows.sorted(using: order).map { r in
            var r = r
            if let c = r.children { r.children = sort(c, by: order) }
            return r
        }
    }

    /// 选中分组行的同时又选了它的子进程时,去掉被覆盖的子行,避免重复发信号、重复列名
    static func dedupe(_ rows: [Row]) -> [Row] {
        let groupPIDs = Set(rows.filter { $0.children != nil }.flatMap(\.pids))
        var seen = Set<String>()
        return rows.filter { r in
            guard seen.insert(r.id).inserted else { return false }
            return r.children != nil || !r.pids.allSatisfy(groupPIDs.contains)
        }
    }

    /// 把树摊平,方便按 id 查找选中的行
    static func flatten(_ rows: [Row]) -> [String: Row] {
        var d: [String: Row] = [:]
        func walk(_ rs: [Row]) { for r in rs { d[r.id] = r; if let c = r.children { walk(c) } } }
        walk(rows)
        return d
    }
}

/// 释放内存前后的对比说明
func describeChange(before b: MemorySnapshot, after a: MemorySnapshot) -> String {
    let freed = b.used > a.used ? b.used - a.used : 0
    var s = tr("已使用 \(fmtBytes(b.used)) → \(fmtBytes(a.used))",
               "Used \(fmtBytes(b.used)) → \(fmtBytes(a.used))")
    s += freed > 0 ? tr(",释放了 \(fmtBytes(freed))", ", freed \(fmtBytes(freed))")
                   : tr("(没有明显变化)", " (no noticeable change)")
    s += tr(";真正空闲 \(fmtDelta(b.freePages, a.freePages))", "; truly free \(fmtDelta(b.freePages, a.freePages))")
    return s
}
