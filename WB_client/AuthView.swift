import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var session: SessionManager

    @State private var phoneNumber = ""
    @State private var verificationCode = ""
    @State private var authSticker = ""
    @State private var isAuthenticating = false
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Вход") {
                    TextField("Телефон (например 7988...)", text: $phoneNumber)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.phonePad)

                    TextField("Код подтверждения", text: $verificationCode)
                        .keyboardType(.numberPad)

                    HStack(spacing: 12) {
                        Button("Отправить код") {
                            Task { await sendCode() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isAuthenticating)

                        Button("Подтвердить") {
                            Task { await verify() }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isAuthenticating)
                    }

                    if !authSticker.isEmpty {
                        Text("Sticker: \(authSticker)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let statusMessage {
                    Section("Статус") {
                        Text(statusMessage)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Авторизация")
            .onAppear {
                if phoneNumber.isEmpty, let saved = session.savedPhoneNumber {
                    phoneNumber = saved
                }
            }
        }
    }

    private func sendCode() async {
        guard !phoneNumber.isEmpty else {
            statusMessage = "Введите номер телефона"
            return
        }
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            authSticker = try await session.sendLoginCode(phoneNumber: phoneNumber)
            statusMessage = "Код отправлен"
        } catch {
            statusMessage = "Ошибка отправки кода: \(error.localizedDescription)"
        }
    }

    private func verify() async {
        guard !phoneNumber.isEmpty, !authSticker.isEmpty else {
            statusMessage = "Сначала отправьте код"
            return
        }
        guard let code = Int(verificationCode) else {
            statusMessage = "Введите цифровой код"
            return
        }
        isAuthenticating = true
        defer { isAuthenticating = false }
        do {
            try await session.verifyLoginCode(phoneNumber: phoneNumber, sticker: authSticker, code: code)
            statusMessage = nil
        } catch {
            statusMessage = "Ошибка подтверждения: \(error.localizedDescription)"
        }
    }
}

#Preview {
    AuthView()
        .environmentObject(SessionManager())
}
