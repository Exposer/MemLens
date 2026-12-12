import Foundation
import Darwin

/// 内存压力:kern.memorystatus_vm_pressure_level,1 正常 / 2 警告 / 4 严重
enum PressureLevel: Int {
    case normal = 1, warning = 2, critical = 4

    var title: String {
        switch self {
        case .normal: return tr("正常", "Normal")
        case .warning: return tr("偏高", "Warning")
        case .critical: return tr("严重", "Critical")
        }
    }
}

/// 一次系统内存快照。口径与「活动监视器 › 内存」一致:
/// - App 内存 = 匿名页 − 可清除页
/// - 已使用 = App 内存 + 联动(wired) + 压缩
/// - 已缓存文件 = 文件页 + 可清除页(系统随时可回收,不算“被占用”)
struct MemorySnapshot {
    var total: UInt64
    var freePages: UInt64        // 真正空闲的页
    var active: UInt64
    var inactive: UInt64
    var speculative: UInt64
    var wired: UInt64
    var compressed: UInt64       // 压缩器实际占用的物理内存
    var compressedOriginal: UInt64 // 被压缩的数据压缩前的大小
    var purgeable: UInt64
    var external: UInt64         // 文件页
    var internalPages: UInt64    // 匿名页
    var swapUsed: UInt64
    var swapTotal: UInt64
    var pressure: PressureLevel
    /// 0–100:越高越紧张;kern.memorystatus_level 是「可用内存百分比」,这里用 100 减去它
    /// 0–100: higher means more strain; kern.memorystatus_level is the available-memory percentage, so this is 100 minus it
    var pressurePercent: Double

    var appMemory: UInt64 { internalPages > purgeable ? internalPages - purgeable : 0 }
    var cachedFiles: UInt64 { external + purgeable }
    var used: UInt64 { appMemory + wired + compressed }
    /// 除去“已使用”的部分(空闲 + 缓存),也就是还能给新程序用的
    var available: UInt64 { total > used ? total - used : 0 }
    var usedFraction: Double { total == 0 ? 0 : min(1, Double(used) / Double(total)) }
}

enum SystemMemory {
    private static let host = mach_host_self()

    static func read() -> MemorySnapshot? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        var ps: vm_size_t = 0
        host_page_size(host, &ps)
        let page = UInt64(ps == 0 ? 16384 : ps)
        func bytes(_ v: UInt32) -> UInt64 { UInt64(v) * page }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) != 0 { swap = xsw_usage() }

        let level = sysctlInt32("kern.memorystatus_vm_pressure_level") ?? 1
        let freeLevel = sysctlInt32("kern.memorystatus_level") ?? 100

        return MemorySnapshot(
            total: ProcessInfo.processInfo.physicalMemory,
            // free_count 里包含 speculative 页(vm_stat 也会减掉),它们已算在「已缓存文件」里,不能重复计
            freePages: bytes(stats.free_count > stats.speculative_count ? stats.free_count - stats.speculative_count : 0),
            active: bytes(stats.active_count),
            inactive: bytes(stats.inactive_count),
            speculative: bytes(stats.speculative_count),
            wired: bytes(stats.wire_count),
            compressed: bytes(stats.compressor_page_count),
            compressedOriginal: UInt64(stats.total_uncompressed_pages_in_compressor) * page,
            purgeable: bytes(stats.purgeable_count),
            external: bytes(stats.external_page_count),
            internalPages: bytes(stats.internal_page_count),
            swapUsed: swap.xsu_used,
            swapTotal: swap.xsu_total,
            pressure: PressureLevel(rawValue: Int(level)) ?? .normal,
            pressurePercent: Double(max(0, min(100, 100 - Int(freeLevel))))
        )
    }

    static func sysctlInt32(_ name: String) -> Int32? {
        var v: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? v : nil
    }
}
