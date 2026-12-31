//
//  WallsFlowWeatherService.swift
//  Vela
//
//  Fast, privacy-friendly keyless weather widget powered by Open-Meteo:
//  - Reuses a persistent HTTP/2 keep-alive URLSession for snappy city switching
//  - Caches geocoded city coordinates and recent snapshots locally
//  - Normalizes Chinese suffixes (市/区/县) so searches always resolve cleanly
//  - Exposes live loading & error feedback for responsive UI updates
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

    public static let quickCities: [String] = [
        "北京", "上海", "武汉", "广州", "深圳", "杭州", "成都", "东京"
    ]

    public private(set) var snapshot: WallsFlowWeatherSnapshot? = nil
    public private(set) var isLoading: Bool = false
    public private(set) var lastError: String? = nil

    @ObservationIgnored private var lastRequestedCity: String = ""
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var coordCache: [String: GeoPlace] = [:]
    @ObservationIgnored private var snapshotCache: [String: WallsFlowWeatherSnapshot] = [:]

    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    private struct GeoPlace: Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
    }

    public func refreshIfNeeded(city rawCity: String, force: Bool = false) {
        let city = rawCity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else {
            activeTask?.cancel()
            snapshot = nil
            lastError = nil
            isLoading = false
            return
        }

        let cacheKey = city.lowercased()
        if !force, let cached = snapshotCache[cacheKey],
           Date().timeIntervalSince(cached.fetchedAt) < 900 {
            lastRequestedCity = city
            snapshot = cached
            lastError = nil
            isLoading = false
            return
        }

        if !force,
           let current = snapshot,
           lastRequestedCity == city,
           Date().timeIntervalSince(current.fetchedAt) < 900 {
            return
        }

        lastRequestedCity = city
        lastError = nil
        activeTask?.cancel()
        isLoading = true

        let cachedCoord = coordCache[cacheKey]
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let outcome = await Self.fetchWeather(for: city, cachedPlace: cachedCoord)
            guard !Task.isCancelled else { return }
            self.isLoading = false
            switch outcome {
            case let .success(pair):
                if self.coordCache.count >= 32 { self.coordCache.removeAll(keepingCapacity: true) }
                if self.snapshotCache.count >= 32 { self.snapshotCache.removeAll(keepingCapacity: true) }
                self.coordCache[cacheKey] = pair.place
                self.snapshotCache[cacheKey] = pair.snapshot
                self.snapshot = pair.snapshot
                self.lastError = nil
            case let .failure(message):
                self.lastError = message
            }
        }
    }

    private enum FetchOutcome: Sendable {
        case success((place: GeoPlace, snapshot: WallsFlowWeatherSnapshot))
        case failure(String)
    }

    private static func normalizedCandidates(for city: String) -> [String] {
        var list = [city]
        let suffixes = ["市", "区", "县"]
        for suffix in suffixes where city.hasSuffix(suffix) && city.count > 1 {
            let trimmed = String(city.dropLast(suffix.count))
            if !list.contains(trimmed) {
                list.append(trimmed)
            }
        }
        return list
    }

    private static func fetchWeather(for city: String, cachedPlace: GeoPlace?) async -> FetchOutcome {
        do {
            let place: GeoPlace
            if let cachedPlace {
                place = cachedPlace
            } else if let resolved = try await resolvePlace(for: city) {
                place = resolved
            } else {
                return .failure("未找到城市「\(city)」，请尝试输入简短城市名")
            }

            guard let weatherURL = URL(
                string: "https://api.open-meteo.com/v1/forecast?latitude=\(place.latitude)&longitude=\(place.longitude)&current=temperature_2m,weather_code&timezone=auto"
            ) else {
                return .failure("天气服务地址无效")
            }

            let (weatherData, weatherResp) = try await sharedSession.data(from: weatherURL)
            guard (weatherResp as? HTTPURLResponse)?.statusCode == 200 else {
                return .failure("天气服务暂时不可用")
            }
            let forecast = try JSONDecoder().decode(ForecastResponse.self, from: weatherData)
            let mapped = mapWMO(forecast.current.weatherCode)
            let snap = WallsFlowWeatherSnapshot(
                cityDisplayName: place.name,
                temperatureCelsius: Int(forecast.current.temperature2m.rounded()),
                conditionText: mapped.label,
                symbolName: mapped.symbol,
                isSunnyTint: mapped.isWarm,
                fetchedAt: Date()
            )
            return .success((place, snap))
        } catch is CancellationError {
            return .failure("")
        } catch {
            return .failure("天气更新超时，请检查网络连接")
        }
    }

    private static func resolvePlace(for city: String) async throws -> GeoPlace? {
        for candidate in normalizedCandidates(for: city) {
            guard let encoded = candidate.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let geoURL = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=3&language=zh&format=json") else {
                continue
            }
            let (geoData, geoResp) = try await sharedSession.data(from: geoURL)
            guard (geoResp as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let geo = try JSONDecoder().decode(GeoResponse.self, from: geoData)
            if let first = geo.results?.first {
                return GeoPlace(name: first.name, latitude: first.latitude, longitude: first.longitude)
            }
        }
        return nil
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
