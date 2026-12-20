import XCTest
@testable import MemLens

final class TopParserTests: XCTestCase {
    func testParseSize() {
        XCTAssertEqual(TopParser.parseSize("12B"), 12)
        XCTAssertEqual(TopParser.parseSize("640K"), 640 * 1024)
        XCTAssertEqual(TopParser.parseSize("98M+"), 98 * 1024 * 1024)
        XCTAssertEqual(TopParser.parseSize("1536M-"), 1536 * 1024 * 1024)
        XCTAssertEqual(TopParser.parseSize("2G"), 2 * 1024 * 1024 * 1024)
        XCTAssertEqual(TopParser.parseSize("1.5G"), UInt64(1.5 * 1024 * 1024 * 1024))
        XCTAssertEqual(TopParser.parseSize("4096"), 4096)
        XCTAssertEqual(TopParser.parseSize("0B"), 0)
        XCTAssertNil(TopParser.parseSize("N/A"))
        XCTAssertNil(TopParser.parseSize("999999999999999999999999999999999999999999T"))
        XCTAssertNil(TopParser.parseSize("1e309G"))
        XCTAssertNil(TopParser.parseSize(""))
    }

    func testParseOutputSkipsHeader() {
        let out = """
        Processes: 612 total, 3 running, 609 sleeping, 3214 threads
        2026/12/09 10:00:00
        PhysMem: 31G used (3912M wired, 2501M compressor), 489M unused.

        PID    MEM
        0      52M
        412    1104M+
        98765  12K-
        abc    1M
        """
        let map = TopParser.parse(out)
        XCTAssertEqual(map[0], 52 * 1024 * 1024)
        XCTAssertEqual(map[412], 1104 * 1024 * 1024)
        XCTAssertEqual(map[98765], 12 * 1024)
        XCTAssertEqual(map.count, 3)
    }
}

final class TopSamplerTests: XCTestCase {
    func testEmptyResultIsCachedUntilMaxAge() {
        var now: TimeInterval = 0
        var samples = 0
        let sampler = TopSampler(maxAge: 10, minAge: 3, sample: {
            samples += 1
            return [:]
        }, clock: { now })

        XCTAssertEqual(sampler.footprints(for: [10]), [:])
        now = 1
        XCTAssertEqual(sampler.footprints(for: [10]), [:])
        XCTAssertEqual(samples, 1)
        now = 10
        XCTAssertEqual(sampler.footprints(for: [10]), [:])
        XCTAssertEqual(samples, 2)
    }

    func testNewMissingPIDRefreshesAfterMinimumAge() {
        var now: TimeInterval = 0
        var samples = 0
        let sampler = TopSampler(maxAge: 10, minAge: 3, sample: {
            samples += 1
            return [10: 100]
        }, clock: { now })

        _ = sampler.footprints(for: [10])
        now = 2
        _ = sampler.footprints(for: [10, 11])
        XCTAssertEqual(samples, 1)
        now = 3
        _ = sampler.footprints(for: [10, 11])
        XCTAssertEqual(samples, 2)
    }

    func testPIDMissingFromTopIsNotAskedRepeatedly() {
        var now: TimeInterval = 0
        var samples = 0
        let sampler = TopSampler(maxAge: 10, minAge: 3, sample: {
            samples += 1
            return [10: 100]
        }, clock: { now })

        _ = sampler.footprints(for: [10])
        now = 3
        _ = sampler.footprints(for: [10, 11])   // 11 没在 top 结果里,重跑一次
        XCTAssertEqual(samples, 2)
        now = 7
        _ = sampler.footprints(for: [10, 11])   // 上次已问过 11,不再提前重跑
        XCTAssertEqual(samples, 2)
        now = 13
        _ = sampler.footprints(for: [10, 11])   // 超过 maxAge 才重跑
        XCTAssertEqual(samples, 3)
    }
}

final class GroupingTests: XCTestCase {
    func testAppBundlePathTakesOutermostApp() {
        XCTAssertEqual(ProcessScanner.appBundlePath(fromExecutable:
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"),
            "/Applications/Google Chrome.app")
        XCTAssertEqual(ProcessScanner.appBundlePath(fromExecutable: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"),
                       "/System/Library/CoreServices/Finder.app")
        XCTAssertNil(ProcessScanner.appBundlePath(fromExecutable: "/usr/sbin/cfprefsd"))
        XCTAssertNil(ProcessScanner.appBundlePath(fromExecutable: ""))
    }

    private func proc(_ pid: pid_t, _ name: String, bundle: String?, main: Bool = false,
                      fp: UInt64, source: ProcInfo.Source = .direct) -> ProcInfo {
        ProcInfo(pid: pid, ppid: 1, uid: 501, user: "max", name: name,
                 path: bundle.map { "\($0)/Contents/MacOS/\(name)" } ?? "/usr/bin/\(name)",
                 bundlePath: bundle, appName: bundle == nil ? nil : "Chrome",
                 isRunningApp: main, isBundleMain: main && bundle != nil, isRegularApp: main, footprint: fp, resident: fp, source: source)
    }

    func testGroupsHelpersUnderApp() {
        let b = "/Applications/Google Chrome.app"
        let procs = [
            proc(10, "Google Chrome", bundle: b, main: true, fp: 500),
            proc(11, "Google Chrome Helper", bundle: b, fp: 300),
            proc(12, "Google Chrome Helper", bundle: b, fp: 200, source: .top),
            proc(20, "node", bundle: nil, fp: 50),
        ]
        let rows = ProcessGrouper.rows(from: procs, grouped: true, query: "")
        XCTAssertEqual(rows.count, 2)
        let chrome = rows.first { $0.id == "g:\(b)" }!
        XCTAssertEqual(chrome.name, "Chrome")
        XCTAssertEqual(chrome.footprint, 1000)
        XCTAssertEqual(chrome.appPID, 10)
        XCTAssertEqual(chrome.processCount, 3)
        XCTAssertEqual(chrome.estimatedCount, 1)
        XCTAssertEqual(chrome.children?.count, 3)

        let flat = ProcessGrouper.rows(from: procs, grouped: false, query: "")
        XCTAssertEqual(flat.count, 4)
        XCTAssertNil(flat.first { $0.pids == [11] }?.appPID, "Helper 本身不是应用主进程")
    }

    func testSearchMatchesAppNameAndPID() {
        let procs = [proc(10, "Google Chrome Helper", bundle: "/Applications/Google Chrome.app", fp: 1),
                     proc(20, "node", bundle: nil, fp: 1)]
        XCTAssertEqual(ProcessGrouper.rows(from: procs, grouped: false, query: "chrome").count, 1)
        XCTAssertEqual(ProcessGrouper.rows(from: procs, grouped: false, query: "20").first?.pids, [20])
        XCTAssertEqual(ProcessGrouper.rows(from: procs, grouped: false, query: "2").first?.pids, [20])
        XCTAssertEqual(ProcessGrouper.rows(from: procs, grouped: false, query: "max").count, 2)
    }

    func testGroupedRowShowsRepresentativePID() {
        let b = "/Applications/Google Chrome.app"
        let procs = [
            proc(10, "Google Chrome", bundle: b, main: true, fp: 500),
            proc(11, "Google Chrome Helper", bundle: b, fp: 300),
            proc(20, "node", bundle: nil, fp: 50),
            proc(21, "node", bundle: nil, fp: 40),
        ]
        let rows = ProcessGrouper.rows(from: procs, grouped: true, query: "")
        XCTAssertEqual(rows.first { $0.id == "g:\(b)" }?.pidText, "10")
        XCTAssertEqual(rows.first { $0.name == "node" }?.pidText, "20")
    }

    func testSingleProcessAppHasNoChildren() {
        let rows = ProcessGrouper.rows(from: [proc(5, "Finder", bundle: "/System/Library/CoreServices/Finder.app", main: true, fp: 1)],
                                       grouped: true, query: "")
        XCTAssertEqual(rows.first?.appPID, 5)
        XCTAssertNil(rows.first?.children)
    }

    func testOutermostBundle() {
        XCTAssertEqual(ProcessScanner.outermostBundle(
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app"),
            "/Applications/Google Chrome.app")
        XCTAssertEqual(ProcessScanner.outermostBundle("/Applications/Safari.app"), "/Applications/Safari.app")
        XCTAssertEqual(ProcessScanner.outermostBundle("/Applications/Safari.app/"), "/Applications/Safari.app")
        XCTAssertNil(ProcessScanner.outermostBundle("/usr/libexec/foo"))
    }

    func testRegisteredHelperAppDoesNotBecomeMain() {
        let b = "/Applications/Google Chrome.app"
        // Helper.app 也登记在 NSWorkspace 里(isRunningApp),但不是最外层 .app 的主进程
        let helper = ProcInfo(pid: 11, ppid: 10, uid: 501, user: "max", name: "Google Chrome Helper",
                              path: "\(b)/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper",
                              bundlePath: b, appName: "Google Chrome Helper",
                              isRunningApp: true, isBundleMain: false, isRegularApp: false,
                              footprint: 900, resident: 900, source: .direct)
        let procs = [helper, proc(10, "Google Chrome", bundle: b, main: true, fp: 100)]
        let rows = ProcessGrouper.rows(from: procs, grouped: true, query: "")
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].appPID, 10)
        XCTAssertEqual(rows[0].name, "Chrome")
    }

    func testDedupeDropsChildrenOfSelectedGroup() {
        let b = "/Applications/X.app"
        let procs = [proc(1, "a", bundle: b, main: true, fp: 1), proc(2, "b", bundle: b, fp: 9), proc(3, "c", bundle: nil, fp: 100)]
        let rows = ProcessGrouper.rows(from: procs, grouped: true, query: "")
        let lookup = ProcessGrouper.flatten(rows)
        let picked = ["g:\(b)", "p:2", "p:3", "p:3"].compactMap { lookup[$0] }
        XCTAssertEqual(ProcessGrouper.dedupe(picked).map(\.id), ["g:\(b)", "p:3"])
    }

    func testSortIsRecursive() {
        let b = "/Applications/X.app"
        let procs = [proc(1, "a", bundle: b, fp: 1), proc(2, "b", bundle: b, fp: 9), proc(3, "c", bundle: nil, fp: 100)]
        let sorted = ProcessGrouper.sort(ProcessGrouper.rows(from: procs, grouped: true, query: ""),
                                         by: [KeyPathComparator(\Row.footprint, order: .reverse)])
        XCTAssertEqual(sorted.first?.pids, [3])
        XCTAssertEqual(sorted.last?.children?.first?.pids, [2])
    }
}

final class FormatTests: XCTestCase {
    func testFmtBytes() {
        XCTAssertEqual(fmtBytes(512), "512 B")
        XCTAssertEqual(fmtBytes(300 * 1024 * 1024), "300 MB")
        XCTAssertEqual(fmtBytes(3 * 1024 * 1024 * 1024 / 2), "1.50 GB")
        XCTAssertEqual(fmtBytes(1024 * 1024 * 1024 - 1), "1.00 GB")
        XCTAssertEqual(fmtBytes(1024 * 1024 - 1), "1 MB")
        XCTAssertEqual(fmtDelta(100 * 1024 * 1024, 300 * 1024 * 1024), "+200 MB")
        XCTAssertEqual(fmtDelta(300 * 1024 * 1024, 100 * 1024 * 1024), "−200 MB")
    }
}

final class MemorySnapshotTests: XCTestCase {
    private func snapshot(free: UInt64, purgeable: UInt64, internalPages: UInt64,
                          external: UInt64, wired: UInt64, compressed: UInt64) -> MemorySnapshot {
        MemorySnapshot(total: 1000, freePages: free, active: 100, inactive: 100, speculative: 10,
                       wired: wired, compressed: compressed, compressedOriginal: compressed * 2,
                       purgeable: purgeable, external: external, internalPages: internalPages,
                       swapUsed: 0, swapTotal: 0, pressure: .normal, pressurePercent: 20)
    }

    func testMemoryAccountingMatchesActivityMonitor() {
        let m = snapshot(free: 100, purgeable: 20, internalPages: 350, external: 300, wired: 200, compressed: 50)
        XCTAssertEqual(m.appMemory, 330)      // 匿名页 − 可清除页
        XCTAssertEqual(m.cachedFiles, 320)    // 文件页 + 可清除页
        XCTAssertEqual(m.used, 580)           // App + 联动 + 压缩
        XCTAssertEqual(m.available, 420)      // 总量 − 已使用
        XCTAssertEqual(m.segments.reduce(0) { $0 + $1.value }, 1000)
    }

    func testPurgeableLargerThanInternalDoesNotUnderflow() {
        let m = snapshot(free: 100, purgeable: 20, internalPages: 10, external: 300, wired: 200, compressed: 50)
        XCTAssertEqual(m.appMemory, 0)
        XCTAssertEqual(m.used, 250)
    }
}

final class KillerTests: XCTestCase {
    private func proc(_ pid: pid_t, _ name: String, path: String, app: Bool = true) -> ProcInfo {
        ProcInfo(pid: pid, ppid: 1, uid: 501, user: "max", name: name, path: path,
                 bundlePath: nil, appName: nil, isRunningApp: app, isBundleMain: false, isRegularApp: app,
                 footprint: 1, resident: 1, source: .direct)
    }

    func testQuitCandidatesExcludeProtectedFinderAndSelf() {
        let procs = [
            proc(500, "Notes", path: "/usr/bin/Notes"),
            proc(501, "Finder", path: ProcessKiller.finderPath),
            proc(502, "loginwindow", path: "/usr/bin/loginwindow"),
            proc(getpid(), "MemLens", path: "/usr/bin/MemLens"),
        ]
        let lookup = Dictionary(uniqueKeysWithValues: procs.map { ($0.pid, $0) })
        let ok = procs.filter { ProcessKiller.isQuitCandidate(Row(process: $0), lookup: lookup) }.map(\.pid)
        XCTAssertEqual(ok, [500])
    }
}
