import Charts
import SwiftData
import SwiftUI

struct TrendsTab: View {
    @State private var selection: String?

    var body: some View {
        NavigationSplitView {
            TrendMetricList(selection: $selection)
                .navigationTitle("趋势")
                .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
        } detail: {
            NavigationStack {
                Group {
                    if let selection {
                        MetricTrendView(canonicalName: selection)
                    } else {
                        TrendsPlaceholder()
                    }
                }
                .archiveDestinations()
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}

struct MacTrendsPane: View {
    @State private var selection: String?

    var body: some View {
        HStack(spacing: 0) {
            TrendMetricList(selection: $selection)
                .frame(width: 300)
            Divider()
            Group {
                if let selection {
                    MetricTrendView(canonicalName: selection)
                } else {
                    TrendsPlaceholder()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.paper)
    }
}

struct TrendsPlaceholder: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 36))
                .foregroundStyle(Theme.accent)
            Text("选一个指标")
                .font(.title3.weight(.semibold))
            Text("同名项目的历次数值会画在这里。超出当次参考区间的点会标出来。")
                .font(.callout)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
    }
}

struct TrendMetricList: View {
    @Binding var selection: String?
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]
    @State private var query = ""

    private var series: [TrendSeries] {
        let all = TrendBuilder.series(from: TrendBuilder.rows(from: reports))
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return all }
        return all.filter {
            $0.displayName.localizedStandardContains(keyword) || $0.canonicalName.localizedStandardContains(keyword)
        }
    }

    private var attention: [TrendSeries] {
        series.filter { $0.latest?.status.isOutside == true }
    }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        phoneBody
        #endif
    }

    private var macBody: some View {
        VStack(spacing: 0) {
            Text("趋势")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 16)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.muted)
                TextField("搜索指标", text: $query)
                    .textFieldStyle(.plain)
            }
            .padding(8)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if series.isEmpty {
                        Text(reports.isEmpty ? "还没有可比较的数值" : "没有符合的指标")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Text("在档案里为同名指标填上结果后，这里会列出每次检查的变化。")
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                    } else {
                        ForEach(series) { item in
                            Button {
                                selection = item.canonicalName
                            } label: {
                                TrendMetricRow(series: item)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        selection == item.canonicalName ? Theme.accent.opacity(0.14) : Theme.card,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
    }

    private var phoneBody: some View {
        List(selection: $selection) {
            if series.isEmpty {
                ContentUnavailableView {
                    Label(reports.isEmpty ? "还没有可比较的数值" : "没有符合的指标", systemImage: "chart.xyaxis.line")
                } description: {
                    Text("在档案里为同名指标填上结果后，这里会列出每次检查的变化。")
                }
                .listRowBackground(Color.clear)
            } else {
                if !attention.isEmpty {
                    Section("最近一次超出参考") {
                        ForEach(attention) { item in
                            TrendMetricRow(series: item)
                                .tag(item.canonicalName as String?)
                        }
                    }
                }
                Section(attention.isEmpty ? "全部指标" : "其余指标") {
                    ForEach(series.filter { item in !attention.contains { $0.canonicalName == item.canonicalName } }) { item in
                        TrendMetricRow(series: item)
                            .tag(item.canonicalName as String?)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
        .searchable(text: $query, prompt: "搜索指标")
    }
}

private struct TrendMetricRow: View {
    var series: TrendSeries

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(series.displayName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if let latest = series.latest {
                    StatusBadge(status: latest.status)
                }
            }
            if let latest = series.latest {
                Text("\(Formatters.day(latest.date))  \(Formatters.number(latest.value)) \(latest.unit)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            Text("\(series.points.count) 次记录")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct MetricTrendView: View {
    var canonicalName: String
    @Query(sort: \ExamReport.examDate, order: .reverse) private var reports: [ExamReport]

    private var series: TrendSeries? {
        TrendBuilder.series(from: TrendBuilder.rows(from: reports)).first { $0.canonicalName == canonicalName }
    }

    var body: some View {
        ScrollView {
            if let series {
                content(series)
                    .padding(16)
            } else {
                ContentUnavailableView {
                    Label("没有这个指标的数值", systemImage: "chart.xyaxis.line")
                } description: {
                    Text("可能只保存了文字结果，或这项已经被删掉。")
                }
            }
        }
        .background(Theme.paper)
        #if os(iOS)
        .navigationTitle(series?.displayName ?? canonicalName)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func content(_ series: TrendSeries) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(series.displayName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
            chartCard(series)
            if series.mixedUnits {
                Text("这些记录的单位不完全相同（\(series.units.joined(separator: "、"))）。图上直接使用原始数值，没有做单位换算。")
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
            }
            if series.points.count < 2 {
                Text("目前只有一次数值。再导入一次同名指标后，才会连成线。")
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(series.points.sorted { $0.date > $1.date }) { point in
                    NavigationLink(value: LibraryRoute.report(point.reportID)) {
                        pointRow(point)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("虚线是最近一次填写了上下限的参考区间。连线只便于查看，不是两次检查之间的测量值。超出范围只按该次自己的参考判断。")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }

    private func chartCard(_ series: TrendSeries) -> some View {
        let guide = series.points.reversed().first { $0.low != nil || $0.high != nil }
        return VStack(alignment: .leading, spacing: 8) {
            Chart {
                if let low = guide?.low {
                    RuleMark(y: .value("下限", low))
                        .foregroundStyle(Theme.accent.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                if let high = guide?.high {
                    RuleMark(y: .value("上限", high))
                        .foregroundStyle(Theme.danger.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                ForEach(series.points) { point in
                    LineMark(
                        x: .value("日期", point.date),
                        y: .value("结果", point.value)
                    )
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.linear)
                }
                ForEach(series.points) { point in
                    PointMark(
                        x: .value("日期", point.date),
                        y: .value("结果", point.value)
                    )
                    .foregroundStyle(point.status.isOutside ? Theme.danger : Theme.accent)
                    .symbolSize(point.status.isOutside ? 110 : 70)
                    .annotation(position: .top) {
                        if point.status.isOutside {
                            Text(point.status.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.danger)
                        }
                    }
                }
            }
            .chartYScale(domain: domain(for: series))
            .frame(height: 240)
            .accessibilityLabel(chartLabel(series))
            if let guide {
                Text("参考 \(Formatters.reference(text: guide.referenceText, low: guide.low, high: guide.high))（取最近一次填写的区间）")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .archiveCard()
    }

    private func pointRow(_ point: TrendPoint) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Formatters.day(point.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(point.reportTitle)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Text("参考 \(Formatters.reference(text: point.referenceText, low: point.low, high: point.high))")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(Formatters.number(point.value)) \(point.unit)")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(point.status.isOutside ? Theme.danger : Theme.ink)
                StatusBadge(status: point.status)
            }
        }
        .archiveCard()
        .accessibilityElement(children: .combine)
    }

    private func domain(for series: TrendSeries) -> ClosedRange<Double> {
        let numbers = series.points.flatMap { [$0.value, $0.low, $0.high].compactMap { $0 } }
        guard let low = numbers.min(), let high = numbers.max() else { return 0...1 }
        if low == high {
            return (low - 1)...(high + 1)
        }
        let pad = (high - low) * 0.18
        return (low - pad)...(high + pad)
    }

    private func chartLabel(_ series: TrendSeries) -> String {
        guard let latest = series.latest else { return series.displayName }
        return "\(series.displayName)趋势，共 \(series.points.count) 次。最近一次 \(Formatters.day(latest.date)) \(Formatters.number(latest.value)) \(latest.unit)，\(latest.status.title)。其中 \(series.outsideCount) 次超出参考区间。"
    }
}
