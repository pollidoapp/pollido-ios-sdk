import Foundation

/// Backend'in döndürdüğü kampanya (yalnızca SDK'nın ihtiyaç duyduğu alanlar).
struct Campaign: Decodable, Equatable {
    let id: String
    let experienceId: String?
    let html: String
}

struct EventBody: Encodable, Equatable {
    let name: String
    let properties: [String: JSONValue]
}

/// POST /sdk/v1/campaigns/evaluate gövdesi
struct EvaluateBody: Encodable, Equatable {
    let anonymousId: String
    let userId: String?
    let platform: String
    let sdkVersion: String
    let event: EventBody?
}

/// POST /sdk/v1/campaigns/:id/impression|click|close gövdesi
struct InteractionBody: Encodable, Equatable {
    let anonymousId: String
    let userId: String?
    let experienceId: String?
}

enum InteractionType: String {
    case impression, click, close
}

/// Backend hata yanıtı: { success: false, message, code? }
private struct APIErrorBody: Decodable {
    let message: String?
}

enum APIError: Error, Equatable {
    case invalidCampaignId
    case http(status: Int, message: String?)
    case invalidResponse
}

/// Pollido SDK uç noktalarına (pk_ anahtarıyla) istek gönderir.
final class APIClient {
    let baseURL: URL
    let sdkKey: String
    private let session: URLSession
    private let encoder = JSONEncoder()

    init(baseURL: URL, sdkKey: String, session: URLSession) {
        self.baseURL = baseURL
        self.sdkKey = sdkKey
        self.session = session
    }

    func evaluate(_ body: EvaluateBody, completion: @escaping (Result<[Campaign], APIError>) -> Void) {
        post(path: "sdk/v1/campaigns/evaluate", body: body) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let data):
                struct Response: Decodable { let campaigns: [Campaign]? }
                guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
                    completion(.failure(.invalidResponse))
                    return
                }
                completion(.success(response.campaigns ?? []))
            }
        }
    }

    func interaction(_ type: InteractionType, campaignId: String, body: InteractionBody,
                     completion: @escaping (Result<Void, APIError>) -> Void = { _ in }) {
        // Kampanya numarası URL yoluna girer: yalnızca MongoDB ObjectId biçimi kabul edilir
        guard APIClient.isObjectId(campaignId) else {
            completion(.failure(.invalidCampaignId))
            return
        }
        post(path: "sdk/v1/campaigns/\(campaignId)/\(type.rawValue)", body: body) { result in
            completion(result.map { _ in () })
        }
    }

    static func isObjectId(_ value: String) -> Bool {
        value.count == 24 && value.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0) }
    }

    private func post<Body: Encodable>(path: String, body: Body, completion: @escaping (Result<Data, APIError>) -> Void) {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(sdkKey, forHTTPHeaderField: "X-API-Key")
        do {
            request.httpBody = try encoder.encode(body)
        } catch {
            completion(.failure(.invalidResponse))
            return
        }

        session.dataTask(with: request) { data, response, error in
            guard error == nil, let http = response as? HTTPURLResponse else {
                completion(.failure(.http(status: 0, message: error?.localizedDescription)))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                let message = data.flatMap { try? JSONDecoder().decode(APIErrorBody.self, from: $0) }?.message
                completion(.failure(.http(status: http.statusCode, message: message)))
                return
            }
            completion(.success(data ?? Data()))
        }.resume()
    }
}
