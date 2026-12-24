import CoreLocation
import Foundation
import Observation

@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    var weather: WeatherInfo?
    var authorizationStatus: CLAuthorizationStatus

    private let locationManager = CLLocationManager()
    private var refreshTimer: Timer?
    private var lastLocation: CLLocation?

    var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .authorizedAlways
    }

    override init() {
        self.authorizationStatus = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer

        if isAuthorized && AppSettings.shared.enableWeather {
            locationManager.requestLocation()
            startTimer()
        }
    }

    deinit {
        refreshTimer?.invalidate()
    }

    func requestAccess() {
        locationManager.requestWhenInUseAuthorization()
    }

    private func startTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            self?.locationManager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if isAuthorized && AppSettings.shared.enableWeather {
            manager.requestLocation()
            startTimer()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        lastLocation = loc
        Task {
            await fetchWeather(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Silently ignore transient location errors
    }

    private func fetchWeather(lat: Double, lon: Double) async {
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,precipitation"
        guard let url = URL(string: urlStr) else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let temp = current["temperature_2m"] as? Double,
                  let code = current["weather_code"] as? Int else {
                return
            }
            let precip = (current["precipitation"] as? Double ?? 0) > 0
            let (symbol, text) = mapWMOCode(code)

            await MainActor.run {
                self.weather = WeatherInfo(
                    temperatureCelsius: temp,
                    conditionSymbol: symbol,
                    conditionText: text,
                    isPrecipitating: precip
                )
            }
        } catch {
            // Network unavailable
        }
    }

    private func mapWMOCode(_ code: Int) -> (String, String) {
        switch code {
        case 0: return ("sun.max.fill", "Clear")
        case 1, 2: return ("cloud.sun.fill", "Partly Cloudy")
        case 3: return ("cloud.fill", "Overcast")
        case 45, 48: return ("cloud.fog.fill", "Fog")
        case 51...57: return ("cloud.drizzle.fill", "Drizzle")
        case 61...67: return ("cloud.rain.fill", "Rain")
        case 71...77: return ("cloud.snow.fill", "Snow")
        case 80...82: return ("cloud.heavyrain.fill", "Showers")
        case 95...99: return ("cloud.bolt.rain.fill", "Thunderstorm")
        default: return ("cloud.fill", "Cloudy")
        }
    }
}
