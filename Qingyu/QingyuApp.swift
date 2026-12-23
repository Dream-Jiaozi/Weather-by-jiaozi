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
    @AppStorage(WeatherLegalConsent.storageKey) private var consentRecord = ""
    @State private var pendingURL: URL?

    var body: some Scene {
        WindowGroup {
            Group {
                switch WeatherLegalConsent.route(welcomeComplete: welcomeComplete, stored: consentRecord) {
                case .dashboard:
                    WeatherHome(pendingURL: $pendingURL).environmentObject(pushRegistration)
                case .intro:
                    WelcomeScreen { welcomeComplete = true }
                case .agreement:
                    WeatherLegalScreen(onAccept: {
                        consentRecord = WeatherLegalConsent.record(at: Date())
                    }, onDecline: {
                        pendingURL = nil
                        welcomeComplete = false
                    }, onBack: {
                        pendingURL = nil
                        welcomeComplete = false
                    })
                }
            }
            .onOpenURL { url in
                if url.scheme == "qingyuweather" { pendingURL = url }
            }
        }
    }
}


private struct WeatherLegalScreen: View {
    var onAccept: (() -> Void)? = nil
    var onDecline: (() -> Void)? = nil
    var onBack: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var showPrivacy = false
    @State private var confirmDecline = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    Text("晴屿天气 · 用户协议及免责声明")
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("协议版本：V1.0\n更新日期：2026年12月8日")
                        .font(.subheadline).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("重要安全提示", systemImage: "exclamationmark.shield.fill")
                            .font(.headline).accessibilityAddTraits(.isHeader)
                        Text(WeatherLegalCopy.safety)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                    Button { showPrivacy = true } label: {
                        Label("查看独立隐私政策", systemImage: "hand.raised")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                    legalSections(WeatherLegalCopy.terms)
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(WeatherLegalCopy.links.indices, id: \.self) { index in
                            let link = WeatherLegalCopy.links[index]
                            if let url = URL(string: link.1) {
                                Link(link.0, destination: url)
                            }
                        }
                    }.font(.subheadline)
                }
                .padding(24).frame(maxWidth: 660).frame(maxWidth: .infinity)
                .textSelection(.enabled)
            }
            .navigationTitle(onAccept == nil ? "关于与法律条款" : "使用前请阅读")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(onBack == nil ? "关闭" : "返回") {
                        if let onBack { onBack() } else { dismiss() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let onAccept {
                    VStack(spacing: 6) {
                        Button(action: onAccept) {
                            Text("同意并继续").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("legal-accept")
                        Button("不同意，暂不使用", role: .cancel) { confirmDecline = true }
                            .frame(minHeight: 44).accessibilityIdentifier("legal-decline")
                    }
                    .padding(.horizontal, 22).padding(.vertical, 7)
                    .background(.regularMaterial)
                }
            }
            .navigationDestination(isPresented: $showPrivacy) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        Text("晴屿天气 · 隐私政策").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Text("版本：V1.0\n更新日期：2026年12月8日")
                            .font(.subheadline).foregroundStyle(.secondary)
                        legalSections(WeatherLegalCopy.privacy)
                        ForEach(WeatherLegalCopy.links.indices, id: \.self) { index in
                            let link = WeatherLegalCopy.links[index]
                            if let url = URL(string: link.1) { Link(link.0, destination: url) }
                        }
                    }
                    .padding(24).frame(maxWidth: 660).frame(maxWidth: .infinity)
                    .textSelection(.enabled)
                }
                .navigationTitle("隐私政策").navigationBarTitleDisplayMode(.inline)
            }
            .confirmationDialog("不同意将返回欢迎页，不会进入天气页面。", isPresented: $confirmDecline,
                                titleVisibility: .visible) {
                Button("不同意并返回", role: .destructive) { onDecline?() }
                Button("继续阅读", role: .cancel) {}
            }
        }
    }

    private func legalSections(_ sections: [(String, String)]) -> some View {
        ForEach(sections.indices, id: \.self) { index in
            let section = sections[index]
            VStack(alignment: .leading, spacing: 6) {
                Text(section.0).font(.headline).accessibilityAddTraits(.isHeader)
                Text(section.1).font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
                    Text("常规天气默认使用中国天气，可手动切换到免 Key 的 Open-Meteo 或已配置密钥的和风天气。气象预警和空气质量使用和风天气，日照和月相在本机计算。")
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

private enum HybridStores {
    static let weather = WeatherModuleCache<Forecast>("qingyu-weathercn-forecast-v1")
    static let alerts = WeatherModuleCache<QWeatherWarningBatch>("qingyu-qweather-alerts-v1")
    static let warningTTL = QWeatherWarningBatch.cacheTTL
    static let history = WeatherModuleCache<HistoricalHighs>("qingyu-archive-highs-v1")
    static let historyFailures = WeatherModuleCache<Bool>("qingyu-archive-retry-v1")
    static let historyTTL: TimeInterval = 370 * 24 * 3600
    static func historyKey(_ city: City, year: Int) -> String {
        cacheKey(["era5_land", city.id, String(year)])
    }
    static func historicalHighs(_ city: City, year: Int) async -> ModuleSnapshot<HistoricalHighs>? {
        let key = historyKey(city, year: year)
        if let saved = await history.read(key, maxAge: historyTTL) { return saved }
        if await historyFailures.read(key, maxAge: 3600) != nil { return nil }
        do {
            let result = try await WeatherAPI.loadHistoricalHighs(city, lastYear: year)
            try Task.checkCancellation()
            return await history.write(key, value: result)
        } catch {
            if !Task.isCancelled { _ = await historyFailures.write(key, value: true) }
            return nil
        }
    }
    static let hours = WeatherModuleCache<HourlyWeatherReport>("qingyu-weathercn-hours-v1")
    static let air = WeatherModuleCache<AirQualityCN>("qingyu-qweather-air-v1")
    static let airTTL: TimeInterval = 60 * 60
    static let airAccount = "qweather-air-api-key"
    static let airHostKey = "qingyu-qweather-air-host"

    static func airConfig() -> QWeatherConfig? {
        QWeatherConfig(host: UserDefaults.standard.string(forKey: airHostKey) ?? "", key: WeatherKey.read(account: airAccount))
    }

    static func cacheKey(_ fields: [String]) -> String {
        // Digest avoids storing raw credentials or city coordinates as cache keys.
        let data = (try? JSONEncoder().encode(fields)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func withAstronomy(_ raw: WeatherMetrics, city: City, now: Date = .now) -> WeatherMetrics {
        let today = DashboardCalendar.dayKey(now)
        var metrics = raw
        if !metrics.days.contains(where: { $0.date == today }) {
            metrics.days.insert(DailyMetricReport(date: today), at: 0)
        }
        metrics.days = metrics.days.map { day in
            var reading = day
            if let sun = LocalSolar.clockTimes(day: day.date, lat: city.lat, lon: city.lon, zone: DashboardCalendar.china) {
                reading.sunrise = .init(sun.rise, local: true)
                reading.sunset = .init(sun.set, local: true)
            }
            if let noon = DashboardCalendar.solarTime(day: day.date, clock: "12:00", zone: DashboardCalendar.china) {
                reading.moon = MetricsDecoder.estimatedMoon(noon).name
                reading.moonIsLocal = true
                reading.moonAge = nil; reading.moonRise = nil; reading.moonSet = nil
            }
            return reading
        }
        return metrics
    }
}

private struct WeatherHome: View {
    @Binding var pendingURL: URL?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var showProvenance = false
    @State private var deckCities = SavedCity.deck()
    @State private var nativePageCache: [String: ModuleSnapshot<Forecast>] = [:]
    @State private var nativeHistoryCache: [String: ModuleSnapshot<HistoricalHighs>] = [:]
    private var historyYear: Int { (Int(DashboardCalendar.dayKey(.now).prefix(4)) ?? 2026) - 1 }
    private func historySample(_ city: City) -> ModuleSnapshot<HistoricalHighs>? {
        nativeHistoryCache[HybridStores.historyKey(city, year: historyYear)]
    }
    @State private var nativeHourCache: [String: ModuleSnapshot<HourlyWeatherReport>] = [:]
    @State private var selectedHoursAt: Date?
    @State private var nativeAirCache: [String: ModuleSnapshot<AirQualityCN>] = [:]
    @State private var nativeWarningCache: [String: ModuleSnapshot<QWeatherWarningBatch>] = [:]
    @State private var requestedPage: WeatherNativeDeck.Slot?
    @State private var backgroundTheme = WeatherBackdropPhase()
    @State private var pagerMoving = false
    @EnvironmentObject private var push: PushRegistration
    @StateObject private var positioning = CurrentPosition()
    @State private var savedCity = SavedCity.load()
    @AppStorage("follow-device-weather-location") private var usesLocation = false
    @State private var alerts: [WeatherAlert]?
    @State private var warningCredits: [String] = []
    private var city: City { (usesLocation ? positioning.city : nil) ?? savedCity }
    private var showingLocation: Bool { usesLocation && positioning.city != nil }
    @State private var key = WeatherKey.read()
    @AppStorage("qingyu-regular-weather-provider") private var provider = RegularWeatherProvider.china
    @State private var qWeather = HybridStores.airConfig()
    @State private var airRecord: ModuleSnapshot<AirQualityCN>?
    @State private var airRecordScope: String?
    @State private var airError: String?
    @State private var airFlight: Task<Void, Never>?
    @State private var airFlightScope: String?
    @State private var airToken: UUID?
    @State private var airLoading = false
    @State private var forecastFetchedAt: Date?
    @State private var warningsFetchedAt: Date?
    @State private var warningsError: String?
    @State private var warningFlight: Task<Void, Never>?
    @State private var warningFlightScope: String?
    @State private var warningToken: UUID?
    @State private var alertRecordScope: String?
    @State private var storedForecast: Forecast?
    private var currentWeatherScopeMatches: Bool { reportTarget == LoadID(city, regularIdentity, provider, 0) }
    private var forecast: Forecast? {
        get { currentWeatherScopeMatches ? storedForecast : nil }
        nonmutating set { storedForecast = newValue }
    }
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
    @ScaledMetric(relativeTo: .largeTitle) private var heroTemperatureSize: CGFloat = 96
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
        let provider: RegularWeatherProvider
        let qConfig: QWeatherConfig?
        let preview: HourlyWeatherReport?
    }

    enum Panel: String, Identifiable {
        case cities, sources, alerts, hourly, metrics, warnings, about
        var id: String { rawValue }
    }

    private var warningScope: String? { secondaryWeatherScope(city) }

    private var activeAlerts: [WeatherAlert] {
        guard let warningScope, warningScope == alertRecordScope else { return [] }
        return (alerts ?? []).filter { $0.expiresAt.map { $0 > .now } ?? true }
    }

    private var activeWarningTime: Date? {
        warningScope == alertRecordScope ? warningsFetchedAt : nil
    }

    private var weatherKey: String { provider.apiKey(key) }
    private var qRegularIdentity: String { qWeather.map { HybridStores.cacheKey([$0.host, $0.key]) } ?? "" }
    private var regularIdentity: String { provider == .qWeather ? qRegularIdentity : weatherKey }
    private var needsWeatherKey: Bool { (provider.needsKey && key.isEmpty) || (provider == .qWeather && qWeather == nil) }

    private var airScope: String? { secondaryWeatherScope(city) }

    private func secondaryWeatherScope(_ target: City) -> String? {
        guard let qWeather, let pair = QWeatherConfig.coordinates(lat: target.lat, lon: target.lon) else { return nil }
        return HybridStores.cacheKey([target.name, target.region, pair, qWeather.host, qWeather.key])
    }

    private var selectedAir: ModuleSnapshot<AirQualityCN>? {
        guard let airScope, airScope == airRecordScope else { return nil }
        return airRecord
    }

    private var airReadout: String? {
        if qWeather == nil { return "在「更多 → 数据源」配置和风天气 API Host 和 Key。" }
        if airScope == nil { return "当前地区坐标不可用。" }
        if airLoading { return "正在读取和风天气空气质量…" }
        if let airError { return selectedAir == nil ? airError : airError + " 仍显示上次数据。" }
        return nil
    }

    var body: some View {
        NavigationStack {
            SystemWeatherPager(pages: nativeDeck.slots, settled: selectedNativeTab,
                               requested: requestedPage, reduceMotion: reduceMotion,
                               onMoving: { pagerMoving = true }, onSettled: commitNativePage,
                               page: makeWeatherPage)
            .onChange(of: forecast?.current.icon, initial: true) { _, icon in
                applyBackground(icon: icon, moving: pagerMoving)
            }
            .toolbar(.hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
            .task(id: nativeForecastAndSecondaryKeys) { await refreshNativePageCache() }
            .safeAreaInset(edge: .bottom, spacing: 0) { dashboardDock }
            .background {
                StableWeatherBackdrop(theme: backgroundTheme.theme, reduceMotion: reduceMotion,
                                      render: weatherBackdrop)
                    .ignoresSafeArea().accessibilityHidden(true)
            }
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
            .fullScreenCover(isPresented: $showProvenance) { provenancePage }
            .sheet(item: $sheet) { item in
                switch item {
                case .cities:
                    CityPicker(key: key, regular: provider, deck: deckCities,
                               selectedCityID: usesLocation ? nil : savedCity.id, locationEnabled: usesLocation,
                               onLocationChanged: setLocationEnabled, onDeckChange: updateCityDeck, onLocation: {
                        selectPage(0, forceLocation: true)
                    }, onSelect: selectCity)
                case .sources:
                    SourcePicker(key: key, provider: $provider, air: qWeather) { next, nextAir in
                        if next != key {
                            savedCity.locationKey = nil
                            key = next
                        }
                        qWeather = nextAir
                    }
                case .hourly:
                    if let hourlyTarget {
                        HourlyDetail(city: hourlyTarget.city, key: hourlyTarget.key, provider: hourlyTarget.provider, qConfig: hourlyTarget.qConfig, initial: hourlyTarget.preview)
                    }
                case .warnings:
                    DashboardWarnings(alerts: activeAlerts, fetchedAt: warningScope == alertRecordScope ? warningsFetchedAt : nil,
                                      error: qWeather == nil ? "请先配置和风天气的 API Host 和 Key。" : warningsError,
                                      attributions: warningScope == alertRecordScope ? warningCredits : [])
                case .metrics:
                    WeatherMetricDetails(selection: $metricSelection, city: city.name, report: forecast,
                                         local: HybridStores.withAstronomy(WeatherMetrics(), city: city),
                                         airSample: selectedAir, airNote: airReadout, loading: detailRefreshing)
                case .about:
                    WeatherLegalScreen()
                case .alerts:
                    AlertPushSettings(city: city,
                                      currentAlerts: activeAlerts,
                                      rescheduleBriefs: rescheduleBriefs)
                }
            }
            .task(id: LoadID(city, regularIdentity, provider, revision)) { await reload() }
            .task(id: warningScope) { await reloadWarnings() }
            .task(id: airScope) { await reloadAir() }
            .onAppear {
                if usesLocation { positioning.activate(ask: true) }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    if usesLocation { positioning.activate() }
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
                selectCity(chosen)
            }
        }
    }

    private func unifiedWeatherPage(_ slot: WeatherNativeDeck.Slot) -> some View {
        let focused = slot == selectedNativeTab
        let pageCity = nativePageCity(slot) ?? (focused ? city : nil)
        let liveMatches = focused && currentWeatherScopeMatches
        let cachedReport = pageCity.flatMap(nativePageSample)
        let pageReport = (liveMatches ? forecast : nil) ?? cachedReport?.value
        let pageHours = (liveMatches ? hourlyPreview : nil) ?? pageCity.flatMap(nativeHoursSample)?.value
        let pageAir = (focused ? selectedAir : nil) ?? pageCity.flatMap(nativeAirSample)
        let warningSample = pageCity.flatMap(nativeWarningSample)
        let useLiveWarnings = focused && activeWarningTime != nil
        let pageAlerts = useLiveWarnings ? activeAlerts : (warningSample?.value.alerts ?? []).filter { $0.expiresAt.map { $0 > .now } ?? true }
        let pageWarningTime = (useLiveWarnings ? activeWarningTime : nil) ?? warningSample?.fetchedAt
        let pageWarningCredits = useLiveWarnings ? warningCredits : warningSample?.value.attributions ?? []
        let phase = WeatherNoReportPhase(focused: focused, scopeMatches: liveMatches, loading: loading,
                                         needsKey: needsWeatherKey, failed: liveMatches && failure != nil)
        let pageRawName = pageCity?.name ?? "当前位置"
        let pageUsesLocation = slot == .location
        return ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let forecast = pageReport {
                        hero(forecast, showing: pageCity ?? city, location: pageUsesLocation && nativePageCity(.location) != nil)
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: DashboardOffsetKey.self,
                                        value: geometry.frame(in: .named("weather-home-scroll")).maxY)
                                }.accessibilityHidden(true)
                            }
                        if forecast.source == RegularWeatherProvider.openMeteo.name {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 9) { openMeteoAttribution }
                                VStack(alignment: .leading, spacing: 3) { openMeteoAttribution }
                            }.font(.caption2).foregroundStyle(.white.opacity(0.85))
                        }
                    }
                    if pageReport == nil {
                        VStack(spacing: 6) {
                            Text(pageRawName).font(.largeTitle)
                            Text(phase.subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.78))
                        }.frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    if focused && usesLocation && !showingLocation {
                        Label(positioning.status, systemImage: "location")
                            .font(.footnote).padding(12).weatherPanel(radius: 16)
                            .accessibilityElement(children: .combine)
                    }
                    if liveMatches, let failure {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(forecast == nil ? "暂时没取到天气" : "刷新失败，仍显示上次数据", systemImage: "exclamationmark.circle")
                                .font(.headline)
                            if forecast == nil {
                                Text("常规天气：\(provider == .china ? "中国天气" : provider.name) · 暂未获取")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Text(failure).font(.subheadline).foregroundStyle(.secondary)
                            HStack {
                                Button("重试") { revision += 1 }.buttonStyle(.bordered).disabled(loading)
                                if provider == .openMeteo {
                                    Link("在浏览器测试", destination: URL(string: "https://api.open-meteo.com/v1/forecast?latitude=39.90&longitude=116.41&current=temperature_2m")!)
                                        .font(.footnote)
                                        .accessibilityHint("用示例城市测试能否连接 Open-Meteo")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17)
                        .weatherPanel(radius: 23)
                    }

                    if let forecast = pageReport {
                        WeatherDashboard(report: forecast, alerts: pageAlerts, warningFetchedAt: pageWarningTime,
                                         warningStale: (pageWarningTime.map { Date.now.timeIntervalSince($0) >= HybridStores.warningTTL } ?? false) || (focused && warningsError != nil), hourly: pageHours,
                                         history: pageCity.flatMap(historySample)?.value,
                                         forecastLoading: !focused || detailRefreshing, air: pageAir, airNote: focused ? airReadout : nil,
                                         openAlerts: { sheet = .warnings }, openHourly: showHourly,
                                         openMetrics: openMetric)
                    } else {
                        if focused && needsWeatherKey {
                            Button { sheet = .sources } label: {
                                Label(provider == .qWeather ? "配置和风天气 API Host 和 Key" : "配置中国天气 API Key", systemImage: "key")
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(16).weatherPanel(radius: 23)
                            }.buttonStyle(.plain)
                        } else if focused && (pageHours != nil || phase == .unavailable || phase == .failed) {
                            hourlyButton
                        }
                        CompactWarningCard(alerts: pageAlerts, fetchedAt: pageWarningTime, stale: (pageWarningTime.map { Date.now.timeIntervalSince($0) >= HybridStores.warningTTL } ?? false) || (focused && warningsError != nil)) { sheet = .warnings }
                        QWeatherAirCard(sample: pageAir, note: focused ? airReadout : nil) { openMetric(.air) }
                        Button { openMetric(.sky) } label: {
                            Label("查看日出日落与月相 · 本机估算", systemImage: "sun.horizon")
                                .frame(maxWidth: .infinity, alignment: .leading).padding(16).weatherPanel(radius: 23)
                        }.buttonStyle(.plain)
                    }
                    if let history = pageCity.flatMap(historySample)?.value,
                       history.average(for: DashboardCalendar.dayKey(.now)) != nil, pageReport != nil {
                        Link("历史气温：Open-Meteo / ERA5-Land · CC BY 4.0",
                             destination: URL(string: "https://open-meteo.com/en/docs/historical-weather-api")!)
                            .font(.caption2).foregroundStyle(.white.opacity(0.82))
                    }
                    if focused {
                        if pageAlerts.isEmpty {
                            dashboardSourceFooter(report: pageReport, hours: pageHours,
                                                  air: pageAir, warningCredits: nil)
                        } else {
                            TimelineView(.periodic(from: .now, by: 30)) { context in
                                let hasVisibleWarning = pageAlerts.contains { $0.expiresAt.map { $0 > context.date } ?? true }
                                dashboardSourceFooter(report: pageReport, hours: pageHours, air: pageAir,
                                                      warningCredits: hasVisibleWarning ? pageWarningCredits : nil)
                            }
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.top, 10).padding(.bottom, 12)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: "weather-home-scroll")
            .onPreferenceChange(DashboardOffsetKey.self) { heroBottom in
                guard focused, slot == selectedNativeTab else { return }
                let next = pageReport != nil && heroBottom < (compactHero ? 62 : 48)
                if next != compactHero {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) { compactHero = next }
                }
            }
            .scrollBounceBehavior(.always)
            .refreshable { if slot == selectedNativeTab { await refreshBoth() } }
            .backgroundPreferenceValue(WeatherSurfaceBounds.self) { anchors in
                if focused, let kind = pageReport?.current.icon, ["rain", "storm", "snow"].contains(kind) {
                    GeometryReader { proxy in
                        WeatherParticles(kind: kind, surfaces: anchors.map { proxy[$0] }, layer: .sky,
                                         running: scenePhase == .active && sheet == nil)
                    }
                    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlayPreferenceValue(WeatherSurfaceBounds.self) { anchors in
                if focused, pageReport?.current.icon == "snow" {
                    GeometryReader { proxy in
                        WeatherParticles(kind: "snow", surfaces: anchors.map { proxy[$0] }, layer: .cardRims,
                                         running: scenePhase == .active && sheet == nil)
                    }
                    .clipped().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .accessibilityHidden(!focused)
            .overlay(alignment: .top) {
                if focused, compactHero, let current = pageReport?.current {
                    VStack(spacing: 2) {
                        Text(pageRawName).font(.headline).foregroundStyle(.white).lineLimit(1)
                        Text("\(current.temp)°" + (current.feels.map { " | 体感温度：\($0)°" } ?? " | \(current.text)")).font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(.ultraThinMaterial)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .combine)
                    .transition(reduceMotion ? .identity : .opacity)
                }
            }
    }

    private func showHourly() {
        hourlyTarget = HourlyTarget(city: city, key: weatherKey, provider: provider, qConfig: qWeather, preview: hourlyPreview)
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


    private var nativeDeck: WeatherNativeDeck { WeatherNativeDeck(savedIDs: deckCities.map(\.id)) }
    private var selectedNativeTab: WeatherNativeDeck.Slot {
        nativeDeck.selection(usesLocation: usesLocation, savedID: savedCity.id)
    }

    private func nativePageCity(_ slot: WeatherNativeDeck.Slot) -> City? {
        switch slot {
        case .location: return positioning.city
        case .saved(let id): return deckCities.first { $0.id == id }
        }
    }

    private func nativeCacheKey(_ city: City) -> String {
        HybridStores.cacheKey(provider.cacheFields(cityID: city.id, chinaKey: weatherKey, qIdentity: qRegularIdentity))
    }

    private var nativeCacheKeys: [String] {
        nativeDeck.slots.compactMap(nativePageCity).map(nativeCacheKey)
    }

    private func nativePageSample(_ city: City) -> ModuleSnapshot<Forecast>? {
        guard let sample = nativePageCache[nativeCacheKey(city)],
              sample.fresh(at: .now, ttl: 12 * 3600) else { return nil }
        return sample
    }

    private var nativeSecondaryKeys: [String] {
        nativeDeck.slots.compactMap(nativePageCity).compactMap(secondaryWeatherScope)
    }

    private var nativeForecastAndSecondaryKeys: [[String]] { [nativeCacheKeys, nativeSecondaryKeys] }

    private func nativeAirSample(_ city: City) -> ModuleSnapshot<AirQualityCN>? {
        secondaryWeatherScope(city).flatMap { nativeAirCache[$0] }
    }

    private func nativeWarningSample(_ city: City) -> ModuleSnapshot<QWeatherWarningBatch>? {
        guard let key = secondaryWeatherScope(city), let snapshot = nativeWarningCache[key],
              snapshot.fresh(at: .now, ttl: 2 * 3600) else { return nil }
        return snapshot
    }

    @MainActor private func refreshNativePageCache() async {
        let keys = Set(nativeCacheKeys)
        let secondaryKeys = Set(nativeSecondaryKeys)
        var next = nativePageCache.filter { keys.contains($0.key) }
        var nextHours = nativeHourCache.filter { keys.contains($0.key) }
        for cacheKey in keys {
            async let cachedForecast = HybridStores.weather.read(cacheKey, maxAge: 12 * 3600)
            async let cachedHours = HybridStores.hours.read(cacheKey, maxAge: 12 * 3600)
            if let cached = await cachedForecast { next[cacheKey] = cached }
            if let cached = await cachedHours { nextHours[cacheKey] = cached }
        }
        var nextAir = nativeAirCache.filter { secondaryKeys.contains($0.key) }
        var nextWarnings = nativeWarningCache.filter { secondaryKeys.contains($0.key) }
        for cacheKey in secondaryKeys {
            async let cachedAir = HybridStores.air.read(cacheKey)
            async let cachedWarnings = HybridStores.alerts.read(cacheKey, maxAge: 2 * 3600)
            if let cached = await cachedAir { nextAir[cacheKey] = cached }
            if let cached = await cachedWarnings { nextWarnings[cacheKey] = cached }
        }
        guard !Task.isCancelled, keys == Set(nativeCacheKeys), secondaryKeys == Set(nativeSecondaryKeys) else { return }
        for (key, value) in nativeAirCache where secondaryKeys.contains(key) {
            if nextAir[key].map({ $0.fetchedAt < value.fetchedAt }) ?? true { nextAir[key] = value }
        }
        for (key, value) in nativeWarningCache where secondaryKeys.contains(key) {
            if nextWarnings[key].map({ $0.fetchedAt < value.fetchedAt }) ?? true { nextWarnings[key] = value }
        }
        nativeAirCache = nextAir
        nativeWarningCache = nextWarnings
        for (key, value) in nativePageCache where keys.contains(key) {
            if next[key].map({ $0.fetchedAt < value.fetchedAt }) ?? true { next[key] = value }
        }
        nativePageCache = next
        for (key, value) in nativeHourCache where keys.contains(key) {
            if nextHours[key].map({ $0.fetchedAt < value.fetchedAt }) ?? true { nextHours[key] = value }
        }
        nativeHourCache = nextHours
    }

    private func nativeHoursSample(_ city: City) -> ModuleSnapshot<HourlyWeatherReport>? {
        guard let sample = nativeHourCache[nativeCacheKey(city)],
              sample.fresh(at: .now, ttl: 12 * 3600) else { return nil }
        return sample
    }

    private func makeWeatherPage(_ slot: WeatherNativeDeck.Slot) -> WeatherPagerContent {
        let focused = slot == selectedNativeTab
        let pageCity = nativePageCity(slot) ?? (focused ? city : nil)
        let liveMatches = focused && currentWeatherScopeMatches
        let forecastAt = pageCity.flatMap(nativePageSample)?.fetchedAt
        let historyStamp = pageCity.flatMap(historySample).map { String($0.fetchedAt.timeIntervalSince1970) } ?? ""
        let hoursAt = pageCity.flatMap(nativeHoursSample)?.fetchedAt
        let presentation = WeatherPagerPresentationKey(slot: slot, city: pageCity?.id,
             provider: provider.rawValue, focus: focused,
             weatherAt: (liveMatches ? forecastFetchedAt : nil) ?? forecastAt,
             hourlyAt: (liveMatches ? selectedHoursAt : nil) ?? hoursAt,
             airAt: (focused ? selectedAir?.fetchedAt : nil) ?? pageCity.flatMap(nativeAirSample)?.fetchedAt,
             warningsAt: (focused ? activeWarningTime : nil) ?? pageCity.flatMap(nativeWarningSample)?.fetchedAt,
             focusedDetails: [historyStamp] + (focused ? [
                airReadout ?? "", failure ?? "", warningsError ?? "", String(liveMatches), String(loading),
                String(detailRefreshing), String(needsWeatherKey), positioning.status, String(compactHero),
                String(scenePhase == .active), String(sheet == nil), String(reduceMotion)
             ] : []))
        return WeatherPagerContent(key: presentation) { AnyView(unifiedWeatherPage(slot)) }
    }

    private var pageIndex: Int { nativeDeck.slots.firstIndex(of: selectedNativeTab) ?? 0 }

    private func updateCityDeck(_ items: [City]) {
        guard !items.isEmpty else { return }
        deckCities = items
        SavedCity.saveDeck(items)
        if !items.contains(where: { $0.id == savedCity.id }), let fallback = items.first {
            savedCity = fallback
            SavedCity.save(fallback)
            compactHero = false
        }
    }

    private func setLocationEnabled(_ enabled: Bool) {
        if enabled {
            selectPage(0, forceLocation: true)
        } else if usesLocation {
            positioning.deactivate()
            usesLocation = false
            requestedPage = .saved(savedCity.id)
        }
    }

    private func selectCity(_ next: City) {
        let pending = SavedCity.add(next, to: deckCities)
        deckCities = pending
        SavedCity.saveDeck(pending)
        requestedPage = .saved(next.id)
    }

    private func selectPage(_ index: Int, forceLocation: Bool = false) {
        guard nativeDeck.slots.indices.contains(index) else { return }
        let page = nativeDeck.slots[index]
        if page == selectedNativeTab {
            if page == .location && forceLocation { positioning.activate(ask: true, force: true) }
            return
        }
        requestedPage = page
    }

    private func applyBackground(icon: String?, moving: Bool) {
        let updated = backgroundTheme.receiving(icon, moving: moving)
        guard updated != backgroundTheme else { return }
        backgroundTheme = updated
    }

    private func commitNativePage(_ page: WeatherNativeDeck.Slot) {
        requestedPage = nil
        pagerMoving = false
        guard nativeDeck.slots.contains(page), page != selectedNativeTab else {
            applyBackground(icon: forecast?.current.icon, moving: false)
            return
        }
        compactHero = false
        failure = nil
        switch page {
        case .location:
            usesLocation = true
            positioning.activate(ask: true)
        case .saved:
            guard let next = nativePageCity(page) else { return }
            positioning.deactivate(keepAuthorizedFix: true)
            usesLocation = false
            savedCity = next
            SavedCity.save(next)
        }
        if let scope = airScope {
            let sample = nativeAirSample(city)
            if airRecordScope != scope || (sample.map { $0.fetchedAt > (airRecord?.fetchedAt ?? .distantPast) } ?? false) {
                airRecordScope = scope
                airRecord = sample
            }
        }
        if let scope = warningScope {
            let batch = nativeWarningSample(city)
            if alertRecordScope != scope || (batch.map { $0.fetchedAt > (warningsFetchedAt ?? .distantPast) } ?? false) {
                alertRecordScope = scope
                alerts = batch?.value.alerts
                warningsFetchedAt = batch?.fetchedAt
                warningCredits = batch?.value.attributions ?? []
            }
        }
        airError = nil; warningsError = nil
        let hours = nativeHoursSample(city)
        if !currentWeatherScopeMatches || (hours.map { $0.fetchedAt > (selectedHoursAt ?? .distantPast) } ?? false) {
            hourlyPreview = hours?.value
            selectedHoursAt = hours?.fetchedAt
        }
        if let snapshot = nativePageSample(city), !currentWeatherScopeMatches || snapshot.fetchedAt > (forecastFetchedAt ?? .distantPast) {
            var report = snapshot.value
            report.metrics = HybridStores.withAstronomy(report.metrics, city: city)
            reportTarget = LoadID(city, regularIdentity, provider, 0)
            forecast = report
            forecastFetchedAt = snapshot.fetchedAt
        }
        applyBackground(icon: forecast?.current.icon, moving: false)
    }

    private var allowGlass: Bool { !reduceTransparency && contrast != .increased }

    @ViewBuilder private var dashboardDock: some View {
        if #available(iOS 26.0, *), allowGlass {
            GlassEffectContainer(spacing: 12) {
                dockContent
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
        } else {
            dockContent
                .padding(.horizontal, 12).padding(.vertical, 3)
                .background(.clear)
        }
    }

    private var dockContent: some View {
        HStack(spacing: 8) {
            Menu {
                Button { selectPage(0, forceLocation: true) } label: { Label("使用当前位置", systemImage: "location.fill") }
                Button { Task { await refreshBoth() } } label: { Label("刷新天气", systemImage: "arrow.clockwise") }
                    .disabled(loading)
                Button { sheet = .sources } label: { Label("数据源", systemImage: "slider.horizontal.3") }
                Button { sheet = .alerts } label: { Label("通知与预警", systemImage: "bell") }
                Button { sheet = .about } label: { Label("关于与法律条款", systemImage: "info.circle") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 23, weight: .medium))
                    .frame(width: 46, height: 44).contentShape(Rectangle()).dashboardGlass(allowGlass)
            }.accessibilityLabel("更多")
            Spacer(minLength: 0)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        pageButton(index: 0, name: "当前位置", systemImage: "location.fill").id(0)
                        ForEach(Array(nativeDeck.slots.dropFirst().enumerated()), id: \.element) { offset, slot in
                            if let choice = nativePageCity(slot) {
                                pageButton(index: offset + 1, name: choice.name, systemImage: nil).id(offset + 1)
                            }
                        }
                    }
                }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
                    .onChange(of: pageIndex, initial: true) { _, index in reader.scrollTo(index, anchor: .center) }
            }
            .frame(maxWidth: CGFloat(min(5, nativeDeck.slots.count)) * 42)
            .dashboardGlass(allowGlass)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("天气城市页")
            .accessibilityAdjustableAction { direction in
                if direction == .increment { selectPage(pageIndex + 1) }
                if direction == .decrement { selectPage(pageIndex - 1) }
            }
            Spacer(minLength: 0)
            Button { sheet = .cities } label: {
                Image(systemName: "list.bullet").font(.system(size: 21, weight: .medium))
                    .frame(width: 46, height: 44).contentShape(Rectangle()).dashboardGlass(allowGlass)
            }
            .accessibilityLabel("城市列表与搜索")
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    private func pageButton(index: Int, name: String, systemImage: String?) -> some View {
        Button { selectPage(index, forceLocation: index == 0) } label: {
            Group {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 11, weight: .semibold)) }
                else { Circle().fill(.white).frame(width: 7, height: 7) }
            }
            .opacity(pageIndex == index ? 1 : 0.57)
            .frame(width: deckCities.count == 4 ? 34 : 42, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(pageIndex == index ? .isSelected : [])
    }

    private func weatherBackdrop(_ theme: String) -> some View {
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
        let key: String; let provider: RegularWeatherProvider; let revision: Int
        init(_ city: City, _ key: String, _ provider: RegularWeatherProvider, _ revision: Int) {
            lat = city.lat; lon = city.lon; placeID = provider == .china ? city.locationKey : nil
            self.key = key; self.provider = provider; self.revision = revision
        }
    }
    @State private var reportTarget: LoadID?

    private enum MetricsRefreshPart: Sendable {
        case weather(Forecast?, String?)
        case hours(HourlyWeatherReport?)
        case history(ModuleSnapshot<HistoricalHighs>?)
    }

    private func openMetric(_ group: MetricGroup) {
        metricSelection = group
        sheet = .metrics
    }

    private func dashboardSourceFooter(report: Forecast?, hours: HourlyWeatherReport?,
                                       air: ModuleSnapshot<AirQualityCN>?, warningCredits: [String]?) -> some View {
        let displayedHours = report != nil && hours?.points.isEmpty == false ? hours : nil
        return sourceFooter(DashboardWeatherCredits(
            weatherSource: report?.source, hourlySource: displayedHours?.source,
            weatherMetadata: report?.attributions ?? [], hourlyMetadata: displayedHours?.attributions ?? [],
            airMetadata: air?.value.attributions, warningMetadata: warningCredits
        ))
    }

    private func sourceFooter(_ credits: DashboardWeatherCredits) -> some View {
        VStack(spacing: 7) {
            if let label = credits.label(for: .qWeather) {
                QRegularCredit(lines: credits.qMetadata, label: label, compactOfficialLink: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            let other = credits.brands.filter { $0 != .qWeather }
            if !other.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(other, id: \.self) { candidate in
                        if let label = credits.label(for: candidate) {
                            Link(label, destination: candidate.website)
                        }
                    }
                }.font(.footnote).foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
                .padding(.horizontal, 10).accessibilityHidden(true)
            Button { showProvenance = true } label: {
                HStack(spacing: 5) {
                    Text("天气数据和地图数据来源")
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.85))
            .font(.footnote)
        }
        .padding(.top, 4)
    }

    private var provenancePage: some View {
        NavigationStack {
            Form {
                Section(provider == .qWeather ? "和风天气 · 实况与预报" : "天气") {
                    Text("常规天气配置：\(provider.name)")
                    if let shown = forecast {
                        Text("显示的数据：\(shown.source)")
                        if let time = forecastFetchedAt { Text("天气获取于 \(DashboardTime.label(time))") }
                        if !shown.current.updated.isEmpty { Text("天气实况观测于 \(shown.current.updated)") }
                        if shown.source != RegularWeatherProvider.openMeteo.name,
                           shown.metrics.current[.pressure]?.isOpenMeteoSupplement == true {
                            Text("气压来源：Open-Meteo")
                        }
                    } else {
                        Text("目前没有显示天气实况")
                    }
                    if let hourlyPreview {
                        Text("逐小时预报：\(hourlyPreview.source)")
                    }
                    let qForecast = forecast?.source == RegularWeatherProvider.qWeather.name
                    let qHours = hourlyPreview?.source == RegularWeatherProvider.qWeather.name
                    if qForecast || qHours {
                        QRegularCredit(lines: (qForecast ? forecast?.attributions ?? [] : [])
                            + (qHours ? hourlyPreview?.attributions ?? [] : []))
                    }
                    Text("最近请求时间未单独记录。").font(.footnote).foregroundStyle(.secondary)
                    if provider != .qWeather { Link("前往 \(provider.name)", destination: provider.website) }
                    if provider == .openMeteo || forecast?.source == RegularWeatherProvider.openMeteo.name {
                        Link("Open-Meteo · CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                    }
                }
                Section("空气质量与预警") {
                    Link("前往和风天气", destination: URL(string: "https://www.qweather.com/")!)
                    Text("AQI CN 与气象预警使用和风天气；发布机构见预警原文。")
                    if let air = selectedAir {
                        Text("空气质量获取于 \(DashboardTime.label(air.fetchedAt))")
                        if let observed = air.value.observedAt { Text("空气质量观测于 \(DashboardTime.label(observed))") }
                        Text(air.fresh(at: .now, ttl: HybridStores.airTTL) ? "空气质量缓存有效（60 分钟）" : "空气质量为上次结果（60 分钟缓存已到期）")
                        provenanceCredits(air.value.attributions)
                    } else { Text("空气质量暂无数据（按城市缓存 60 分钟）") }
                    if let time = activeWarningTime { Text("预警检查获取于 \(DashboardTime.label(time))") }
                    Text("预警按城市缓存 5 分钟；有效时间见预警原文。")
                    if let warningsError { Text(warningsError) }
                    if let airReadout { Text(airReadout) }
                    if warningScope == alertRecordScope { provenanceCredits(warningCredits) }
                    Text("最近请求时间未单独记录。").font(.footnote).foregroundStyle(.secondary)
                }
                Section("地图与天文") {
                    Text("当前页面不显示地图瓦片。日出、日落与月相由设备本机估算。")
                    if provider == .openMeteo {
                        Link("离线地名索引：GeoNames", destination: URL(string: "https://www.geonames.org/export/")!)
                        Link("GeoNames · CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                        Text("离线索引已筛选、译名和去重，仅用于查询天气。")
                        Link("Open-Meteo 地名检索（GeoNames）", destination: URL(string: "https://open-meteo.com/en/docs/geocoding-api")!)
                    }
                }
            }
            .navigationTitle("天气数据和地图数据来源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { showProvenance = false } label: { Label("返回", systemImage: "chevron.left") }
                }
            }
        }
    }

    private func provenanceCredits(_ values: [String]) -> some View {
        ExactQWeatherCreditLines(lines: values)
    }

    @MainActor private func rescheduleBriefs() {
        let selected = city
        let matching = reportTarget == LoadID(selected, regularIdentity, provider, 0)
        WeatherBriefNotifications.replace(city: selected, hourly: matching ? hourlyPreview : nil,
                                          air: selectedAir?.value, airFetchedAt: selectedAir?.fetchedAt)
    }

    @MainActor private func refreshBoth() async {
        async let weather: Void = reload()
        async let air: Void = reloadAir()
        async let warnings: Void = reloadWarnings()
        _ = await (weather, air, warnings)
    }

    @MainActor private func reloadAir() async {
        let selected = city
        guard let config = qWeather, let scope = airScope else {
            airFlight?.cancel()
            airToken = nil; airFlightScope = nil; airFlight = nil
            airRecord = nil; airRecordScope = nil; airError = nil; airLoading = false
            return
        }
        if let airFlight, airFlightScope == scope { await airFlight.value; return }
        airFlight?.cancel()
        let token = UUID()
        airToken = token; airFlightScope = scope
        if airRecordScope != scope { airRecord = nativeAirCache[scope] }
        airRecordScope = scope; airError = nil
        let task = Task { @MainActor in
            defer {
                if airToken == token {
                    airFlight = nil; airFlightScope = nil; airToken = nil; airLoading = false
                }
            }
            let cached = await HybridStores.air.read(scope)
            guard !Task.isCancelled, airToken == token, airScope == scope else { return }
            if let cached, airRecord.map({ $0.fetchedAt <= cached.fetchedAt }) ?? true {
                airRecord = cached
                if nativeSecondaryKeys.contains(scope) { nativeAirCache[scope] = cached }
            }
            if airRecord?.fresh(at: .now, ttl: HybridStores.airTTL) == true { return }
            airLoading = true
            do {
                let value = try await QWeatherAir.fetch(config: config, lat: selected.lat, lon: selected.lon)
                try Task.checkCancellation()
                let stored = await HybridStores.air.write(scope, value: value)
                guard airToken == token, airScope == scope else { return }
                airRecord = stored; airError = nil
                if nativeSecondaryKeys.contains(scope) { nativeAirCache[scope] = stored }
                rescheduleBriefs()
            } catch {
                guard !Task.isCancelled, airToken == token, airScope == scope else { return }
                airError = message(error)
            }
        }
        airFlight = task
        await task.value
    }

    @MainActor private func reloadWarnings() async {
        let selected = city
        guard let config = qWeather, let scope = warningScope else {
            warningFlight?.cancel()
            warningToken = nil; warningFlightScope = nil; warningFlight = nil
            alerts = nil; warningsFetchedAt = nil; warningsError = nil; warningCredits = []; alertRecordScope = nil
            return
        }
        if let warningFlight, warningFlightScope == scope { await warningFlight.value; return }
        warningFlight?.cancel()
        let token = UUID()
        warningToken = token; warningFlightScope = scope
        if alertRecordScope != scope {
            let batch = nativeWarningSample(city)
            alerts = batch?.value.alerts
            warningsFetchedAt = batch?.fetchedAt
            warningCredits = batch?.value.attributions ?? []
        }
        alertRecordScope = scope; warningsError = nil
        let task = Task { @MainActor in
            defer {
                if warningToken == token { warningToken = nil; warningFlightScope = nil; warningFlight = nil }
            }
            func applies() -> Bool { !Task.isCancelled && warningToken == token && warningScope == scope }
            let cached = await HybridStores.alerts.read(scope, maxAge: 2 * 3600)
            guard applies() else { return }
            if let cached, warningsFetchedAt.map({ $0 <= cached.fetchedAt }) ?? true {
                alerts = cached.value.alerts; warningsFetchedAt = cached.fetchedAt
                warningCredits = cached.value.attributions
                if nativeSecondaryKeys.contains(scope) { nativeWarningCache[scope] = cached }
            }
            if nativeWarningCache[scope]?.fresh(at: .now, ttl: HybridStores.warningTTL) == true
                || cached?.fresh(at: .now, ttl: HybridStores.warningTTL) == true { return }
            do {
                let next = try await QWeatherAir.fetchWarnings(config: config, lat: selected.lat, lon: selected.lon)
                guard applies() else { return }
                let now = Date.now
                alerts = next.alerts; warningsFetchedAt = now; warningsError = nil; warningCredits = next.attributions
                let stored = await HybridStores.alerts.write(scope, value: next, now: now)
                if applies() {
                    if nativeSecondaryKeys.contains(scope) { nativeWarningCache[scope] = stored }
                    await LocalWeatherAlerts.deliver(next.alerts.map(\.localCandidate), cityName: selected.name)
                }
            } catch {
                guard applies() else { return }
                let reason = message(error)
                warningsError = "和风天气预警未能更新：" + reason + (cached == nil ? "" : " 暂显示上次检查结果。")
            }
        }
        warningFlight = task
        await task.value
    }

    @MainActor private func reload() async {
        let selected = city
        let regular = provider
        let selectedKey = weatherKey
        let selectedQ = qWeather
        let selectedQIdentity = qRegularIdentity
        let target = LoadID(selected, regularIdentity, regular, revision)
        let snapshotTarget = LoadID(selected, regularIdentity, regular, 0)
        if let flight, flightTarget == target { await flight.value; return }
        flight?.cancel()
        let token = UUID()
        flightToken = token; flightTarget = target
        if reportTarget != snapshotTarget {
            forecast = nil; forecastFetchedAt = nil
            let cached = nativeHoursSample(selected)
            hourlyPreview = cached?.value; selectedHoursAt = cached?.fetchedAt
            if reportTarget != nil { rescheduleBriefs() }
        }
        reportTarget = snapshotTarget
        failure = nil
        guard (!regular.needsKey || !selectedKey.isEmpty) && (regular != .qWeather || selectedQ != nil) else {
            flight = nil; flightToken = nil; flightTarget = nil
            loading = false; detailRefreshing = false
            return
        }
        loading = true; detailRefreshing = true
        let storeKey = HybridStores.cacheKey(regular.cacheFields(cityID: selected.id, chinaKey: selectedKey, qIdentity: selectedQIdentity))
        let request = Task { @MainActor in
            defer {
                if flightToken == token {
                    flight = nil; flightToken = nil; flightTarget = nil
                    loading = false; detailRefreshing = false
                    if !Task.isCancelled { rescheduleBriefs() }
                }
            }
            func applies() -> Bool { !Task.isCancelled && flightToken == token && LoadID(city, regularIdentity, provider, revision) == target }
            async let cachedForecast = HybridStores.weather.read(storeKey, maxAge: 12 * 3600)
            async let cachedHours = HybridStores.hours.read(storeKey, maxAge: 12 * 3600)
            let (lastForecast, lastHours) = await (cachedForecast, cachedHours)
            guard applies() else { return }
            if var snapshot = lastForecast?.value {
                snapshot.metrics = HybridStores.withAstronomy(snapshot.metrics, city: selected)
                forecast = snapshot; forecastFetchedAt = lastForecast?.fetchedAt
            }
            if let lastHours {
                hourlyPreview = lastHours.value
                selectedHoursAt = lastHours.fetchedAt
                if nativeCacheKeys.contains(storeKey) { nativeHourCache[storeKey] = lastHours }
            }
            var resolved = selected
            if regular.needsKey {
                do { resolved.locationKey = try await WeatherAPI.chinaLocationID(selected, key: selectedKey) }
                catch {
                    guard applies() else { return }
                    failure = message(error)
                    return
                }
            }
            guard applies() else { return }
            let requestCity = resolved
            let archiveYear = historyYear
            let archiveKey = HybridStores.historyKey(selected, year: archiveYear)
            // History has its own cache and failure handling; only refresh for the settled city.
            await withTaskGroup(of: MetricsRefreshPart.self) { group in
                group.addTask {
                    do { return .weather(try await RegularWeatherRouting.load(requestCity, provider: regular, chinaKey: selectedKey, qConfig: selectedQ), nil) }
                    catch { return .weather(nil, message(error)) }
                }
                group.addTask { .hours(try? await RegularWeatherRouting.hourly(requestCity, provider: regular, chinaKey: selectedKey, qConfig: selectedQ)) }
                group.addTask { .history(await HybridStores.historicalHighs(selected, year: archiveYear)) }
                for await item in group {
                    guard applies() else { group.cancelAll(); return }
                    switch item {
                    case .weather(let value, let error):
                        if var report = value {
                            let now = Date.now
                            let raw = report
                            report.metrics = HybridStores.withAstronomy(report.metrics, city: selected, now: now)
                            forecast = report; forecastFetchedAt = now; failure = nil
                            let fresh = await HybridStores.weather.write(storeKey, value: raw, now: now)
                            if applies(), nativeCacheKeys.contains(storeKey) { nativePageCache[storeKey] = fresh }
                        } else { failure = error }
                        if applies() { loading = false }
                    case .history(let sample):
                        if let sample { nativeHistoryCache[archiveKey] = sample }
                    case .hours(let next):
                        if let next {
                            let received = Date.now
                            hourlyPreview = next
                            selectedHoursAt = received
                            let fresh = await HybridStores.hours.write(storeKey, value: next, now: received)
                            if applies(), nativeCacheKeys.contains(storeKey) { nativeHourCache[storeKey] = fresh }
                        }
                    }
                }
            }
        }
        flight = request
        await request.value
    }

    @ViewBuilder
    private var openMeteoAttribution: some View {
        Link("天气数据：Open-Meteo", destination: RegularWeatherProvider.openMeteo.website)
        Link("数据许可：CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
    }

    private func hero(_ report: Forecast) -> some View { hero(report, showing: city, location: showingLocation) }

    private func hero(_ report: Forecast, showing displayCity: City, location: Bool) -> some View {
        let now = report.current
        let feels = report.metrics.current[.feelsLike]?.value ?? now.feels.map(Double.init)
        return VStack(spacing: 5) {
            if location {
                Label("当前位置", systemImage: "location.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
            Text(displayCity.name).font(.system(.largeTitle, design: .default).weight(.semibold))
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if !displayCity.region.isEmpty && displayCity.region != displayCity.name {
                Text(displayCity.region).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.76))
            }
            Text("\(now.temp)°")
                .font(.system(size: min(heroTemperatureSize, 160), weight: .light)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel("气温 \(now.temp) 摄氏度")
            if let first = report.days.first(where: { $0.date == DashboardCalendar.dayKey(.now) }) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 19) {
                        heroExtreme("高", temperature: first.high)
                        heroExtreme("低", temperature: first.low)
                    }
                    VStack(spacing: 4) {
                        heroExtreme("高", temperature: first.high)
                        heroExtreme("低", temperature: first.low)
                    }
                }
            }
            Text(now.text).font(.title3.weight(.semibold))
                .multilineTextAlignment(.center).padding(.top, 1)
            if let feels, feels.isFinite, (-150...100).contains(feels) {
                Text("体感温度：\(Int(feels.rounded()))°")
                    .font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.96))
                    .monospacedDigit()
            } else {
                Text("体感温度：暂无数据").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.74))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top).padding(.bottom, 6)
        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 5)
    }

    private func heroExtreme(_ suffix: String, temperature: Int) -> some View {
        HStack(spacing: 4) {
            VStack(spacing: -1) {
                Text("最")
                Text(suffix)
            }
            .font(.caption2.weight(.semibold))
            Text("\(temperature)°")
                .font(.system(.largeTitle, design: .default).weight(.medium)).monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.96))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("最\(suffix) \(temperature) 摄氏度")
    }



}


private struct SystemWeatherPager: UIViewControllerRepresentable {
    typealias Slot = WeatherNativeDeck.Slot
    let pages: [Slot]
    let settled: Slot
    let requested: Slot?
    let reduceMotion: Bool
    let onMoving: () -> Void
    let onSettled: (Slot) -> Void
    let page: (Slot) -> WeatherPagerContent

    func makeUIViewController(context: Context) -> SystemWeatherPagerController {
        let controller = SystemWeatherPagerController()
        controller.update(self)
        return controller
    }

    func updateUIViewController(_ controller: SystemWeatherPagerController, context: Context) {
        controller.update(self)
    }
}

private final class SystemWeatherPagerController: UIViewController, UICollectionViewDataSource,
        UICollectionViewDelegateFlowLayout {
    typealias Slot = WeatherNativeDeck.Slot
    private let layout = UICollectionViewFlowLayout()
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var configuration: SystemWeatherPager?
    private var pages: [Slot] = []
    private var slotOnScreen: Slot?
    private var animatingTo: Slot?
    private var emittedSlot: Slot?
    private var layoutSize = CGSize.zero
    private var needsPosition = true
    private var movementReported = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        layout.scrollDirection = .horizontal
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.estimatedItemSize = .zero
        list.backgroundColor = .clear
        list.isOpaque = false
        list.contentInsetAdjustmentBehavior = .never
        list.isPagingEnabled = true
        list.bounces = false
        list.alwaysBounceHorizontal = false
        list.alwaysBounceVertical = false
        list.isDirectionalLockEnabled = true
        list.showsHorizontalScrollIndicator = false
        list.showsVerticalScrollIndicator = false
        list.delegate = self
        list.dataSource = self
        list.register(WeatherPagerCell.self, forCellWithReuseIdentifier: "weather")
        list.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(list)
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.topAnchor.constraint(equalTo: view.topAnchor),
            list.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = list.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if layoutSize != size {
            layoutSize = size
            layout.invalidateLayout()
            needsPosition = true
        }
        if needsPosition {
            needsPosition = false
            list.layoutIfNeeded()
            if let slot = slotOnScreen ?? configuration?.settled, let index = pages.firstIndex(of: slot) {
                list.setContentOffset(CGPoint(x: CGFloat(index) * layoutSize.width, y: 0), animated: false)
            }
        }
        runRequestedPage()
    }

    func update(_ next: SystemWeatherPager) {
        loadViewIfNeeded()
        configuration = next
        if next.settled == emittedSlot { emittedSlot = nil }
        if pages != next.pages {
            pages = next.pages
            if let current = slotOnScreen, !pages.contains(current) { slotOnScreen = nil }
            if let target = animatingTo, !pages.contains(target) { animatingTo = nil }
            list.reloadData()
            needsPosition = true
            view.setNeedsLayout()
        } else if !isMoving {
            for indexPath in list.indexPathsForVisibleItems {
                guard pages.indices.contains(indexPath.item),
                      let cell = list.cellForItem(at: indexPath) as? WeatherPagerCell else { continue }
                cell.show(next.page(pages[indexPath.item]), in: self)
            }
            if !needsPosition { runRequestedPage() }
        }
    }

    private var isMoving: Bool { list.isTracking || list.isDragging || list.isDecelerating || animatingTo != nil }

    private func reportMoving() {
        guard !movementReported else { return }
        movementReported = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.movementReported else { return }
            self.configuration?.onMoving()
        }
    }

    private func runRequestedPage() {
        guard let configuration, let requested = configuration.requested,
              requested != emittedSlot, requested != animatingTo, !list.isTracking, !list.isDragging,
              !list.isDecelerating, layoutSize.width > 0,
              let index = pages.firstIndex(of: requested) else { return }
        let x = CGFloat(index) * layoutSize.width
        if configuration.reduceMotion || abs(list.contentOffset.x - x) < 0.5 {
            list.setContentOffset(CGPoint(x: x, y: 0), animated: false)
            reportSettled()
        } else {
            animatingTo = requested
            reportMoving()
            list.setContentOffset(CGPoint(x: x, y: 0), animated: true)
        }
    }

    private func reportSettled() {
        guard let slot = WeatherNativeDeck.settledSlot(in: pages,
            x: Double(list.contentOffset.x), pageWidth: Double(layoutSize.width)) else { return }
        slotOnScreen = slot
        animatingTo = nil
        let wasMoving = movementReported
        movementReported = false
        guard let configuration, slot != emittedSlot,
              wasMoving || slot != configuration.settled || configuration.requested != nil else { return }
        emittedSlot = slot
        // Delegate and no-animation paths may run while a representable is being updated.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.emittedSlot == slot else { return }
            self.configuration?.onSettled(slot)
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        animatingTo = nil
        reportMoving()
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { reportSettled() }
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { reportSettled() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { reportSettled() }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { pages.count }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                         sizeForItemAt indexPath: IndexPath) -> CGSize {
        collectionView.bounds.size
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "weather", for: indexPath) as! WeatherPagerCell
        if pages.indices.contains(indexPath.item), let configuration {
            cell.show(configuration.page(pages[indexPath.item]), in: self)
        }
        return cell
    }
}

private struct StableWeatherBackdrop<Backdrop: View>: View {
    let theme: String
    let reduceMotion: Bool
    let render: (String) -> Backdrop
    @State private var base: String?
    @State private var incoming: String?
    @State private var opacity = 0.0
    @State private var incarnation = 0

    var body: some View {
        ZStack {
            render(base ?? theme)
            // Keep the upper layer mounted so only its alpha needs to animate.
            render(incoming ?? base ?? theme).opacity(opacity)
        }
        .onChange(of: theme, initial: true) { _, target in transition(to: target) }
    }

    private func transition(to target: String) {
        incarnation += 1
        let own = incarnation
        if base == nil || reduceMotion {
            base = target; incoming = nil; opacity = 0
            return
        }
        if target == base {
            withAnimation(.easeInOut(duration: 0.34), completionCriteria: .logicallyComplete) {
                opacity = 0
            } completion: {
                guard incarnation == own else { return }
                incoming = nil
            }
            return
        }
        if let incoming, incoming != target {
            base = incoming
            opacity = 0
        }
        incoming = target
        withAnimation(.easeInOut(duration: 0.34), completionCriteria: .logicallyComplete) {
            opacity = 1
        } completion: {
            guard incarnation == own else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                base = target; incoming = nil; opacity = 0
            }
        }
    }
}

private struct WeatherPagerContent {
    let key: WeatherPagerPresentationKey
    let make: () -> AnyView
}

private final class WeatherPagerCellModel: ObservableObject {
    @Published private(set) var rendered: AnyView?
    private var renderedKey: WeatherPagerPresentationKey?

    func apply(_ page: WeatherPagerContent) {
        guard renderedKey != page.key else { return }
        renderedKey = page.key
        rendered = page.make()
    }
}

private struct WeatherPagerCellRoot: View {
    @ObservedObject var model: WeatherPagerCellModel
    var body: some View { model.rendered }
}

private final class WeatherPagerCell: UICollectionViewCell {
    private var host: UIHostingController<WeatherPagerCellRoot>?
    private var model = WeatherPagerCellModel()

    func show(_ page: WeatherPagerContent, in parent: UIViewController) {
        model.apply(page)
        guard host == nil else { return }
        let controller = UIHostingController(rootView: WeatherPagerCellRoot(model: model))
        controller.safeAreaRegions = []
        host = controller
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        parent.addChild(controller)
        let hostingView = controller.view!
        hostingView.isOpaque = false
        hostingView.backgroundColor = .clear
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: contentView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
        controller.didMove(toParent: parent)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let host {
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }
        host = nil
        model = WeatherPagerCellModel()
    }
}

private struct CityPicker: View {
    let key: String
    let regular: RegularWeatherProvider
    let deck: [City]
    let selectedCityID: String?
    let locationEnabled: Bool
    let onLocationChanged: (Bool) -> Void
    let onDeckChange: ([City]) -> Void
    let onLocation: () -> Void
    let onSelect: (City) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var matches: [City] = []
    @State private var isSearching = false
    @State private var failure: String?
    @State private var regions: [String] = []
    @State private var localDeck: [City] = []
    @State private var locationOn = false

    var body: some View {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            List {
                Section {
                    Toggle("使用当前位置", isOn: $locationOn)
                        .onChange(of: locationOn) { _, active in
                            if active != locationEnabled { onLocationChanged(active) }
                        }
                    Button {
                        onLocation()
                        dismiss()
                    } label: {
                        HStack {
                            Label("当前位置", systemImage: "location.fill")
                            Spacer()
                            if selectedCityID == nil { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                        }
                    }
                }
                if term.isEmpty {
                    Section("天气页面 · (localDeck.count)/12") {
                        ForEach(localDeck) { row($0) }
                            .onMove { source, destination in
                                localDeck.move(fromOffsets: source, toOffset: destination)
                                onDeckChange(localDeck)
                            }
                            .onDelete { offsets in
                                guard localDeck.count > offsets.count else {
                                    failure = "请至少保留一个手动城市。"; return
                                }
                                localDeck.remove(atOffsets: offsets)
                                onDeckChange(localDeck)
                            }
                        if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
                    }
                    Section("推荐城市") {
                        ForEach(WeatherAPI.cities.filter { candidate in !localDeck.contains { $0.id == candidate.id } }.prefix(10)) { row($0) }
                    }
                    Section("按地区离线浏览") {
                        if regions.isEmpty { Text("正在读取离线索引…").font(.footnote) }
                        ForEach(regions, id: \.self) { region in
                            NavigationLink(region) {
                                OfflineCityRegion(region: region) { city in
                                    onSelect(city)
                                    dismiss()
                                }
                            }
                        }
                        Link("GeoNames · CC BY 4.0", destination: URL(string: "https://www.geonames.org/export/")!)
                            .font(.footnote)
                    }
                } else {
                    if isSearching { ProgressView("搜索中…") }
                    if let failure { Text(failure).foregroundStyle(.secondary) }
                    if matches.isEmpty && !isSearching && failure == nil { Text("没找到城市，试试全名或拼音。").foregroundStyle(.secondary) }
                    ForEach(matches) { row($0) }
                    Button("联网补充搜索") { Task { await remoteSearch(term) } }.disabled(isSearching)
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "城市名或拼音")
            .navigationTitle("切换城市")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { if term.isEmpty { EditButton() } }
            }
            .onAppear { if localDeck.isEmpty { localDeck = deck }; locationOn = locationEnabled }
            .task { regions = await QingyuOfflineCities.shared.regions() }
            .task(id: term) {
                guard !term.isEmpty else { matches = []; failure = nil; isSearching = false; return }
                matches = []
                failure = nil
                isSearching = true
                let local = await QingyuOfflineCities.shared.search(term)
                guard !Task.isCancelled else { return }
                matches = local.isEmpty ? WeatherAPI.cities.filter { $0.name.localizedCaseInsensitiveContains(term) } : local
                isSearching = false
            }
        }
    }

    @MainActor private func remoteSearch(_ term: String) async {
        isSearching = true; failure = nil
        do {
            let found = regular == .china
                ? try await WeatherAPI.searchMainApp(term, key: key)
                : try await WeatherAPI.search(term, key: "")
            guard text.trimmingCharacters(in: .whitespacesAndNewlines) == term else { return }
            var seen = Set(matches.map(\.id))
            matches += found.filter { seen.insert($0.id).inserted }
        } catch {
            if text.trimmingCharacters(in: .whitespacesAndNewlines) == term { failure = message(error) }
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines) == term { isSearching = false }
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
                Image(systemName: selectedCityID == city.id ? "checkmark" : "chevron.right").font(.caption)
                    .foregroundStyle(selectedCityID == city.id ? Color.accentColor : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct OfflineCityRegion: View {
    let region: String
    let onSelect: (City) -> Void
    @State private var cities: [City] = []

    var body: some View {
        List {
            ForEach(cities) { city in
                Button { onSelect(city) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(city.name)
                        Text(city.region).font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle(region)
        .task(id: region) { cities = await QingyuOfflineCities.shared.places(in: region) }
    }
}

private struct SourcePicker: View {
    let onSave: (String, QWeatherConfig?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Binding private var regular: RegularWeatherProvider
    @State private var weatherKey: String
    @State private var host: String
    @State private var airKey: String
    @State private var error: String?

    init(key: String, provider: Binding<RegularWeatherProvider>, air: QWeatherConfig?,
         onSave: @escaping (String, QWeatherConfig?) -> Void) {
        self.onSave = onSave
        _regular = provider
        _weatherKey = State(initialValue: key)
        _host = State(initialValue: air?.host ?? "")
        _airKey = State(initialValue: air?.key ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("常规天气") {
                    Picker("数据源", selection: $regular) {
                        Text("中国天气（默认）").tag(RegularWeatherProvider.china)
                        Text("Open-Meteo（免 Key）").tag(RegularWeatherProvider.openMeteo)
                        Text("和风天气").tag(RegularWeatherProvider.qWeather)
                    }
                    Text("选中即切换实况与逐时、逐日预报，不自动换源。选和风天气时复用下方已保存的 Host 和 Key，空气质量与预警仍独立。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if regular == .openMeteo {
                        Link("Open-Meteo · CC BY 4.0", destination: URL(string: "https://open-meteo.com/en/license")!)
                    }
                }
                Section("中国天气 · 常规天气密钥") {
                    SecureField("华风爱科 OpenAPI Key", text: $weatherKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("选用中国天气提供实况和预报时需要此 Key。与和风天气的预警及空气质量无关。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Link("华风爱科开发平台", destination: URL(string: "https://platform.weathercn.com/")!)
                }
                Section("和风天气 · 预报、空气质量与预警") {
                    TextField("API Host", text: $host)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("和风天气 API Key", text: $airKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("填写你的和风天气控制台专属 *.qweatherapi.com 主机名。仅发送保留两位小数的地区坐标。按城市缓存，空气质量 60 分钟、预警 5 分钟。清空两项可停用。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Link("和风天气开发者控制台", destination: URL(string: "https://console.qweather.com/")!)
                }
                Section {
                    Text("两个 Key 分开存入本机钥匙串，不内置进安装包。日出、日落和月相由本机估算，不调用天文接口。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("混合数据源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存密钥", action: save).fontWeight(.semibold) }
            }
        }
    }

    private func save() {
        let cn = weatherKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cn.isEmpty && (!(4...256).contains(cn.count) || cn.contains(where: \.isWhitespace)) {
            error = "请填写有效的华风爱科 OpenAPI Key。"; return
        }
        let hasAir = !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  || !airKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let config = hasAir ? QWeatherConfig(host: host, key: airKey) : nil
        if hasAir && config == nil {
            error = "请同时填写和风天气专属 API Host 与有效的 Key。"; return
        }
        let prior = WeatherKey.read()
        let priorAir = WeatherKey.read(account: HybridStores.airAccount)
        let nextAir = config?.key ?? ""
        // Selecting a keyless provider must work without doing an unrelated Keychain write.
        if prior != cn && !WeatherKey.save(cn) {
            error = "无法保存华风爱科 Key。"; return
        }
        if priorAir != nextAir && !WeatherKey.save(nextAir, account: HybridStores.airAccount) {
            if prior != cn { _ = WeatherKey.save(prior) }
            error = "无法保存和风天气 Key。"; return
        }
        UserDefaults.standard.set(config?.host, forKey: HybridStores.airHostKey)
        onSave(cn, config)
        dismiss()
    }
}

private enum SavedCity {
    private static let deckKey = "qingyu-city-pages-v1"

    static func deck() -> [City] {
        let stored = UserDefaults.standard.data(forKey: deckKey).flatMap { try? JSONDecoder().decode([City].self, from: $0) } ?? []
        return add(load(), to: stored)
    }

    static func add(_ city: City, to saved: [City]) -> [City] {
        var items = saved
        if let index = items.firstIndex(where: { $0.id == city.id }) { items[index] = city }
        else { items.append(city) }
        return Array(items.suffix(12))
    }

    static func saveDeck(_ items: [City]) {
        let safe = items.map { city -> City in
            var city = city; city.locationKey = nil; return city
        }
        if let bytes = try? JSONEncoder().encode(safe) { UserDefaults.standard.set(bytes, forKey: deckKey) }
    }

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

    @ViewBuilder func dashboardGlass(_ allowed: Bool) -> some View {
        if #available(iOS 26.0, *), allowed { glassEffect(.regular.interactive(), in: .capsule) }
        else { self }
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
    private var enabled = false
    private var fixGeneration: UInt64 = 0

    private var locationAuthorized: Bool {
        manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
    }

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
    }

    func activate(ask: Bool = false, force: Bool = false) {
        enabled = true
        refresh(ask: ask, force: force)
    }

    func deactivate(keepAuthorizedFix: Bool = false) {
        enabled = false
        fixGeneration &+= 1
        inFlight = false
        manager.stopUpdatingLocation()
        geocoder.cancelGeocode()
        lastRequest = .distantPast
        if !WeatherLocationFixPolicy.retain(authorised: locationAuthorized, pagingAway: keepAuthorizedFix) { city = nil }
    }

    private func refresh(ask: Bool = false, force: Bool = false) {
        guard enabled else { return }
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
        if !locationAuthorized {
            fixGeneration &+= 1
            geocoder.cancelGeocode()
            city = nil
        }
        refresh()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        inFlight = false
        guard WeatherLocationFixPolicy.acceptCallback(active: enabled, authorised: locationAuthorized),
              let point = locations.last, point.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(point.coordinate),
              abs(point.timestamp.timeIntervalSinceNow) < 600 else {
            if city == nil { status = "暂时没有可用的定位，显示常用城市。" }
            return
        }
        let lat = (point.coordinate.latitude * 100).rounded() / 100
        let lon = (point.coordinate.longitude * 100).rounded() / 100
        let previous = city
        if previous?.lat == lat && previous?.lon == lon { return }
        fixGeneration &+= 1
        let generation = fixGeneration
        geocoder.cancelGeocode()
        city = City(name: "本地天气", region: "", lat: lat, lon: lon)
        Task { @MainActor in
            let results = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon), preferredLocale: Locale(identifier: "zh_CN"))
            guard WeatherLocationFixPolicy.acceptCallback(active: enabled, authorised: locationAuthorized),
                  generation == fixGeneration, city?.lat == lat, city?.lon == lon,
                  let place = results?.first else { return }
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
        let accepted = WeatherLegalConsent.isAccepted(UserDefaults.standard.string(forKey: WeatherLegalConsent.storageKey) ?? "")
        completionHandler(accepted ? [.banner, .list, .sound] : [])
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
    let currentAlerts: [WeatherAlert]
    let rescheduleBriefs: () -> Void
    @EnvironmentObject private var push: PushRegistration
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                WeatherBriefSettings(reschedule: rescheduleBriefs)
                LocalNotificationsSections(city: city, currentAlerts: currentAlerts)
                if let sub = push.subscription {
                    Section("旧版自建远程预警") {
                        Text(sub.city)
                        Text("旧版自建远程服务与和风天气预警独立。本版本不会新建或自动续订；已订阅的服务器仍可能发送旧版通知，可在此退订。")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("退订旧版远程预警", role: .destructive) { push.disable() }
                    }
                }
                if !push.status.isEmpty { Text(push.status).font(.footnote) }
                Section {
                    Text("本地预警使用和风天气转发的官方预警。不会在 App 关闭后实时检查，不替代官方应急通知。")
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
            Text("打开或刷新 App 时检查和风天气的橙色、红色预警。关闭 App 后，不会靠本地通知持续检查新预警。")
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
    let provider: RegularWeatherProvider
    let qConfig: QWeatherConfig?
    @Environment(\.dismiss) private var dismiss
    @State private var report: HourlyWeatherReport?
    @State private var problem: String?
    @State private var revision = 0
    @State private var selectedTime: Date?
    @State private var measure: Measure = .temperature
    @State private var showList = false

    init(city: City, key: String, provider: RegularWeatherProvider, qConfig: QWeatherConfig? = nil, initial: HourlyWeatherReport? = nil) {
        self.city = city
        self.key = key
        self.provider = provider
        self.qConfig = qConfig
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
                        if report.source == RegularWeatherProvider.qWeather.name {
                            QRegularCredit(lines: report.attributions ?? [])
                        }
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
                guard !provider.needsKey || !key.isEmpty else { problem = "请先配置华风爱科 OpenAPI Key。"; return }
                let result = try await RegularWeatherRouting.hourly(city, provider: provider, chinaKey: key, qConfig: qConfig)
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
            Link(destination: provider.website) {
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


private enum WeatherLegalCopy {
    static let safety = "天气数据仅供参考，不替代官方气象与应急指令。请重点阅读第四、第五、第六与第十二条。"
    static let terms: [(String, String)] = [
        ("第一条　总则", "晴屿天气由 Dream-Jiaozi 独立开发，为个人非商业性气象信息查询工具，供学习、研究及日常参考。本应用不由国家气象主管机构或所属气象台站运营，不是官方气象信息发布平台，也不代表任何政府机关、气象机构或数据服务提供商。使用前请阅读本协议，尤其是信息准确性、预警、高风险活动和责任限制条款。不同意时可以返回或停止使用。"),
        ("第二条　服务性质及使用范围", "本应用获取、展示、整理、按需缓存第三方气象资料，并提供辅助估算，不自行制作或以发布主体身份发布公众气象预报、灾害性天气警报或气象灾害预警。本应用不能替代专业监测设备、应急系统、医疗或公共安全系统。未经相关权利人许可，不得转售第三方气象数据，或将服务用于未经许可的商业用途。通过私下交付获得的安装包，请勿擅自转发；对项目中按 MIT 许可开放的源码，权利和条件仍以其 MIT 许可为准，本协议不另行限制该许可授予的权利。"),
        ("第三条　数据来源及知识产权", "中国天气（华风爱科）提供可选的实况和预报；Open-Meteo 是无需 Key 的另一项可选天气来源，可在其授权范围内提供常规天气及相应指标；也可主动选择和风天气提供常规天气。选择哪一项、实际显示何种指标及哪一来源提供该指标，以应用标注为准，并不默认在服务失败时自动换源。空气质量及气象预警由和风天气（QWeather）提供，预警发布机构以原文为准。日出日落和月相是本机估算。数据、商标与标识的权利归各权利人；Open-Meteo 数据采用 CC BY 4.0 许可。使用第三方数据不代表第三方对本应用认证、担保或背书；数据及接口使用同时受其适用条款约束。"),
        ("第四条　气象信息准确性声明", "气象信息具有预测性、时效性和地域性，仅供参考。观测、模型、位置精度、传输、第三方服务、缓存、本地估算等因素可能造成误差、延迟、缺失或更新失败；不同来源的数值也可能不同。在法律允许范围内，本应用不保证信息绝对准确、完整、即时或持续可用。"),
        ("第五条　气象灾害预警特别声明", "本应用不是官方应急预警系统，不应作为接收灾害预警的唯一渠道。首页摘要不是预警原文。点开详情可查看接口提供的预警正文、发布机构、发布时间及有效期等信息（以服务实际返回为准）。通知可能因网络、接口更新、后台限制、电量或权限而延迟、遗漏或无法送达。未显示预警不代表没有风险；遇到暴雨、洪涝、台风、雷电、暴雪等危险情况，请以当地气象主管机构、应急管理部门及其他有权机关发布的信息和指令为准。"),
        ("第六条　高风险活动及使用限制", "本应用信息不得作为危及生命安全、重大财产安全或专业决策的唯一依据，包括航空、航海、探险登山、应急救援、医疗、施工及农业重大决策。须结合现场情况、专业意见及官方信息判断。"),
        ("第七条　网络连接及本地缓存", "核心天气查询由客户端直接访问第三方，不依赖开发者运营的业务后端；如设备上仍配置旧版独立推送，则该项由用户另行配置的服务处理。获取最新天气需要联网。网络故障、认证失败或额度耗尽时，可能无法更新，并可能展示明确标识的本机缓存。请核对数据时间和有效期。本应用不保证后台、休眠、关机或进程终止后刷新或送达通知。"),
        ("第八条　第三方服务及接口限制", "第三方可能修改接口、授权、收费、频率及可用范围，也可能暂停服务。本应用不能控制第三方服务运行，不作超出自身控制的保证。服务异常造成的损失，依实际原因、各方过错及适用法律确定。"),
        ("第九条　隐私及数据处理", "本应用不设置开发者运营的用户账号。天气查询会按功能和数据源使用必要的城市标识、地点搜索词或坐标；自动定位须经系统授权，也可手动选城市。第三方可能处理 IP、请求时间及必要的网络信息。数据接收方、用途、本机保存及权限管理见独立《隐私政策》。同意本协议不等于授予定位或通知权限。"),
        ("第十条　API 凭据及使用安全", "请妥善保管你的 API Key、令牌及其他认证凭据。不得未经授权获取、使用、传播、出售他人的凭据，恶意消耗额度或规避服务限制。自行管理的凭据产生的费用，按服务商规则及实际使用处理。"),
        ("第十一条　不可抗力及服务中断", "自然灾害、通信或基础设施故障、第三方中断或政策调整等可能导致部分或全部功能不可用。构成不可抗力时依法按影响范围处理；其他情形依原因、过错及适用法律确定责任。"),
        ("第十二条　责任限制", "在法律允许的范围内，开发者不对非因自身过错造成的数据偏差、服务或网络异常、用户不当使用等相应损失承担赔偿责任；具体责任依法按实际情况和各方过错认定。本协议不排除或限制依法不得排除的责任，包括依法应承担的人身损害责任，以及因故意或重大过失造成他人财产损失的责任；也不排除用户依法享有的权利，不免除开发者依法应承担的民事、行政或刑事责任。"),
        ("第十三条　服务变更及终止", "开发者可能因技术、授权、法规或维护能力调整功能、停止维护或终止服务，并依法履行义务。本应用不承诺永久维护或固定期限的技术支持。你可随时停止使用或卸载。"),
        ("第十四条　协议修改", "法律法规、功能或授权条件变化时，协议可能修订。涉及重大权益的修改将适当提示，并在依法需要时重新取得同意。协议版本和同意时间仅保存在设备上。"),
        ("第十五条　法律适用及争议解决", "本协议适用中华人民共和国大陆地区法律，法律另有强制性规定的除外。争议可先协商；协商不成可依法向有管辖权的人民法院起诉。部分条款无效或不可执行，不影响其他合法有效条款的效力。"),
        ("第十六条　第三方服务协议", "中国天气 API 授权以你在平台取得的授权及其有效条款为准。和风天气的品牌归因和接口要求的内容，在相关数据视图中按规则显示。Open-Meteo 免费接口限非商业用途，使用其数据需要遵守 CC BY 4.0。文末链接可查阅相关资料。")
    ]
    static let privacy: [(String, String)] = [
        ("一、适用范围", "本政策说明由 Dream-Jiaozi 独立开发的晴屿天气如何使用查询参数和设备权限。应用没有开发者运营的登录账号，不通过开发者自建业务后端集中收集天气查询。用户主动打开第三方网页或配置独立服务时，相关处理另受该第三方或该服务管理者的规则约束。"),
        ("二、地点、定位及第三方请求", "• 手动选城市即可查天气，不必开启设备定位。仅在你单独启用定位并允许系统权限后，应用才使用设备提供的位置来选当前地区和查天气。关闭定位后可继续手动选城市。\n• 中国天气（华风爱科）：启用该天气来源或用其联网搜地名时，可接收城市标识、搜索关键词或经纬度及你配置的中国天气认证凭据，用于搜地区、实况、预报等功能。\n• Open-Meteo：选择该天气来源时接收用于天气查询的经纬度和必要请求参数；使用其在线地名搜索时接收搜索词和国家或地区限定参数。它不接收你的中国天气或和风天气 Key。\n• 和风天气：配置该服务后，接收用于空气质量及预警查询的坐标、必要的查询参数和你的和风天气凭据。仅当你主动将常规天气切换至和风天气时，才向其发送同类必要参数和凭据以查询实况及预报。应用按各接口实现对部分坐标作取整；即便取整，坐标仍是位置相关信息。\n• 外部服务通常可从连接获知 IP 和请求时间；其留存和使用由各服务按自己的政策、合同和法规处理。离线城市索引可在本机搜索，不会发送搜索词。通过文末链接可查服务资料。日出日落和月相由本机估算，本地计算本身不要求发送坐标。\n• iOS 若仍保留早期的独立自托管推送设置，只有用户专门配置、调用该旧服务时，才会涉及把通知设备令牌和订阅所需地点等参数给该服务。它不是当前和风预警查询的必要条件，系统通知授权也不等于启用该旧服务。"),
        ("三、设备内保存", "城市与偏好、必要的天气和预警缓存、通知安排以及协议同意版本和时间保存在设备内，以便恢复设置和在短时断网时展示有明确时间的缓存。缓存更新周期不是服务器保存期限。配置的 API 凭据保存在设备的受保护存储中（Android 由 Keystore 支持加密，iOS 使用 Keychain；可用性受系统和签名限制）。启用小组件时，支持的配置和显示数据可由系统允许的方式在本机应用与小组件之间共享；这不等于上传到开发者服务器。"),
        ("四、通知", "仅在你单独授予系统权限并启用相关功能时，应用才请求显示天气报或预警通知。可在应用或系统设置中关闭通知或相关计划。设备系统、网络及数据更新限制可能影响通知送达。通知权限不影响手动天气查询。"),
        ("五、管理与删除", "可在应用设置中更改城市、移除已填 API Key、关闭天气报；可在系统设置中撤回定位和通知权限。Android 可通过清除应用数据删除本机应用记录；iOS 可在应用内先清除凭据再卸载，系统钥匙串内容可能在卸载后保留。已发送到第三方的数据，由该第三方按其政策管理；如需查询或删除，应通过该服务的渠道办理。应用权限和数据用途有重要变化时，会适当提示并在依法需要时取得同意。"),
        ("六、联系与外部资料", "可通过你获取此安装包时与开发者沟通的渠道联系 Dream-Jiaozi。反馈时请勿公开发送 API Key、精确住址、定位截图或其他敏感信息。下列外部链接由相应服务提供，打开网页后按其规则处理。")
    ]
    static let links: [(String, String)] = [
        ("中国天气 API 文档", "https://apidoc.weathercn.com/"),
        ("和风天气开发者服务条款", "https://dev.qweather.com/docs/terms/"),
        ("Open-Meteo 服务条款及隐私政策", "https://open-meteo.com/en/terms"),
        ("CC BY 4.0 许可协议", "https://creativecommons.org/licenses/by/4.0/")
    ]
}


private enum RegularWeatherRouting {
    static func load(_ city: City, provider: RegularWeatherProvider, chinaKey: String, qConfig: QWeatherConfig?) async throws -> Forecast {
        guard provider == .qWeather else { return try await WeatherAPI.loadRegular(city, provider: provider, chinaKey: chinaKey) }
        guard let qConfig else { throw QWeatherAirError.denied }
        let snapshot = try await QWeatherAir.forecastPayload(config: qConfig, kind: .current, lat: city.lat, lon: city.lon)
        let outlook = try? await QWeatherAir.forecastPayload(config: qConfig, kind: .daily, lat: city.lat, lon: city.lon)
        try Task.checkCancellation()
        return try QRegularWeatherDecoder.forecast(current: snapshot, daily: outlook)
    }

    static func hourly(_ city: City, provider: RegularWeatherProvider, chinaKey: String, qConfig: QWeatherConfig?) async throws -> HourlyWeatherReport {
        guard provider == .qWeather else { return try await WeatherAPI.loadRegularHourly(city, provider: provider, chinaKey: chinaKey) }
        guard let qConfig else { throw QWeatherAirError.denied }
        return try QRegularWeatherDecoder.hourly(await QWeatherAir.forecastPayload(config: qConfig, kind: .hourly, lat: city.lat, lon: city.lon))
    }
}

struct QRegularCredit: View {
    let lines: [String]
    var label = "数据由和风天气提供"
    var compactOfficialLink = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Link(label, destination: RegularWeatherProvider.qWeather.website)
            ExactQWeatherCreditLines(lines: lines, compactOfficialLink: compactOfficialLink)
        }
        .font(.footnote).foregroundStyle(.white.opacity(0.87))
    }
}

struct ExactQWeatherCreditLines: View {
    let lines: [String]
    var compactOfficialLink = false
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    var body: some View {
        ForEach(Array(QWeatherAttribution.exactLines(lines).enumerated()), id: \.offset) { _, line in
            if compactOfficialLink, let link = QWeatherAttribution.compactOfficialURL(line) {
                Link(destination: link) {
                    Text("和风天气署名说明").foregroundStyle(Color(red: 0.43, green: 0.75, blue: 1))
                }.accessibilityHint(line)
            } else {
                Text(Self.linked(line)).tint(.cyan)
            }
        }
    }

    private static func linked(_ line: String) -> AttributedString {
        var result = AttributedString()
        var cursor = line.startIndex
        for match in detector?.matches(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)) ?? [] {
            guard let url = match.url, ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil, let range = Range(match.range, in: line), range.lowerBound >= cursor else { continue }
            result.append(AttributedString(String(line[cursor..<range.lowerBound])))
            var linked = AttributedString(String(line[range]))
            linked.link = url
            result.append(linked)
            cursor = range.upperBound
        }
        result.append(AttributedString(String(line[cursor...])))
        return result
    }
}
