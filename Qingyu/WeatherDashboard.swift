import SwiftUI
import Charts

struct DashboardOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct WeatherDashboard: View {
    let report: Forecast
    let alerts: [WeatherAlert]
    let warningFetchedAt: Date?
    let warningStale: Bool
    let hourly: HourlyWeatherReport?
    let history: HistoricalHighs?
    let forecastLoading: Bool
    let air: ModuleSnapshot<AirQualityCN>?
    let airNote: String?
    let openAlerts: () -> Void
    let openHourly: () -> Void
    let openMetrics: (MetricGroup) -> Void
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .caption) private var hourColumnWidth: CGFloat = 52
    @ScaledMetric(relativeTo: .title3) private var hourDryHeight: CGFloat = 25
    @ScaledMetric(relativeTo: .title3) private var hourWetHeight: CGFloat = 39
    @ScaledMetric(relativeTo: .title3) private var dailyRowHeight: CGFloat = 38
    @ScaledMetric(relativeTo: .subheadline) private var dailyIconWidth: CGFloat = 34

    private var metrics: WeatherMetrics { report.metrics }
    private var today: DailyMetricReport? {
        metrics.days.first { $0.date == DashboardCalendar.dayKey(.now) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompactWarningCard(alerts: alerts, fetchedAt: warningFetchedAt, stale: warningStale, action: openAlerts)
            QWeatherAirCard(sample: air, note: airNote) { openMetrics(.air) }
            hourlyRail
            if !report.days.isEmpty { week }
            else {
                Label("逐日预报暂无数据", systemImage: "calendar")
                    .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).weatherPanel(radius: 23)
            }
            wind
            moon
            tiles
        }
    }

    private struct HourItem: Identifiable {
        var id: String
        var title: String
        var icon: String
        var chance: Int? = nil
        var value: String
        var description: String
        var tint: Color
    }

    private func forecastHours(_ input: HourlyWeatherReport?) -> [HourItem] {
        var items = [HourItem(id: "now", title: "现在", icon: symbol(report.current.icon),
                              value: "\(report.current.temp)°", description: report.current.text, tint: .white)]
        guard let input, let last = input.points.last?.time else { return items }
        let now = Date.now
        let hourRows: [(Date, HourItem)] = input.points.filter { $0.time > now }.map { hour in
            (hour.time, HourItem(id: String(hour.time.timeIntervalSince1970),
                                title: DashboardCalendar.clock(hour.time, zone: input.timeZone), icon: symbol(hour.icon),
                                chance: DashboardWeatherPresentation.visibleChance(hour.precipitation, icon: hour.icon), value: dashboardValue(hour.temperature, "°", precision: 0),
                                description: hour.condition, tint: .white))
        }
        var solarRows: [(Date, HourItem)] = []
        for day in metrics.days {
            for (reading, name, icon) in [(day.sunrise, "日出", "sunrise.fill"),
                                           (day.sunset, "日落", "sunset.fill")] {
                guard let reading, let date = DashboardCalendar.solarTime(day: day.date, clock: reading.value, zone: DashboardCalendar.china),
                      date > now, date <= last else { continue }
                solarRows.append((date, HourItem(id: "\(day.date)-\(name)", title: DashboardCalendar.clock(date, zone: input.timeZone),
                                                icon: icon, value: reading.isLocalEstimate ? name + "（估）" : name,
                                                description: reading.isLocalEstimate ? name + "，本机估算" : name, tint: .yellow)))
            }
        }
        items += (hourRows + solarRows).sorted { $0.0 < $1.0 }.map { $0.1 }
        return items
    }

    private var hourlyRail: some View {
        let items = forecastHours(hourly)
        let hasPrecipitation = items.contains { $0.chance != nil }
        return VStack(alignment: .leading, spacing: 7) {
            Button(action: openHourly) {
                VStack(alignment: .leading, spacing: 5) {
                    cardHeading("天气状况", icon: "cloud.sun", link: true)
                    Text(hourly.map { $0.source == RegularWeatherProvider.qWeather.name ? "逐小时预报" : "逐小时 · \($0.source)" }
                         ?? (forecastLoading ? "正在读取逐小时天气…" : "逐小时预报暂无数据，点此查看或重试"))
                        .font(.caption).foregroundStyle(.white.opacity(0.76))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if hourly?.source == RegularWeatherProvider.openMeteo.name {
                Link("Open-Meteo · CC BY 4.0", destination: RegularWeatherProvider.openMeteo.website)
                    .font(.caption2).foregroundStyle(.white.opacity(0.82))
            }
            Divider().overlay(.white.opacity(0.12)).accessibilityHidden(true)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(items) { item in
                        Button(action: openHourly) { hourTile(item, hasPrecipitation: hasPrecipitation) }.buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(14).weatherPanel(radius: 21, snowLanding: true)
    }

    private func hourTile(_ item: HourItem, hasPrecipitation: Bool) -> some View {
        VStack(spacing: 4) {
            Text(item.title).font(.caption.weight(.medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
            // The icon group is centred. With no wet hours there is no probability row at all.
            VStack(spacing: 1) {
                Image(systemName: item.icon).symbolRenderingMode(.multicolor)
                    .font(.title3).foregroundStyle(item.tint)
                if let chance = item.chance {
                    Text("\(chance)%").font(.caption2.weight(.semibold)).foregroundStyle(.cyan)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: hasPrecipitation ? hourWetHeight : hourDryHeight, alignment: .center)
            Text(item.value).font(.subheadline.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.68)
        }
        .frame(width: hourColumnWidth)
        .padding(.vertical, 3).contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title + "，" + item.description + "，" + item.value + (item.chance.map { "，降水概率 \($0)%" } ?? ""))
    }

    private var week: some View {
        let displayed = Array(report.days.prefix(10))
        let floor = displayed.map(\.low).min() ?? 0
        let top = max(floor + 1, displayed.map(\.high).max() ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            cardHeading("\(displayed.count) 天预报", icon: "calendar", link: false).padding(.bottom, 8)
            ForEach(displayed) { day in
                let label = DashboardCalendar.weekday(day.date)
                let current = label == "今天" ? report.current.temp : nil
                let chance = DashboardWeatherPresentation.visibleChance(day.rain, icon: day.icon)
                Divider().overlay(.white.opacity(0.12)).accessibilityHidden(true)
                HStack(spacing: 7) {
                    Text(label).fontWeight(.medium).frame(minWidth: 36, alignment: .leading)
                    VStack(spacing: 1) {
                        Image(systemName: symbol(day.icon)).symbolRenderingMode(.multicolor).font(.title3)
                        if let chance {
                            Text("\(chance)%").font(.caption2.weight(.medium)).foregroundStyle(.cyan)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: dailyIconWidth).frame(minHeight: dailyRowHeight, alignment: .center)
                    .accessibilityLabel(day.text + (chance.map { "，降水概率 \($0)%" } ?? ""))
                    Text("\(day.low)°").foregroundStyle(.white.opacity(0.68)).frame(minWidth: 31, alignment: .trailing)
                    DashboardTemperatureTrack(low: day.low, high: day.high, floor: floor, top: top, now: current)
                    Text("\(day.high)°").fontWeight(.semibold).frame(minWidth: 31, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit().frame(minHeight: dailyRowHeight, alignment: .center).padding(.vertical, 3)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14).weatherPanel(radius: 21, snowLanding: true)
    }

    private var wind: some View {
        let speed = metrics.current[.windSpeed]
        let gust = metrics.current[.windGust]
        let direction = metrics.current[.windDirection]
        return card(.wind) {
            cardHeading("风", icon: "wind", link: true)
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 9) {
                    windValue("风速", value: speed.map { dashboardValue($0.value, " km/h") }, supplement: speed?.isOpenMeteoSupplement)
                    windValue("阵风", value: gust.map { dashboardValue($0.value, " km/h") }, supplement: gust?.isOpenMeteoSupplement)
                    windValue("风向", value: direction.map { MetricsDecoder.cardinal($0.value) }, supplement: direction?.isOpenMeteoSupplement)
                }.frame(maxWidth: .infinity, alignment: .leading)
                DashboardCompass(bearing: direction?.value)
            }
        }
    }

    private func windValue(_ title: String, value: String?, supplement: Bool?) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.subheadline)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value ?? "暂无数据").font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(value == nil ? 0.60 : 0.82))
                if supplement == true { providerNote }
            }
        }
    }

    private var moon: some View {
        let known = today?.moon
        let approx = MetricsDecoder.estimatedMoon(.now)
        let renderedMoon = known.flatMap { MetricsDecoder.phases.firstIndex(of: $0) }.map { MetricsDecoder.moonIcons[$0] } ?? approx.symbol
        return card(.sky) {
            cardHeading("月相", icon: "moon.stars", link: true)
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(known ?? approx.name).font(.title2.weight(.medium))
                    if known == nil || today?.moonIsLocal == true { Text("本机近似估算").font(.footnote).foregroundStyle(.white.opacity(0.72)) }
                    if let age = today?.moonAge { Text("月龄 \(dashboardValue(age, " 天"))").font(.subheadline) }
                    if let rise = today?.moonRise { Text("月出 \(rise)").font(.subheadline).monospacedDigit() }
                    if let set = today?.moonSet { Text("月落 \(set)").font(.subheadline).monospacedDigit() }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: renderedMoon)
                    .font(.system(size: 66, weight: .regular)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .accessibilityHidden(true)
            }
        }
    }

    private var tiles: some View {
        let measurements = metrics.current
        let daily = today?.values ?? [:]
        let currentTemp = Double(report.current.temp)
        let feels = measurements[.feelsLike]?.value ?? report.current.feels.map(Double.init)
        let humidity = measurements[.humidity]?.value ?? report.current.humidity.map(Double.init)
        let uv = measurements[.uv] ?? daily[.maximumUV]
        let todayHigh = report.days.first { $0.date == DashboardCalendar.dayKey(.now) }?.high
        let reference = history?.average(for: DashboardCalendar.dayKey(.now))
        let delta = todayHigh.flatMap { high in reference.map { Double(high) - $0 } }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: type.isAccessibilitySize ? 1 : 2), spacing: 10) {
            metricTile("日出日落", icon: "sun.horizon", group: .sky) {
                metricNumber(today?.sunset?.value ?? "—")
                Text("日落").font(.subheadline)
                Spacer(minLength: 6)
                if let rise = today?.sunrise?.value, let set = today?.sunset?.value {
                    DashboardSolarChart(rise: rise, set: set)
                }
                metricCaption("日出：\(today?.sunrise?.value ?? "—") · 本机估算")
            }
            metricTile("紫外线指数", icon: "sun.max", group: .sky) {
                metricNumber(uv.map { dashboardValue($0.value, "", precision: 1) } ?? "—")
                Text(uv.map { DashboardWeatherPresentation.uvCategory($0.value) } ?? "暂无数据").font(.subheadline)
                Spacer(minLength: 8)
                if let uv {
                    Gauge(value: min(uv.value, 12), in: 0...12) { Text("紫外线指数") }
                        .gaugeStyle(.linearCapacity).tint(Gradient(colors: [.green, .yellow, .orange, .red, .purple]))
                        .labelsHidden()
                }
                metricCaption(measurements[.uv] == nil ? "今日最高（预报）" : "当前指数")
            }
            metricTile("体感温度", icon: "thermometer.medium", group: .temperature) {
                metricNumber(feels.map { dashboardValue($0, "°", precision: 0) } ?? "—")
                Text("实际气温：\(report.current.temp)°").font(.subheadline)
                Spacer(minLength: 8)
                if let feels {
                    let difference = feels - currentTemp
                    Gauge(value: max(-15, min(difference, 15)), in: -15...15) { Text("体感与实际温度差") }
                        .gaugeStyle(.linearCapacity).tint(Gradient(colors: [.cyan, .mint, .orange])).labelsHidden()
                    metricCaption(abs(difference) < 0.5 ? "体感接近实际气温。" : "体感温度\(difference > 0 ? "高" : "低") \(dashboardValue(abs(difference), "°"))。")
                } else { metricCaption("当前体感暂无数据") }
            }
            metricTile("平均", icon: "chart.xyaxis.line", group: .temperature) {
                metricNumber(delta.map { ($0 > 0.5 ? "+" : "") + dashboardValue($0, "°", precision: 0) } ?? "—")
                Text(delta.map { abs($0) < 0.5 ? "接近同期最高均温" : ($0 > 0 ? "高于同期最高均温" : "低于同期最高均温") } ?? "同期历史数据暂缺")
                    .font(.subheadline)
                Spacer(minLength: 6)
                HStack { metricCaption("今天"); Spacer(); Text(todayHigh.map { "最高 \($0)°" } ?? "—").font(.caption.weight(.semibold)) }
                HStack { metricCaption("近5年同期"); Spacer(); Text(reference.map { dashboardValue($0, "°") } ?? "—").font(.caption.weight(.semibold)) }
                metricCaption("历史：Open-Meteo · ERA5-Land")
            }
            metricTile("降水", icon: "drop.fill", group: .precipitation) {
                metricNumber(daily[.precipitation].map { dashboardValue($0.value, "毫米") } ?? "—")
                Text("今天").font(.subheadline)
                Spacer(minLength: 8)
                metricCaption(precipitationSummary)
            }
            metricTile("能见度", icon: "eye", group: .precipitation) {
                metricNumber(measurements[.visibility].map { dashboardValue($0.value, "公里") } ?? "—")
                Spacer(minLength: 8)
                metricCaption(measurements[.visibility].map { $0.value >= 10 ? "视野良好。" : $0.value >= 4 ? "视野一般。" : "能见度较低，外出注意。" } ?? "当前能见度暂无数据")
            }
            metricTile("湿度", icon: "humidity", group: .precipitation) {
                metricNumber(humidity.map { dashboardValue($0, "%", precision: 0) } ?? "—")
                Spacer(minLength: 8)
                if let humidity, let dew = DashboardWeatherPresentation.dewPoint(temperature: currentTemp, humidity: humidity) {
                    metricCaption("露点温度约为 \(dashboardValue(dew, "°"))（估算）。")
                } else { metricCaption("当前相对湿度") }
            }
            metricTile("气压", icon: "gauge.with.needle", group: .wind) {
                if let pressure = measurements[.pressure]?.value {
                    let seaLevel = metrics.pressureName == "海平面气压"
                    let bounds: ClosedRange<Double> = seaLevel ? 950...1050 : 250...1150
                    Gauge(value: min(max(pressure, bounds.lowerBound), bounds.upperBound), in: bounds) {
                        Text("气压")
                    } currentValueLabel: {
                        Text(dashboardValue(pressure, "", precision: 1)).font(.headline.monospacedDigit()).minimumScaleFactor(0.65)
                    } minimumValueLabel: { Text("低") } maximumValueLabel: { Text("高") }
                        .gaugeStyle(.accessoryCircular).tint(.white.opacity(0.8))
                        .scaleEffect(type.isAccessibilitySize ? 1 : 1.35)
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .accessibilityValue(dashboardValue(pressure, " 百帕"))
                    Text("百帕").font(.caption).frame(maxWidth: .infinity)
                } else { metricNumber("—") }
                Spacer(minLength: 6)
                metricCaption(metrics.pressureName)
            }
        }
    }

    private var precipitationSummary: String {
        let days = report.days.filter { $0.date >= DashboardCalendar.dayKey(.now) }
        let totals = days.map { day in metrics.days.first { $0.date == day.date }?.values[.precipitation]?.value }
        if !totals.isEmpty, totals.allSatisfy({ $0 == 0 }) { return "预计未来 \(totals.count) 天无降水。" }
        return "今日预计累计降水量"
    }

    private func metricNumber(_ value: String) -> some View {
        Text(value).font(.system(.largeTitle, design: .default).weight(.regular)).monospacedDigit()
            .minimumScaleFactor(0.55).lineLimit(type.isAccessibilitySize ? 2 : 1)
    }

    private func metricCaption(_ note: String) -> some View {
        Text(note).font(.caption).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
    }

    private func metricTile<Content: View>(_ title: String, icon: String, group: MetricGroup,
                                            @ViewBuilder content: () -> Content) -> some View {
        Button { openMetrics(group) } label: {
            VStack(alignment: .leading, spacing: 5) {
                cardHeading(title, icon: icon, link: false)
                content()
            }
            .frame(maxWidth: .infinity, minHeight: type.isAccessibilitySize ? 160 : 156, alignment: .topLeading)
            .padding(14).weatherPanel(radius: 21, snowLanding: true)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    private var providerNote: some View {
        Text("Open-Meteo 补充").font(.caption2).foregroundStyle(.white.opacity(0.72))
    }

    private func card<Content: View>(_ group: MetricGroup, @ViewBuilder content: () -> Content) -> some View {
        Button {
            openMetrics(group)
        } label: {
            VStack(alignment: .leading, spacing: 8, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).weatherPanel(radius: 21, snowLanding: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func cardHeading(_ title: String, icon: String, link: Bool, accent: Color = .white) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
            Text(title)
            Spacer(minLength: 0)
            if link { Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true) }
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(accent.opacity(0.78))
        .accessibilityAddTraits(.isHeader)
    }
}

private struct DashboardSolarChart: View {
    let rise: String
    let set: String
    private var clock: Double {
        let components = Calendar(identifier: .gregorian).dateComponents(in: DashboardCalendar.china, from: .now)
        return Double((components.hour ?? 0) * 60 + (components.minute ?? 0))
    }
    private func minutes(_ text: String) -> Double? {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard parts.count >= 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }
    var body: some View {
        if let start = minutes(rise), let end = minutes(set), end > start {
            let duration = end - start
            let fraction = (clock - start) / duration
            Chart {
                ForEach(0..<49, id: \.self) { tick in
                    let x = Double(tick) / 48
                    let y = cos((x - 0.5) * .pi * 2)
                    LineMark(x: .value("时段", x), y: .value("日照", y))
                        .foregroundStyle(.white.opacity(0.65)).lineStyle(StrokeStyle(lineWidth: 2.8))
                        .interpolationMethod(.catmullRom)
                }
                RuleMark(y: .value("地平线", 0)).foregroundStyle(.white.opacity(0.35))
                if fraction >= 0, fraction <= 1 {
                    let x = 0.25 + fraction * 0.5
                    PointMark(x: .value("太阳位置", x), y: .value("日照", cos((x - 0.5) * .pi * 2)))
                        .symbolSize(55).foregroundStyle(.yellow)
                }
            }
            .chartXScale(domain: 0.0...1.0).chartYScale(domain: -1.0...1.0)
            .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 45)
            .accessibilityLabel("日照轨迹，本机示意")
        }
    }
}

private func dashboardValue(_ value: Double, _ unit: String, precision: Int = 1) -> String {
    value.formatted(.number.precision(.fractionLength(0...precision)).grouping(.never)) + unit
}

private struct DashboardAQIGauge: View {
    let index: Int

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let dot: CGFloat = 9
            let position = CGFloat(min(max(index, 0), 500)) / 500
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(stops: [
                    .init(color: .green, location: 0), .init(color: .green, location: 0.10),
                    .init(color: .yellow, location: 0.20), .init(color: .orange, location: 0.30),
                    .init(color: .red, location: 0.40), .init(color: .purple, location: 0.60),
                    .init(color: Color(red: 0.52, green: 0.16, blue: 0.26), location: 1)
                ], startPoint: .leading, endPoint: .trailing)).frame(height: 6)
                Circle().fill(.white).overlay { Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1) }
                    .frame(width: dot, height: dot).offset(x: max(0, width - dot) * position)
            }.frame(height: 12)
        }.frame(height: 12).accessibilityHidden(true)
    }
}

private struct DashboardTemperatureTrack: View {
    let low: Int, high: Int, floor: Int, top: Int
    let now: Int?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let span = CGFloat(max(top - floor, 1))
            let start = fraction(low, span: span)
            let end = fraction(high, span: span)
            let bar = min(width, max(5, (end - start) * width))
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.30)).frame(height: 5)
                Capsule().fill(LinearGradient(colors: high <= 0 ? [.cyan, .blue] : [.cyan, .mint, .yellow],
                                               startPoint: .leading, endPoint: .trailing))
                    .frame(width: bar, height: 5).offset(x: min(start * width, max(0, width - bar)))
                if let now {
                    Circle().fill(.white).overlay { Circle().strokeBorder(.black.opacity(0.45), lineWidth: 1) }
                        .frame(width: 8, height: 8)
                        .offset(x: max(0, width - 8) * fraction(now, span: span))
                }
            }.frame(height: 10)
        }.frame(minWidth: 12, maxWidth: .infinity).frame(height: 10).accessibilityHidden(true)
    }

    private func fraction(_ value: Int, span: CGFloat) -> CGFloat {
        min(max(CGFloat(value - floor) / span, 0), 1)
    }
}

private struct DashboardCompass: View {
    let bearing: Double?

    var body: some View {
        ZStack {
            Circle().fill(.black.opacity(0.20))
            Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)
            ForEach(0..<24) { tick in
                Capsule().fill(.white.opacity(tick.isMultiple(of: 6) ? 0.62 : 0.28))
                    .frame(width: 1, height: tick.isMultiple(of: 6) ? 7 : 4)
                    .offset(y: -42)
                    .rotationEffect(.degrees(Double(tick) * 15))
            }
            compassLabel("北", x: 0, y: -29)
            compassLabel("东", x: 29, y: 0)
            compassLabel("南", x: 0, y: 29)
            compassLabel("西", x: -29, y: 0)
            if let bearing {
                Image(systemName: "location.north.line.fill").font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.cyan).rotationEffect(.degrees(bearing))
            } else {
                Circle().fill(.white.opacity(0.45)).frame(width: 4, height: 4)
            }
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }

    private func compassLabel(_ title: String, x: CGFloat, y: CGFloat) -> some View {
        Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.76)).offset(x: x, y: y)
    }
}

struct CompactWarningCard: View {
    let alerts: [WeatherAlert]
    let fetchedAt: Date?
    let stale: Bool
    let action: () -> Void

    var body: some View {
        if !alerts.isEmpty {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let active = alerts.filter { $0.expiresAt.map { $0 > context.date } ?? true }
                if let first = active.first {
                    let elapsed = fetchedAt.map { context.date.timeIntervalSince($0) }
                    let fresh = !stale && elapsed.map { $0 >= 0 && $0 < QWeatherWarningBatch.cacheTTL } == true
                    let names = WeatherAlert.compactEventNames(active).joined(separator: "、")
                    Button(action: action) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.yellow).accessibilityHidden(true)
                                Text(first.compactEventName).lineLimit(1)
                                if active.count > 1 { Text("及其他 \(active.count - 1) 则").fixedSize(horizontal: true, vertical: false) }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right").font(.caption2)
                                    .foregroundStyle(.white.opacity(0.68)).accessibilityHidden(true)
                            }.font(.subheadline.weight(.semibold))
                            Text((fresh ? "警报生效中：" : "上次检查：") + names)
                                .font(.footnote).lineLimit(1).foregroundStyle(.white.opacity(0.89))
                            if !first.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(first.source).font(.caption2).lineLimit(1).foregroundStyle(.white.opacity(0.65))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .weatherPanel(radius: 19, snowLanding: true)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("查看完整预警原文和来源")
                }
            }
        }
    }
}

struct DashboardWarnings: View {
    @Environment(\.dismiss) private var dismiss
    let alerts: [WeatherAlert]
    let fetchedAt: Date?
    let error: String?
    let attributions: [String]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("数据来源：和风天气转发；发布机构见下方原文。")
                    if let fetchedAt { Text("检查于 \(DashboardTime.label(fetchedAt))") }
                    if let error { Text(error).foregroundStyle(.secondary) }
                    else if alerts.isEmpty { Text(fetchedAt == nil ? "暂未获得预警数据" : "当前没有生效中的气象预警") }
                    ExactQWeatherCreditLines(lines: attributions)
                }
                ForEach(alerts) { alert in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(alert.title, systemImage: "exclamationmark.triangle.fill")
                            .font(.headline).foregroundStyle(.yellow)
                        if !alert.source.isEmpty {
                            Text(alert.source).font(.footnote).foregroundStyle(.secondary)
                        }
                        if let issued = alert.issuedAt {
                            Text("发布于 \(DashboardTime.label(issued))").font(.caption).foregroundStyle(.secondary)
                        }
                        if let expiry = alert.expiresAt {
                            Text("有效期至 \(DashboardTime.label(expiry))").font(.caption).foregroundStyle(.secondary)
                        }
                        if !alert.detail.isEmpty { Text(alert.detail).font(.subheadline).textSelection(.enabled) }
                        if let instruction = alert.instruction, !instruction.isEmpty {
                            Text(instruction).font(.subheadline).textSelection(.enabled)
                        }
                    }.padding(.vertical, 8)
                }
            }
            .navigationTitle("气象预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

struct QWeatherAirCard: View {
    let sample: ModuleSnapshot<AirQualityCN>?
    let note: String?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) { heading; Spacer(minLength: 4); detailButton }
                VStack(alignment: .leading, spacing: 2) {
                    heading
                    detailButton.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            if let sample {
                Text("\(sample.value.displayValue) · \(sample.value.category)")
                    .font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                DashboardAQIGauge(index: sample.value.index)
                Text("获取于 \(DashboardTime.label(sample.fetchedAt))")
                    .font(.caption).foregroundStyle(.white.opacity(0.76))
            } else {
                Text("和风天气 · 暂无数据").font(.headline)
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.white.opacity(0.78)) }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).weatherPanel(radius: 21, snowLanding: true)
    }

    private var heading: some View {
        Label("空气质量 · AQI CN", systemImage: "aqi.medium")
            .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.78))
    }

    private var detailButton: some View {
        Button(action: action) {
            Label("污染物详情", systemImage: "chevron.right").font(.caption.weight(.semibold))
                .frame(minHeight: 44)
        }.buttonStyle(.plain)
    }


}

enum DashboardTime {
    static func label(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = DashboardCalendar.china
        return f.string(from: date)
    }
}
