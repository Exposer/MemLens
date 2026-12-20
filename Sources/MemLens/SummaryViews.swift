import SwiftUI
import Charts

struct Segment: Identifiable {
    let id: String
    let name: String
    let value: UInt64
    let color: Color
    let help: String
}

extension MemorySnapshot {
    var segments: [Segment] {
        [
            Segment(id: "app", name: tr("App 内存", "App Memory"), value: appMemory, color: .blue,
                    help: tr("各程序自己申请并正在使用的内存", "Memory programs allocated and are using")),
            Segment(id: "wired", name: tr("联动内存", "Wired"), value: wired, color: .orange,
                    help: tr("内核和驱动锁定的内存,不能被压缩或换出", "Locked by the kernel and drivers; can't be compressed or swapped")),
            Segment(id: "comp", name: tr("被压缩", "Compressed"), value: compressed, color: .purple,
                    help: tr("压缩后占用的物理内存;压缩前为 \(fmtBytes(compressedOriginal))",
                             "Physical memory used by compressed data; \(fmtBytes(compressedOriginal)) before compression")),
            Segment(id: "cache", name: tr("已缓存文件", "Cached Files"), value: cachedFiles, color: .teal,
                    help: tr("最近读过的文件缓存,有程序需要时系统会立即回收", "Recently used file data; reclaimed instantly when needed")),
            Segment(id: "free", name: tr("空闲", "Free"), value: freePages, color: Color.secondary.opacity(0.45),
                    help: tr("完全没有被使用的内存", "Completely unused memory")),
        ]
    }
}

struct SummaryPanel: View {
    @EnvironmentObject var monitor: MemoryMonitor

    var body: some View {
        if let m = monitor.memory {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(tr("内存", "Memory")).font(.title2.bold())
                        Text("\(fmtBytes(m.used)) / \(fmtBytes(m.total))")
                            .font(.title3.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        PressureBadge(level: m.pressure, percent: m.pressurePercent)
                    }
                    MemoryBar(snapshot: m).frame(height: 22)
                    LegendRow(snapshot: m)
                    HStack(spacing: 18) {
                        StatText(title: tr("可用", "Available"), value: fmtBytes(m.available),
                                 help: tr("空闲 + 可回收的缓存", "Free + reclaimable cache"))
                        StatText(title: tr("交换", "Swap"), value: "\(fmtBytes(m.swapUsed)) / \(fmtBytes(m.swapTotal))",
                                 help: tr("写到磁盘上的内存。持续增长说明物理内存不够用了", "Memory written to disk. Steady growth means RAM is short"))
                        StatText(title: tr("非活跃", "Inactive"), value: fmtBytes(m.inactive),
                                 help: tr("最近没用到、可优先回收的页", "Pages not used recently, reclaimed first"))
                    }
                }
                HistoryChart(points: monitor.history)
                    .frame(width: 280, height: 130)
            }
        } else {
            HStack { ProgressView(); Text(tr("正在读取…", "Reading…")) }
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }
}

struct MemoryBar: View {
    let snapshot: MemorySnapshot

    var body: some View {
        let segs = snapshot.segments
        let sum = segs.reduce(UInt64(0)) { $0 + $1.value }
        let denom = Double(max(snapshot.total, sum, 1))
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(segs) { s in
                    Rectangle()
                        .fill(s.color)
                        .frame(width: max(0, geo.size.width * CGFloat(Double(s.value) / denom) - 1))
                        .help("\(s.name): \(fmtBytes(s.value))")
                }
                Spacer(minLength: 0)
            }
        }
        .background(Color.secondary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct LegendRow: View {
    let snapshot: MemorySnapshot

    var body: some View {
        let segs = snapshot.segments
        // 一行放得下就一行;放不下换成 3 列 / 2 列网格,文字永远不截断
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                ForEach(segs) { LegendItem(segment: $0) }
            }
            LegendGrid(segments: segs, columns: 3)
            LegendGrid(segments: segs, columns: 2)
        }
    }
}

private struct LegendGrid: View {
    let segments: [Segment]
    let columns: Int

    var body: some View {
        let rows = stride(from: 0, to: segments.count, by: columns).map {
            Array(segments[$0..<min($0 + columns, segments.count)])
        }
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            ForEach(rows.indices, id: \.self) { i in
                GridRow {
                    ForEach(rows[i]) { LegendItem(segment: $0) }
                }
            }
        }
    }
}

private struct LegendItem: View {
    let segment: Segment

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(segment.color).frame(width: 10, height: 10)
            Text(segment.name).foregroundStyle(.secondary)
            Text(fmtBytes(segment.value)).monospacedDigit()
        }
        .font(.callout)
        .lineLimit(1)
        .fixedSize()
        .help(segment.help)
    }
}

struct StatText: View {
    let title: String
    let value: String
    let help: String

    var body: some View {
        HStack(spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
        .font(.callout)
        .help(help)
    }
}

struct PressureBadge: View {
    let level: PressureLevel
    let percent: Double

    var color: Color {
        switch level {
        case .normal: return .green
        case .warning: return .yellow
        case .critical: return .red
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(tr("内存压力:", "Pressure: ") + level.title)
            Text("\(Int(percent.rounded()))%").monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(color.opacity(0.15), in: Capsule())
        .help(tr("macOS 判断内存是否紧张的指标。绿色时不需要释放内存,即使「空闲」很少",
                 "macOS's own measure of memory strain. While green there's no need to free memory, even if Free looks small"))
    }
}

struct HistoryChart: View {
    let points: [HistoryPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Label(tr("已使用 %", "Used %"), systemImage: "square.fill").foregroundStyle(.blue)
                Label(tr("压力 %", "Pressure %"), systemImage: "minus").foregroundStyle(.green)
            }
            .font(.caption)
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("t", p.date), y: .value("used", p.usedPercent))
                        .foregroundStyle(Color.blue.opacity(0.25))
                }
                ForEach(points) { p in
                    LineMark(x: .value("t", p.date), y: .value("pressure", p.pressurePercent))
                        .foregroundStyle(Color.green)
                }
            }
            .chartYScale(domain: 0...100)
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(values: [0, 50, 100]) }
        }
    }
}
