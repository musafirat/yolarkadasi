import Foundation

/// OpenStreetMap verisini sorgulamak için Overpass API (ücretsiz, anahtar gerekmez).
enum Overpass {
    struct Element: Decodable {
        let lat: Double?
        let lon: Double?
        let tags: [String: String]?
        /// "out geom" ile yolların köşe noktaları.
        let geometry: [Point]?
        /// "out center" ile alanların (ör. okul) orta noktası.
        let center: Point?
    }

    struct Point: Decodable {
        let lat: Double
        let lon: Double
    }

    private struct Response: Decodable {
        let elements: [Element]
    }

    static func query(_ query: String) async throws -> [Element] {
        var request = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("YolArkadasi-iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        request.httpBody = Data("data=\(encoded)".utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(Response.self, from: data).elements
    }
}
