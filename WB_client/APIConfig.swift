import Foundation

struct APIConfig {
    var baseURL: URL = URL(string: "https://courier.api/mobile-api/delivery-api-proxy")!
    var authBaseURL: URL = URL(string: "https://courier.api/mobile-api")!
    var bearerToken: String = ""
    var userAgent: String = "WBCourier/2.51.1 (com.wb.courierClient; build:3; iOS 26.3.1) Alamofire/5.11.0"
    var deviceName: String = "iPhone 16 Pro"
    var deviceID: String = DeviceIDProvider.current()
    var appVersion: String = "2.51.1"
    var appType: String = "ios"
    var pushToken: String = Self.makeRandomKey(length: 44)

    private static func makeRandomKey(length: Int) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return String((0 ..< length).map { _ in alphabet.randomElement()! })
    }
}
