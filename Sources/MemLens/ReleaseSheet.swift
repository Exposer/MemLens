import SwiftUI
import AppKit

/// 「释放内存」面板:
/// 1. 退出不用的应用 —— 真正有效的办法
/// 2. 清理磁盘缓存(purge)—— 只回收「已缓存文件」,效果往往是暂时的
private struct PendingAppQuit {
    let rows: [Row]
    let estimatedBytes: UInt64
}

struct ReleaseSheet: View {
    @EnvironmentObject var monitor: MemoryMonitor
    @Environment(\.dismiss) private var dismiss
    @State private var checked = Set<String>()
    @State private var status: String?
    @State private var working = false
    @State private var pendingQuit: PendingAppQuit?

    private var candidates: [Row] {
        let lookup = Dictionary(monitor.processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        return ProcessGrouper.rows(from: monitor.processes, grouped: true, query: "")
            .filter { ProcessKiller.isQuitCandidate($0, lookup: lookup) }
            .sorted { $0.footprint > $1.footprint }
    }

    var body: some View {
        let list = candidates
        let selected = list.filter { checked.contains($0.id) }
        let selectedBytes = selected.reduce(UInt64(0)) { $0 + $1.footprint }

        VStack(alignment: .leading, spacing: 14) {
            Text(tr("释放内存", "Free Memory")).font(.title2.bold())
            if let m = monitor.memory {
                Text(tr("当前已使用 \(fmtBytes(m.used)),内存压力「\(m.pressure.title)」。macOS 会把空闲内存拿来做缓存,「空闲」少是正常的;只有压力变黄/红、或交换持续增长时,才真正需要释放。",
                        "Currently \(fmtBytes(m.used)) used, pressure \(m.pressure.title). macOS fills spare RAM with cache, so little Free memory is normal; you only really need to free memory when pressure turns yellow/red or swap keeps growing."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    List {
                        ForEach(list) { r in
                            Toggle(isOn: binding(for: r.id)) {
                                HStack(spacing: 8) {
                                    if let p = r.iconPath {
                                        Image(nsImage: IconCache.shared.icon(for: p)).resizable().frame(width: 18, height: 18)
                                    }
                                    Text(r.name)
                                    if r.processCount > 1 {
                                        Text(tr("\(r.processCount) 个进程", "\(r.processCount) procs"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(fmtBytes(r.footprint)).monospacedDigit()
                                }
                            }
                        }
                    }
                    .frame(height: 230)
                    HStack {
                        Text(tr("已选 \(selected.count) 个,预计可释放约 \(fmtBytes(selectedBytes))",
                                "\(selected.count) selected, about \(fmtBytes(selectedBytes)) to free"))
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button(tr("退出所选应用", "Quit Selected Apps")) {
                            pendingQuit = PendingAppQuit(rows: selected, estimatedBytes: selectedBytes)
                        }
                        .disabled(selected.isEmpty || working)
                    }
                }
                .padding(4)
            } label: {
                Text(tr("① 退出不用的应用(最有效)", "① Quit apps you're not using (most effective)")).font(.headline)
            }

            GroupBox {
                HStack(alignment: .center) {
                    Text(tr("运行系统自带的 purge 命令,清掉「已缓存文件」。之后打开文件会变慢一点,缓存会随使用重新长回来。需要管理员密码。",
                            "Runs macOS's built-in purge command to drop Cached Files. Opening files gets a little slower afterwards and the cache grows back with use. Needs an administrator password."))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(tr("清理缓存", "Purge Cache")) {
                        working = true
                        status = tr("正在清理…", "Purging…")
                        monitor.purge { msg in
                            status = msg
                            working = false
                        }
                    }
                    .disabled(working)
                }
                .padding(4)
            } label: {
                Text(tr("② 清理磁盘缓存", "② Purge the disk cache")).font(.headline)
            }

            HStack {
                if working { ProgressView().controlSize(.small) }
                if let s = status, !s.isEmpty {
                    Text(s).font(.callout).textSelection(.enabled)
                }
                Spacer()
                Button(tr("完成", "Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580)
        .confirmationDialog(tr("退出所选应用?", "Quit Selected Apps?"),
                            isPresented: Binding(get: { pendingQuit != nil }, set: { if !$0 { pendingQuit = nil } }),
                            presenting: pendingQuit) { pending in
            Button(tr("退出", "Quit"), role: .destructive) {
                pendingQuit = nil
                working = true
                status = tr("正在退出…", "Quitting…")
                monitor.quitApps(pending.rows) { msg in
                    status = msg
                    working = false
                    checked.removeAll()
                }
            }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: { pending in
            Text(tr("将退出 \(pending.rows.count) 个应用,预计释放约 \(fmtBytes(pending.estimatedBytes))。有未保存文档的应用会提示你保存。",
                    "Quits \(pending.rows.count) app(s), freeing about \(fmtBytes(pending.estimatedBytes)). Apps with unsaved documents will ask you to save."))
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { checked.contains(id) },
                set: { on in if on { checked.insert(id) } else { checked.remove(id) } })
    }
}
