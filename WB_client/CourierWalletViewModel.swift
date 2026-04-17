import Combine
import Foundation

@MainActor
final class CourierWalletViewModel: ObservableObject {
    @Published private(set) var balance: CourierBalanceResponse?
    @Published private(set) var dailySummaries: [DailyTransactionSummary] = []
    @Published private(set) var isLoading = false
    @Published var statusMessage: String?

    private let networkManager: NetworkManager
    private var hasLoaded = false
    private let calendar = Calendar.current

    init(networkManager: NetworkManager) {
        self.networkManager = networkManager
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await refresh()
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        var loadedBalance: CourierBalanceResponse?
        var loadedTransactions: CourierTransactionsResponse?
        var errors: [String] = []

        do {
            loadedBalance = try await networkManager.getBalance()
        } catch {
            errors.append("баланс: \(error.localizedDescription)")
        }

        do {
            loadedTransactions = try await networkManager.getTransactions()
        } catch {
            errors.append("история: \(error.localizedDescription)")
        }

        if let loadedBalance {
            balance = loadedBalance
        }

        if let loadedTransactions {
            dailySummaries = makeDailySummaries(from: loadedTransactions.transactions)
        } else {
            dailySummaries = []
        }

        if loadedBalance != nil || loadedTransactions != nil {
            hasLoaded = true
        }

        if !errors.isEmpty {
            if loadedBalance != nil || loadedTransactions != nil {
                statusMessage = "Частично загружено: " + errors.joined(separator: " • ")
            } else {
                statusMessage = "Ошибка загрузки кошелька: " + errors.joined(separator: " • ")
            }
            return
        }

        if let loadedTransactions {
            if loadedTransactions.transactions.isEmpty {
                statusMessage = "История начислений пока пуста"
            } else {
                statusMessage = "Загружено \(loadedTransactions.transactions.count) начислений"
            }
        }
    }

    func aboutRows(phoneNumber: String?) -> [(title: String, value: String)] {
        var rows: [(title: String, value: String)] = []

        if let phoneNumber, !phoneNumber.isEmpty {
            rows.append(("Телефон", formattedPhoneNumber(phoneNumber)))
        }
        return rows
    }

    func amountText(_ amount: WalletAmount) -> String {
        amountText(amount.value, symbol: amount.currencySymbol)
    }

    func amountText(_ value: Double, symbol: String) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = value.isWholeNumber ? 0 : 2
        formatter.maximumFractionDigits = 2
        let number = formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        return "\(number) \(symbol)".trimmingCharacters(in: .whitespaces)
    }

    func dayTitle(for summary: DailyTransactionSummary) -> String {
        if calendar.isDateInToday(summary.date) {
            return "Сегодня, \(Self.dayMonthFormatter.string(from: summary.date))"
        }
        return Self.weekdayDayMonthFormatter.string(from: summary.date).capitalizedSentence
    }

    func timeText(for transaction: CourierTransaction) -> String {
        Self.timeFormatter.string(from: transaction.createdAt)
    }

    func transactionDescriptionText(for transaction: CourierTransaction) -> String? {
        let trimmed = transaction.operationDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("Доставка ") {
            return "Доставка"
        }

        return trimmed
    }

    private func makeDailySummaries(from transactions: [CourierTransaction]) -> [DailyTransactionSummary] {
        let grouped = Dictionary(grouping: transactions) { transaction in
            calendar.startOfDay(for: transaction.createdAt)
        }

        return grouped
            .map { date, transactionsForDay in
                let sortedTransactions = transactionsForDay.sorted { $0.createdAt > $1.createdAt }
                return DailyTransactionSummary(
                    date: date,
                    totalAmount: sortedTransactions.reduce(0) { $0 + $1.amount.value },
                    currencySymbol: sortedTransactions.first?.amount.currencySymbol ?? "₽",
                    transactions: sortedTransactions
                )
            }
            .sorted { $0.date > $1.date }
    }

    private func formattedPhoneNumber(_ phoneNumber: String) -> String {
        let trimmed = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return phoneNumber }
        return trimmed.hasPrefix("+") ? trimmed : "+\(trimmed)"
    }

    private static let weekdayDayMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter
    }()

    private static let dayMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "d MMMM"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

private extension Double {
    var isWholeNumber: Bool {
        rounded() == self
    }
}

private extension String {
    var capitalizedSentence: String {
        prefix(1).uppercased() + dropFirst()
    }
}
