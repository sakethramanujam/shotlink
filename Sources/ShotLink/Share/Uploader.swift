import Foundation

enum UploadError: LocalizedError {
    case missingEndpoint
    case invalidEndpoint
    case badResponse(Int)
    case noURLInResponse

    var errorDescription: String? {
        switch self {
        case .missingEndpoint: return "No upload endpoint configured. Set one in Preferences."
        case .invalidEndpoint: return "The configured upload endpoint is not a valid URL."
        case .badResponse(let code): return "The upload endpoint returned HTTP \(code)."
        case .noURLInResponse:
            return "Couldn't find a URL in the endpoint response. Expected JSON {\"url\": \"…\"} or a plain-text URL."
        }
    }
}

/// Uploads a PNG to a user-configured HTTP endpoint as multipart/form-data
/// (field name: "file"). Accepts the resulting URL as JSON
/// ({"url": …}, {"link": …}, {"data": {"url": …}}) or plain text.
final class Uploader: Sendable {
    static let shared = Uploader()

    func upload(png: Data, id: String) async throws -> URL {
        let endpointString = Settings.shared.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !endpointString.isEmpty else { throw UploadError.missingEndpoint }
        guard let endpoint = URL(string: endpointString), endpoint.scheme?.hasPrefix("http") == true else {
            throw UploadError.invalidEndpoint
        }

        let boundary = "ShotLink-\(UUID().uuidString)"
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let token = Settings.shared.endpointToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(id).png\"\r\n".utf8))
        body.append(Data("Content-Type: image/png\r\n\r\n".utf8))
        body.append(png)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw UploadError.badResponse(status) }

        if let url = Self.extractURL(from: data) {
            return url
        }
        throw UploadError.noURLInResponse
    }

    private static func extractURL(from data: Data) -> URL? {
        // JSON first.
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["url", "link", "href"] {
                if let string = object[key] as? String, let url = URL(string: string), url.scheme?.hasPrefix("http") == true {
                    return url
                }
            }
            if let nested = object["data"] as? [String: Any],
               let string = nested["url"] as? String,
               let url = URL(string: string), url.scheme?.hasPrefix("http") == true {
                return url
            }
        }
        // Plain text fallback.
        if let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: text), url.scheme?.hasPrefix("http") == true {
            return url
        }
        return nil
    }
}
