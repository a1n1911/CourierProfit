import Combine
import Foundation

@MainActor
final class SessionManager: ObservableObject {
    @Published private(set) var isLoggedIn = false

    let networkManager: NetworkManager

    init() {
        networkManager = NetworkManager()
        restoreSession()
    }

    func restoreSession() {
        guard let access = KeychainStore.load(.accessToken), !access.isEmpty else {
            isLoggedIn = false
            networkManager.clearBearerToken()
            return
        }
        networkManager.updateBearerToken(access)
        isLoggedIn = true
    }

    func persistSession(accessToken: String, refreshToken: String, phone: String) {
        KeychainStore.save(.accessToken, value: accessToken)
        KeychainStore.save(.refreshToken, value: refreshToken)
        KeychainStore.save(.phoneNumber, value: phone)
        networkManager.updateBearerToken(accessToken)
        isLoggedIn = true
    }

    func logout() {
        KeychainStore.clearSessionKeys()
        networkManager.clearBearerToken()
        isLoggedIn = false
    }

    func sendLoginCode(phoneNumber: String) async throws -> String {
        let response = try await networkManager.sendLoginCode(phoneNumber: phoneNumber)
        return response.data.sticker
    }

    func verifyLoginCode(phoneNumber: String, sticker: String, code: Int) async throws {
        let auth = try await networkManager.checkLoginCode(sticker: sticker, phone: phoneNumber, code: code)
        persistSession(accessToken: auth.accessToken, refreshToken: auth.refreshToken, phone: phoneNumber)
    }

    var savedPhoneNumber: String? {
        KeychainStore.load(.phoneNumber)
    }
}
