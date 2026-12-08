import Foundation

@main
struct TestWidgetSync {
    static func main() throws {
        let city = City(name: "咸阳", region: "陕西", lat: 34.33, lon: 108.71, locationKey: "NOT_PERSISTED")
        let open = try XCT(WidgetWeatherSelection(city: city, key: ""))
        let weatherCN = try XCT(WidgetWeatherSelection(city: city, key: "example-fixture-key"))
        precondition(open.provider == "Open-Meteo")
        precondition(weatherCN.provider == "华风爱科")
        precondition(open != weatherCN)
        precondition(weatherCN.city.name == "咸阳" && weatherCN.city.locationKey == nil)
        let data = try JSONEncoder().encode(weatherCN)
        precondition(WidgetWeatherSelection.decode(data) == weatherCN)
        precondition(!String(decoding: data, as: UTF8.self).contains("NOT_PERSISTED"))
        precondition(WidgetWeatherSelection.decode(Data("{}".utf8)) == nil)
        precondition(WidgetWeatherSelection(city: City(name: "错误", region: "", lat: 91, lon: 0), key: "") == nil)
        precondition(WidgetWeatherSelection(city: city, key: "bad key") == nil)
        print("PASS: city and source switch kept together, provider-specific IDs omitted.")
    }

    static func XCT<T>(_ value: T?) throws -> T {
        guard let value else { throw CocoaError(.coderInvalidValue) }
        return value
    }
}
