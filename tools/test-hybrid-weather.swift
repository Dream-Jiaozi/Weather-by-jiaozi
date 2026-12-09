import Foundation

@main
enum HybridTests {
    static func main() async throws {
        assert(WeatherLocationFixPolicy.retain(authorised: true, pagingAway: true))
        assert(!WeatherLocationFixPolicy.retain(authorised: true, pagingAway: false))
        assert(!WeatherLocationFixPolicy.retain(authorised: false, pagingAway: true))
        assert(!WeatherLocationFixPolicy.acceptCallback(active: false, authorised: true))
        assert(!WeatherLocationFixPolicy.acceptCallback(active: true, authorised: false))
        assert(WeatherLocationFixPolicy.acceptCallback(active: true, authorised: true))
        assert(WeatherNoReportPhase(focused: true, scopeMatches: false, loading: false,
                                   needsKey: false, failed: true) == .loading)
        assert(WeatherNoReportPhase(focused: true, scopeMatches: true, loading: false,
                                   needsKey: false, failed: false) == .unavailable)
        assert(WeatherNoReportPhase(focused: true, scopeMatches: true, loading: false,
                                   needsKey: true, failed: false) == .needsSetup)
        print("PASS: paging retains entitled location cache, privacy-off/revocation clears, inactive callbacks and wrong-city flags rejected")
        let largerDeck = WeatherNativeDeck(savedIDs: (0..<9).map { "old\($0)" } + ["a", "b", "a", "c", "d", ""] )
        assert(largerDeck.slots.count == 13 && Array(largerDeck.slots.suffix(4)) == [.saved("b"), .saved("a"), .saved("c"), .saved("d")])
        let deck = WeatherNativeDeck(savedIDs: ["a", "b", "a", "c", "d", ""])
        assert(deck.selection(usesLocation: true, savedID: "a") == .location)
        assert(deck.selection(usesLocation: false, savedID: "a") == .saved("a"))
        assert(deck.selection(usesLocation: false, savedID: "invalid") == .saved("b"))
        assert(WeatherNativeDeck(savedIDs: []).selection(usesLocation: false, savedID: "invalid") == .location)
        assert(deck.selectionChange(from: .location, to: .saved("c")) == 3)
        assert(deck.selectionChange(from: .saved("a"), to: .saved("a")) == nil)
        assert(deck.selectionChange(from: .location, to: .saved("old")) == nil)
        let reordered = WeatherNativeDeck(savedIDs: ["a", "b", "c", "d"])
        assert(reordered.selection(usesLocation: false, savedID: "a") == deck.selection(usesLocation: false, savedID: "a"))
        assert(WeatherNativeDeck.settledSlot(in: deck.slots, x: -50, pageWidth: 390) == .location)
        assert(WeatherNativeDeck.settledSlot(in: deck.slots, x: 779, pageWidth: 390) == .saved("a"))
        assert(WeatherNativeDeck.settledSlot(in: deck.slots, x: 99999, pageWidth: 390) == .saved("d"))
        assert(WeatherNativeDeck.settledSlot(in: deck.slots, x: 0, pageWidth: 0) == nil)
        assert(WeatherNativeDeck.settledSlot(in: deck.slots, x: .nan, pageWidth: 390) == nil)
        let pageID = WeatherNativeDeck.Slot.saved("a")
        let savedAt = Date(timeIntervalSince1970: 100)
        let inactive = WeatherPagerPresentationKey(slot: pageID, city: "a", provider: "openMeteo",
            focus: false, weatherAt: savedAt, hourlyAt: savedAt, airAt: savedAt, warningsAt: savedAt, focusedDetails: [])
        let repeated = WeatherPagerPresentationKey(slot: pageID, city: "a", provider: "openMeteo",
            focus: false, weatherAt: savedAt, hourlyAt: savedAt, airAt: savedAt, warningsAt: savedAt, focusedDetails: [])
        let settled = WeatherPagerPresentationKey(slot: pageID, city: "a", provider: "openMeteo",
            focus: true, weatherAt: savedAt, hourlyAt: savedAt, airAt: savedAt, warningsAt: savedAt, focusedDetails: ["false"])
        assert(inactive == repeated)
        assert(inactive.slot == settled.slot && inactive.hourlyAt == settled.hourlyAt && inactive != settled)
        let oldSky = WeatherBackdropPhase(theme: "rain")
        assert(oldSky.receiving("snow", moving: true) == oldSky)
        assert(oldSky.receiving(nil, moving: false) == oldSky)
        assert(oldSky.receiving("snow", moving: false).theme == "snow")
        print("PASS: native page identities and settle bounds; backdrop freezes in motion and preserves old theme when next weather is unavailable")
        assert(RegularWeatherProvider.china.apiKey("china-key") == "china-key")
        assert(RegularWeatherProvider.openMeteo.apiKey("china-key") == "")
        let qWeather = RegularWeatherProvider.qWeather.name
        let notice = "发布机构声明：https://example.org/warning"
        let url = "https://developer.qweather.com/attribution.html"
        let all = DashboardWeatherCredits(weatherSource: qWeather, hourlySource: qWeather,
            weatherMetadata: [url], hourlyMetadata: [url, notice], airMetadata: [url], warningMetadata: [notice, "其他资料"])
        assert(all.brands == [.qWeather] && all.qMetadata == [url, notice, "其他资料"])
        let mixed = DashboardWeatherCredits(weatherSource: RegularWeatherProvider.china.name,
            hourlySource: RegularWeatherProvider.openMeteo.name, weatherMetadata: ["not Q"], hourlyMetadata: [],
            airMetadata: ["  exact"], warningMetadata: nil)
        assert(mixed.brands == [.china, .openMeteo, .qWeather] && mixed.qMetadata == ["  exact"])
        let missing = DashboardWeatherCredits(weatherSource: nil, hourlySource: nil,
            weatherMetadata: [url], hourlyMetadata: [], airMetadata: nil, warningMetadata: nil)
        assert(missing.brands.isEmpty && missing.qMetadata.isEmpty)
        // The screenshot: selected China is unavailable; only QWeather AQI and an active alert are shown.
        let screenshot = DashboardWeatherCredits(weatherSource: nil, hourlySource: nil,
            weatherMetadata: [], hourlyMetadata: [], airMetadata: [url], warningMetadata: [notice])
        assert(screenshot.brands == [.qWeather])
        assert(screenshot.label(for: .qWeather) == "空气质量和气象预警由和风天气提供")
        assert(screenshot.label(for: .china) == nil && screenshot.qMetadata == [url, notice])
        let airOnly = DashboardWeatherCredits(weatherSource: nil, hourlySource: nil,
            weatherMetadata: [], hourlyMetadata: [], airMetadata: [url], warningMetadata: nil)
        assert(airOnly.label(for: .qWeather) == "空气质量由和风天气提供")
        let hourlyOnly = DashboardWeatherCredits(weatherSource: nil, hourlySource: qWeather,
            weatherMetadata: [], hourlyMetadata: [], airMetadata: nil, warningMetadata: nil)
        assert(hourlyOnly.label(for: .qWeather) == "逐小时预报由和风天气提供")
        assert(mixed.label(for: .qWeather) == "空气质量由和风天气提供")
        assert(mixed.label(for: .china) == "常规天气由中国天气（华风爱科）提供")
        assert(mixed.label(for: .openMeteo) == "逐小时预报由Open-Meteo提供")
        assert(all.label(for: .qWeather) == "数据由和风天气提供")
        assert(QWeatherAttribution.compactOfficialURL(url)?.absoluteString == url)
        assert(QWeatherAttribution.compactOfficialURL(notice) == nil)
        assert(QWeatherAttribution.compactOfficialURL("https://dev.qweather.com/docs/terms/attribution/") != nil)
        assert(QWeatherAttribution.compactOfficialURL("https://developer.qweather.com/attribution.html?different=1") == nil)
        assert(QWeatherAttribution.exactLines(["", "  ", "A", " A ", "A"]) == ["A", " A "])
        print("PASS: scoped dashboard source labels for missing-China screenshot, mixed, absent and actual all-Q; exact metadata URLs retained")
        let configuredQ = QWeatherConfig(host: "h2a9cf3mhs.xy.qweatherapi.com", key: "key-for-tests")!
        for product in QWeatherConfig.WeatherProduct.allCases {
            let request = configuredQ.forecastRequest(product, lat: 34.261, lon: 108.952)!
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            assert(components.path == "/weather/v1/\(product.rawValue)/34.26/108.95")
            assert(components.queryItems?.contains(where: { $0.name == "localTime" && $0.value == "true" }) == true)
            assert(components.query?.contains("key-for-tests") == false)
            assert(request.value(forHTTPHeaderField: "X-QW-Api-Key") == "key-for-tests")
        }
        assert(configuredQ.forecastRequest(.hourly, lat: .infinity, lon: 110) == nil)
        assert(QWeatherAir.explicitlyDeniedForecastHorizon(status: 403, bytes: Data("10 forecast days not supported on the plan".utf8)))
        assert(!QWeatherAir.explicitlyDeniedForecastHorizon(status: 403, bytes: Data("API key not allowed".utf8)))
        assert(!QWeatherAir.explicitlyDeniedForecastHorizon(status: 429, bytes: Data("forecast days not supported".utf8)))
        assert(RegularWeatherProvider.allCases.count == 3)
        assert(RegularWeatherProvider.qWeather.cacheFields(cityID: "city", chinaKey: "A", qIdentity: "host-A") !=
               RegularWeatherProvider.qWeather.cacheFields(cityID: "city", chinaKey: "A", qIdentity: "host-B"))
        assert(RegularWeatherProvider.qWeather.cacheFields(cityID: "city", chinaKey: "A", qIdentity: "host-A") ==
               RegularWeatherProvider.qWeather.cacheFields(cityID: "city", chinaKey: "", qIdentity: "host-A"))
        assert(RegularWeatherProvider.openMeteo.cacheFields(cityID: "city", chinaKey: "china-key")
               == RegularWeatherProvider.openMeteo.cacheFields(cityID: "city", chinaKey: ""))
        assert(RegularWeatherProvider.china.cacheFields(cityID: "city", chinaKey: "")
               != RegularWeatherProvider.openMeteo.cacheFields(cityID: "city", chinaKey: ""))
        assert(QWeatherAttribution.label("official", url: URL(string: "https://developer.qweather.com/attribution.html")!) == "前往和风天气")
        assert(QWeatherAttribution.label("other", url: URL(string: "https://qweather.com.example.org/attribution.html")!) == "other")
        let config = QWeatherConfig(host: " HTTPS://abc123.qweatherapi.com/ ", key: "fixture-secret")!
        assert(config.host == "abc123.qweatherapi.com")
        assert(QWeatherConfig(host: "h2a9cf3mhs.xy.qweatherapi.com", key: "fixture-secret")?.host == "h2a9cf3mhs.xy.qweatherapi.com")
        assert(QWeatherConfig(host: "qweatherapi.com", key: "fixture-secret") == nil)
        assert(QWeatherConfig(host: "x.-zone.qweatherapi.com", key: "fixture-secret") == nil)
        for host in ["http://abc123.qweatherapi.com", "abc123.qweatherapi.com.evil.example",
                     "foo.evil.example", "foo@abc123.qweatherapi.com", "abc123.qweatherapi.com:443",
                     "abc123.qweatherapi.com/key", "https://abc123.qweatherapi.com?key=bad",
                     "https://abc123.qweatherapi.com/#frag", "abc123.qweatherapi.com."] {
            assert(QWeatherConfig(host: host, key: "fixture-secret") == nil, host)
        }
        assert(QWeatherConfig(host: config.host, key: "hi\nmalicious") == nil)
        let req = config.request(lat: 34.33333, lon: 108.709999)!
        assert(req.url!.absoluteString == "https://abc123.qweatherapi.com/airquality/v1/current/34.33/108.71?lang=zh")
        assert(req.value(forHTTPHeaderField: "X-QW-Api-Key") == "fixture-secret")
        assert(!req.url!.absoluteString.contains("fixture-secret"))
        assert(config.request(lat: .nan, lon: 108.71) == nil)

        let packet = """
        {
          "metadata": {"attributions": ["https://developer.qweather.com/attribution.html", "某地数据提供方"]},
          "indexes": [{"code": "us-epa", "aqi": 103, "aqiDisplay": "103"},
                      {"code": "cn-mee", "aqi": 42, "aqiDisplay": "42"}],
          "pollutants": [{"code":"pm2p5","concentration":{"value":12.4,"unit":"μg/m³"}},
                         {"code":"co","concentration":{"value":321,"unit":"μg/m³"}},
                         {"code":"o3","concentration":{"value":0,"unit":"μg/m³"}}]
        }
        """
        let sample = try QWeatherAir.decode(Data(packet.utf8))
        assert(sample.index == 42 && sample.category == "优")
        assert(sample.pollutantUnits["CO"] == "μg/m³" && sample.pollutants["CO"] == 321)
        assert(sample.pollutants["O₃"] == 0)
        assert(sample.attributions.count == 2 && sample.observedAt == nil)
        let missingCN = #"{"indexes":[{"code":"cn-mee-1h","aqi":57},{"code":"us-epa","aqi":70}]}"#
        do { _ = try QWeatherAir.decode(Data(missingCN.utf8)); assertionFailure("wrong standard accepted") }
        catch QWeatherAirError.unavailableCN {}

        let warningURL = config.warningRequest(lat: 34.3333, lon: 108.7099)!
        assert(warningURL.url?.absoluteString == "https://abc123.qweatherapi.com/weatheralert/v1/current/34.33/108.71?localTime=true&lang=zh")
        assert(warningURL.value(forHTTPHeaderField: "X-QW-Api-Key") == "fixture-secret")
        let warningNow = ISO8601DateFormatter().date(from:"2026-12-08T04:30:00Z")!
        let warnings = #"""
        {"metadata":{"zeroResult":false,"attributions":["https://developer.qweather.com/attribution.html","以气象台发布为准"]},"alerts":[
           {"id":"cancel","messageType":{"code":"cancel","supersedes":["old"]},"effectiveTime":"2026-12-08T12:00+08:00"},
           {"id":"old","headline":"已取消","effectiveTime":"2026-12-08T03:00Z"},
           {"id":"before-update","headline":"已替代","effectiveTime":"2026-12-08T03:00Z"},
           {"id":"replacement","headline":"暴雪橙色预警","eventType":{"name":"暴雪"},"senderName":"某市气象台","description":"原文第一行。\n原文第二行。",
            "instruction":"官方指引","issuedTime":"2026-12-08T11:30+08:00","expireTime":"2026-12-08T14:20+08:00",
            "color":{"code":"orange"},"messageType":{"code":"update","supersedes":["before-update"]}},
           {"id":"future","headline":"未生效","effectiveTime":"2026-12-08T16:00+08:00"},
           {"id":"expired","headline":"过期","effectiveTime":"2026-12-08T03:00Z","expireTime":"2026-12-08T03:30Z"},
           {"id":"past","headline":"已结束","urgency":"past"}
        ]}
        """#
        let warningBatch = try QWeatherWarningBatch.decode(Data(warnings.utf8), now: warningNow)
        assert(warningBatch.alerts.count == 1 && warningBatch.alerts[0].id == "replacement")
        let alert = warningBatch.alerts[0]
        assert(alert.source == "某市气象台" && alert.detail == "原文第一行。\n原文第二行。")
        assert(alert.issuedAt != nil && alert.expiresAt != nil && alert.severity == "orange" && alert.instruction == "官方指引")
        assert(warningBatch.attributions.count == 2)
        assert(alert.compactEventName == "暴雪")
        let cachedAlert = WeatherAlert(id: "cached", title: "某市气象台发布寒潮蓝色预警", source: "某市气象台", detail: "原文", eventName: "Cold Wave")
        assert(cachedAlert.compactEventName == "寒潮蓝色预警")
        assert(WeatherAlert.compactEventNames([alert, cachedAlert, alert]) == ["暴雪", "寒潮蓝色预警"])
        let zeroResponse = try QWeatherWarningBatch.decode(Data(#"{"metadata":{"zeroResult":true,"attributions":["official"]}}"#.utf8))
        assert(zeroResponse.alerts.isEmpty && zeroResponse.attributions == ["official"])
        assert((try? QWeatherWarningBatch.decode(Data(#"{"metadata":{}}"#.utf8))) == nil)

        let suite = "QingyuHybridTest-" + UUID().uuidString
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        assert(WeatherLegalConsent.route(welcomeComplete: false, stored: "") == .intro)
        assert(WeatherLegalConsent.route(welcomeComplete: true, stored: "") == .agreement)
        assert(WeatherLegalConsent.route(welcomeComplete: true, stored: "0.9|1800000000") == .agreement)
        assert(WeatherLegalConsent.route(welcomeComplete: false, stored: "1.0|nan") == .intro)
        assert(WeatherLegalConsent.route(welcomeComplete: true, stored: "1.0|0") == .agreement)
        let granted = WeatherLegalConsent.record(at: now)
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(granted, forKey: WeatherLegalConsent.storageKey)
        let stored = UserDefaults(suiteName: suite)?.string(forKey: WeatherLegalConsent.storageKey)
        assert(stored == "1.0|1800000000.0")
        assert(WeatherLegalConsent.route(welcomeComplete: true, stored: stored ?? "") == .dashboard)
        assert(WeatherLegalConsent.route(welcomeComplete: false, stored: stored ?? "") == .dashboard)
        print("PASS: legal onboarding route, previous welcome is not consent, exact-version timestamp persistence")
        let store = WeatherModuleCache<AirQualityCN>("aqi", suiteName: suite)
        let saved = await store.write("city-A+credential-a", value: sample, now: now)
        assert(saved.fresh(at: now.addingTimeInterval(3599), ttl: 3600))
        assert(!saved.fresh(at: now.addingTimeInterval(3600), ttl: 3600))
        assert(!saved.fresh(at: now.addingTimeInterval(-1), ttl: 3600))
        let altCity = await store.read("city-B+credential-a", now: now)
        let altKey = await store.read("city-A+credential-b", now: now)
        let origin = await store.read("city-A+credential-a", now: now)
        assert(altCity == nil && altKey == nil && origin?.value.index == 42)
        let restarted = WeatherModuleCache<AirQualityCN>("aqi", suiteName: suite)
        let restored = await restarted.read("city-A+credential-a", now: now)
        assert(restored?.value.index == 42)
        let alerts = WeatherModuleCache<AirQualityCN>("alerts", suiteName: suite)
        let isolated = await alerts.read("city-A+credential-a", now: now)
        assert(isolated == nil)
        let warningCache = WeatherModuleCache<QWeatherWarningBatch>("qweather-warnings", suiteName: suite)
        let warningSnapshot = await warningCache.write("city-A+credential-a", value: warningBatch, now: now)
        assert(warningSnapshot.fresh(at: now.addingTimeInterval(299), ttl: 300))
        assert(!warningSnapshot.fresh(at: now.addingTimeInterval(300), ttl: 300))
        let warningRestore = await WeatherModuleCache<QWeatherWarningBatch>("qweather-warnings", suiteName: suite)
            .read("city-A+credential-a", now: now)
        assert(warningRestore?.value.alerts.first?.title == "暴雪橙色预警")
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)

        let zone = DashboardCalendar.china
        let solar = LocalSolar.clockTimes(day: "2026-12-08", lat: 34.33, lon: 108.71, zone: zone)!
        let minutes: (String) -> Int = { Int($0.prefix(2))! * 60 + Int($0.suffix(2))! }
        assert(abs(minutes(solar.rise) - (7 * 60 + 38)) < 15, solar.rise)
        assert(abs(minutes(solar.set) - (17 * 60 + 35)) < 15, solar.set)
        assert(LocalSolar.clockTimes(day: "2026-06-21", lat: 89, lon: 0, zone: zone) == nil)
        assert(LocalSolar.clockTimes(day: "broken", lat: 34.33, lon: 108.71, zone: zone) == nil)
        print("PASS: secure QWeather request, exact AQI standard, units and attribution, 60-minute TTL, city/account/namespace isolation, disk round-trip and local solar")
    }
}
