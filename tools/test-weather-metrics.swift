import Foundation

@main
enum WeatherMetricsTests {
    static func main() {
        let china = MetricsDecoder.weatherCN(current: [
            "UVIndex": 0, "RelativeHumidity": 93,
            "Wind": [
                "Speed": ["Metric": ["Value": 3.4, "Unit": "km/h"]],
                "Direction": ["Degrees": 225]
            ],
            "Visibility": ["Metric": ["Value": 3.2, "Unit": "km"]],
            "Pressure": ["Metric": ["Value": 1014.2, "Unit": "mb"]],
            "PrecipitationSummary": [
                "PastHour": ["Metric": ["Value": 0.0, "Unit": "mm"]],
                "Past24Hours": ["Metric": ["Value": 1.5, "Unit": "mm"]]
            ]
        ], daily: ["DailyForecasts": [
            ["Date": "2026-12-08T07:00:00+08:00",
             "Temperature": ["Minimum": ["Value": 1], "Maximum": ["Value": 5]],
             "Sun": ["Rise": "2026-12-08T07:38:00+08:00"],
             "Moon": ["Phase": "WaningCrescent", "Age": 27, "Rise": "2026-12-08T05:54:00+08:00", "Set": "2026-12-08T16:58:00+08:00"],
             "Day": ["TotalLiquid": ["Value": 0.2, "Unit": "mm"], "PrecipitationProbability": 5],
             "Night": ["TotalLiquid": ["Value": 1.5, "Unit": "mm"], "PrecipitationProbability": 80]],
            ["Date": "2026-12-09T07:00:00+08:00",
             "Day": ["TotalLiquid": ["Value": 0.1, "Unit": "mm"]]]
        ]])
        assert(china.current[.uv]?.value == 0)
        assert(china.current[.visibility]?.value == 3.2)
        assert(china.current[.pressure]?.value == 1014.2)
        assert(china.current[.recentHourRain]?.value == 0)
        assert(china.current[.recentDayRain]?.value == 1.5)
        assert(china.current[.windDirection]?.value == 225)
        assert(china.day?.values[.average] == nil, "Do not call the extrema midpoint a daily mean")
        assert(china.day?.values[.precipitation]?.value == 1.7)
        assert(china.day?.values[.chance]?.value == 80)
        assert(china.day?.moon == "残月")
        assert(china.day?.moonAge == 27 && china.day?.moonRise == "05:54" && china.day?.moonSet == "16:58")
        assert(china.days.last?.moonAge == nil && china.days.last?.moonRise == nil, "No estimated lunar event times")
        let shanghai = DashboardCalendar.china
        let encoder = ISO8601DateFormatter()
        let lateShanghai = encoder.date(from: "2026-12-08T16:01:00Z")!
        assert(DashboardCalendar.weekday("2026-12-09", now: lateShanghai) == "今天")
        assert(DashboardCalendar.weekday("2026-12-10", now: lateShanghai) == "周四")
        assert(DashboardCalendar.weekday("2026-12-35", now: lateShanghai) == "2026-12-35")
        assert(DashboardCalendar.solarTime(day: "2026-12-08", clock: "17:35", zone: shanghai)
               == encoder.date(from: "2026-12-08T09:35:00Z"))
        assert(DashboardCalendar.solarTime(day: "2026-12-08", clock: "25:75", zone: shanghai) == nil)
        assert(china.day?.sunrise?.value == "07:38")
        assert(china.days.last?.values[.precipitation] == nil, "Half a day is not a whole day")
        assert(china.needsSupplement)

        let open = MetricsDecoder.openMeteo(current: [
            "visibility": 2620.0, "surface_pressure": 981.0, "uv_index": 0.1,
            "apparent_temperature": -1, "relative_humidity_2m": 98
        ], daily: [
            "time": ["2026-12-07", "2026-12-08", "2026-12-09"],
            "temperature_2m_mean": [10.2, 1.6, NSNull()],
            "precipitation_sum": [0.0, 6.1, 1.2],
            "sunset": ["2026-12-07T17:35", "2026-12-08T17:35", "2026-12-09T17:35"]
        ])
        assert(abs((open.current[.visibility]?.value ?? 0) - 2.62) < 1e-6)
        let combined = china.fillingGaps(from: open)
        assert(combined.current[.humidity]?.value == 93)
        assert(combined.current[.uv]?.value == 0, "Preserve valid zero from primary")
        assert(combined.current[.feelsLike]?.value == -1)
        assert(combined.current[.feelsLike]?.isOpenMeteoSupplement == true)
        assert(combined.current[.humidity]?.isOpenMeteoSupplement == false)
        assert(combined.current[.pressure]?.value == 1014.2)
        assert(combined.pressureName == "气压（基准未注明）")
        assert(combined.day?.values[.average]?.value == 1.6, "Only merge matching forecast dates")
        assert(combined.day?.values[.average]?.isOpenMeteoSupplement == true)
        assert(combined.day?.values[.precipitation]?.value == 1.7)
        assert(combined.day?.sunset?.value == "17:35")
        assert(combined.days.last?.values[.average] == nil)
        assert(combined.days.last?.values[.precipitation]?.value == 1.2)
        assert(WeatherMetrics().fillingGaps(from: open).pressureName == "地面气压")
        assert(MetricsDecoder.openMeteo(current: ["uv_index": true, "visibility": -1], daily: [:]).current.isEmpty)

        let air = MetricsDecoder.aqCN(["Index": 114, "ParticulateMatter2_5": 39, "ParticulateMatter10": 178,
                                       "CarbonMonoxide": 0.8, "Date": "2015-07-07T22:00:00+08:00"])
        assert(air?.index == 114 && air?.category == "轻度污染")
        assert(air?.pollutants["PM2.5"] == 39 && air?.pollutants["CO"] == 0.8)
        assert(air?.updated == "2015-07-07 22:00")
        assert(MetricsDecoder.aqCN(["Index": 501]) == nil)
        assert(MetricsDecoder.aqCN(["Index": true]) == nil)
        assert(MetricsDecoder.aqCN(["us_aqi": 123]) == nil, "Don't claim a foreign index is AQI CN")
        assert(MetricsDecoder.aqCN(["Index": 0])?.category == "优")
        assert(MetricsDecoder.cardinal(0) == "北风" && MetricsDecoder.cardinal(225) == "西南风")
        assert(MetricsDecoder.cardinal(360) == "北风")
        let epoch = 947_182_440.0
        assert(MetricsDecoder.estimatedMoon(Date(timeIntervalSince1970: epoch)).name == "朔月")
        assert(MetricsDecoder.estimatedMoon(Date(timeIntervalSince1970: epoch + 14.76 * 86400)).name == "满月")
        assert(DashboardWeatherPresentation.visibleChance(5, icon: "sun") == nil)
        assert(DashboardWeatherPresentation.visibleChance(100, icon: "cloud") == nil)
        assert(DashboardWeatherPresentation.visibleChance(0, icon: "rain") == nil)
        assert(DashboardWeatherPresentation.visibleChance(nil, icon: "snow") == nil)
        assert(DashboardWeatherPresentation.visibleChance(1, icon: "rain") == 1)
        assert(DashboardWeatherPresentation.visibleChance(70, icon: "snow") == 70)
        assert(DashboardWeatherPresentation.visibleChance(101, icon: "storm") == nil)
        assert(abs((DashboardWeatherPresentation.dewPoint(temperature: 7, humidity: 55) ?? 99) - (-1.4)) < 1)
        assert(DashboardWeatherPresentation.dewPoint(temperature: 7, humidity: 0) == nil)
        assert(DashboardWeatherPresentation.uvCategory(2) == "低")
        let history = HistoricalHighs(firstYear: 2021, lastYear: 2025, maximums: [
            "2021-12-23": 3, "2022-12-23": 5, "2023-12-23": 7, "2024-12-23": 9, "2025-12-23": 11
        ])
        assert(history.average(for: "2026-12-23") == 7)
        assert(history.average(for: "2026-12-24") == nil)
        assert(HistoricalHighs.decode(dates: ["2021-12-23"], values: [3], firstYear: 2021, lastYear: 2025) == nil)
        print("PASS: WeatherCN fields, Open-Meteo fields, per-field provenance and matched dates, missing vs. zero, AQI CN, moon approximation")
    }
}
