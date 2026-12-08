import Foundation

@main
struct TestHourlyWeather {
    static func main() async throws {
        let epoch = 1_800_000_000
        let now = Date(timeIntervalSince1970: Double(epoch))
        func hour(_ hours: Int, value: Double = 6.25) -> [String: Any] {
            ["EpochDateTime": epoch + hours * 3600,
             "DateTime": "2027-01-15T17:00:00+08:00",
             "Temperature": ["Value": value, "Unit": "C"],
             "IconPhrase": "小雪", "WeatherIcon": 19]
        }
        var noFeels = hour(1)
        noFeels["PrecipitationProbability"] = 0
        var fahrenheitFeels = hour(2)
        fahrenheitFeels["RealFeelTemperature"] = ["Value": 41, "Unit": "F"]
        fahrenheitFeels["PrecipitationProbability"] = 73
        var malformed = hour(3)
        malformed["Temperature"] = ["Value": 1000, "Unit": "C"]
        let china = try WeatherAPI.decodeChinaHourly(
            [fahrenheitFeels, hour(-1), noFeels, hour(25), noFeels, malformed], now: now)
        precondition(china.points.count == 2)
        precondition(china.points[0].temperature == 6.25 && china.points[0].feelsLike == nil)
        precondition(china.points[0].precipitation == 0)
        precondition(china.points[1].feelsLike == 5 && china.points[1].precipitation == 73)
        precondition(china.timeZone.secondsFromGMT(for: now) == 8 * 3600)

        let open = try WeatherAPI.decodeOpenHourly([
            "timezone": "Asia/Shanghai",
            "hourly": [
                "time": [epoch - 3600, epoch + 3600, epoch + 7200, epoch + 10800],
                "temperature_2m": [20.0, -2.5, -1.5, 1.0],
                "apparent_temperature": [19.0, NSNull(), -5.75] as [Any],
                "precipitation_probability": [5, NSNull(), 100, 120] as [Any],
                "weather_code": [0, 71, 3, 2], "is_day": [0, 0, 1, 1]
            ] as [String: Any]
        ], now: now)
        precondition(open.source == "Open-Meteo" && open.points.count == 3)
        precondition(open.points[0].temperature == -2.5 && open.points[0].feelsLike == nil)
        precondition(open.points[0].precipitation == nil)
        precondition(open.points[1].feelsLike == -5.75 && open.points[1].precipitation == 100)
        precondition(open.points[2].precipitation == nil && open.points[2].feelsLike == nil)
        precondition(open.timeZone.secondsFromGMT(for: now) == 8 * 3600)
        await fixturesForRegularEntryPoints()
        print("PASS WeatherCN/Open-Meteo hourly fixtures: future/order/dedup, optional data, units, zero, timestamps")
    }
    private static func fixturesForRegularEntryPoints() async {
        let city = City(name: "咸阳", region: "陕西", lat: 34.33, lon: 108.71)
        let currentOnly: [String: Any] = ["current": [
            "time": "2026-12-08T16:30", "temperature_2m": 3.4, "weather_code": 71, "is_day": 1
        ]]
        let complete: [String: Any] = ["current": currentOnly["current"]!, "daily": [
            "time": ["2026-12-08"], "weather_code": [71], "temperature_2m_min": [-2],
            "temperature_2m_max": [4], "precipitation_probability_max": [20]
        ]]
        do {
            let normal = try await WeatherAPI.loadRegular(city, provider: .openMeteo, chinaKey: "test-not-sent") { query in
                precondition(query["apikey"] == nil && query["forecast_days"] == "10")
                precondition(query["current"]?.contains("visibility") == true)
                return complete
            }
            precondition(normal.source == "Open-Meteo" && normal.current.temp == 3 && normal.days.count == 1)

            let fallback = try await WeatherAPI.loadRegular(city, provider: .openMeteo, chinaKey: "") { query in
                precondition(query["apikey"] == nil)
                if query["daily"]?.contains("temperature_2m_mean") == true { throw OpenMeteoFailure.unsupportedFields }
                precondition(query["current"]?.contains("temperature_2m") == true)
                return complete
            }
            precondition(fallback.source == "Open-Meteo" && fallback.days.count == 1)
            precondition(fallback.metrics.current[.visibility] == nil && fallback.metrics.day?.values[.average] == nil)
            let partial = try await WeatherAPI.loadRegular(city, provider: .openMeteo, chinaKey: "") { query in
                if query["current"]?.contains("visibility") == true { return currentOnly }
                throw OpenMeteoFailure.connection
            }
            precondition(partial.days.isEmpty && partial.current.temp == 3 && partial.source == "Open-Meteo")

            let future = Int(Date().addingTimeInterval(3600).timeIntervalSince1970)
            let hourly = try await WeatherAPI.loadRegularHourly(city, provider: .openMeteo, chinaKey: "retained-china-key") { query in
                precondition(query["apikey"] == nil && query["timeformat"] == "unixtime")
                if query["hourly"]?.contains("apparent_temperature") == true { throw OpenMeteoFailure.unsupportedFields }
                return ["timezone":"Asia/Shanghai", "hourly":["time":[future],"temperature_2m":[2.5],"weather_code":[71]]] as [String: Any]
            }
            precondition(hourly.source == "Open-Meteo" && hourly.points.first?.temperature == 2.5)
            precondition(hourly.points.first?.feelsLike == nil && hourly.points.first?.precipitation == nil)

            do {
                _ = try await WeatherAPI.loadRegular(city, provider: .openMeteo, chinaKey: "") { query in
                    precondition(query["current"]?.contains("visibility") == true, "Do not retry a 403")
                    throw OpenMeteoFailure.rejected
                }
                preconditionFailure("403 unexpectedly became weather")
            } catch OpenMeteoFailure.rejected {}
            do {
                _ = try await WeatherAPI.loadRegular(city, provider: .china, chinaKey: "") { _ in
                    preconditionFailure("Must not silently call Open-Meteo")
                }
                preconditionFailure("China mode without credentials")
            } catch {
                precondition(error.localizedDescription.contains("华风爱科"))
            }
        } catch { preconditionFailure(error.localizedDescription) }
        try! testQRegularForecastFixtures()
        print("PASS production regular-provider entries: keyless Open, request fallback, partial current, blocked access and separate hourly")
    }
}


func testQRegularForecastFixtures() throws {
    let current = Data(#"{"metadata":{"attributions":["https://developer.qweather.com/attribution.html"]},"validTime":"2026-12-08T13:20+08:00","temperature":{"value":2.4,"unit":"°C"},"condition":{"code":"405","text":"雨夹雪"},"humidity":0.91,"wind":{"speed":{"value":3,"unit":"m/s"},"direction":{"degree":270}},"pressure":{"value":100200,"unit":"Pa"},"visibility":{"value":7000,"unit":"m"}}"#.utf8)
    let daily = Data(#"{"days":[{"forecastStartTime":"2026-12-08T06:00+08:00","temperatureMax":{"value":3,"unit":"°C"},"temperatureMin":{"value":-2,"unit":"°C"},"temperatureAvg":{"value":0.7,"unit":"°C"},"daytime":{"condition":{"code":"101","text":"多云"},"precipitation":{"probability":0.3,"amount":{"value":1.7,"unit":"mm"}}},"nighttime":{"precipitation":{"probability":0.45,"amount":{"value":0.2,"unit":"mm"}}}}]}"#.utf8)
    let hourly = Data(#"{"hours":[{"forecastTime":"2026-12-08T16:00+08:00","temperature":{"value":1.9,"unit":"°C"},"condition":{"code":"100","text":"晴"},"precipitation":{"probability":0}},{"forecastTime":"2026-12-08T15:00+08:00","temperature":{"value":3.5,"unit":"°C"},"condition":{"code":"302","text":"雷阵雨"},"precipitation":{"probability":0.76}},{"forecastTime":"2026-12-08T15:00+08:00","temperature":{"value":3.5,"unit":"K"},"condition":{"code":"302","text":"雷阵雨"}}]}"#.utf8)
    let parsed = try QRegularWeatherDecoder.forecast(current: current, daily: daily)
    precondition(parsed.source == RegularWeatherProvider.qWeather.name && parsed.days.count == 1)
    precondition(parsed.current.temp == 2 && parsed.current.updated == "2026-12-08 13:20")
    precondition(parsed.current.humidity == 91 && parsed.current.wind == 11)
    precondition(parsed.metrics.current[.pressure]?.value == 1002 && parsed.metrics.pressureName == "海平面气压")
    precondition(parsed.metrics.current[.visibility]?.value == 7 && parsed.metrics.current[.feelsLike] == nil)
    precondition(parsed.metrics.day?.values[.average]?.value == 0.7 && parsed.days.first?.rain == 30)
    precondition(abs((parsed.metrics.day?.values[.precipitation]?.value ?? -1) - 1.9) < 0.001)
    precondition(parsed.attributions?.count == 1)
    let partial = try QRegularWeatherDecoder.forecast(current: current, daily: Data("invalid".utf8))
    precondition(partial.source == RegularWeatherProvider.qWeather.name && partial.days.isEmpty)
    let hours = try QRegularWeatherDecoder.hourly(hourly)
    precondition(hours.points.count == 2 && hours.points.first?.precipitation == 76 && hours.points.last?.precipitation == 0)
    precondition(hours.points.first?.icon == "storm" && hours.points.last?.icon == "sun")
    let offline = QingyuOfflineCityIndex(tsv: "王益区\t陕西 · 铜川\t35.07\t109.07\t王益|wangyi\n台北\t台湾\t25.05\t121.52\t臺北市|taipei")
    precondition(offline.search("wangyi").first?.name == "王益区")
    precondition(offline.search("陕西 王益").first?.region == "陕西 · 铜川")
    precondition(offline.search("臺北市").first?.name == "台北")
    precondition(offline.places(in: "陕西").count == 1)
    print("PASS: local city TSV indexing, aliases and regional matching")
    print("PASS: QWeather v1 weather/hourly units and schedule, metadata, partial daily, ordering and missing fields")
}
