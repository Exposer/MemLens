import SwiftUI
import AppKit

enum RowAction { case quit, forceQuit, reveal, copyPID }

struct PendingQuit {
    let rows: [Row]
    let force: Bool
}

enum AlertKind {
    case admin(pids: [pid_t], force: Bool)
    case info(String)
}

struct ContentView: View {
    @EnvironmentObject var monitor: MemoryMonitor
    @AppStorage(Prefs.langKey) private var lang = "auto"   // 改语言时刷新界面
    @AppStorage(Prefs.groupedKey) private var grouped = true
    @State private var query = ""
    @State private var selection = Set<String>()
    @State private var sortOrder = [KeyPathComparator(\Row.footprint, order: .reverse)]
    @State private var showRelease = false
    @State private var pendingQuit: PendingQuit?
    @State private var alert: AlertKind?

    private var rows: [Row] {
        ProcessGrouper.sort(ProcessGrouper.rows(from: monitor.processes, grouped: grouped, query: query), by: sortOrder)
    }

    var body: some View {
        let current = rows
        let lookup = ProcessGrouper.flatten(current)
        // 进程退出或切换分组后,选中的 id 可能已经不在表里了
        let selectedRows = selection.compactMap { lookup[$0] }
        VStack(spacing: 0) {
            SummaryPanel().padding(16)
            Divider()
            ProcessTable(rows: current, total: monitor.memory?.total ?? 1,
                         selection: $selection, sortOrder: $sortOrder) { action, ids in
                handle(action, ids.compactMap { lookup[$0] })
            }
            Divider()
            StatusBar(processes: monitor.processes)
        }
        .searchable(text: $query, placement: .toolbar, prompt: tr("搜索进程、应用或 PID", "Search process, app or PID"))
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: $grouped) {
                    Label(tr("按应用分组", "Group by App"), systemImage: "square.stack.3d.up")
                }
                .toggleStyle(.button)
                .help(tr("把同一个应用的所有进程(含 Helper)合并成一行", "Combine all processes of one app (helpers included) into one row"))

                Button {
                    handle(.quit, selectedRows)
                } label: {
                    Label(tr("退出所选", "Quit Selected"), systemImage: "xmark.octagon")
                }
                .disabled(selectedRows.isEmpty)
                .help(tr("退出选中的应用或进程", "Quit the selected apps or processes"))

                Button { showRelease = true } label: {
                    Label(tr("释放内存", "Free Memory"), systemImage: "wand.and.stars")
                }
                .labelStyle(.titleAndIcon)   // 工具栏默认只显示图标,这是主要功能,带上文字更容易找到
                .help(tr("退出不用的应用、清理磁盘缓存", "Quit unused apps, purge the disk cache"))

                Button { monitor.refresh() } label: {
                    Label(tr("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r")
            }
        }
        .onChange(of: grouped) { _ in selection.removeAll() }
        // 菜单栏里点「释放内存…」时打开面板
        .onAppear(perform: takeReleaseRequest)
        .onChange(of: monitor.releaseRequested) { _ in takeReleaseRequest() }
        .sheet(isPresented: $showRelease) { ReleaseSheet().environmentObject(monitor) }
        .confirmationDialog(quitTitle,
                            isPresented: Binding(get: { pendingQuit != nil }, set: { if !$0 { pendingQuit = nil } }),
                            presenting: pendingQuit) { pq in
            Button(pq.force ? tr("强制退出", "Force Quit") : tr("退出", "Quit"), role: .destructive) { execute(pq) }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: { pq in
            Text(pq.force
                 ? tr("强制退出会丢失未保存的内容。", "Force quitting loses unsaved work.")
                 : tr("应用会正常退出,有未保存的文档时会提示你保存。", "Apps quit normally and ask you to save unsaved documents."))
        }
        .alert(alertTitle,
               isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } }),
               presenting: alert) { kind in
            switch kind {
            case .admin(let pids, let force):
                Button(tr("以管理员身份结束", "End as Administrator"), role: .destructive) {
                    ProcessKiller.adminKill(pids, force: force) { ok, msg in
                        if ok {
                            selection.removeAll()
                            monitor.invalidateTop()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { monitor.refresh() }
                        } else if !msg.isEmpty {
                            // 等当前弹窗收起后再弹,否则新弹窗会被随后的 dismiss 立刻清掉
                            DispatchQueue.main.async { alert = .info(msg) }
                        } else {
                            monitor.refresh()
                        }
                    }
                }
                Button(tr("取消", "Cancel"), role: .cancel) {}
            case .info:
                Button(tr("好", "OK"), role: .cancel) {}
            }
        } message: { kind in
            switch kind {
            case .admin(let pids, _):
                Text(tr("有 \(pids.count) 个进程属于系统或其他用户,需要输入管理员密码才能结束。结束系统进程可能导致功能异常,通常它们会被自动重启。",
                        "\(pids.count) process(es) belong to the system or another user and need an administrator password. Ending system processes can break things; most are restarted automatically."))
            case .info(let s):
                Text(s)
            }
        }
    }

    private func takeReleaseRequest() {
        guard monitor.releaseRequested else { return }
        monitor.releaseRequested = false
        showRelease = true
    }

    private var quitTitle: String {
        guard let pq = pendingQuit else { return "" }
        let sep = tr("、", ", ")
        let names = pq.rows.prefix(3).map(\.name).joined(separator: sep)
        let more = pq.rows.count > 3 ? tr(" 等 \(pq.rows.count) 项", " and \(pq.rows.count - 3) more") : ""
        return (pq.force ? tr("强制退出 ", "Force quit ") : tr("退出 ", "Quit ")) + names + more + "?"
    }

    private var alertTitle: String {
        switch alert {
        case .admin: return tr("需要管理员权限", "Administrator Rights Needed")
        case .info, .none: return "MemLens"
        }
    }

    private func handle(_ action: RowAction, _ picked: [Row]) {
        let rows = ProcessGrouper.dedupe(picked)
        guard !rows.isEmpty else { return }
        switch action {
        case .quit: pendingQuit = PendingQuit(rows: rows, force: false)
        case .forceQuit: pendingQuit = PendingQuit(rows: rows, force: true)
        case .reveal: rows.forEach(RowTools.reveal)
        case .copyPID: RowTools.copyPIDs(rows)
        }
    }

    private func execute(_ pq: PendingQuit) {
        var procLookup: [pid_t: ProcInfo] = [:]
        for p in monitor.processes { procLookup[p.pid] = p }
        switch ProcessKiller.quit(pq.rows, force: pq.force, lookup: procLookup) {
        case .ok:
            selection.removeAll()
            monitor.invalidateTop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { monitor.refresh() }
        case .protected(let names):
            let sep = tr("、", ", ")
            alert = .info(tr("「\(names.joined(separator: sep))」是系统关键进程,结束它会导致系统崩溃或注销,MemLens 不允许这样做。",
                             "\(names.joined(separator: sep)) is critical to macOS; ending it would crash the system or log you out, so MemLens won't."))
        case .needsAdmin(let pids):
            alert = .admin(pids: pids, force: pq.force)
        }
    }
}

struct ProcessTable: View {
    let rows: [Row]
    let total: UInt64
    @Binding var selection: Set<String>
    @Binding var sortOrder: [KeyPathComparator<Row>]
    let onAction: (RowAction, [String]) -> Void

    var body: some View {
        // 可展开的层级表格要 macOS 14;macOS 13 上退化为平铺表格(分组行不能展开,但合计数值不变)
        Group {
            if #available(macOS 14.0, *) {
                Table(rows, children: \.children, selection: $selection, sortOrder: $sortOrder) { columns }
            } else {
                Table(rows, selection: $selection, sortOrder: $sortOrder) { columns }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if !ids.isEmpty {
                Button(tr("退出", "Quit")) { onAction(.quit, Array(ids)) }
                Button(tr("强制退出", "Force Quit")) { onAction(.forceQuit, Array(ids)) }
                Divider()
                Button(tr("在访达中显示", "Show in Finder")) { onAction(.reveal, Array(ids)) }
                Button(tr("拷贝 PID", "Copy PID")) { onAction(.copyPID, Array(ids)) }
            }
        }
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    private var columns: some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(tr("名称", "Name"), value: \.name) { r in
            NameCell(row: r)
        }
        .width(min: 200, ideal: 300)

        TableColumn(tr("内存", "Memory"), value: \.footprint) { r in
            Text(r.memoryText)
                .monospacedDigit()
                .foregroundStyle(r.isUnknown ? Color.secondary : Color.primary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help(memoryHelp(r))
        }
        .width(min: 80, ideal: 100)

        TableColumn(tr("占比", "Share"), value: \.footprint) { r in
            ShareBar(fraction: Double(r.footprint) / Double(max(total, 1)))
        }
        .width(min: 70, ideal: 110)

        TableColumn(tr("实际驻留", "Resident"), value: \.resident) { r in
            Text(r.residentText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .width(min: 80, ideal: 100)

        TableColumn(tr("进程数", "Procs"), value: \.processCount) { r in
            Text("\(r.processCount)").monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .width(min: 50, ideal: 60)

        TableColumn("PID", value: \.sortPID) { r in
            Text(r.pidText).monospacedDigit().foregroundStyle(.secondary)
        }
        .width(min: 50, ideal: 70)

        TableColumn(tr("用户", "User"), value: \.user) { r in
            Text(r.user).foregroundStyle(.secondary)
        }
        .width(min: 60, ideal: 90)
    }

    private func memoryHelp(_ r: Row) -> String {
        var parts: [String] = []
        if r.estimatedCount > 0 {
            parts.append(tr("含 \(r.estimatedCount) 个系统进程的数值来自 top",
                            "Includes \(r.estimatedCount) system process(es) measured via top"))
        }
        if r.unknownCount > 0 && !r.isUnknown {
            parts.append(tr("另有 \(r.unknownCount) 个进程读不到,合计偏低",
                            "\(r.unknownCount) process(es) could not be read, so the total is low"))
        }
        return parts.joined(separator: " · ")
    }
}

struct NameCell: View {
    let row: Row

    var body: some View {
        HStack(spacing: 6) {
            if let p = row.iconPath {
                Image(nsImage: IconCache.shared.icon(for: p))
                    .resizable().frame(width: 16, height: 16)
            } else {
                Image(systemName: row.user == "root" ? "gearshape.2" : "terminal")
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.secondary)
            }
            Text(row.name).lineLimit(1)
        }
        .help(row.path)
    }
}

struct ShareBar: View {
    let fraction: Double

    var body: some View {
        let f = min(1, max(0, fraction))
        HStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule().fill(f > 0.15 ? Color.red : (f > 0.05 ? Color.orange : Color.blue))
                        .frame(width: geo.size.width * f)
                }
            }
            .frame(height: 6)
            Text(String(format: "%.1f%%", f * 100))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
    }
}

struct StatusBar: View {
    let processes: [ProcInfo]

    var body: some View {
        let sum = processes.reduce(UInt64(0)) { $0 + $1.footprint }
        let viaTop = processes.filter { $0.source == .top }.count
        let unknown = processes.filter { $0.source == .unavailable }.count
        HStack(spacing: 14) {
            Text(tr("共 \(processes.count) 个进程", "\(processes.count) processes"))
            Text(tr("进程内存合计 \(fmtBytes(sum))", "Process total \(fmtBytes(sum))"))
                .help(tr("和「已使用」不完全相等:还有内核、共享内存和压缩带来的差异",
                         "Won't exactly equal Used: the kernel, shared memory and compression account for the difference"))
            if viaTop > 0 {
                Text(tr("\(viaTop) 个系统进程的数值来自 top", "\(viaTop) system processes measured via top"))
            }
            if unknown > 0 {
                Text(tr("\(unknown) 个无法读取", "\(unknown) unreadable"))
                    .help(tr("其他用户的进程。可在设置里开启「读取系统进程」", "Owned by other users. Turn on reading system processes in Settings"))
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
