import SwiftUI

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
    let forecastLoading: Bool
    let air: ModuleSnapshot<AirQualityCN>?
    let airNote: String?
    let openAlerts: () -> Void
    let openHourly: () -> Void
    let openMetrics: (MetricGroup) -> Void
    @Environment(\.dynamicTypeSize) private var type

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
                                chance: hour.precipitation, value: dashboardValue(hour.temperature, "°", precision: 0),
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
        VStack(alignment: .leading, spacing: 8) {
            Button(action: openHourly) {
                VStack(alignment: .leading, spacing: 5) {
                    cardHeading("天气状况", icon: "cloud.sun", link: true)
                    Text(hourly.map { "逐小时 · \($0.source)" }
                         ?? (forecastLoading ? "正在读取逐小时天气…" : "逐小时预报暂无数据，点此查看或重试"))
                        .font(.caption).foregroundStyle(.white.opacity(0.76))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let hourly, hourly.source == RegularWeatherProvider.qWeather.name {
                QRegularCredit(lines: hourly.attributions ?? [])
            }
            if hourly?.source == RegularWeatherProvider.openMeteo.name {
                Link("Open-Meteo · CC BY 4.0", destination: RegularWeatherProvider.openMeteo.website)
                    .font(.caption2).foregroundStyle(.white.opacity(0.82))
            }
            Divider().overlay(.white.opacity(0.12)).accessibilityHidden(true)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(forecastHours(hourly)) { item in
                        Button(action: openHourly) { hourTile(item) }.buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(14).weatherPanel(radius: 21, snowLanding: true)
    }

    private func hourTile(_ item: HourItem) -> some View {
        VStack(spacing: 6) {
            Text(item.title).font(.caption.weight(.semibold)).monospacedDigit()
            Image(systemName: item.icon).symbolRenderingMode(.multicolor)
                .font(.title3).foregroundStyle(item.tint).frame(height: 25)
            Text(item.chance.map { "\($0)%" } ?? " ").font(.caption2.weight(.semibold)).foregroundStyle(.cyan)
                .accessibilityHidden(true)
            Text(item.value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .frame(minWidth: 51).padding(.vertical, 4).contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title + "，" + item.description + "，" + item.value + (item.chance.map { "，降水概率 \($0)%" } ?? ""))
    }

    private var week: some View {
        let displayed = Array(report.days.prefix(10))
        let floor = displayed.map(\.low).min() ?? 0
        let top = max(floor + 1, displayed.map(\.high).max() ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            cardHeading("\(displayed.count) 天预报", icon: "calendar", link: false).padding(.bottom, 10)
            ForEach(displayed) { day in
                let label = DashboardCalendar.weekday(day.date)
                let current = label == "今天" ? report.current.temp : nil
                Divider().overlay(.white.opacity(0.10)).accessibilityHidden(true)
                HStack(spacing: 7) {
                    Text(label).fontWeight(.medium).frame(minWidth: 36, alignment: .leading)
                    VStack(spacing: 2) {
                        Image(systemName: symbol(day.icon)).symbolRenderingMode(.multicolor)
                        if let chance = day.rain, chance > 0 {
                            Text("\(chance)%").font(.caption2.weight(.semibold)).foregroundStyle(.cyan)
                        }
                    }
                    .frame(minWidth: 32)
                    .accessibilityLabel(day.text + (day.rain.map { "，降水概率 \($0)%" } ?? ""))
                    Text("\(day.low)°").foregroundStyle(.white.opacity(0.68)).frame(minWidth: 31, alignment: .trailing)
                    DashboardTemperatureTrack(low: day.low, high: day.high, floor: floor, top: top, now: current)
                    Text("\(day.high)°").fontWeight(.semibold).frame(minWidth: 31, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit().padding(.vertical, 8)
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
        let speed = metrics.current
        let todayForecast = today?.values ?? [:]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: type.isAccessibilitySize ? 1 : 2), spacing: 8) {
            tile("日出日落", icon: "sun.horizon", group: .sky,
                 value: (today?.sunrise?.value ?? "—") + " / " + (today?.sunset?.value ?? "—"),
                 note: (today?.sunrise?.isLocalEstimate == true || today?.sunset?.isLocalEstimate == true) ? "本机估算 · 当地时间" : "地区当地时间", fallback: false)
            valueTile("紫外线指数", icon: "sun.max", group: .sky,
                      value: speed[.uv] ?? todayForecast[.maximumUV], unit: "",
                      note: speed[.uv] == nil ? "今日最高（预报）" : "当前")
            valueTile("体感温度", icon: "thermometer.medium", group: .temperature, value: speed[.feelsLike], unit: "°", note: "当前体感")
            valueTile("今日平均", icon: "chart.xyaxis.line", group: .temperature, value: todayForecast[.average], unit: "°", note: "日均预报气温")
            valueTile("降水", icon: "drop", group: .precipitation, value: todayForecast[.precipitation], unit: " mm", note: "今日预计累计")
            valueTile("能见度", icon: "eye", group: .precipitation, value: speed[.visibility], unit: " km", note: "当前")
            valueTile("湿度", icon: "humidity", group: .precipitation, value: speed[.humidity], unit: "%", note: "相对湿度")
            valueTile("气压", icon: "gauge.with.needle", group: .wind, value: speed[.pressure], unit: " hPa", note: metrics.pressureName)
        }
    }

    private func valueTile(_ label: String, icon: String, group: MetricGroup, value: MetricReading<Double>?, unit: String, note: String) -> some View {
        tile(label, icon: icon, group: group, value: value.map { dashboardValue($0.value, unit) }, note: note,
             fallback: value?.isOpenMeteoSupplement == true)
    }

    private func tile(_ label: String, icon: String, group: MetricGroup, value: String?, note: String, fallback: Bool) -> some View {
        card(group) {
            cardHeading(label, icon: icon, link: false)
            Text(value ?? "暂无数据").font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit().minimumScaleFactor(0.68).lineLimit(type.isAccessibilitySize ? 2 : 1)
            Text(note).font(.caption).foregroundStyle(.white.opacity(0.75))
            if fallback { providerNote }
            else if !type.isAccessibilitySize { Text(" ").font(.caption2).accessibilityHidden(true) }
        }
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
                    ForEach(Array(attributions.enumerated()), id: \.offset) { _, credit in
                        if let url = URL(string: credit), url.scheme == "https", url.host != nil {
                            Link(QWeatherAttribution.label(credit, url: url), destination: url)
                        } else { Text(credit).font(.footnote).foregroundStyle(.secondary) }
                    }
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
                Text("和风天气 · 获取于 \(DashboardTime.label(sample.fetchedAt))")
                    .font(.caption).foregroundStyle(.white.opacity(0.76))
            } else {
                Text("和风天气 · 暂无数据").font(.headline)
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.white.opacity(0.78)) }
            if let sample {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { bottomLinks }
                    VStack(alignment: .leading, spacing: 6) { bottomLinks }
                }
                ForEach(Array(sample.value.attributions.enumerated()), id: \.offset) { _, credit in
                    if let url = URL(string: credit), url.scheme == "https", url.host != nil {
                        if url.absoluteString != attributionDestination.absoluteString && url != RegularWeatherProvider.qWeather.website {
                            Link(credit, destination: url).font(.caption2)
                        }
                    } else {
                        Text(credit).font(.caption2).foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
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

    private var attributionDestination: URL {
        sample?.value.attributions.compactMap { URL(string: $0) }.first(where: {
            $0.scheme == "https" && $0.host.map(QWeatherAttribution.isOfficial) == true
        }) ?? URL(string: "https://dev.qweather.com/docs/terms/attribution/")!
    }

    @ViewBuilder private var bottomLinks: some View {
        Link(destination: RegularWeatherProvider.qWeather.website) {
            Text("数据由和风天气提供").frame(minHeight: 44)
        }.font(.caption2)
        Link(destination: attributionDestination) {
            Text("前往和风天气").frame(minHeight: 44)
        }.font(.caption2)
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
