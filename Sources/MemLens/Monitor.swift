import Foundation
import AppKit

struct HistoryPoint: Identifiable {
    let id: Int
    let date: Date
    let usedPercent: Double
    let pressurePercent: Double
}

/// 定时采样系统内存和进程列表。扫描在后台串行队列里做,结果回到主线程发布。
final class MemoryMonitor: ObservableObject {
    @Published private(set) var memory: MemorySnapshot?
    @Published private(set) var processes: [ProcInfo] = []
    @Published private(set) var history: [HistoryPoint] = []
    /// 菜单栏请求主窗口打开「释放内存」面板
    @Published var releaseRequested = false
    @Published var interval: Double {
        didSet {
            UserDefaults.standard.set(interval, forKey: Prefs.intervalKey)
            restartTimer()
        }
    }

    private var timer: Timer?
    private let queue = DispatchQueue(label: "memlens.scan", qos: .utility)
    private var busy = false
    private var waiting: [() -> Void] = []
    private let maxHistory = 150
    private var historySeq = 0
    private var purging = false
    private let topSampler = TopSampler()   // 只在 queue 上用
    private static let allowedIntervals: Set<Double> = [1, 2, 5, 10]

    init() {
        let saved = UserDefaults.standard.double(forKey: Prefs.intervalKey)
        interval = Self.allowedIntervals.contains(saved) ? saved : 2
        refresh()
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// 立即采样一次;completion 在这次(或正在进行的那次)采样完成后调用
    func refresh(completion: (() -> Void)? = nil) {
        if let c = completion { waiting.append(c) }
        guard !busy else { return }
        busy = true

        var apps: [pid_t: AppMeta] = [:]
        for a in NSWorkspace.shared.runningApplications {
            apps[a.processIdentifier] = AppMeta(name: a.localizedName,
                                                bundlePath: a.bundleURL?.path,
                                                regular: a.activationPolicy == .regular)
        }
        let useTop = UserDefaults.standard.object(forKey: Prefs.useTopKey) as? Bool ?? true

        let sampler = topSampler
        queue.async { [weak self] in
            let mem = SystemMemory.read()
            let procs = ProcessScanner.scan(apps: apps, top: useTop ? sampler : nil)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.memory = mem
                self.processes = procs
                if let m = mem {
                    self.historySeq += 1
                    self.history.append(HistoryPoint(id: self.historySeq, date: Date(), usedPercent: m.usedFraction * 100,
                                                     pressurePercent: m.pressurePercent))
                    if self.history.count > self.maxHistory { self.history.removeFirst(self.history.count - self.maxHistory) }
                }
                self.busy = false
                let w = self.waiting
                self.waiting = []
                w.forEach { $0() }
            }
        }
    }

    /// 作废缓存的 top 结果,让下一轮扫描重新运行 top(进程表变化后用)
    func invalidateTop() {
        queue.async { [weak self] in self?.topSampler.invalidate() }
    }

    /// 执行完释放操作后,等一会儿再采样,对比前后
    func reportChange(since before: MemorySnapshot?, after delay: Double, completion: @escaping (String) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            // 先让 top 重跑,对比里的系统进程数值才是操作后的
            self.invalidateTop()
            // 刚好有一次采样在进行时,它可能是操作前开始的,所以再多等一次
            self.refresh {
                self.refresh {
                    guard let b = before, let a = self.memory else { completion(""); return }
                    completion(describeChange(before: b, after: a))
                }
            }
        }
    }

    /// 清理磁盘缓存:运行系统自带的 /usr/sbin/purge(需要管理员密码)
    func purge(completion: @escaping (String) -> Void) {
        guard !purging else { return }
        purging = true
        let before = memory
        AdminRunner.run("/usr/sbin/purge") { [weak self] ok, msg in
            guard ok else {
                self?.purging = false
                completion(tr("没有执行:", "Not run: ") + msg)
                return
            }
            guard let self else {
                completion("")
                return
            }
            self.reportChange(since: before, after: 1) { text in
                self.purging = false
                completion(text)
            }
        }
    }

    /// 退出一批应用(优雅退出,有未保存文档的应用会自己弹窗询问)
    func quitApps(_ rows: [Row], completion: @escaping (String) -> Void) {
        let before = memory
        invalidateTop()   // 进程表变了,下一轮直接用新的 top 结果
        // 再检查一次:受保护进程、自己和访达一律不退出。
        // 应用拒绝正常退出、或 NSRunningApplication 已经拿不到时,退回 SIGTERM,与主窗口的退出路径一致。
        let lookup = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let candidates = rows.filter { ProcessKiller.isQuitCandidate($0, lookup: lookup) }
        _ = ProcessKiller.quit(candidates, force: false, lookup: lookup)
        reportChange(since: before, after: 3, completion: completion)
    }
}
