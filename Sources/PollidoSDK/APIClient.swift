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

/// POST /sdk/v1/push/token gövdesi. userId yoksa cihaz kullanıcıdan ayrılır (çıkış).
struct PushTokenBody: Encodable, Equatable {
    let anonymousId: String
    let userId: String?
    let pushToken: String
    let platform: String
    let sdkVersion: String
    /// Uygulamanın adres şeması (ör. "myapp"). Panel, test cihazı QR kodunu bu adresle oluşturur.
    var urlScheme: String? = nil

    // userId nil olsa da gönderilsin (null): backend cihazı kullanıcıdan ayırır
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(anonymousId, forKey: .anonymousId)
        try c.encode(userId, forKey: .userId)
        try c.encode(pushToken, forKey: .pushToken)
        try c.encode(platform, forKey: .platform)
        try c.encode(sdkVersion, forKey: .sdkVersion)
        try c.encodeIfPresent(urlScheme, forKey: .urlScheme)
    }

    private enum CodingKeys: String, CodingKey {
        case anonymousId, userId, pushToken, platform, sdkVersion, urlScheme
    }
}

/// POST /sdk/v1/push/token/remove gövdesi
struct PushRemoveBody: Encodable, Equatable {
    let anonymousId: String
}

/// POST /sdk/v1/push/test-device gövdesi (panelde gösterilen QR kod okutuldu)
struct PushTestDeviceBody: Encodable, Equatable {
    let anonymousId: String
    let code: String
}

/// POST /sdk/v1/push/test-device yanıtı: { data: { name } }
private struct PushTestDeviceResponse: Decodable {
    struct Data: Decodable { let name: String? }
    let data: Data?
}

/// POST /sdk/v1/push/opened gövdesi
struct PushOpenedBody: Encodable, Equatable {
    let anonymousId: String
    let pushId: String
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

    func registerPushToken(_ body: PushTokenBody, completion: @escaping (Result<Void, APIError>) -> Void = { _ in }) {
        post(path: "sdk/v1/push/token", body: body) { completion($0.map { _ in () }) }
    }

    func removePushToken(_ body: PushRemoveBody, completion: @escaping (Result<Void, APIError>) -> Void = { _ in }) {
        post(path: "sdk/v1/push/token/remove", body: body) { completion($0.map { _ in () }) }
    }

    func pushOpened(_ body: PushOpenedBody, completion: @escaping (Result<Void, APIError>) -> Void = { _ in }) {
        guard APIClient.isObjectId(body.pushId) else {
            completion(.failure(.invalidCampaignId))
            return
        }
        post(path: "sdk/v1/push/opened", body: body) { completion($0.map { _ in () }) }
    }

    /// Bu cihazı test cihazı yapar; başarılıysa panelde verilen cihaz adını döner
    func pairTestDevice(_ body: PushTestDeviceBody, completion: @escaping (Result<String?, APIError>) -> Void) {
        post(path: "sdk/v1/push/test-device", body: body) { result in
            completion(result.map { data in
                (try? JSONDecoder().decode(PushTestDeviceResponse.self, from: data))?.data?.name
            })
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
