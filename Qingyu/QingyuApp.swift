import SwiftUI
import Charts
import CoreLocation
import CryptoKit
import UIKit
import UserNotifications

@main
struct QingyuApp: App {
    @UIApplicationDelegateAdaptor(PushRegistration.self) private var pushRegistration
    @AppStorage("welcome-complete") private var welcomeComplete = false
    @State private var pendingURL: URL?

    var body: some Scene {
        WindowGroup {
            Group {
                if welcomeComplete {
                    WeatherHome(pendingURL: $pendingURL).environmentObject(pushRegistration)
                } else {
                    WelcomeScreen { welcomeComplete = true }
                }
            }
            .onOpenURL { url in
                if url.scheme == "qingyuweather" { pendingURL = url }
            }
        }
    }
}

private struct WelcomeScreen: View {
    let onContinue: () -> Void
    private static let portal = URL(string: "https://platform.weathercn.com/")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "cloud.sun.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.yellow, .white)
                    .font(.system(size: 33, weight: .medium))
                    .frame(width: 65, height: 65)
                    .background(.blue.gradient, in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text("欢迎使用晴屿天气")
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("Weather-by-jiaozi · MIT 许可证")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    Text("由 Dream-Jiaozi 开发。MIT 许可证适用于 App 源代码，天气数据须遵守各数据源的使用条款。")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 11) {
                    Text("接入华风爱科 API")
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    step(1, "打开华风爱科平台，申请试用版 API 并复制你的 API Key。")
                    step(2, "在 App 底部打开「更多 → 数据源」，选择「华风爱科」。")
                    step(3, "粘贴你的 API Key，再点击保存。")
                    Text(Self.portal.absoluteString)
                        .font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("为保证数据的更为准确，建议您采用华风天气API")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    Link(destination: Self.portal) {
                        Label("在浏览器打开 API 平台", systemImage: "arrow.up.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("welcome-api-link")
                }
                .padding(17)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))

                VStack(alignment: .leading, spacing: 8) {
                    Button(action: onContinue) {
                        Text("开始使用").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .accessibilityIdentifier("welcome-continue")
                    Text("没有 API Key 也可以直接使用，默认数据源是 Open-Meteo。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 500)
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack {
                Color(uiColor: .systemBackground)
                LinearGradient(colors: [.blue.opacity(0.18), .clear, .blue.opacity(0.05)],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
    }

    private func step(_ number: Int, _ instruction: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(number, format: .number)
                .font(.caption.weight(.semibold)).monospacedDigit()
                .padding(.horizontal, 8).padding(.vertical, 3)
                .foregroundStyle(Color.accentColor)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
            Text(instruction).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WeatherHome: View {
    @Binding var pendingURL: URL?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var push: PushRegistration
    @StateObject private var positioning = CurrentPosition()
    @State private var savedCity = SavedCity.load()
    @AppStorage("follow-device-weather-location") private var usesLocation = true
    @State private var alerts: [WeatherAlert]?
    @State private var alertQuery: String?
    private var city: City { (usesLocation ? positioning.city : nil) ?? savedCity }
    private var showingLocation: Bool { usesLocation && positioning.city != nil }
    @State private var key = WeatherKey.read()
    @State private var forecast: Forecast?
    @State private var failure: String?
    @State private var loading = true
    @State private var revision = 0
    @State private var flight: Task<Void, Never>?
    @State private var flightTarget: LoadID?
    @State private var flightToken: UUID?
    @State private var sheet: Panel?
    @State private var hourlyTarget: HourlyTarget?
    @State private var metricSelection = MetricGroup.temperature
    @State private var detailRefreshing = false
    @State private var compactHero = false
    @State private var hourlyPreview: HourlyWeatherReport?
    @State private var widgetRecipient: String?
    @State private var showWidgetGrant = false
    @State private var showWidgetCopyResult = false
    @State private var widgetCopyNote = ""

    init(pendingURL: Binding<URL?>) {
        _pendingURL = pendingURL
    }

    @MainActor private func copyWidgetGrant() {
        guard let widgetRecipient, let recipient = WidgetCredentialLink.recipient(from: widgetRecipient),
              let code = try? WidgetCredentialLink.seal(WeatherKey.read(), to: recipient) else {
            widgetCopyNote = "没有生成授权码。请确认 App 已设置华风爱科 Key，再从小组件点进来。"
            showWidgetCopyResult = true
            return
        }
        UIPasteboard.general.setItems([["public.utf8-plain-text": code]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(10 * 60)])
        widgetCopyNote = "授权码已复制。长按该小组件 → 编辑小组件，粘贴到「组件授权码」。不要粘贴原始 Key。"
        showWidgetCopyResult = true
    }

    private struct HourlyTarget {
        let city: City
        let key: String
        let preview: HourlyWeatherReport?
    }

    enum Panel: String, Identifiable {
        case cities, sources, alerts, hourly, metrics, warnings
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    GeometryReader { geometry in
                        Color.clear.preference(key: DashboardOffsetKey.self, value: geometry.frame(in: .named("weather-home-scroll")).minY)
                    }.frame(height: 0).accessibilityHidden(true)
                    if let forecast { hero(forecast) }
                    if usesLocation && !showingLocation {
                        Label(positioning.status, systemImage: "location")
                            .font(.footnote).padding(12).weatherPanel(radius: 16)
                            .accessibilityElement(children: .combine)
                    }
                    if let failure {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(forecast == nil ? "暂时没取到天气" : "刷新失败，仍显示上次数据", systemImage: "exclamationmark.circle")
                                .font(.headline)
                            Text(failure).font(.subheadline).foregroundStyle(.secondary)
                            Button("重试") { revision += 1 }.buttonStyle(.bordered).disabled(loading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17)
                        .weatherPanel(radius: 23)
                    }

                    if let forecast {
                        WeatherDashboard(report: forecast, alerts: alerts ?? [], hourly: hourlyPreview,
                                         forecastLoading: detailRefreshing, weatherCN: !key.isEmpty,
                                         openAlerts: { sheet = .warnings }, openHourly: showHourly,
                                         openMetrics: { group in metricSelection = group; sheet = .metrics })
                    } else if loading {
                        VStack(spacing: 12) {
                            Text(city.name).font(.largeTitle)
                            ProgressView("读取天气…").tint(.white)
                        }.frame(maxWidth: .infinity).padding(.vertical, 56)
                    } else {
                        hourlyButton
                    }

                    HStack {
                        Link(destination: URL(string: key.isEmpty ? "https://open-meteo.com/" : "https://platform.weathercn.com/")!) {
                            Label("数据：\(forecast?.source ?? (key.isEmpty ? "Open-Meteo" : "华风爱科"))", systemImage: "arrow.up.right")
                                .font(.footnote).foregroundStyle(.white.opacity(0.86))
                        }

                    }
                    .padding(.horizontal, 4)
                    if let updated = forecast?.current.updated, !updated.isEmpty {
                        Text("实况更新于 \(updated)").font(.caption2).foregroundStyle(.white.opacity(0.72)).padding(.horizontal, 4)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: "weather-home-scroll")
            .onPreferenceChange(DashboardOffsetKey.self) { top in
                let next = top < (compactHero ? -151 : -176)
                if next != compactHero {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) { compactHero = next }
                }
            }
            .scrollBounceBehavior(.always)
            .refreshable { await reload() }
            .backgroundPreferenceValue(WeatherSurfaceBounds.self) { anchors in
                if let kind = forecast?.current.icon, ["rain", "storm", "snow"].contains(kind) {
                    GeometryReader { proxy in
                        WeatherParticles(kind: kind, surfaces: anchors.map { proxy[$0] }, layer: .sky,
                                         running: scenePhase == .active && sheet == nil)
                    }
                    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .background(backdrop.ignoresSafeArea())
            .overlayPreferenceValue(WeatherSurfaceBounds.self) { anchors in
                if forecast?.current.icon == "snow" {
                    GeometryReader { proxy in
                        WeatherParticles(kind: "snow", surfaces: anchors.map { proxy[$0] }, layer: .cardRims,
                                         running: scenePhase == .active && sheet == nil)
                    }
                    .clipped().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(compactHero && forecast != nil ? .visible : .hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(city.name).font(.headline).lineLimit(1)
                        if let current = forecast?.current {
                            Text("\(current.temp)° | \(current.text)").font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .opacity(compactHero && forecast != nil ? 1 : 0)
                    .accessibilityHidden(!compactHero || forecast == nil)
                    .accessibilityElement(children: .combine)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { dashboardDock }
            .alert("华风爱科小组件授权", isPresented: $showWidgetGrant) {
                if WeatherKey.read().isEmpty {
                    Button("填写 Key") { sheet = .sources }
                } else {
                    Button("复制授权码") { copyWidgetGrant() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                if WeatherKey.read().isEmpty {
                    Text("请先在 App 的「数据源」填写华风爱科 Key，再点小组件回来授权。")
                } else if let widgetRecipient, let recipient = WidgetCredentialLink.recipient(from: widgetRecipient) {
                    Text("仅在你刚从自己的小组件点进来、配对号为 \(WidgetCredentialLink.fingerprint(recipient)) 时复制。授权码只能由这台设备上的这个小组件解开。")
                }
            }
            .alert("组件授权码", isPresented: $showWidgetCopyResult) {
                Button("好", role: .cancel) {}
            } message: { Text(widgetCopyNote) }
            .sheet(item: $sheet) { item in
                switch item {
                case .cities:
                    CityPicker(key: key, onLocation: {
                        usesLocation = true
                        positioning.refresh(ask: true, force: true)
                    }) { next in
                        usesLocation = false
                        savedCity = next
                        // Persist the explicit choice without WeatherCN's provider-specific identifier.
                        SavedCity.save(next)
                    }
                case .sources:
                    SourcePicker(key: key) { next in
                        guard next != key else { return }
                        savedCity.locationKey = nil
                        key = next
                        revision += 1
                    }
                case .hourly:
                    if let hourlyTarget {
                        HourlyDetail(city: hourlyTarget.city, key: hourlyTarget.key, initial: hourlyTarget.preview)
                    }
                case .warnings:
                    DashboardWarnings(alerts: alerts ?? [])
                case .metrics:
                    WeatherMetricDetails(selection: $metricSelection, city: city.name, report: forecast,
                                         fromCN: !key.isEmpty, loading: detailRefreshing)
                case .alerts:
                    AlertPushSettings(city: city, locationKey: reportCity.map { LoadID($0, key, revision) } == LoadID(city, key, revision) && reportKey == key ? alertQuery : nil,
                                      currentAlerts: reportCity == city && reportKey == key ? (alerts ?? []) : [],
                                      rescheduleBriefs: rescheduleBriefs)
                }
            }
            .task(id: LoadID(city, key, revision)) { await reload() }
            .onAppear {
                if usesLocation { positioning.refresh(ask: true) }
                push.renew()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    if usesLocation { positioning.refresh() }
                    push.renew()
                    if forecast != nil { rescheduleBriefs() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                rescheduleBriefs()
            }
            .onChange(of: pendingURL, initial: true) { _, value in
                guard let url = value else { return }
                pendingURL = nil
                if url.host == "widget-key",
                   let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   components.queryItems?.count == 1,
                   let recipient = components.queryItems?.first,
                   recipient.name == "recipient", let publicKey = recipient.value,
                   WidgetCredentialLink.recipient(from: publicKey) != nil {
                    widgetRecipient = publicKey
                    showWidgetGrant = true
                    return
                }
                guard url.host == "city",
                      let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                      let name = params.first(where: { $0.name == "name" })?.value,
                      let chosen = WeatherAPI.cities.first(where: { $0.name == name }) else { return }
                usesLocation = false
                savedCity = chosen
                SavedCity.save(chosen)
                revision += 1
            }
        }
    }

    private func showHourly() {
        hourlyTarget = HourlyTarget(city: city, key: key, preview: hourlyPreview)
        sheet = .hourly
    }

    private var hourlyButton: some View {
        Button(action: showHourly) {
            Label("逐小时天气", systemImage: "clock")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).weatherPanel(radius: 23)
        }.buttonStyle(.plain)
    }

    private var dashboardDock: some View {
        HStack(spacing: 10) {
            Menu {
                Button {
                    usesLocation = true
                    positioning.refresh(ask: true, force: true)
                } label: { Label("使用当前位置", systemImage: "location.fill") }
                Button { Task { await reload() } } label: { Label("刷新天气", systemImage: "arrow.clockwise") }
                    .disabled(loading)
                Button { sheet = .sources } label: { Label("数据源", systemImage: "slider.horizontal.3") }
                Button { sheet = .alerts } label: { Label("通知与预警", systemImage: "bell") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 23)).frame(width: 48, height: 44)
            }
            .accessibilityLabel("更多")
            Spacer()
            HStack(spacing: 2) {
                Button {
                    usesLocation = true
                    positioning.refresh(ask: true, force: true)
                } label: {
                    Image(systemName: "location.fill").font(.system(size: 11, weight: .semibold))
                        .opacity(usesLocation ? 1 : 0.44).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("当前位置")
                .accessibilityAddTraits(usesLocation ? .isSelected : [])
                Button { usesLocation = false } label: {
                    Circle().fill(.white.opacity(usesLocation ? 0.44 : 1)).frame(width: 8, height: 8)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("常用城市，\(savedCity.name)")
                .accessibilityAddTraits(usesLocation ? [] : .isSelected)
            }.buttonStyle(.plain)
            Spacer()
            Button { sheet = .cities } label: {
                Image(systemName: "list.bullet").font(.system(size: 22)).frame(width: 48, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("城市列表与搜索")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 3)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.13)).frame(height: 1).allowsHitTesting(false)
        }
    }

    private var backdrop: some View {
        let theme = forecast?.current.icon ?? "cloud"
        let sky: [Color]
        let glow: Color
        switch theme {
        case "sun": sky = [Color(red:0.10,green:0.30,blue:0.63), Color(red:0.26,green:0.56,blue:0.80), Color(red:0.11,green:0.32,blue:0.55)]; glow = .orange
        case "night": sky = [Color(red:0.03,green:0.07,blue:0.19), Color(red:0.10,green:0.18,blue:0.36), Color(red:0.05,green:0.11,blue:0.25)]; glow = .indigo
        case "snow": sky = [Color(red:0.42,green:0.57,blue:0.73), Color(red:0.32,green:0.47,blue:0.63), Color(red:0.18,green:0.33,blue:0.51)]; glow = .white
        case "fog": sky = [Color(red:0.21,green:0.32,blue:0.49), Color(red:0.43,green:0.55,blue:0.66), Color(red:0.21,green:0.36,blue:0.48)]; glow = .white
        case "rain", "storm": sky = [Color(red:0.09,green:0.14,blue:0.22), Color(red:0.24,green:0.33,blue:0.45), Color(red:0.13,green:0.22,blue:0.30)]; glow = .cyan
        default: sky = [Color(red:0.15,green:0.28,blue:0.49), Color(red:0.34,green:0.51,blue:0.68), Color(red:0.15,green:0.30,blue:0.49)]; glow = .white
        }
        return ZStack {
            LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [glow.opacity(theme == "sun" ? 0.44 : 0.26), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color.white.opacity(theme == "night" ? 0.09 : 0.21), .clear], center: UnitPoint(x: 0.10, y: 0.36), startRadius: 5, endRadius: 250)
            if theme == "snow" {
                RadialGradient(colors: [.white.opacity(0.26), .clear],
                    center: UnitPoint(x: 0.18, y: 0.08), startRadius: 12, endRadius: 215)
                RadialGradient(colors: [Color(red:0.71, green:0.84, blue:0.97).opacity(0.32), .clear],
                    center: UnitPoint(x: 0.85, y: 0.30), startRadius: 30, endRadius: 270)
            }
            if theme == "night" {
                Canvas { ctx, size in
                    for i in 0..<48 {
                        let x = size.width * CGFloat(i * 47 % 101) / 101
                        let y = size.height * CGFloat(i * 73 % 97) / 97
                        let dot = CGFloat(i % 3 + 1)
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)),
                                 with: .color(.white.opacity(i % 4 == 0 ? 0.43 : 0.19)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private struct LoadID: Equatable {
        let lat: Double; let lon: Double; let placeID: String?
        let key: String; let revision: Int
        init(_ city: City, _ key: String, _ revision: Int) {
            lat = city.lat; lon = city.lon; placeID = city.locationKey
            self.key = key; self.revision = revision
        }
    }
    @State private var reportCity: City?
    @State private var reportKey: String?

    private enum MetricsRefreshPart: Sendable {
        case alerts([WeatherAlert]?)
        case air(AirQualityCN?)
        case supplement(WeatherMetrics?)
        case hours(HourlyWeatherReport?)
    }

    @MainActor private func rescheduleBriefs() {
        let selected = city
        let matching = reportCity.map { LoadID($0, reportKey ?? "", 0) } == LoadID(selected, key, 0)
        WeatherBriefNotifications.replace(city: selected, hourly: matching ? hourlyPreview : nil,
                                          air: matching ? forecast?.metrics.air : nil)
    }

    @MainActor private func reload() async {
        let selected = city
        let selectedKey = key
        let target = LoadID(selected, selectedKey, revision)
        if let flight, flightTarget == target {
            await flight.value
            return
        }

        flight?.cancel()
        let token = UUID()
        flightToken = token
        flightTarget = target
        if reportCity.map({ LoadID($0, reportKey ?? "", 0) }) != LoadID(selected, selectedKey, 0) {
            forecast = nil
            alerts = nil
            alertQuery = nil
            hourlyPreview = nil
            if reportCity != nil { rescheduleBriefs() }
        }
        loading = true
        detailRefreshing = false
        failure = nil

        let request = Task { @MainActor in
            defer {
                if flightToken == token {
                    flight = nil
                    flightToken = nil
                    flightTarget = nil
                    loading = false
                    detailRefreshing = false
                    if !Task.isCancelled { rescheduleBriefs() }
                }
            }
            do {
                let report = try await WeatherAPI.load(selected, key: selectedKey, extended: true)
                try Task.checkCancellation()
                guard flightToken == token, LoadID(city, key, revision) == target else { return }
                forecast = report
                reportCity = selected
                reportKey = selectedKey
                alertQuery = report.locationKey
                detailRefreshing = true
                var selectedForHourly = selected
                selectedForHourly.locationKey = report.locationKey
                let hourlyCity = selectedForHourly
                await withTaskGroup(of: MetricsRefreshPart.self) { group in
                    group.addTask {
                        if let primary = try? await WeatherAPI.loadHourly(hourlyCity, key: selectedKey) { return .hours(primary) }
                        guard !selectedKey.isEmpty, !Task.isCancelled else { return .hours(nil) }
                        return .hours(try? await WeatherAPI.loadHourly(hourlyCity, key: ""))
                    }
                    if let id = report.locationKey {
                        group.addTask { .alerts(try? await WeatherAPI.loadAlerts(id, key: selectedKey)) }
                        group.addTask { .air(try? await WeatherAPI.loadAirQualityCN(id, key: selectedKey)) }
                        if report.metrics.needsSupplement {
                            let days = report.days.count
                            group.addTask { .supplement(try? await WeatherAPI.loadOpenMetrics(selected, days: days)) }
                        }
                    }
                    for await part in group {
                        guard !Task.isCancelled, flightToken == token, LoadID(city, key, revision) == target else {
                            group.cancelAll()
                            return
                        }
                        switch part {
                        case .alerts(let fresh):
                            alerts = fresh
                            await LocalWeatherAlerts.deliver((fresh ?? []).map(\.localCandidate), cityName: selected.name)
                        case .air(let fresh):
                            forecast?.metrics.air = fresh
                        case .supplement(let extra):
                            if let extra, let metrics = forecast?.metrics {
                                forecast?.metrics = metrics.fillingGaps(from: extra)
                            }
                        case .hours(let hours):
                            if let hours { hourlyPreview = hours }
                        }
                    }
                }
            } catch {
                guard !Task.isCancelled, flightToken == token, LoadID(city, key, revision) == target else { return }
                failure = message(error)
            }
        }
        flight = request
        await request.value
    }

    private func hero(_ report: Forecast) -> some View {
        let now = report.current
        return VStack(spacing: 3) {
            if showingLocation {
                Label("当前位置", systemImage: "location.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
            Text(city.name).font(.system(.largeTitle, design: .default).weight(.medium))
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if !city.region.isEmpty && city.region != city.name {
                Text(city.region).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.76))
            }
            Text("\(now.temp)°")
                .font(.system(size: 100, weight: .ultraLight)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel("气温 \(now.temp) 摄氏度")
            Label { Text(now.text) } icon: {
                Image(systemName: symbol(now.icon)).symbolRenderingMode(.multicolor).accessibilityHidden(true)
            }
            .font(.title3.weight(.semibold))
            if let first = report.days.first(where: { $0.date == DashboardCalendar.dayKey(.now) }) {
                Text("最高 \(first.high)°   最低 \(first.low)°")
                    .font(.headline).foregroundStyle(.white.opacity(0.92)).monospacedDigit().padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 278).padding(.top, 36).padding(.bottom, 36)
        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 5)
    }


}

private struct CityPicker: View {
    let key: String
    let onLocation: () -> Void
    let onSelect: (City) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var matches: [City] = []
    @State private var isSearching = false
    @State private var failure: String?

    var body: some View {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            List {
                Section {
                    Button {
                        onLocation()
                        dismiss()
                    } label: { Label("当前位置", systemImage: "location.fill") }
                }
                if term.isEmpty {
                    Section("常用城市") { ForEach(WeatherAPI.cities.prefix(10)) { row($0) } }
                } else {
                    if isSearching { ProgressView("搜索中…") }
                    if let failure { Text(failure).foregroundStyle(.secondary) }
                    if matches.isEmpty && !isSearching && failure == nil { Text("没找到城市，试试全名或拼音。").foregroundStyle(.secondary) }
                    ForEach(matches) { row($0) }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "城市名或拼音")
            .navigationTitle("切换城市")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .task(id: term) {
                guard !term.isEmpty else { matches = []; failure = nil; isSearching = false; return }
                matches = WeatherAPI.cities.filter { $0.name.contains(term) }
                failure = nil
                isSearching = true
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    let found = try await WeatherAPI.search(term, key: key)
                    try Task.checkCancellation()
                    matches = found
                    isSearching = false
                } catch {
                    guard !Task.isCancelled else { return }
                    failure = message(error)
                    isSearching = false
                }
            }
        }
    }

    private func row(_ city: City) -> some View {
        Button {
            onSelect(city)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(city.name).foregroundStyle(.primary)
                    if !city.region.isEmpty && city.region != city.name {
                        Text(city.region).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SourcePicker: View {
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isHuafeng: Bool
    @State private var draft: String
    @State private var error: String?

    init(key: String, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        _isHuafeng = State(initialValue: !key.isEmpty)
        _draft = State(initialValue: key)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务") {
                    Picker("数据源", selection: $isHuafeng) {
                        Text("Open-Meteo（免密钥）").tag(false)
                        Text("华风爱科").tag(true)
                    }
                    .pickerStyle(.inline)
                }
                if isHuafeng {
                    Section("华风爱科标准 OpenAPI") {
                        SecureField("OpenAPI Key", text: $draft)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Text("Key 加密保存在这台设备的钥匙串，不会内置到安装包。").font(.footnote).foregroundStyle(.secondary)
                        Link("查看华风爱科文档", destination: URL(string: "https://platform.weathercn.com/doc/api/")!)
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("天气数据源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let clean = isHuafeng ? draft.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                        if isHuafeng && (!(4...256).contains(clean.count) || clean.contains(where: \.isWhitespace)) {
                            error = "请填写有效的华风爱科 OpenAPI Key。"
                            return
                        }
                        guard WeatherKey.save(clean) else { error = "钥匙串保存失败，请重试。"; return }
                        onSave(clean)
                        dismiss()
                    }.fontWeight(.semibold)
                }
            }
        }
    }
}

private enum SavedCity {
    static func load() -> City {
        guard let data = UserDefaults.standard.data(forKey: "preferred-city"),
              let city = try? JSONDecoder().decode(City.self, from: data) else { return WeatherAPI.cities[0] }
        return city
    }
    static func save(_ city: City) {
        var city = city
        city.locationKey = nil
        if let data = try? JSONEncoder().encode(city) { UserDefaults.standard.set(data, forKey: "preferred-city") }
    }
}

extension View {
    @ViewBuilder func weatherPanel(radius: CGFloat, snowLanding: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let panel = background(.black.opacity(0.26), in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.15), lineWidth: 1) }
        if snowLanding {
            panel.anchorPreference(key: WeatherSurfaceBounds.self, value: .bounds) { [$0] }
        } else {
            panel
        }
    }

    @ViewBuilder func liquidControl() -> some View {
        if #available(iOS 26.0, *) { glassEffect(.regular.interactive(), in: .capsule) }
        else { background(.regularMaterial, in: Capsule()) }
    }
}

private func message(_ error: Error) -> String {
    if let localized = error as? LocalizedError, let detail = localized.errorDescription,
       detail.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return detail }
    if let e = error as? URLError, e.code == .timedOut { return "天气服务响应超时，请稍后重试。" }
    return "暂时连不上天气服务，请检查网络或数据源设置。"
}

func symbol(_ icon: String) -> String {
    switch icon {
    case "sun": return "sun.max.fill"
    case "night": return "moon.stars.fill"
    case "rain": return "cloud.rain.fill"
    case "snow": return "cloud.snow.fill"
    case "storm": return "cloud.bolt.rain.fill"
    case "fog": return "cloud.fog.fill"
    default: return "cloud.sun.fill"
    }
}

@MainActor
private final class CurrentPosition: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var city: City?
    @Published private(set) var status = "定位中，暂显示常用城市"
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastRequest = Date.distantPast
    private var inFlight = false
    private var awaitingPermission = false

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
    }

    func refresh(ask: Bool = false, force: Bool = false) {
        switch manager.authorizationStatus {
        case .notDetermined:
            status = "允许定位后，首页优先显示当前位置"
            if ask && !awaitingPermission {
                awaitingPermission = true
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways, .authorizedWhenInUse:
            guard !inFlight, force || Date().timeIntervalSince(lastRequest) > 60 else { return }
            inFlight = true
            lastRequest = Date()
            if city == nil { status = "定位中，暂显示常用城市" }
            manager.requestLocation()
        case .denied, .restricted:
            city = nil
            status = "未启用定位，显示常用城市。可在 iOS 设置里开启定位权限。"
        @unknown default:
            city = nil
            status = "当前无法定位，显示常用城市。"
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined { awaitingPermission = false }
        refresh()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        inFlight = false
        guard let point = locations.last, point.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(point.coordinate),
              abs(point.timestamp.timeIntervalSinceNow) < 600 else {
            if city == nil { status = "暂时没有可用的定位，显示常用城市。" }
            return
        }
        let lat = (point.coordinate.latitude * 100).rounded() / 100
        let lon = (point.coordinate.longitude * 100).rounded() / 100
        let previous = city
        if previous?.lat == lat && previous?.lon == lon { return }
        geocoder.cancelGeocode()
        city = City(name: "本地天气", region: "", lat: lat, lon: lon)
        Task { @MainActor in
            let results = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon), preferredLocale: Locale(identifier: "zh_CN"))
            guard city?.lat == lat, city?.lon == lon, let place = results?.first else { return }
            let name = place.locality ?? place.subAdministrativeArea ?? place.administrativeArea ?? "本地天气"
            let region = place.subLocality ?? place.administrativeArea ?? ""
            city = City(name: name, region: region, lat: lat, lon: lon)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        inFlight = false
        if city == nil && manager.authorizationStatus != .denied {
            status = "暂时无法获取定位，显示常用城市。"
        }
    }
}

private struct AlertSubscription: Codable {
    var server: URL
    var bearer: String
    var locationKey: String
    var city: String
    var token: String? = nil

    static func endpoint(_ raw: String) -> URL? {
        guard var c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              ["", "/", "/v1/subscription"].contains(c.path) else { return nil }
        c.path = "/v1/subscription"
        return c.url
    }
}

private final class PushNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
private final class PushRegistration: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    private static let account = "qingyu-alert-subscription"
    private static let session = URLSession(configuration: .ephemeral, delegate: PushNoRedirect(), delegateQueue: nil)
    @Published private(set) var subscription: AlertSubscription?
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    private var lastRenew = Date.distantPast
    private var pending: CheckedContinuation<String?, Never>?
    private var timeout: Task<Void, Never>?

    override init() {
        let raw = WeatherKey.read(account: Self.account)
        let data = Data(base64Encoded: raw)
        subscription = data.flatMap { try? JSONDecoder().decode(AlertSubscription.self, from: $0) }
        super.init()
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func renew() {
        guard let subscription, !busy, Date().timeIntervalSince(lastRenew) > 600 else { return }
        lastRenew = Date()
        update(subscription, ask: false)
    }

    func update(_ settings: AlertSubscription, ask: Bool) {
        guard !busy else { return }
        busy = true
        status = "正在注册预警推送…"
        Task { @MainActor in
            defer { busy = false }
            let center = UNUserNotificationCenter.current()
            let granted: Bool
            if ask {
                granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            } else {
                let permission = (await center.notificationSettings()).authorizationStatus
                granted = permission == .authorized || permission == .provisional || permission == .ephemeral
            }
            guard granted else {
                if let old = subscription, let token = old.token {
                    _ = await request("DELETE", old, token)
                }
                status = "通知权限未开启。"
                return
            }
            guard let token = await register() else {
                status = "未取得 APNs 设备令牌。请检查网络，以及安装包签名是否启用了推送能力。"
                return
            }
            if let old = subscription, let oldToken = old.token, oldToken != token {
                guard await request("DELETE", old, oldToken) else {
                    status = "旧设备令牌退订失败，稍后再试。"
                    return
                }
            }
            var next = settings
            next.token = token
            guard let encoded = try? JSONEncoder().encode(next),
                  WeatherKey.save(encoded.base64EncodedString(), account: Self.account) else {
                status = "无法将推送配置保存到钥匙串。"
                return
            }
            subscription = next
            if await request("POST", next, token) {
                status = "服务端已确认订阅。"
            } else {
                status = "服务端未确认订阅。请检查 HTTPS 地址、订阅口令和服务状态，然后重试。"
            }
        }
    }

    func disable() {
        guard let subscription, !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            if let token = subscription.token, !(await request("DELETE", subscription, token)) {
                status = "服务端未确认退订。请重试，或先在 iOS 设置里关闭通知。"
                return
            }
            guard WeatherKey.save("", account: Self.account) else {
                status = "已向服务端退订，但未能清除本机配置。请再试一次。"
                return
            }
            self.subscription = nil
            UIApplication.shared.unregisterForRemoteNotifications()
            status = "已关闭预警推送。"
        }
    }

    private func register() async -> String? {
        await withCheckedContinuation { continuation in
            pending = continuation
            timeout = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                finish(nil)
            }
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    private func finish(_ token: String?) {
        timeout?.cancel()
        timeout = nil
        let callback = pending
        pending = nil
        callback?.resume(returning: token)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        finish(deviceToken.map { String(format: "%02x", $0) }.joined())
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        finish(nil)
    }

    private func request(_ method: String, _ settings: AlertSubscription, _ token: String) async -> Bool {
        var req = URLRequest(url: settings.server, timeoutInterval: 12)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + settings.bearer, forHTTPHeaderField: "Authorization")
        var body = ["token": token]
        if method == "POST" { body["locationKey"] = settings.locationKey }
        req.httpBody = try? JSONEncoder().encode(body)
        let response = try? await Self.session.data(for: req).1 as? HTTPURLResponse
        return response?.statusCode == 204
    }
}

private struct AlertPushSettings: View {
    let city: City
    let locationKey: String?
    let currentAlerts: [WeatherAlert]
    let rescheduleBriefs: () -> Void
    @EnvironmentObject private var push: PushRegistration
    @Environment(\.dismiss) private var dismiss
    @State private var server = ""
    @State private var bearer = ""
    @State private var validation = ""

    var body: some View {
        NavigationStack {
            Form {
                WeatherBriefSettings(reschedule: rescheduleBriefs)
                LocalNotificationsSections(city: city, currentAlerts: currentAlerts)
                if let sub = push.subscription {
                    Section("订阅地区") {
                        Text(sub.city)
                        Button("重试订阅") { push.update(sub, ask: true) }
                        Button("退订并关闭", role: .destructive) { push.disable() }
                    }
                } else {
                    Section("订阅地区") {
                        Text(city.name)
                        if locationKey == nil {
                            Text("请先切换到华风爱科，并等待该地区天气成功加载。").font(.footnote)
                        }
                    }
                    Section("自建预警服务") {
                        TextField("HTTPS 服务地址", text: $server).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("订阅口令", text: $bearer).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("启用预警推送") {
                            guard let endpoint = AlertSubscription.endpoint(server), let locationKey,
                                  bearer.range(of: "^[A-Za-z0-9_-]{43,128}$", options: .regularExpression) != nil else {
                                validation = "请填写有效 HTTPS 地址和订阅口令。"
                                return
                            }
                            validation = ""
                            push.update(AlertSubscription(server: endpoint, bearer: bearer, locationKey: locationKey, city: city.name), ask: true)
                        }.disabled(locationKey == nil)
                    }
                }
                if !validation.isEmpty { Text(validation).font(.footnote).foregroundStyle(.red) }
                if !push.status.isEmpty { Text(push.status).font(.footnote) }
                Section {
                    Text("订阅固定地区的橙色和红色预警。服务端只接收地区代码和 APNs 设备令牌，不接收 GPS 坐标。需要自建服务和支持 APNs 的签名；不替代官方应急通知。")
                        .font(.footnote)
                    Text("晴屿天气 " + (Bundle.main.object(forInfoDictionaryKey: "QingyuDisplayVersion") as? String ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .disabled(push.busy)
            .navigationTitle("通知与预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }
}

@MainActor
private struct LocalNotificationsSections: View {
    let city: City
    let currentAlerts: [WeatherAlert]
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("qingyu-local-alerts-enabled") private var localEnabled = false
    @AppStorage("qingyu-local-notification-test-delay") private var delay = LocalNotificationTest.defaultDelay
    @State private var permission: UNAuthorizationStatus?
    @State private var testDue: Date?
    @State private var working = false
    @State private var feedback: String?

    var body: some View {
        Section {
            Toggle("本地气象预警", isOn: Binding(get: { localEnabled }, set: setLocalAlerts))
                .disabled(working)
            Text("打开或刷新 App 时检查华风爱科的橙色、红色预警。关闭 App 后，不会靠本地通知持续检查新预警。")
                .font(.footnote).foregroundStyle(.secondary)
        } header: { Text("本地通知") }

        Section {
            Stepper("测试延迟：\(delay) 秒", value: $delay, in: LocalNotificationTest.allowed)
                .disabled(working)
            Button("发送测试通知") { startTest() }.disabled(working)
            Text("默认 5 秒。测试通知由这台 iPhone 发送，不用 APNs，也不会生成真实预警。")
                .font(.footnote).foregroundStyle(.secondary)

            if let due = testDue {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(ceil(due.timeIntervalSince(context.date))))
                    if left > 0 {
                        Label("测试通知将在约 \(left) 秒后发送", systemImage: "timer")
                            .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                    } else {
                        Text("已到预计发送时间，请看系统横幅或通知中心。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if let feedback { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            if permission == .denied {
                Button("去系统设置开启通知") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
            }
        } header: { Text("测试通知") }

        .task { await updateStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await updateStatus() } }
        }
    }

    private func updateStatus() async {
        let center = UNUserNotificationCenter.current()
        permission = (await center.notificationSettings()).authorizationStatus
        if testDue == nil,
           let pending = (await center.pendingNotificationRequests()).first(where: { $0.identifier == LocalNotificationTest.requestID }),
           let trigger = pending.trigger as? UNTimeIntervalNotificationTrigger {
            testDue = trigger.nextTriggerDate()
        }
    }

    private func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        var status = (await center.notificationSettings()).authorizationStatus
        if status == .notDetermined {
            do { _ = try await center.requestAuthorization(options: [.alert, .sound]) }
            catch { feedback = "无法请求通知权限。"; return false }
            status = (await center.notificationSettings()).authorizationStatus
        }
        permission = status
        if LocalNotificationTest.mayDeliver(status) { return true }
        feedback = "通知权限未开启，请在系统设置中允许通知。"
        return false
    }

    private func setLocalAlerts(_ requested: Bool) {
        if !requested { localEnabled = false; feedback = nil; return }
        guard !working else { return }
        working = true
        feedback = nil
        Task { @MainActor in
            defer { working = false }
            guard await authorize() else { return }
            localEnabled = true
            await LocalWeatherAlerts.deliver(currentAlerts.map(\.localCandidate), cityName: city.name)
        }
    }

    private func startTest() {
        guard !working else { return }
        working = true
        feedback = nil
        Task { @MainActor in
            defer { working = false }
            guard await authorize() else { return }
            do { testDue = try await LocalNotificationTest.schedule(delay: delay) }
            catch { feedback = "测试通知没有安排成功，请稍后重试。" }
        }
    }
}

private struct HourlyDetail: View {
    let city: City
    let key: String
    @Environment(\.dismiss) private var dismiss
    @State private var report: HourlyWeatherReport?
    @State private var problem: String?
    @State private var revision = 0
    @State private var selectedTime: Date?
    @State private var measure: Measure = .temperature
    @State private var showList = false

    init(city: City, key: String, initial: HourlyWeatherReport? = nil) {
        self.city = city
        self.key = key
        _report = State(initialValue: initial)
    }

    private enum Measure: String, CaseIterable, Identifiable {
        case temperature = "气温"
        case feels = "体感温度"
        var id: Self { self }
        func value(_ p: HourlyWeatherPoint) -> Double? { self == .temperature ? p.temperature : p.feelsLike }
    }

    private struct Sample: Identifiable {
        let time: Date
        let value: Double
        let segment: Int
        var id: Date { time }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let report {
                        details(report)
                    } else if let problem {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("逐小时预报未加载", systemImage: "exclamationmark.circle").font(.headline)
                            Text(problem).foregroundStyle(.secondary)
                            Button("重试") { revision += 1 }.buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18).weatherPanel(radius: 20)
                    } else {
                        ProgressView("读取逐小时预报…").frame(maxWidth: .infinity).padding(30)
                    }
                }
                .frame(maxWidth: 660).frame(maxWidth: .infinity)
                .padding(18)
            }
            .background(LinearGradient(colors: [Color(red: 0.07, green: 0.18, blue: 0.35), Color(red: 0.03, green: 0.08, blue: 0.20)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("逐小时天气")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .task(id: revision) {
            if report != nil && revision == 0 { return }
            problem = nil
            do {
                let result: HourlyWeatherReport
                do {
                    result = try await WeatherAPI.loadHourly(city, key: key)
                } catch {
                    try Task.checkCancellation()
                    if key.isEmpty { throw error }
                    result = try await WeatherAPI.loadHourly(city, key: "")
                }
                try Task.checkCancellation()
                report = result
            } catch {
                guard !Task.isCancelled else { return }
                problem = message(error)
            }
        }
    }

    private func details(_ report: HourlyWeatherReport) -> some View {
        let points = report.points
        let active = nearest(points)
        let hasFeels = points.contains { $0.feelsLike != nil }
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(city.name).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if !city.region.isEmpty && city.region != city.name {
                    Text(city.region).font(.subheadline).foregroundStyle(.secondary)
                }
                Text("未来 24 小时 · 地区当地时间").font(.footnote).foregroundStyle(.secondary)
            }
            if let active {
                selectedReadout(active, zone: report.timeZone)
            }
            VStack(alignment: .leading, spacing: 12) {
                Picker("温度类型", selection: $measure) {
                    Text(Measure.temperature.rawValue).tag(Measure.temperature)
                    Text(Measure.feels.rawValue).tag(Measure.feels).disabled(!hasFeels)
                }
                .pickerStyle(.segmented)
                if !hasFeels {
                    Text("该数据源未返回逐小时体感温度。").font(.footnote).foregroundStyle(.secondary)
                }
                conditionStrip(points, zone: report.timeZone)
                let temperature = samples(points, using: measure.value)
                if temperature.isEmpty {
                    Text("此时段暂无\(measure.rawValue)数据。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    temperatureChart(temperature, active: active, zone: report.timeZone, extent: dateExtent(points))
                    if let low = temperature.map(\.value).min(), let high = temperature.map(\.value).max() {
                        Text("图中范围：最低 \(degree(low)) · 最高 \(degree(high))")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                Text("轻触或横向滑动图表查看每小时数值").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14).weatherPanel(radius: 22)

            VStack(alignment: .leading, spacing: 10) {
                Label("降水概率", systemImage: "drop.fill").font(.headline).accessibilityAddTraits(.isHeader)
                let precipitation = samples(points) { $0.precipitation.map(Double.init) }
                if precipitation.isEmpty {
                    Text("该数据源未返回逐小时降水概率。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    precipitationChart(precipitation, active: active, zone: report.timeZone, extent: dateExtent(points))
                }
                Text("概率以百分比显示，不是降水量。").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14).weatherPanel(radius: 22)

            DisclosureGroup("逐小时数值列表", isExpanded: $showList) {
                ForEach(points) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(timeLabel(point.time, zone: report.timeZone, showsDate: true))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Text(point.condition).font(.subheadline)
                        Spacer(minLength: 4)
                        Text(degree(measure.value(point))).font(.subheadline.monospacedDigit())
                        Text(point.precipitation.map { "\($0)%" } ?? "—").font(.caption.monospacedDigit()).foregroundStyle(.cyan)
                    }
                    .padding(.vertical, 5)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(14).weatherPanel(radius: 20)
            Link(destination: URL(string: key.isEmpty ? "https://open-meteo.com/" : "https://platform.weathercn.com/")!) {
                Label("预报来源：\(report.source)", systemImage: "arrow.up.right").font(.caption)
            }
        }
    }

    private func selectedReadout(_ point: HourlyWeatherPoint, zone: TimeZone) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol(point.icon)).symbolRenderingMode(.multicolor).font(.title)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(timeLabel(point.time, zone: zone, showsDate: true)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                Text(point.condition).font(.headline)
                Text("降水概率 " + (point.precipitation.map { "\($0)%" } ?? "—")).font(.caption).foregroundStyle(.cyan)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(degree(measure.value(point))).font(.system(.largeTitle,design:.rounded).weight(.medium)).monospacedDigit()
                Text(measure.rawValue).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14).weatherPanel(radius: 22)
        .accessibilityElement(children: .combine)
    }

    private func conditionStrip(_ points: [HourlyWeatherPoint], zone: TimeZone) -> some View {
        let total = min(points.count, 6)
        let chips = (0..<total).map { points[$0 * max(0,points.count - 1) / max(1,total - 1)] }
        return HStack(spacing: 3) {
            ForEach(chips) { point in
                Button { selectedTime = point.time } label: {
                    VStack(spacing: 5) {
                        Image(systemName: symbol(point.icon)).symbolRenderingMode(.multicolor)
                            .font(.system(size: 17)).accessibilityHidden(true)
                        Text(timeLabel(point.time, zone: zone)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(timeLabel(point.time, zone: zone, showsDate: true) + " " + point.condition)
            }
        }
    }

    private func temperatureChart(_ values: [Sample], active: HourlyWeatherPoint?, zone: TimeZone, extent: ClosedRange<Date>) -> some View {
        let low = values.map(\.value).min() ?? 0
        let high = values.map(\.value).max() ?? 1
        return Chart {
            if let active {
                RuleMark(x: .value("时刻", active.time))
                    .foregroundStyle(Color.white.opacity(0.36)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(values) { sample in
                AreaMark(x: .value("时刻", sample.time), yStart: .value("图表下界", low - 2),
                         yEnd: .value(measure.rawValue, sample.value), series: .value("时段", sample.segment))
                    .foregroundStyle(LinearGradient(colors: [Color.mint.opacity(0.46), Color.mint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
            ForEach(values) { sample in
                LineMark(x: .value("时刻", sample.time), y: .value(measure.rawValue, sample.value), series: .value("时段", sample.segment))
                    .foregroundStyle(Color.mint).lineStyle(StrokeStyle(lineWidth: 3))
                    .accessibilityLabel(Text(timeLabel(sample.time, zone: zone, showsDate: true)))
                    .accessibilityValue(Text(degree(sample.value)))
                PointMark(x: .value("时刻", sample.time), y: .value(measure.rawValue, sample.value))
                    .foregroundStyle(sample.time == active?.time ? Color.white : Color.mint)
                    .symbolSize(sample.time == active?.time ? 70 : 12)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: extent)
        .chartYScale(domain: (low - 2)...(high + 2))
        .chartXSelection(value: $selectedTime)
        .chartXAxis { timeAxis(zone) }
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel { if let d = value.as(Double.self) { Text(degree(d)) } }
            }
        }
        .frame(height: 190).accessibilityLabel("逐小时\(measure.rawValue)图")
    }

    private func precipitationChart(_ values: [Sample], active: HourlyWeatherPoint?, zone: TimeZone, extent: ClosedRange<Date>) -> some View {
        Chart {
            if let active {
                RuleMark(x: .value("时刻", active.time))
                    .foregroundStyle(Color.white.opacity(0.36)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(values) { sample in
                AreaMark(x: .value("时刻", sample.time), yStart: .value("图表下界", 0.0),
                         yEnd: .value("降水概率", sample.value), series: .value("时段", sample.segment))
                    .foregroundStyle(LinearGradient(colors: [Color.cyan.opacity(0.48), Color.cyan.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
            ForEach(values) { sample in
                LineMark(x: .value("时刻", sample.time), y: .value("降水概率", sample.value), series: .value("时段", sample.segment))
                    .foregroundStyle(Color.cyan).lineStyle(StrokeStyle(lineWidth: 2))
                    .accessibilityLabel(Text(timeLabel(sample.time, zone: zone, showsDate: true)))
                    .accessibilityValue(Text("\(Int(sample.value))%"))
                PointMark(x: .value("时刻", sample.time), y: .value("降水概率", sample.value))
                    .foregroundStyle(sample.time == active?.time ? Color.white : Color.cyan)
                    .symbolSize(sample.time == active?.time ? 52 : 8)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: extent)
        .chartYScale(domain: 0.0...100.0)
        .chartXSelection(value: $selectedTime)
        .chartXAxis { timeAxis(zone) }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0.0,25.0,50.0,75.0,100.0]) { value in
                AxisGridLine()
                AxisValueLabel { if let d = value.as(Double.self) { Text("\(Int(d))%") } }
            }
        }
        .frame(height: 140).accessibilityLabel("逐小时降水概率图")
    }

    private func timeAxis(_ zone: TimeZone) -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { value in
            AxisGridLine()
            AxisValueLabel { if let time = value.as(Date.self) { Text(timeLabel(time, zone: zone)) } }
        }
    }

    private func samples(_ points: [HourlyWeatherPoint], using field: (HourlyWeatherPoint) -> Double?) -> [Sample] {
        var last: Date?
        var segment = 0
        return points.compactMap { p in
            guard let value = field(p) else { last = nil; return nil }
            if let last {
                if p.time.timeIntervalSince(last) > 90 * 60 { segment += 1 }
            } else { segment += 1 }
            last = p.time
            return Sample(time: p.time, value: value, segment: segment)
        }
    }

    private func nearest(_ points: [HourlyWeatherPoint]) -> HourlyWeatherPoint? {
        guard let selectedTime else { return points.first }
        return points.min { abs($0.time.timeIntervalSince(selectedTime)) < abs($1.time.timeIntervalSince(selectedTime)) }
    }

    private func dateExtent(_ points: [HourlyWeatherPoint]) -> ClosedRange<Date> {
        let first = points.first?.time ?? .now
        let last = points.last?.time ?? first
        return first...max(last,first.addingTimeInterval(3600))
    }

    private func timeLabel(_ date: Date, zone: TimeZone, showsDate: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = zone
        formatter.dateFormat = showsDate ? "M月d日 HH:mm" : "HH:mm"
        return formatter.string(from: date)
    }

    private func degree(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...2))) + "°"
    }
}
