import Charts
import SwiftUI

enum MetricGroup: String, CaseIterable, Identifiable {
    case temperature = "气温与体感"
    case precipitation = "降水与能见度"
    case wind = "风与气压"
    case air = "空气质量"
    case sky = "日照与月相"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .temperature: return "thermometer.medium"
        case .precipitation: return "cloud.rain"
        case .wind: return "wind"
        case .air: return "aqi.medium"
        case .sky: return "moon.stars"
        }
    }

    func summary(_ report: Forecast, fromCN: Bool) -> String {
        let values = report.metrics
        switch self {
        case .temperature:
            return values.current[.feelsLike].map { "体感 \(metricNumber($0.value, "°", precision: 0))" }
                ?? report.current.feels.map { "体感 \($0)°" }
                ?? "当前 \(report.current.temp)°"
        case .precipitation:
            if let rain = values.day?.values[.precipitation] { return "今日预计 \(metricNumber(rain.value, " mm"))" }
            if let visibility = values.current[.visibility] { return "能见度 \(metricNumber(visibility.value, " km"))" }
            return "暂无数据"
        case .wind:
            if let speed = values.current[.windSpeed] {
                let dir = values.current[.windDirection].map { MetricsDecoder.cardinal($0.value) + " " } ?? ""
                return dir + metricNumber(speed.value, " km/h")
            }
            return "暂无数据"
        case .air:
            if let air = values.air { return "AQI CN \(air.index) · \(air.category)" }
            return fromCN ? "AQI CN 暂无数据" : "AQI CN 需华风爱科"
        case .sky:
            if let uv = values.current[.uv] { return "紫外线 \(metricNumber(uv.value, ""))" }
            if let uv = values.day?.values[.maximumUV] { return "今日最高 UV \(metricNumber(uv.value, ""))" }
            return values.day?.moon ?? MetricsDecoder.estimatedMoon(Date()).name + " · 估算"
        }
    }
}

private func metricNumber(_ value: Double, _ suffix: String, precision: Int = 1) -> String {
    value.formatted(.number.precision(.fractionLength(0...precision)).grouping(.never)) + suffix
}

struct WeatherMetricDetails: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: MetricGroup
    let city: String
    let report: Forecast?
    let fromCN: Bool
    let loading: Bool

    private var data: WeatherMetrics { report?.metrics ?? WeatherMetrics() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(city).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    if loading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在读取补充指标").font(.footnote).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    }
                    switch selection {
                    case .temperature: temperature
                    case .precipitation: precipitation
                    case .wind: wind
                    case .air: air
                    case .sky: sky
                    }
                    if let source = report?.source {
                        Text("天气数据：\(source)。标有「Open-Meteo 补充」的指标单独取自 Open-Meteo。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(Color(red: 0.06, green: 0.13, blue: 0.21).ignoresSafeArea())
            .navigationTitle(selection.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(MetricGroup.allCases) { group in
                            Button {
                                selection = group
                            } label: {
                                Label(group.rawValue, systemImage: selection == group ? "checkmark" : group.icon)
                            }
                        }
                    } label: { Label("切换指标", systemImage: selection.icon) }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var temperature: some View {
        VStack(alignment: .leading, spacing: 14) {
            panel("当前与今日", "thermometer.medium") {
                row("当前气温", report.map { "\($0.current.temp) °C" })
                measurement("当前体感", data.current[.feelsLike], " °C", rawFallback: report?.current.feels.map { Double($0) })
                measurement("今日平均气温（预报）", data.day?.values[.average], " °C")
                row("今日最高 / 最低", report?.days.first.map { "\($0.high)° / \($0.low)°" })
            }
            trend("未来每日平均气温", .average, "°C")
        }
    }

    private var precipitation: some View {
        VStack(alignment: .leading, spacing: 14) {
            panel("降水", "drop") {
                measurement("过去 1 小时降水（实况）", data.current[.recentHourRain], " mm")
                measurement("过去 24 小时降水（实况）", data.current[.recentDayRain], " mm")
                measurement("今日预计累计降水", data.day?.values[.precipitation], " mm")
                measurement("今日最高降水概率", data.day?.values[.chance], "%", rawFallback: report?.days.first?.rain.map { Double($0) })
                Text("概率表示发生降水的可能性；累计量用毫米表示。").font(.footnote).foregroundStyle(.secondary)
            }
            panel("能见度与湿度", "eye") {
                measurement("当前能见度", data.current[.visibility], " km")
                measurement("相对湿度", data.current[.humidity], "%", rawFallback: report?.current.humidity.map { Double($0) })
            }
            trend("未来每日预计累计降水", .precipitation, "mm")
        }
    }

    private var wind: some View {
        panel("风速、风向与气压", "wind") {
            measurement("当前风速", data.current[.windSpeed], " km/h", rawFallback: report?.current.wind.map { Double($0) })
            if let direction = data.current[.windDirection] {
                let azimuth = direction.value == 360 ? 0 : direction.value
                row("风向（来向）", "\(MetricsDecoder.cardinal(azimuth)) · \(metricNumber(azimuth, "°", precision: 0))", direction.isOpenMeteoSupplement)
            } else {
                row("风向（来向）", nil)
            }
            measurement("阵风", data.current[.windGust], " km/h")
            measurement(data.pressureName, data.current[.pressure], " hPa")
        }
    }

    private var air: some View {
        panel("中国空气质量指数", "aqi.medium") {
            if let aq = data.air {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(aq.index)").font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                    Text(aq.category).font(.title3.weight(.medium))
                }.accessibilityElement(children: .combine)
                airGauge(aq)
                if let updated = aq.updated {
                    Text("观测时间：\(updated)").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(["PM2.5", "PM10", "O₃", "NO₂", "SO₂", "CO"], id: \.self) { key in
                    let unit = key == "CO" ? " mg/m³" : " μg/m³"
                    row(key, aq.pollutants[key].map { metricNumber($0, unit, precision: 2) })
                }
                Text("数据来源：华风爱科。").font(.footnote).foregroundStyle(.secondary)
            } else {
                row("AQI CN", nil)
                Text(fromCN ? "华风爱科没有返回此地的中国 AQI，可能与区域覆盖、接口权限或网络有关。" : "切换到华风爱科可以尝试读取中国 AQI。Open-Meteo 的其他 AQI 口径不会当成中国 AQI 展示。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func airGauge(_ aq: AirQualityCN) -> some View {
        GeometryReader { geometry in
            let ratio = Double(aq.index) / 500.0
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(stops: [
                        .init(color: .green, location: 0), .init(color: .yellow, location: 0.2),
                        .init(color: .orange, location: 0.3), .init(color: .red, location: 0.4),
                        .init(color: .purple, location: 0.6), .init(color: Color(red: 0.53, green: 0.15, blue: 0.25), location: 1)
                    ], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 5)
                Circle().fill(.white).frame(width: 10, height: 10)
                    .offset(x: max(0, geometry.size.width - 10) * CGFloat(ratio))
            }.frame(height: 14)
        }.frame(height: 14).accessibilityHidden(true)
    }

    private var sky: some View {
        let moon = data.day?.moon
        let approx = MetricsDecoder.estimatedMoon(Date())
        let idx = moon.flatMap { MetricsDecoder.phases.firstIndex(of: $0) }
        return VStack(alignment: .leading, spacing: 14) {
            panel("日照与紫外线", "sun.max") {
                measurement("当前紫外线指数", data.current[.uv], "")
                measurement("今日最高紫外线指数（预报）", data.day?.values[.maximumUV], "")
                row("日出", data.day?.sunrise?.value, data.day?.sunrise?.isOpenMeteoSupplement ?? false)
                row("日落", data.day?.sunset?.value, data.day?.sunset?.isOpenMeteoSupplement ?? false)
            }
            panel("月相", "moon.stars") {
                Label(moon ?? approx.name, systemImage: idx.map { MetricsDecoder.moonIcons[$0] } ?? approx.symbol)
                    .font(.title2.weight(.medium)).symbolRenderingMode(.hierarchical)
                Text(moon != nil ? "数据来源：华风爱科。" : "根据朔望月周期在本机粗略估算，不代表天文精确时刻。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func trend(_ title: String, _ field: DailyMeasure, _ unit: String) -> some View {
        let available = data.days.filter { $0.values[field] != nil }
        return panel(title, "chart.xyaxis.line") {
            if available.count >= 2 {
                let allValues = available.compactMap { $0.values[field]?.value }
                let lower = field == .precipitation ? 0 : ((allValues.min() ?? 0).rounded(.down) - 1)
                let upper = max(lower + 1, (allValues.max() ?? 0).rounded(.up) + 1)
                Chart(available, id: \.date) { item in
                    if let value = item.values[field]?.value {
                        BarMark(x: .value("日期", String(item.date.suffix(5))),
                                yStart: .value("刻度起点", lower), yEnd: .value(unit, value))
                            .foregroundStyle(Color.cyan.gradient)
                    }
                }
                .chartYScale(domain: lower...upper)
                .frame(height: 105)
                .accessibilityHidden(true)
            }
            if data.days.isEmpty { row("暂无预报", nil) }
            ForEach(data.days, id: \.date) { item in
                measurement(String(item.date.suffix(5)), item.values[field], " " + unit)
            }
        }
    }

    private func panel<Content: View>(_ title: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func measurement(_ title: String, _ value: MetricReading<Double>?, _ unit: String, rawFallback: Double? = nil) -> some View {
        row(title, (value?.value ?? rawFallback).map { metricNumber($0, unit) }, value?.isOpenMeteoSupplement ?? false)
    }

    private func row(_ title: String, _ value: String?, _ supplement: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                if let value { Text(value).foregroundStyle(.primary).monospacedDigit() }
                else { Text("暂无数据").foregroundStyle(.secondary) }
                if supplement {
                    Text("Open-Meteo 补充").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }.font(.subheadline).accessibilityElement(children: .combine)
    }
}
