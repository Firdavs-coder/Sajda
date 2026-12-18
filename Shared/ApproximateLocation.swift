import Foundation

/// City-level location derived from the network address. Used when precise
/// location is unavailable or has not been granted.
struct ApproximateLocation {
    let latitude: Double
    let longitude: Double
    let displayName: String
}

enum ApproximateLocationError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        "Your current location could not be determined."
    }
}

enum ApproximateLocationService {
    static func fetch() async throws -> ApproximateLocation {
        var request = URLRequest(url: URL(string: "https://ipwho.is/")!)
        request.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw ApproximateLocationError.unavailable
        }

        let decoded = try JSONDecoder().decode(IPWhoIsLocationResponse.self, from: data)
        guard decoded.success else {
            throw ApproximateLocationError.unavailable
        }

        return ApproximateLocation(
            latitude: decoded.latitude,
            longitude: decoded.longitude,
            displayName: decoded.displayName
        )
    }
}

private struct IPWhoIsLocationResponse: Decodable {
    let success: Bool
    let latitude: Double
    let longitude: Double
    let city: String?
    let region: String?
    let country: String?

    var displayName: String {
        let primary = city ?? region

        switch (primary, country) {
        case let (primary?, country?) where primary != country:
            return "\(primary), \(country)"
        case let (primary?, _):
            return primary
        case let (_, country?):
            return country
        default:
            return "Approximate Location"
        }
    }
}
