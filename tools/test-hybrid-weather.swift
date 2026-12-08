import Foundation

@main
enum HybridTests {
    static func main() async throws {
        assert(RegularWeatherProvider.china.apiKey("china-key") == "china-key")
        assert(RegularWeatherProvider.openMeteo.apiKey("china-key") == "")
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

        let suite = "QingyuHybridTest-" + UUID().uuidString
        let now = Date(timeIntervalSince1970: 1_800_000_000)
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
