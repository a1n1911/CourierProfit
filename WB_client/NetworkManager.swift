import Foundation

#if canImport(Alamofire)
import Alamofire
#endif

enum NetworkError: LocalizedError {
    case invalidURL
    case missingToken
    case invalidResponse
    case statusCode(Int)
    case serverError(statusCode: Int, serverMessage: String)
    case invalidAuthURL

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Невалидный URL"
        case .missingToken:
            return "Не задан Bearer токен"
        case .invalidResponse:
            return "Некорректный ответ сервера"
        case let .statusCode(code):
            return "Ошибка сервера: \(code)"
        case let .serverError(statusCode, serverMessage):
            return "Ошибка сервера: \(statusCode). \(serverMessage)"
        case .invalidAuthURL:
            return "Невалидный URL авторизации"
        }
    }
}

final class NetworkManager {
    private var config: APIConfig
    private let jsonDecoder = JSONDecoder()
    private let isLoggingEnabled = true
    private var currentCoordinatesHeader: String?
    private let responseStorageLock = NSLock()
    private var latestResponsesByEndpoint: [String: Data] = [:]
    private let lossyArrayEndpoints = Set([
        "/api/v2/delivery/find-free-tasks-by-coords",
        "/api/v1/delivery/find-free-tasks-by-office",
        "/api/v1/delivery/tasks-get-by-assignee"
    ])

    init(config: APIConfig = APIConfig()) {
        self.config = config
    }

    func findFreeTasksByCoords(lat: Double, lon: Double) async throws -> [OfficeSummaryResponse] {
        let endpoint = "/api/v2/delivery/find-free-tasks-by-coords"
        let queryItems = [
            URLQueryItem(name: "lat", value: "\(lat)"),
            URLQueryItem(name: "long", value: "\(lon)"),
            URLQueryItem(name: "sm", value: "")
        ]
        return try await request(endpoint: endpoint, method: "GET", queryItems: queryItems)
    }

    func findFreeTasksByOffice(officeID: Int, sm: String = "5,100,103,200") async throws -> [TaskDetailsResponse] {
        let endpoint = "/api/v1/delivery/find-free-tasks-by-office"
        let queryItems = [
            URLQueryItem(name: "office", value: "\(officeID)"),
            URLQueryItem(name: "sm", value: sm)
        ]
        return try await request(endpoint: endpoint, method: "GET", queryItems: queryItems)
    }

    func assignTask(uid: String) async throws -> TaskAssignResponse {
        let endpoint = "/api/v1/delivery/task-assign"
        let body = TaskAssignRequest(uid: uid)
        return try await request(endpoint: endpoint, method: "POST", body: body)
    }

    func getAcceptedTasks() async throws -> [AcceptedTaskResponse] {
        let endpoint = "/api/v1/delivery/tasks-get-by-assignee"
        return try await request(endpoint: endpoint, method: "GET")
    }

    func getBalance() async throws -> CourierBalanceResponse {
        try await requestMobileAPI(endpoint: "api/v1/balance", method: "GET")
    }

    func getTransactions(offset: Int = 0) async throws -> CourierTransactionsResponse {
        try await requestMobileAPI(
            endpoint: "api/v1/transactions",
            method: "GET",
            queryItems: [URLQueryItem(name: "offset", value: "\(offset)")]
        )
    }

    func sendLoginCode(phoneNumber: String, captchaToken: String = "") async throws -> AuthSendCodeResponse {
        let endpoint = "api/v1/auth/mobile/\(phoneNumber)/send"
        let body = AuthSendCodeRequest(
            token: config.pushToken,
            captchaToken: captchaToken,
            phoneNumber: phoneNumber
        )
        return try await requestAuth(endpoint: endpoint, method: "POST", body: body)
    }

    func checkLoginCode(sticker: String, phone: String, code: Int) async throws -> AuthCheckResponse {
        let endpoint = "api/v1/auth/mobile/check"
        let body = AuthCheckRequest(sticker: sticker, phone: phone, code: code)
        return try await requestAuth(endpoint: endpoint, method: "POST", body: body)
    }

    func updateBearerToken(_ token: String) {
        config.bearerToken = token
    }

    func clearBearerToken() {
        config.bearerToken = ""
    }

    func updateCoordinates(lat: Double, lon: Double) {
        currentCoordinatesHeader = "\(lat):\(lon)"
    }

    func latestResponseData(for endpoint: String) -> Data? {
        responseStorageLock.lock()
        defer { responseStorageLock.unlock() }
        return latestResponsesByEndpoint[endpoint]
    }

    // Temporary fallback: returns random signature per request.
    func generateSignature(timestamp: String, method: String, path: String, body: Data?) -> String {
        _ = (timestamp, method, path, body)
        return Self.makeRandomHex(length: 64)
    }

    private func makeHeaders(method: String, path: String, body: Data?) throws -> [String: String] {
        guard !config.bearerToken.isEmpty else {
            throw NetworkError.missingToken
        }

        let timestamp = String(Int(Date().timeIntervalSince1970))
        let signature = generateSignature(timestamp: timestamp, method: method, path: path, body: body)
        var headers = [
            "Authorization": "Bearer \(config.bearerToken)",
            "x-signature": signature,
            "x-timestamp": timestamp,
            "x-app-type": config.appType,
            "x-app-version": config.appVersion,
            "User-Agent": config.userAgent,
            "Device-Name": config.deviceName,
            "Accept": "application/json",
            "Accept-Encoding": "gzip, deflate"
        ]
        if let currentCoordinatesHeader {
            headers["X-Coordinates"] = currentCoordinatesHeader
        }
        return headers
    }

    private func makeAuthHeaders() -> [String: String] {
        [
            "x-app-type": config.appType,
            "Device-ID": config.deviceID,
            "Device-Name": config.deviceName,
            "User-Agent": config.userAgent,
            "Accept": "application/json, text/plain",
            "Accept-Encoding": "gzip, deflate"
        ]
    }

    private func request<T: Decodable>(
        endpoint: String,
        method: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> T {
        try await request(endpoint: endpoint, method: method, queryItems: queryItems, bodyData: nil)
    }

    private func requestMobileAPI<T: Decodable>(
        endpoint: String,
        method: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> T {
        try await request(
            baseURL: config.authBaseURL,
            endpoint: endpoint,
            method: method,
            queryItems: queryItems,
            bodyData: nil
        )
    }

    private func request<T: Decodable, B: Encodable>(
        endpoint: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: B
    ) async throws -> T {
        let bodyData = try JSONEncoder().encode(body)
        return try await request(endpoint: endpoint, method: method, queryItems: queryItems, bodyData: bodyData)
    }

    private func request<T: Decodable>(
        endpoint: String,
        method: String,
        queryItems: [URLQueryItem],
        bodyData: Data?
    ) async throws -> T {
        try await request(
            baseURL: config.baseURL,
            endpoint: endpoint,
            method: method,
            queryItems: queryItems,
            bodyData: bodyData
        )
    }

    private func request<T: Decodable>(
        baseURL: URL,
        endpoint: String,
        method: String,
        queryItems: [URLQueryItem],
        bodyData: Data?
    ) async throws -> T {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false) else {
            throw NetworkError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw NetworkError.invalidURL
        }

        let headers = try makeHeaders(method: method, path: endpoint, body: bodyData)
        logRequest(method: method, endpoint: endpoint, queryItems: queryItems)

        #if canImport(Alamofire)
        return try await withCheckedThrowingContinuation { continuation in
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.httpBody = bodyData
            request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            headers.forEach { key, value in
                request.setValue(value, forHTTPHeaderField: key)
            }

            func performAFRequest(attempt: Int) {
                AF.request(request)
                    .validate(statusCode: 200 ... 299)
                    .responseData { response in
                        self.logAFResponse(response, endpoint: endpoint)
                        switch response.result {
                        case let .success(data):
                            do {
                                self.storeLatestResponseData(data, endpoint: endpoint)
                                let decoded = try self.decodeResponse(
                                    T.self,
                                    from: data,
                                    endpoint: endpoint,
                                    queryItems: queryItems
                                )
                                self.logDecodedSummary(decoded, endpoint: endpoint, queryItems: queryItems)
                                continuation.resume(returning: decoded)
                            } catch {
                                self.logDecodeError(error, endpoint: endpoint, data: data)
                                continuation.resume(throwing: error)
                            }
                        case let .failure(error):
                            let canRetry = attempt < 2 && method.uppercased() == "GET" && self.shouldRetryTransportError(error)
                            if canRetry {
                                if self.isLoggingEnabled {
                                    print("↻ [WB] retry \(attempt + 1) for \(endpoint) due to transport decode/network error")
                                }
                                performAFRequest(attempt: attempt + 1)
                                return
                            }
                            if let statusCode = error.responseCode {
                                continuation.resume(throwing: self.makeHTTPError(statusCode: statusCode, data: response.data))
                            } else {
                                continuation.resume(throwing: error)
                            }
                        }
                    }
                }
            performAFRequest(attempt: 0)
        }
        #else
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = bodyData
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        headers.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        logURLSessionResponse(statusCode: httpResponse.statusCode, data: data, endpoint: endpoint)
        guard 200 ... 299 ~= httpResponse.statusCode else {
            throw makeHTTPError(statusCode: httpResponse.statusCode, data: data)
        }
        storeLatestResponseData(data, endpoint: endpoint)
        let decoded = try decodeResponse(
            T.self,
            from: data,
            endpoint: endpoint,
            queryItems: queryItems
        )
        logDecodedSummary(decoded, endpoint: endpoint, queryItems: queryItems)
        return decoded
        #endif
    }

    private func requestAuth<T: Decodable, B: Encodable>(
        endpoint: String,
        method: String,
        body: B
    ) async throws -> T {
        let normalizedBase = config.authBaseURL.absoluteString.hasSuffix("/") ? config.authBaseURL : config.authBaseURL.appendingPathComponent("")
        guard let url = URL(string: endpoint, relativeTo: normalizedBase) else {
            throw NetworkError.invalidAuthURL
        }
        let bodyData = try JSONEncoder().encode(body)
        let headers = makeAuthHeaders()
        logRequest(method: method, endpoint: endpoint, queryItems: [])

        #if canImport(Alamofire)
        return try await withCheckedThrowingContinuation { continuation in
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.httpBody = bodyData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            headers.forEach { key, value in
                request.setValue(value, forHTTPHeaderField: key)
            }

            AF.request(request)
                .validate(statusCode: 200 ... 299)
                .responseData { response in
                    self.logAFResponse(response, endpoint: endpoint)
                    switch response.result {
                    case let .success(data):
                        do {
                            let decoded = try self.decodeResponse(T.self, from: data, endpoint: endpoint, queryItems: [])
                            continuation.resume(returning: decoded)
                        } catch {
                            self.logDecodeError(error, endpoint: endpoint, data: data)
                            continuation.resume(throwing: error)
                        }
                    case let .failure(error):
                        if let statusCode = error.responseCode {
                            continuation.resume(throwing: self.makeHTTPError(statusCode: statusCode, data: response.data))
                        } else {
                            continuation.resume(throwing: error)
                        }
                    }
                }
        }
        #else
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = bodyData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        logURLSessionResponse(statusCode: httpResponse.statusCode, data: data, endpoint: endpoint)
        guard 200 ... 299 ~= httpResponse.statusCode else {
            throw makeHTTPError(statusCode: httpResponse.statusCode, data: data)
        }
        return try decodeResponse(T.self, from: data, endpoint: endpoint, queryItems: [])
        #endif
    }

    private func makeHTTPError(statusCode: Int, data: Data?) -> NetworkError {
        guard
            let data,
            let serverMessage = extractServerMessage(from: data),
            !serverMessage.isEmpty
        else {
            return .statusCode(statusCode)
        }
        return .serverError(statusCode: statusCode, serverMessage: serverMessage)
    }

    private func extractServerMessage(from data: Data) -> String? {
        if
            let object = try? JSONSerialization.jsonObject(with: data),
            let message = extractMessageRecursively(from: object)
        {
            return message
        }

        if let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        {
            return text
        }

        return nil
    }

    private func extractMessageRecursively(from object: Any) -> String? {
        if let dictionary = object as? [String: Any] {
            let preferredKeys = ["message", "error", "detail", "description", "title", "reason"]
            for key in preferredKeys {
                if let value = dictionary[key] as? String {
                    let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !normalized.isEmpty {
                        return normalized
                    }
                }
            }

            for value in dictionary.values {
                if let nested = extractMessageRecursively(from: value) {
                    return nested
                }
            }
        }

        if let array = object as? [Any] {
            for item in array {
                if let nested = extractMessageRecursively(from: item) {
                    return nested
                }
            }
        }

        return nil
    }

    private func decodeResponse<T: Decodable>(
        _ type: T.Type,
        from data: Data,
        endpoint: String,
        queryItems: [URLQueryItem]
    ) throws -> T {
        do {
            return try jsonDecoder.decode(T.self, from: data)
        } catch {
            if type == CourierBalanceResponse.self {
                let decoded = try decodeBalanceResponse(from: data, endpoint: endpoint)
                return decoded as! T
            }

            if type == CourierTransactionsResponse.self {
                let decoded = try decodeTransactionsResponse(from: data, endpoint: endpoint)
                return decoded as! T
            }

            if lossyArrayEndpoints.contains(endpoint) {
                if type == [TaskDetailsResponse].self {
                    let lossy = try jsonDecoder.decode(LossyDecodableArray<TaskDetailsResponse>.self, from: data)
                    if isLoggingEnabled {
                        let officeID = queryItems.first(where: { $0.name == "office" })?.value ?? "unknown"
                        print("⚠️ [WB] lossy decode \(endpoint) office=\(officeID) kept=\(lossy.elements.count) dropped=\(lossy.droppedCount)")
                    }
                    return lossy.elements as! T
                }
                if type == [OfficeSummaryResponse].self {
                    let lossy = try jsonDecoder.decode(LossyDecodableArray<OfficeSummaryResponse>.self, from: data)
                    if isLoggingEnabled {
                        print("⚠️ [WB] lossy decode \(endpoint) kept=\(lossy.elements.count) dropped=\(lossy.droppedCount)")
                    }
                    return lossy.elements as! T
                }
                if type == [AcceptedTaskResponse].self {
                    let lossy = try decodeAcceptedTasksResponse(from: data, endpoint: endpoint)
                    if isLoggingEnabled {
                        print("⚠️ [WB] lossy decode \(endpoint) kept=\(lossy.elements.count) dropped=\(lossy.droppedCount)")
                    }
                    return lossy.elements as! T
                }
            }
            throw error
        }
    }

    private func decodeBalanceResponse(from data: Data, endpoint: String) throws -> CourierBalanceResponse {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any],
              let normalized = normalizedBalanceDictionary(from: dictionary),
              let balance = parseBalance(from: normalized)
        else {
            logWalletPayload(data, endpoint: endpoint, label: "unexpected payload")
            return try jsonDecoder.decode(CourierBalanceResponse.self, from: data)
        }
        return balance
    }

    private func decodeTransactionsResponse(from data: Data, endpoint: String) throws -> CourierTransactionsResponse {
        let object = try JSONSerialization.jsonObject(with: data)

        if let array = object as? [Any] {
            let transactions = parseTransactions(from: array, endpoint: endpoint)
            return CourierTransactionsResponse(offset: 0, limit: array.count, transactions: transactions)
        }

        guard let dictionary = object as? [String: Any],
              let normalized = normalizedTransactionsDictionary(from: dictionary),
              let rawTransactions = normalized["transactions"] as? [Any]
        else {
            logWalletPayload(data, endpoint: endpoint, label: "unexpected payload")
            return try jsonDecoder.decode(CourierTransactionsResponse.self, from: data)
        }

        let transactions = parseTransactions(from: rawTransactions, endpoint: endpoint)
        return CourierTransactionsResponse(
            offset: integerValue(from: normalized["offset"]) ?? 0,
            limit: integerValue(from: normalized["limit"]) ?? rawTransactions.count,
            transactions: transactions
        )
    }

    private func logRequest(method: String, endpoint: String, queryItems: [URLQueryItem]) {
        guard isLoggingEnabled else { return }
        if endpoint.contains("api/v1/balance") || endpoint.contains("api/v1/transactions") {
            if queryItems.isEmpty {
                print("➡️ [WB] \(method) \(endpoint)")
            } else {
                let queryDescription = queryItems
                    .map { "\($0.name)=\($0.value ?? "")" }
                    .joined(separator: "&")
                print("➡️ [WB] \(method) \(endpoint)?\(queryDescription)")
            }
            return
        }

        if let officeID = queryItems.first(where: { $0.name == "office" })?.value {
            print("➡️ [WB] \(method) \(endpoint) office=\(officeID)")
        } else {
            print("➡️ [WB] \(method) \(endpoint)")
        }
    }

    #if canImport(Alamofire)
    private func logAFResponse(_ response: AFDataResponse<Data>, endpoint: String) {
        guard isLoggingEnabled else { return }
        let status = response.response?.statusCode ?? -1
        print("⬅️ [WB] \(endpoint) status=\(status)")
        if let data = response.data, endpoint.contains("api/v1/balance") || endpoint.contains("api/v1/transactions") {
            logWalletPayload(data, endpoint: endpoint, label: "response")
        }
        if let error = response.error {
            logTransportError(error, endpoint: endpoint)
        }
    }
    #endif

    private func logURLSessionResponse(statusCode: Int, data: Data, endpoint: String) {
        guard isLoggingEnabled else { return }
        print("⬅️ [WB] \(endpoint) status=\(statusCode)")
        if endpoint.contains("api/v1/balance") || endpoint.contains("api/v1/transactions") {
            logWalletPayload(data, endpoint: endpoint, label: "response")
        }
    }

    private func logDecodedSummary<T: Decodable>(_ decoded: T, endpoint: String, queryItems: [URLQueryItem]) {
        guard isLoggingEnabled else { return }

        switch decoded {
        case let offices as [OfficeSummaryResponse]:
            print("ℹ️ [WB] \(endpoint) offices=\(offices.count)")
        case let tasks as [TaskDetailsResponse]:
            let officeID = queryItems.first(where: { $0.name == "office" })?.value ?? "unknown"
            print("ℹ️ [WB] \(endpoint) office=\(officeID) tasks=\(tasks.count)")
        case let accepted as [AcceptedTaskResponse]:
            print("ℹ️ [WB] \(endpoint) tasks=\(accepted.count)")
        default:
            break
        }
    }

    private func logDecodeError(_ error: Error, endpoint: String, data: Data) {
        guard isLoggingEnabled else { return }
        let sizeKB = Double(data.count) / 1024
        if let details = decodeErrorDetails(error) {
            print("❌ [WB] decode failed \(endpoint) payload=\(String(format: "%.1f", sizeKB))KB \(details)")
        } else {
            print("❌ [WB] decode failed \(endpoint) payload=\(String(format: "%.1f", sizeKB))KB error=\(error)")
        }
    }

    private func logTransportError(_ error: Error, endpoint: String) {
        guard isLoggingEnabled else { return }

        #if canImport(Alamofire)
        if let afError = error as? AFError {
            if case let .sessionTaskFailed(underlyingError as URLError) = afError {
                print("❌ [WB] transport failed \(endpoint) urlError=\(underlyingError.code.rawValue) \(underlyingError.code) \(underlyingError.localizedDescription)")
                return
            }
            print("❌ [WB] transport failed \(endpoint) afError=\(afError)")
            return
        }
        #endif

        if let urlError = error as? URLError {
            print("❌ [WB] transport failed \(endpoint) urlError=\(urlError.code.rawValue) \(urlError.code) \(urlError.localizedDescription)")
            return
        }

        print("❌ [WB] transport failed \(endpoint) error=\(error.localizedDescription)")
    }

    private func decodeAcceptedTasksResponse(
        from data: Data,
        endpoint: String
    ) throws -> LossyDecodableArray<AcceptedTaskResponse> {
        logAcceptedTasksPayload(data, endpoint: endpoint)

        let object = try? JSONSerialization.jsonObject(with: data)
        if let array = object as? [Any] {
            return try decodeAcceptedTasksArray(array, endpoint: endpoint, rootLabel: "root")
        }

        if let dictionary = object as? [String: Any] {
            let sortedKeys = dictionary.keys.sorted().joined(separator: ", ")
            if isLoggingEnabled {
                print("ℹ️ [WB] \(endpoint) root keys=[\(sortedKeys)]")
            }

            let topLevelCandidates = ["tasks", "data", "items", "result", "results"]
            for key in topLevelCandidates {
                if let array = dictionary[key] as? [Any] {
                    return try decodeAcceptedTasksArray(array, endpoint: endpoint, rootLabel: key)
                }
            }

            if let dataObject = dictionary["data"] as? [String: Any] {
                let nestedCandidates = ["tasks", "items", "result", "results"]
                for key in nestedCandidates {
                    if let array = dataObject[key] as? [Any] {
                        return try decodeAcceptedTasksArray(array, endpoint: endpoint, rootLabel: "data.\(key)")
                    }
                }
            }
        }

        let lossy = try jsonDecoder.decode(LossyDecodableArray<AcceptedTaskResponse>.self, from: data)
        return lossy
    }

    private func decodeAcceptedTasksArray(
        _ rawArray: [Any],
        endpoint: String,
        rootLabel: String
    ) throws -> LossyDecodableArray<AcceptedTaskResponse> {
        var elements: [AcceptedTaskResponse] = []
        var droppedCount = 0

        for (index, rawElement) in rawArray.enumerated() {
            do {
                let elementData = try JSONSerialization.data(withJSONObject: rawElement)
                let task = try jsonDecoder.decode(AcceptedTaskResponse.self, from: elementData)
                elements.append(task)
            } catch {
                droppedCount += 1
                if isLoggingEnabled {
                    let snippet = compactJSONString(from: rawElement) ?? "<unprintable>"
                    let details = decodeErrorDetails(error) ?? String(describing: error)
                    print("⚠️ [WB] \(endpoint) dropped[\(index)] root=\(rootLabel) \(details)")
                    print("🧾 [WB] \(endpoint) dropped[\(index)] payload=\(snippet)")
                }
            }
        }

        if isLoggingEnabled {
            print("ℹ️ [WB] \(endpoint) parsed root=\(rootLabel) items=\(rawArray.count)")
        }

        return LossyDecodableArray(elements: elements, droppedCount: droppedCount)
    }

    private func logAcceptedTasksPayload(_ data: Data, endpoint: String) {
        guard isLoggingEnabled else { return }
        guard endpoint == "/api/v1/delivery/tasks-get-by-assignee" else { return }

        let sizeKB = Double(data.count) / 1024
        let payload: String
        if
            let object = try? JSONSerialization.jsonObject(with: data),
            let prettyData = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]),
            let prettyString = String(data: prettyData, encoding: .utf8)
        {
            payload = prettyString
        } else {
            payload = String(data: data, encoding: .utf8) ?? "<non-utf8 payload>"
        }

        let maxLength = 8_000
        let truncatedPayload = payload.count > maxLength
            ? String(payload.prefix(maxLength)) + "\n... <truncated>"
            : payload
        print("🧾 [WB] \(endpoint) raw payload=\(String(format: "%.1f", sizeKB))KB\n\(truncatedPayload)")
    }

    private func logWalletPayload(_ data: Data, endpoint: String, label: String) {
        guard isLoggingEnabled else { return }
        guard endpoint.contains("api/v1/balance") || endpoint.contains("api/v1/transactions") else { return }

        let sizeKB = Double(data.count) / 1024
        let payload = String(data: data, encoding: .utf8) ?? "<non-utf8 payload>"
        let maxLength = 4_000
        let truncatedPayload = payload.count > maxLength
            ? String(payload.prefix(maxLength)) + "\n... <truncated>"
            : payload
        print("🧾 [WB] \(endpoint) \(label)=\(String(format: "%.1f", sizeKB))KB\n\(truncatedPayload)")
    }

    private func normalizedBalanceDictionary(from dictionary: [String: Any]) -> [String: Any]? {
        let normalized = normalizeKeys(in: dictionary)
        if normalized["amount"] != nil, normalized["withdrawable_amount"] != nil {
            return normalized
        }

        let nestedCandidates = ["data", "result", "results", "payload"]
        for key in nestedCandidates {
            if let nested = normalized[key] as? [String: Any],
               let extracted = normalizedBalanceDictionary(from: nested)
            {
                return extracted
            }
        }

        return nil
    }

    private func normalizedTransactionsDictionary(from dictionary: [String: Any]) -> [String: Any]? {
        let normalized = normalizeKeys(in: dictionary)

        if let transactions = normalized["transactions"] as? [Any] {
            return [
                "offset": integerValue(from: normalized["offset"]) ?? 0,
                "limit": integerValue(from: normalized["limit"]) ?? transactions.count,
                "transactions": normalizeTransactions(transactions)
            ]
        }

        let arrayCandidates = ["items", "result", "results"]
        for key in arrayCandidates {
            if let transactions = normalized[key] as? [Any] {
                return [
                    "offset": integerValue(from: normalized["offset"]) ?? 0,
                    "limit": integerValue(from: normalized["limit"]) ?? transactions.count,
                    "transactions": normalizeTransactions(transactions)
                ]
            }
        }

        let nestedCandidates = ["data", "payload"]
        for key in nestedCandidates {
            if let nested = normalized[key] as? [String: Any],
               let extracted = normalizedTransactionsDictionary(from: nested)
            {
                return extracted
            }
        }

        return nil
    }

    private func parseBalance(from dictionary: [String: Any]) -> CourierBalanceResponse? {
        guard let ownerID = stringValue(from: dictionary["owner_id"]),
              let amountDictionary = dictionary["amount"] as? [String: Any],
              let withdrawableDictionary = dictionary["withdrawable_amount"] as? [String: Any],
              let amount = parseWalletAmount(from: amountDictionary),
              let withdrawableAmount = parseWalletAmount(from: withdrawableDictionary)
        else {
            return nil
        }

        return CourierBalanceResponse(
            ownerID: ownerID,
            amount: amount,
            withdrawableAmount: withdrawableAmount
        )
    }

    private func parseWalletAmount(from dictionary: [String: Any]) -> WalletAmount? {
        guard let value = doubleValue(from: dictionary["value"]) else {
            return nil
        }

        return WalletAmount(
            value: value,
            currencyCode: stringValue(from: dictionary["currency_code"]) ?? "",
            color: stringValue(from: dictionary["color"]),
            currencySymbol: stringValue(from: dictionary["currencySymb"]) ?? "₽"
        )
    }

    private func parseTransactions(from rawTransactions: [Any], endpoint: String) -> [CourierTransaction] {
        var transactions: [CourierTransaction] = []
        var droppedCount = 0

        for (index, item) in rawTransactions.enumerated() {
            guard let dictionary = item as? [String: Any] else {
                droppedCount += 1
                continue
            }

            let normalized = normalizeKeys(in: dictionary)
            guard let transaction = parseTransaction(from: normalized) else {
                droppedCount += 1
                if isLoggingEnabled {
                    let snippet = compactJSONString(from: normalized) ?? "<unprintable>"
                    print("⚠️ [WB] \(endpoint) dropped wallet transaction[\(index)] payload=\(snippet)")
                }
                continue
            }

            transactions.append(transaction)
        }

        if isLoggingEnabled {
            print("ℹ️ [WB] \(endpoint) wallet transactions kept=\(transactions.count) dropped=\(droppedCount)")
        }

        return transactions
    }

    private func parseTransaction(from dictionary: [String: Any]) -> CourierTransaction? {
        guard let transactionID = stringValue(from: dictionary["transactionId"]),
              let createdAtString = stringValue(from: dictionary["createdAt"]),
              let createdAt = CourierTransaction.parseDate(from: createdAtString),
              let amountDictionary = dictionary["amount"] as? [String: Any],
              let amount = parseWalletAmount(from: amountDictionary)
        else {
            return nil
        }

        return CourierTransaction(
            transactionId: transactionID,
            operation: stringValue(from: dictionary["operation"]) ?? "",
            operationDescription: stringValue(from: dictionary["operationDesc"]) ?? "",
            createdAt: createdAt,
            key: stringValue(from: dictionary["key"]),
            amount: amount,
            operationTitle: stringValue(from: dictionary["operationTitle"]) ?? "Операция",
            iconType: stringValue(from: dictionary["iconType"])
        )
    }

    private func normalizeTransactions(_ rawTransactions: [Any]) -> [Any] {
        rawTransactions.map { item in
            guard let dictionary = item as? [String: Any] else { return item }
            return normalizeKeys(in: dictionary)
        }
    }

    private func normalizeKeys(in dictionary: [String: Any]) -> [String: Any] {
        var normalized: [String: Any] = [:]

        for (key, value) in dictionary {
            let normalizedKey: String
            switch key {
            case "ownerId":
                normalizedKey = "owner_id"
            case "withdrawableAmount":
                normalizedKey = "withdrawable_amount"
            case "transaction_id":
                normalizedKey = "transactionId"
            case "operation_desc":
                normalizedKey = "operationDesc"
            case "created_at":
                normalizedKey = "createdAt"
            case "operation_title":
                normalizedKey = "operationTitle"
            case "icon_type":
                normalizedKey = "iconType"
            case "currencySymb":
                normalizedKey = "currencySymb"
            default:
                normalizedKey = key
            }

            if let nestedDictionary = value as? [String: Any] {
                normalized[normalizedKey] = normalizeKeys(in: nestedDictionary)
            } else if let nestedArray = value as? [Any] {
                normalized[normalizedKey] = nestedArray.map { element in
                    guard let nested = element as? [String: Any] else { return element }
                    return normalizeKeys(in: nested)
                }
            } else {
                normalized[normalizedKey] = value
            }
        }

        return normalized
    }

    private func integerValue(from rawValue: Any?) -> Int? {
        switch rawValue {
        case let value as Int:
            return value
        case let value as Double:
            return Int(value.rounded())
        case let value as String:
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let intValue = Int(trimmed) {
                return intValue
            }
            if let doubleValue = Double(trimmed.replacingOccurrences(of: ",", with: ".")) {
                return Int(doubleValue.rounded())
            }
            return nil
        default:
            return nil
        }
    }

    private func doubleValue(from rawValue: Any?) -> Double? {
        switch rawValue {
        case let value as Double:
            return value
        case let value as Int:
            return Double(value)
        case let value as String:
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(trimmed.replacingOccurrences(of: ",", with: "."))
        default:
            return nil
        }
    }

    private func stringValue(from rawValue: Any?) -> String? {
        switch rawValue {
        case let value as String:
            return value
        case let value as Int:
            return String(value)
        case let value as Double:
            return value.rounded() == value ? String(Int(value)) : String(value)
        case let value as Bool:
            return value ? "true" : "false"
        default:
            return nil
        }
    }

    private func compactJSONString(from object: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let string = String(data: data, encoding: .utf8)
        else {
            return nil
        }

        let maxLength = 1_200
        if string.count > maxLength {
            return String(string.prefix(maxLength)) + "... <truncated>"
        }
        return string
    }

    private func storeLatestResponseData(_ data: Data, endpoint: String) {
        responseStorageLock.lock()
        latestResponsesByEndpoint[endpoint] = data
        responseStorageLock.unlock()
    }

    private func decodeErrorDetails(_ error: Error) -> String? {
        guard let decodingError = error as? DecodingError else { return nil }

        func path(_ codingPath: [CodingKey]) -> String {
            if codingPath.isEmpty {
                return "<root>"
            }
            return codingPath
                .map { key in
                    if let index = key.intValue {
                        return "[\(index)]"
                    }
                    return key.stringValue
                }
                .joined(separator: ".")
                .replacingOccurrences(of: ".[", with: "[")
        }

        switch decodingError {
        case let .typeMismatch(type, context):
            return "typeMismatch type=\(type) path=\(path(context.codingPath)) reason=\(context.debugDescription)"
        case let .valueNotFound(type, context):
            return "valueNotFound type=\(type) path=\(path(context.codingPath)) reason=\(context.debugDescription)"
        case let .keyNotFound(key, context):
            let fullPath = context.codingPath + [key]
            return "keyNotFound key=\(key.stringValue) path=\(path(fullPath)) reason=\(context.debugDescription)"
        case let .dataCorrupted(context):
            return "dataCorrupted path=\(path(context.codingPath)) reason=\(context.debugDescription)"
        @unknown default:
            return "unknown DecodingError=\(decodingError)"
        }
    }

    #if canImport(Alamofire)
    private func shouldRetryTransportError(_ error: AFError) -> Bool {
        if case let .sessionTaskFailed(underlyingError as URLError) = error {
            switch underlyingError.code {
            case .cannotDecodeRawData,
                 .networkConnectionLost,
                 .cannotConnectToHost,
                 .timedOut,
                 .resourceUnavailable,
                 .badServerResponse:
                return true
            default:
                return false
            }
        }
        return false
    }
    #endif

    private static func makeRandomHex(length: Int) -> String {
        let alphabet = Array("0123456789abcdef")
        return String((0 ..< length).map { _ in alphabet.randomElement()! })
    }
}

private struct LossyDecodableArray<Element: Decodable>: Decodable {
    var elements: [Element]
    var droppedCount: Int

    init(elements: [Element], droppedCount: Int) {
        self.elements = elements
        self.droppedCount = droppedCount
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decodedElements: [Element] = []
        var dropped = 0

        while !container.isAtEnd {
            do {
                let value = try container.decode(Element.self)
                decodedElements.append(value)
            } catch {
                dropped += 1
                _ = try? container.decode(DiscardedJSONValue.self)
            }
        }

        elements = decodedElements
        droppedCount = dropped
    }
}

private struct DiscardedJSONValue: Decodable {
    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try? unkeyed.decode(DiscardedJSONValue.self)
            }
            return
        }

        if let keyed = try? decoder.container(keyedBy: AnyCodingKey.self) {
            for key in keyed.allKeys {
                _ = try? keyed.decode(DiscardedJSONValue.self, forKey: key)
            }
            return
        }

        _ = try? decoder.singleValueContainer()
    }
}

private struct AnyCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = "\(intValue)"
        self.intValue = intValue
    }
}
