import SwiftUI

struct CourierWalletView: View {
    @EnvironmentObject private var session: SessionManager
    @StateObject private var viewModel: CourierWalletViewModel

    init(networkManager: NetworkManager) {
        _viewModel = StateObject(wrappedValue: CourierWalletViewModel(networkManager: networkManager))
    }

    var body: some View {
        NavigationStack {
            List {
                aboutSection

                if let balance = viewModel.balance {
                    Section("Баланс") {
                        WalletAmountRow(
                            title: "Текущий баланс",
                            value: viewModel.amountText(balance.amount),
                            tint: .primary
                        )
                        WalletAmountRow(
                            title: "Доступно к выводу",
                            value: viewModel.amountText(balance.withdrawableAmount),
                            tint: balance.withdrawableAmount.value > 0 ? .green : .secondary
                        )
                    }
                }

                Section("Начисления по дням") {
                    if viewModel.isLoading, viewModel.dailySummaries.isEmpty {
                        ProgressView("Загружаю баланс и историю...")
                    } else if viewModel.dailySummaries.isEmpty {
                        Text("Начислений пока нет")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.dailySummaries) { summary in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(viewModel.dayTitle(for: summary))
                                        .font(.headline)
                                    Spacer()
                                    Text(viewModel.amountText(summary.totalAmount, symbol: summary.currencySymbol))
                                        .font(.headline)
                                        .foregroundStyle(summary.totalAmount >= 0 ? .green : .red)
                                        .monospacedDigit()
                                }

                                Text("\(summary.transactions.count) начислений")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                ForEach(summary.transactions) { transaction in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(alignment: .top, spacing: 12) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(transaction.operationTitle)
                                                    .font(.subheadline)
                                                    .fontWeight(.semibold)

                                                if let description = viewModel.transactionDescriptionText(for: transaction) {
                                                    Text(description)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }

                                                Text(viewModel.timeText(for: transaction))
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Spacer()

                                            Text(viewModel.amountText(transaction.amount))
                                                .font(.subheadline)
                                                .foregroundStyle(transaction.amount.value >= 0 ? .green : .primary)
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if let statusMessage = viewModel.statusMessage {
                    Section("Статус") {
                        Text(statusMessage)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Кошелек")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await viewModel.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(viewModel.isLoading)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Выйти", role: .destructive) {
                            session.logout()
                        }
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
            }
            .task {
                await viewModel.loadIfNeeded()
            }
            .refreshable {
                await viewModel.refresh()
            }
        }
    }

    @ViewBuilder
    private var aboutSection: some View {
        Section("О курьере") {
            let rows = viewModel.aboutRows(phoneNumber: session.savedPhoneNumber)
            if rows.isEmpty, viewModel.isLoading {
                ProgressView("Загружаю данные курьера...")
            } else if rows.isEmpty {
                Text("Данные о курьере появятся после первой загрузки")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rows, id: \.title) { row in
                    LabeledContent(row.title) {
                        Text(row.value)
                            .monospacedDigit()
                    }
                }
            }
        }
    }
}

private struct WalletAmountRow: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
                .monospacedDigit()
        }
    }
}

#Preview {
    CourierWalletView(networkManager: NetworkManager())
        .environmentObject(SessionManager())
}
