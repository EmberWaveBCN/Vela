//
//  WallsFlowWeatherService.swift
//  Vela
//
//  Lightweight, privacy-friendly keyless weather widget powered by Open-Meteo.
//  Caches results locally for 30 minutes and gracefully hides if offline.
//

import Foundation
import Observation

public struct WallsFlowWeatherSnapshot: Equatable, Sendable {
    public let cityDisplayName: String
    public let temperatureCelsius: Int
    public let conditionText: String
    public let symbolName: String
    public let isSunnyTint: Bool
    public let fetchedAt: Date
}

@MainActor
@Observable
public final class WallsFlowWeatherService {
    public static let shared = WallsFlowWeatherService()

    public private(set) var snapshot: WallsFlowWeatherSnapshot? = nil
    public private(set) var isLoading: Bool = false

    @ObservationIgnored private var lastRequestedCity: String = ""
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public func refreshIfNeeded(city rawCity: String, force: Bool = false) {
        let city = rawCity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else {
            snapshot = nil
            return
        }
        if !force,
           let current = snapshot,
           lastRequestedCity == city,
           Date().timeIntervalSince(current.fetchedAt) < 1800 {
            return
        }
        lastRequestedCity = city
        activeTask?.cancel()
        isLoading = true

        activeTask = Task { @MainActor [weak self] in
            defer { self?.isLoading = false }
            guard let result = await Self.fetchWeather(for: city) else { return }
            guard !Task.isCancelled else { return }
            self?.snapshot = result
        }
    }

    private static func fetchWeather(for city: String) async -> WallsFlowWeatherSnapshot? {
        guard let encoded = city.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let geoURL = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=1&language=zh&format=json") else {
            return nil
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        do {
            let (geoData, geoResp) = try await session.data(from: geoURL)
            guard (geoResp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let geo = try JSONDecoder().decode(GeoResponse.self, from: geoData)
            guard let place = geo.results?.first else { return nil }

            guard let weatherURL = URL(
                string: "https://api.open-meteo.com/v1/forecast?latitude=\(place.latitude)&longitude=\(place.longitude)&current=temperature_2m,weather_code&timezone=auto"
            ) else { return nil }

            let (weatherData, weatherResp) = try await session.data(from: weatherURL)
            guard (weatherResp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let forecast = try JSONDecoder().decode(ForecastResponse.self, from: weatherData)

            let mapped = mapWMO(forecast.current.weatherCode)
            return WallsFlowWeatherSnapshot(
                cityDisplayName: place.name,
                temperatureCelsius: Int(forecast.current.temperature2m.rounded()),
                conditionText: mapped.label,
                symbolName: mapped.symbol,
                isSunnyTint: mapped.isWarm,
                fetchedAt: Date()
            )
        } catch {
            return nil
        }
    }

    private static func mapWMO(_ code: Int) -> (label: String, symbol: String, isWarm: Bool) {
        switch code {
        case 0: return ("晴", "sun.max.fill", true)
        case 1, 2: return ("多云", "cloud.sun.fill", true)
        case 3: return ("阴", "cloud.fill", false)
        case 45, 48: return ("雾", "cloud.fog.fill", false)
        case 51, 53, 55, 56, 57: return ("毛毛雨", "cloud.drizzle.fill", false)
        case 61, 63, 65, 66, 67, 80, 81, 82: return ("雨", "cloud.rain.fill", false)
        case 71, 73, 75, 77, 85, 86: return ("雪", "cloud.snow.fill", false)
        case 95, 96, 99: return ("雷阵雨", "cloud.bolt.rain.fill", false)
        default: return ("多云", "cloud.sun.fill", false)
        }
    }

    private struct GeoResponse: Decodable {
        let results: [Place]?
        struct Place: Decodable {
            let name: String
            let latitude: Double
            let longitude: Double
        }
    }

    private struct ForecastResponse: Decodable {
        let current: Current
        struct Current: Decodable {
            let temperature2m: Double
            let weatherCode: Int
            enum CodingKeys: String, CodingKey {
                case temperature2m = "temperature_2m"
                case weatherCode = "weather_code"
            }
        }
    }
}
