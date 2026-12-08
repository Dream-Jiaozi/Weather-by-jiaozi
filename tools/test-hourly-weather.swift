import Foundation

@main
struct TestHourlyWeather {
    static func main() throws {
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
        print("PASS WeatherCN/Open-Meteo hourly fixtures: future/order/dedup, optional data, units, zero, timestamps")
    }
}
