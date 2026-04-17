import CoreLocation
import Foundation

struct AuthSendCodeRequest: Encodable {
    let token: String
    let captchaToken: String
    let phoneNumber: String

    enum CodingKeys: String, CodingKey {
        case token
        case captchaToken = "captcha_token"
        case phoneNumber = "phone_number"
    }
}

struct AuthSendCodeResponse: Decodable {
    let data: AuthSendCodeData
}

struct AuthSendCodeData: Decodable {
    let ttl: Int
    let sticker: String
    let authMethod: String
}

struct AuthCheckRequest: Encodable {
    let sticker: String
    let phone: String
    let code: Int
}

struct AuthCheckResponse: Decodable {
    let accessToken: String
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
    }
}

struct WalletAmount: Decodable, Hashable {
    let value: Double
    let currencyCode: String
    let color: String?
    let currencySymbol: String

    init(value: Double, currencyCode: String, color: String?, currencySymbol: String) {
        self.value = value
        self.currencyCode = currencyCode
        self.color = color
        self.currencySymbol = currencySymbol
    }

    enum CodingKeys: String, CodingKey {
        case value
        case currencyCode = "currency_code"
        case color
        case currencySymbol = "currencySymb"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        value = try container.decodeFlexibleDouble(forKey: .value)
        currencyCode = try container.decodeFlexibleStringIfPresent(forKey: .currencyCode) ?? ""
        color = try container.decodeFlexibleStringIfPresent(forKey: .color)
        currencySymbol = try container.decodeFlexibleStringIfPresent(forKey: .currencySymbol) ?? ""
    }
}

struct CourierBalanceResponse: Decodable, Hashable {
    let ownerID: String
    let amount: WalletAmount
    let withdrawableAmount: WalletAmount

    init(ownerID: String, amount: WalletAmount, withdrawableAmount: WalletAmount) {
        self.ownerID = ownerID
        self.amount = amount
        self.withdrawableAmount = withdrawableAmount
    }

    enum CodingKeys: String, CodingKey {
        case ownerID = "owner_id"
        case amount
        case withdrawableAmount = "withdrawable_amount"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ownerID = try container.decodeFlexibleString(forKey: .ownerID)
        amount = try container.decode(WalletAmount.self, forKey: .amount)
        withdrawableAmount = try container.decode(WalletAmount.self, forKey: .withdrawableAmount)
    }
}

struct CourierTransactionsResponse: Decodable, Hashable {
    let offset: Int
    let limit: Int
    let transactions: [CourierTransaction]

    init(offset: Int, limit: Int, transactions: [CourierTransaction]) {
        self.offset = offset
        self.limit = limit
        self.transactions = transactions
    }

    enum CodingKeys: String, CodingKey {
        case offset
        case limit
        case transactions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        offset = try container.decodeFlexibleInt(forKey: .offset)
        limit = try container.decodeFlexibleInt(forKey: .limit)
        transactions = try container.decode([CourierTransaction].self, forKey: .transactions)
    }
}

struct CourierTransaction: Decodable, Identifiable, Hashable {
    let transactionId: String
    let operation: String
    let operationDescription: String
    let createdAt: Date
    let key: String?
    let amount: WalletAmount
    let operationTitle: String
    let iconType: String?

    init(
        transactionId: String,
        operation: String,
        operationDescription: String,
        createdAt: Date,
        key: String?,
        amount: WalletAmount,
        operationTitle: String,
        iconType: String?
    ) {
        self.transactionId = transactionId
        self.operation = operation
        self.operationDescription = operationDescription
        self.createdAt = createdAt
        self.key = key
        self.amount = amount
        self.operationTitle = operationTitle
        self.iconType = iconType
    }

    var id: String { transactionId }

    enum CodingKeys: String, CodingKey {
        case transactionId
        case operation
        case operationDescription = "operationDesc"
        case createdAt
        case key
        case amount
        case operationTitle
        case iconType
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        transactionId = try container.decodeFlexibleString(forKey: .transactionId)
        operation = try container.decodeFlexibleStringIfPresent(forKey: .operation) ?? ""
        operationDescription = try container.decodeFlexibleStringIfPresent(forKey: .operationDescription) ?? ""
        let createdAtString = try container.decodeFlexibleString(forKey: .createdAt)
        guard let parsedDate = Self.parseDate(from: createdAtString) else {
            throw DecodingError.dataCorruptedError(
                forKey: .createdAt,
                in: container,
                debugDescription: "Unsupported transaction date format: \(createdAtString)"
            )
        }
        createdAt = parsedDate
        key = try container.decodeFlexibleStringIfPresent(forKey: .key)
        amount = try container.decode(WalletAmount.self, forKey: .amount)
        operationTitle = try container.decodeFlexibleStringIfPresent(forKey: .operationTitle) ?? "Операция"
        iconType = try container.decodeFlexibleStringIfPresent(forKey: .iconType)
    }

    static func parseDate(from string: String) -> Date? {
        fractionalDateFormatter.date(from: string) ?? standardDateFormatter.date(from: string)
    }

    private static let fractionalDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let standardDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}

struct DailyTransactionSummary: Identifiable, Hashable {
    let date: Date
    let totalAmount: Double
    let currencySymbol: String
    let transactions: [CourierTransaction]

    var id: String {
        Self.identifierFormatter.string(from: date)
    }

    private static let identifierFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

struct OfficeSummaryResponse: Decodable {
    let srcOffice: SourceOffice
    let tasks: [OfficeTaskSummary]

    enum CodingKeys: String, CodingKey {
        case srcOffice = "src_office"
        case tasks
    }
}

struct Office: Identifiable {
    var id: Int { srcOffice.id }
    let srcOffice: SourceOffice
    let tasks: [OfficeTaskSummary]
    let distanceToOffice: Double
    let nearestOfficeDistance: Double

    var taskCount: Int {
        tasks.reduce(0) { $0 + $1.qty }
    }
}

struct OfficeTaskSummary: Decodable {
    let type: Int
    let qty: Int
    let smID: Int

    enum CodingKeys: String, CodingKey {
        case type
        case qty
        case smID = "sm_id"
    }
}

struct SourceOffice: Decodable, Hashable {
    let id: Int
    let addressName: String
    let addressLat: Double
    let addressLong: Double

    enum CodingKeys: String, CodingKey {
        case id
        case addressName = "address_name"
        case addressLat = "address_lat"
        case addressLong = "address_long"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeFlexibleInt(forKey: .id)
        addressName = try container.decodeFlexibleString(forKey: .addressName)
        addressLat = try container.decodeFlexibleDouble(forKey: .addressLat)
        addressLong = try container.decodeFlexibleDouble(forKey: .addressLong)
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexibleString(forKey key: Key) throws -> String {
        if let value = try decodeFlexibleStringIfPresent(forKey: key) {
            return value
        }

        throw DecodingError.keyNotFound(
            key,
            DecodingError.Context(
                codingPath: codingPath + [key],
                debugDescription: "Expected String-compatible value"
            )
        )
    }

    func decodeFlexibleStringIfPresent(forKey key: Key) throws -> String? {
        if let value = try decodeIfPresent(String.self, forKey: key) {
            return value
        }
        if let value = try decodeIfPresent(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try decodeIfPresent(Double.self, forKey: key) {
            return value.rounded() == value ? String(Int(value)) : String(value)
        }
        if let value = try decodeIfPresent(Bool.self, forKey: key) {
            return value ? "true" : "false"
        }
        return nil
    }

    func decodeFlexibleInt(forKey key: Key) throws -> Int {
        if let value = try decodeFlexibleIntIfPresent(forKey: key) {
            return value
        }

        throw DecodingError.keyNotFound(
            key,
            DecodingError.Context(
                codingPath: codingPath + [key],
                debugDescription: "Expected Int-compatible value"
            )
        )
    }

    func decodeFlexibleIntIfPresent(forKey key: Key) throws -> Int? {
        if let value = try decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let value = try decodeIfPresent(Double.self, forKey: key) {
            return Int(value.rounded())
        }
        if let value = try decodeIfPresent(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let intValue = Int(trimmed) {
                return intValue
            }
            if let doubleValue = Double(trimmed.replacingOccurrences(of: ",", with: ".")) {
                return Int(doubleValue.rounded())
            }
        }
        return nil
    }

    func decodeFlexibleDouble(forKey key: Key) throws -> Double {
        if let value = try decodeFlexibleDoubleIfPresent(forKey: key) {
            return value
        }

        throw DecodingError.keyNotFound(
            key,
            DecodingError.Context(
                codingPath: codingPath + [key],
                debugDescription: "Expected Double-compatible value"
            )
        )
    }

    func decodeFlexibleDoubleIfPresent(forKey key: Key) throws -> Double? {
        if let value = try decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try decodeIfPresent(Int.self, forKey: key) {
            return Double(value)
        }
        if let value = try decodeIfPresent(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(trimmed.replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }

    func decodeFlexibleBoolIfPresent(forKey key: Key) throws -> Bool? {
        if let value = try decodeIfPresent(Bool.self, forKey: key) {
            return value
        }
        if let value = try decodeIfPresent(Int.self, forKey: key) {
            return value != 0
        }
        if let value = try decodeIfPresent(String.self, forKey: key) {
            switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes":
                return true
            case "false", "0", "no":
                return false
            default:
                return nil
            }
        }
        return nil
    }
}

struct TaskDetailsResponse: Decodable {
    struct SalaryOffer: Decodable {
        struct Bonus: Decodable {
            let priceRub: Double
            let isApplied: Bool

            enum CodingKeys: String, CodingKey {
                case priceRub = "price_ru"
                case isApplied = "is_applied"
            }
        }

        let bonuses: [Bonus]
    }

    struct Delivery: Decodable {
        let dst: Point
    }

    struct Point: Decodable {
        let refID: String
        let lat: Double
        let long: Double
        let addressStr: String

        enum CodingKeys: String, CodingKey {
            case refID = "ref_id"
            case lat
            case long
            case addressStr = "address_str"
        }
    }

    private struct DynamicCodingKey: CodingKey {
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

    let uid: String
    let srcOffice: SourceOffice
    let distance: Double
    let weightDelivery: Double
    let preliminaryCostRub: Double
    let surgeValue: Double
    let deliveries: [Delivery]
    let salaryOffers: [SalaryOffer]
    let etaSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case uid
        case srcOffice = "src_office"
        case distance
        case weightDelivery = "weight_delivery"
        case preliminaryCostRub = "preliminary_cost_rub"
        case surgeValue = "surge_value"
        case deliveries
        case salaryOffers = "salary_offers"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = try container.decode(String.self, forKey: .uid)
        srcOffice = try container.decode(SourceOffice.self, forKey: .srcOffice)
        distance = try container.decode(Double.self, forKey: .distance)
        weightDelivery = try container.decode(Double.self, forKey: .weightDelivery)
        preliminaryCostRub = try container.decode(Double.self, forKey: .preliminaryCostRub)
        surgeValue = try container.decode(Double.self, forKey: .surgeValue)
        deliveries = try container.decode([Delivery].self, forKey: .deliveries)
        salaryOffers = try container.decode([SalaryOffer].self, forKey: .salaryOffers)

        let dynamicContainer = try decoder.container(keyedBy: DynamicCodingKey.self)
        let possibleETAKeys = [
            "eta_seconds",
            "eta_sec",
            "eta",
            "preliminary_route_seconds",
            "preliminary_route_sec",
            "preliminary_route_duration_sec",
            "preliminary_route_duration_seconds",
            "duration_sec",
            "duration_seconds"
        ]

        var resolvedETASeconds: Int?
        for key in possibleETAKeys {
            guard let codingKey = DynamicCodingKey(stringValue: key) else { continue }

            if let intValue = try dynamicContainer.decodeIfPresent(Int.self, forKey: codingKey) {
                resolvedETASeconds = intValue
                break
            }

            if let doubleValue = try dynamicContainer.decodeIfPresent(Double.self, forKey: codingKey) {
                resolvedETASeconds = Int(doubleValue.rounded())
                break
            }
        }

        etaSeconds = resolvedETASeconds
    }
}

struct TaskAssignRequest: Encodable {
    let uid: String
}

struct TaskAssignResponse: Decodable {
    let assignDT: String
    let expireDT: String
    let rv: String?

    enum CodingKeys: String, CodingKey {
        case assignDT = "assign_dt"
        case expireDT = "expire_dt"
        case rv
    }
}

struct AcceptedTaskResponse: Decodable, Identifiable {
    struct ForeignInfo: Decodable {
        struct DostavistaInfo: Decodable {
            let foreignTaskStatus: String?
            let pickupCode: String?

            enum CodingKeys: String, CodingKey {
                case foreignTaskStatus = "foreign_task_status"
                case pickupCode = "pickup_code"
            }
        }

        let dostavista: DostavistaInfo?

        enum CodingKeys: String, CodingKey {
            case dostavista = "Dostavista"
        }
    }

    struct Delivery: Decodable {
        struct ContactInfo: Decodable {
            let method: String
            let value: String

            private enum CodingKeys: String, CodingKey {
                case method
                case value
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                method = try container.decodeFlexibleStringIfPresent(forKey: .method) ?? ""
                value = try container.decodeFlexibleStringIfPresent(forKey: .value) ?? ""
            }
        }

        struct Position: Decodable {
            struct PositionInfo: Decodable {
                let brandName: String?
                let barcode: String?
                let chrtInfo: String?
                let description: String?

                enum CodingKeys: String, CodingKey {
                    case brandName = "brand_name"
                    case barcode
                    case chrtInfo = "chrt_info"
                    case description
                }
            }

            let uid: String
            let id: String?
            let price: Double?
            let paymentStatus: String?
            let postPayment: Bool?
            let info: PositionInfo?

            enum CodingKeys: String, CodingKey {
                case uid
                case id
                case price
                case paymentStatus = "payment_status"
                case postPayment = "post_payment"
                case info
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                uid = try container.decodeFlexibleString(forKey: .uid)
                id = try container.decodeFlexibleStringIfPresent(forKey: .id)
                price = try container.decodeFlexibleDoubleIfPresent(forKey: .price)
                paymentStatus = try container.decodeFlexibleStringIfPresent(forKey: .paymentStatus)
                postPayment = try container.decodeFlexibleBoolIfPresent(forKey: .postPayment)
                info = try? container.decode(PositionInfo.self, forKey: .info)
            }

            var title: String {
                let parts = [info?.brandName, info?.chrtInfo]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if !parts.isEmpty {
                    return parts.joined(separator: " • ")
                }
                if let id, !id.isEmpty {
                    return "Товар \(id)"
                }
                return "Товар \(uid.prefix(8))"
            }

            var barcode: String? {
                info?.barcode?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let uid: String
        let addressName: String
        let addressLat: Double?
        let addressLong: Double?
        let customerName: String?
        let contactInfo: [ContactInfo]
        let paymentStatus: String?
        let atTheDoor: Bool?
        let comment: String?
        let userComment: String?
        let hourFrom: Int?
        let hourTo: Int?
        let positions: [Position]

        enum CodingKeys: String, CodingKey {
            case uid
            case addressName = "address_name"
            case addressLat = "address_lat"
            case addressLong = "address_long"
            case customerName = "customer_name"
            case contactInfo = "contact_info"
            case paymentStatus = "payment_status"
            case atTheDoor = "at_the_door"
            case comment
            case userComment = "user_comment"
            case hourFrom = "hour_from"
            case hourTo = "hour_to"
            case positions
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            uid = try container.decodeFlexibleString(forKey: .uid)
            addressName = try container.decodeFlexibleStringIfPresent(forKey: .addressName) ?? ""
            addressLat = try container.decodeFlexibleDoubleIfPresent(forKey: .addressLat)
            addressLong = try container.decodeFlexibleDoubleIfPresent(forKey: .addressLong)
            customerName = try container.decodeFlexibleStringIfPresent(forKey: .customerName)
            contactInfo = (try? container.decode([ContactInfo].self, forKey: .contactInfo)) ?? []
            paymentStatus = try container.decodeFlexibleStringIfPresent(forKey: .paymentStatus)
            atTheDoor = try container.decodeFlexibleBoolIfPresent(forKey: .atTheDoor)
            comment = try container.decodeFlexibleStringIfPresent(forKey: .comment)
            userComment = try container.decodeFlexibleStringIfPresent(forKey: .userComment)
            hourFrom = try container.decodeFlexibleIntIfPresent(forKey: .hourFrom)
            hourTo = try container.decodeFlexibleIntIfPresent(forKey: .hourTo)
            positions = (try? container.decode([Position].self, forKey: .positions)) ?? []
        }

        var nonEmptyComment: String? {
            let trimmedComment = comment?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmedComment, !trimmedComment.isEmpty {
                return trimmedComment
            }
            let trimmedUserComment = userComment?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmedUserComment, !trimmedUserComment.isEmpty {
                return trimmedUserComment
            }
            return nil
        }

        var positionsTotalCostRub: Double {
            positions.compactMap(\.price).reduce(0, +)
        }

        var visiblePaymentStatus: String? {
            guard let paymentStatus else { return nil }
            let trimmed = paymentStatus.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.lowercased() != "successful" else { return nil }
            return trimmed
        }

        var primaryPhoneNumber: String? {
            let preferredOrder = ["phone", "additional_phone"]
            for method in preferredOrder {
                if let rawValue = contactInfo.first(where: { $0.method == method })?.value,
                   let phone = Self.extractPhoneNumber(from: rawValue)
                {
                    return phone
                }
            }

            for info in contactInfo {
                if let phone = Self.extractPhoneNumber(from: info.value) {
                    return phone
                }
            }
            return nil
        }

        var primaryPhoneDisplayNumber: String? {
            guard let phone = primaryPhoneNumber else {
                return nil
            }
            return Self.formatPhoneNumberForDisplay(phone)
        }

        var primaryPhoneCallURL: URL? {
            guard let phone = primaryPhoneDisplayNumber else {
                return nil
            }
            return URL(string: "tel:\(phone)")
        }

        private static func extractPhoneNumber(from raw: String) -> String? {
            let primaryChunk = raw.split(separator: ",").first.map(String.init) ?? raw
            let digits = primaryChunk.filter(\.isNumber)
            return digits.isEmpty ? nil : digits
        }

        private static func formatPhoneNumberForDisplay(_ phone: String) -> String {
            if phone.hasPrefix("+") {
                return phone
            }
            return "+\(phone)"
        }
    }

    let id: Int
    let uid: String
    let code: String
    let taskStatus: Int
    let foreignInfo: ForeignInfo?
    let srcOffice: SourceOffice
    let deliveries: [Delivery]
    let assignDT: String?
    let expireDT: String?
    let remainSeconds: Int?
    let weightDelivery: Double?
    let preliminaryCostRub: Double?
    let distance: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case uid
        case code
        case taskStatus = "task_status"
        case foreignInfo = "foreign_info"
        case srcOffice = "src_office"
        case deliveries
        case assignDT = "assign_dt"
        case expireDT = "expire_dt"
        case remainSeconds = "remain_seconds"
        case weightDelivery = "weight_delivery"
        case preliminaryCostRub = "preliminary_cost_rub"
        case distance
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeFlexibleInt(forKey: .id)
        uid = try container.decodeFlexibleString(forKey: .uid)
        code = try container.decodeFlexibleString(forKey: .code)
        taskStatus = try container.decodeFlexibleInt(forKey: .taskStatus)
        foreignInfo = try? container.decode(ForeignInfo.self, forKey: .foreignInfo)
        srcOffice = try container.decode(SourceOffice.self, forKey: .srcOffice)
        deliveries = (try? container.decode([Delivery].self, forKey: .deliveries)) ?? []
        assignDT = try container.decodeFlexibleStringIfPresent(forKey: .assignDT)
        expireDT = try container.decodeFlexibleStringIfPresent(forKey: .expireDT)
        remainSeconds = try container.decodeFlexibleIntIfPresent(forKey: .remainSeconds)
        weightDelivery = try container.decodeFlexibleDoubleIfPresent(forKey: .weightDelivery)
        preliminaryCostRub = try container.decodeFlexibleDoubleIfPresent(forKey: .preliminaryCostRub)
        distance = try container.decodeFlexibleDoubleIfPresent(forKey: .distance)
    }

    var foreignTaskStatus: String? {
        foreignInfo?.dostavista?.foreignTaskStatus
    }

    var barcodes: [String] {
        var seen = Set<String>()
        var result: [String] = []

        for delivery in deliveries {
            for position in delivery.positions {
                guard let barcode = position.barcode, !barcode.isEmpty else { continue }
                if seen.insert(barcode).inserted {
                    result.append(barcode)
                }
            }
        }

        return result
    }

    var isCancelled: Bool {
        let statusText = foreignTaskStatus?.lowercased() ?? ""
        return statusText == "cancelled" || taskStatus == 0
    }

    var deliveriesCount: Int {
        deliveries.count
    }

    var positionsCount: Int {
        deliveries.reduce(0) { $0 + $1.positions.count }
    }

    var positionsTotalCostRub: Double {
        deliveries.reduce(0) { $0 + $1.positionsTotalCostRub }
    }

    var hasAtDoorDelivery: Bool {
        deliveries.contains { $0.atTheDoor == true }
    }

    var hasDeliveryComment: Bool {
        deliveries.contains { $0.nonEmptyComment != nil }
    }

    var normalizedPaymentStatus: String? {
        let fromDelivery = deliveries
            .compactMap(\.paymentStatus)
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return fromDelivery
    }

    var taskStatusLabel: String {
        switch taskStatus {
        case 0:
            return "Отменен"
        case 1:
            return "Новый"
        case 2:
            return "В обработке"
        case 3:
            return "В пути"
        case 4:
            return "Принят"
        case 5:
            return "Завершен"
        default:
            return "Статус \(taskStatus)"
        }
    }

    var paymentStatusLabel: String? {
        guard let normalizedPaymentStatus else { return nil }
        switch normalizedPaymentStatus.lowercased() {
        case "successful":
            return nil
        case "waiting_for_delivery":
            return "Оплата: при доставке"
        case "failed":
            return "Оплата: ошибка"
        default:
            return "Оплата: \(normalizedPaymentStatus)"
        }
    }

    var foreignStatusLabel: String? {
        guard let foreignTaskStatus, !foreignTaskStatus.isEmpty else { return nil }
        return "Внешний: \(foreignTaskStatus)"
    }
}

struct CourierTask: Identifiable, Hashable {
    var id: String { uid }
    let uid: String
    let srcOffice: SourceOffice
    let distanceToOffice: Double
    let nearestOfficeDistance: Double
    let distanceToClient: Double
    let deliveryAddress: String?
    let deliveryLatitude: Double?
    let deliveryLongitude: Double?
    let weightDeliveryGrams: Double
    let preliminaryCostRub: Double
    let surgeValue: Double
    let possibleBonusRub: Double
    let etaSeconds: Int?

    var weightKg: Double {
        weightDeliveryGrams / 1000.0
    }

    var etaText: String? {
        etaSeconds?.durationText
    }
}

struct TaskFilters: Hashable, Codable {
    var officeRadiusMeters: Double = 2500
    var maxDistanceBetweenOffices: Double = 1200
    var maxDistanceToClient: Double = 1000
    var minWeightGrams: Double = 3000
    var maxWeightGrams: Double = 11000
    var minRewardRub: Double = 90
    var repeatedOnlyInRadius: Bool = true
    var topN: Int = 10
}

struct DeliveryZonePoint: Identifiable, Hashable, Codable {
    let id: UUID
    let latitude: Double
    let longitude: Double

    init(id: UUID = UUID(), latitude: Double, longitude: Double) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct DeliveryZone: Hashable, Codable {
    var points: [DeliveryZonePoint] = []
    var isClosed = false

    var coordinates: [CLLocationCoordinate2D] {
        points.map(\.coordinate)
    }

    var isValidPolygon: Bool {
        isClosed && points.count >= 3
    }

    var centroid: CLLocationCoordinate2D? {
        guard !points.isEmpty else { return nil }
        let latitude = points.map(\.latitude).reduce(0, +) / Double(points.count)
        let longitude = points.map(\.longitude).reduce(0, +) / Double(points.count)
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var searchRadiusMeters: Double {
        guard let centroid else { return 0 }
        let center = CLLocation(latitude: centroid.latitude, longitude: centroid.longitude)
        return points
            .map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: center) }
            .max() ?? 0
    }

    mutating func addPoint(_ coordinate: CLLocationCoordinate2D) {
        guard !isClosed else { return }
        points.append(DeliveryZonePoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    mutating func close() {
        guard points.count >= 3 else { return }
        isClosed = true
    }

    mutating func clear() {
        points.removeAll()
        isClosed = false
    }

    func contains(latitude: Double, longitude: Double) -> Bool {
        guard isValidPolygon else { return false }

        var containsPoint = false
        var previousIndex = points.count - 1

        for index in points.indices {
            let current = points[index]
            let previous = points[previousIndex]

            let intersects = ((current.longitude > longitude) != (previous.longitude > longitude)) &&
                (latitude < (previous.latitude - current.latitude) * (longitude - current.longitude) /
                    ((previous.longitude - current.longitude) == 0 ? .ulpOfOne : (previous.longitude - current.longitude))
                    + current.latitude)

            if intersects {
                containsPoint.toggle()
            }

            previousIndex = index
        }

        return containsPoint
    }
}

struct AutoAcceptSettings: Hashable, Codable {
    var maxDistanceToClient: Double = 1000
    var maxWeightGrams: Double = 11000
    var minRewardRub: Double = 90
    var targetOrdersCount: Int = 5
    var pollingIntervalSeconds: Double = 10
    var isEnabled = false
}

struct SearchAutoAcceptSettings: Hashable, Codable {
    var officeRadiusMeters: Double = 2500
    var maxDistanceToClient: Double = 1000
    var maxWeightGrams: Double = 11000
    var targetOrdersCount: Int = 5
}

struct FavoriteZone: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var zone: DeliveryZone
    let createdAt: Date

    init(id: UUID = UUID(), name: String, zone: DeliveryZone, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.zone = zone
        self.createdAt = createdAt
    }

    var pointsCount: Int {
        zone.points.count
    }
}

extension TaskFilters {
    static func autoAcceptDefaults(for zone: DeliveryZone, settings: AutoAcceptSettings) -> TaskFilters {
        let searchRadius = max(zone.searchRadiusMeters * 1.3, 1000)
        return TaskFilters(
            officeRadiusMeters: searchRadius,
            maxDistanceBetweenOffices: .greatestFiniteMagnitude,
            maxDistanceToClient: settings.maxDistanceToClient,
            minWeightGrams: 0,
            maxWeightGrams: settings.maxWeightGrams,
            minRewardRub: settings.minRewardRub,
            repeatedOnlyInRadius: false,
            topN: max(settings.targetOrdersCount * 4, 20)
        )
    }

    func applying(searchAutoAcceptSettings settings: SearchAutoAcceptSettings) -> TaskFilters {
        var updatedFilters = self
        updatedFilters.officeRadiusMeters = settings.officeRadiusMeters
        updatedFilters.maxDistanceToClient = settings.maxDistanceToClient
        updatedFilters.maxWeightGrams = settings.maxWeightGrams
        updatedFilters.topN = max(settings.targetOrdersCount * 4, 20)
        return updatedFilters
    }
}

extension Double {
    var metersText: String {
        guard isFinite, !isNaN else { return "н/д" }
        return "\(Int(rounded())) м"
    }
}

extension Int {
    var durationText: String {
        guard self > 0 else { return "0 мин" }

        let hours = self / 3600
        let minutes = (self % 3600) / 60

        if hours > 0 {
            if minutes > 0 {
                return "\(hours) ч \(minutes) мин"
            }
            return "\(hours) ч"
        }

        if minutes > 0 {
            return "\(minutes) мин"
        }

        return "меньше минуты"
    }
}
