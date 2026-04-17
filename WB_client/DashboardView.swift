import MapKit
import SwiftUI

struct DashboardView: View {
    private struct ShareFileItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    @EnvironmentObject private var session: SessionManager
    @StateObject private var viewModel: CourierDashboardViewModel
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var exportStatusMessage: String?
    @State private var shareFileItem: ShareFileItem?
    @State private var isAutoAcceptMenuExpanded = false

    init(networkManager: NetworkManager) {
        _viewModel = StateObject(wrappedValue: CourierDashboardViewModel(networkManager: networkManager))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Параметры фильтрации") {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent("Макс. до адреса, м") {
                                TextField("1000", value: $viewModel.filters.maxDistanceToClient, format: .number)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 120)
                            }
                            Slider(value: $viewModel.filters.maxDistanceToClient, in: 100 ... 5000, step: 50)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent("Мин. награда, ₽") {
                                TextField("90", value: $viewModel.filters.minRewardRub, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 120)
                            }
                            Slider(value: $viewModel.filters.minRewardRub, in: 50 ... 500, step: 5)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent("Макс. вес, г") {
                                TextField("11000", value: $viewModel.filters.maxWeightGrams, format: .number)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 120)
                            }
                            Slider(value: $viewModel.filters.maxWeightGrams, in: 1000 ... 30000, step: 250)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent("Радиус до ПВЗ, м") {
                                TextField("2500", value: $viewModel.filters.officeRadiusMeters, format: .number)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 120)
                            }
                            Slider(value: $viewModel.filters.officeRadiusMeters, in: 500 ... 10000, step: 100)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent("Макс. между ПВЗ, м") {
                                TextField("1200", value: $viewModel.filters.maxDistanceBetweenOffices, format: .number)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 120)
                            }
                            Slider(value: $viewModel.filters.maxDistanceBetweenOffices, in: 100 ... 5000, step: 50)
                        }
                        Toggle("Одинаковые точки только в радиусе", isOn: $viewModel.filters.repeatedOnlyInRadius)
                            .font(.subheadline)
                        LabeledContent("Top-N") {
                            Stepper(value: $viewModel.filters.topN, in: 1 ... 50) {
                                Text("\(viewModel.filters.topN)")
                            }
                            .frame(width: 160)
                        }
                    }
                }

                Section("Автопринятие") {
                    DisclosureGroup("Меню автопринятия", isExpanded: $isAutoAcceptMenuExpanded) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent("До ПВЗ от меня, м") {
                                    TextField("2500", value: $viewModel.autoAcceptSettings.officeRadiusMeters, format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 120)
                                }
                                Slider(value: $viewModel.autoAcceptSettings.officeRadiusMeters, in: 500 ... 10000, step: 100)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent("ПВЗ -> адрес, м") {
                                    TextField("1000", value: $viewModel.autoAcceptSettings.maxDistanceToClient, format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 120)
                                }
                                Slider(value: $viewModel.autoAcceptSettings.maxDistanceToClient, in: 100 ... 5000, step: 50)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent("Макс. вес, г") {
                                    TextField("11000", value: $viewModel.autoAcceptSettings.maxWeightGrams, format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 120)
                                }
                                Slider(value: $viewModel.autoAcceptSettings.maxWeightGrams, in: 1000 ... 30000, step: 250)
                            }

                            LabeledContent("Заказов принять") {
                                Stepper(value: $viewModel.autoAcceptSettings.targetOrdersCount, in: 1 ... 50) {
                                    Text("\(viewModel.autoAcceptSettings.targetOrdersCount)")
                                }
                                .frame(width: 160)
                            }

                            Text("Автопринятие использует эти лимиты и принимает верхние подходящие заказы из отдельного поиска.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Button("Обновить и автопринять") {
                                Task { await viewModel.autoAcceptTopTasks() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(viewModel.isLoading || viewModel.isBooking)
                        }
                        .padding(.top, 8)
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        Button("Обновить выгодные заказы") {
                            Task { await viewModel.refreshProfitableTasks() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 4)
                }

                if let statusMessage = viewModel.statusMessage {
                    Section("Статус") {
                        Text(statusMessage)
                            .font(.footnote)
                    }
                }

                Section("Карта ПВЗ") {
                    if officeMapItems.isEmpty {
                        Text("После загрузки здесь появятся все найденные точки ПВЗ")
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Map(position: $mapPosition) {
                                UserAnnotation()

                                ForEach(officeMapItems) { item in
                                    Annotation("", coordinate: item.coordinate) {
                                        OfficeCountAnnotationView(
                                            title: "",
                                            taskCount: item.taskCount,
                                            badgeColor: item.isProfitable ? .orange : .blue
                                        )
                                    }
                                }
                            }
                            .frame(height: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                            HStack(spacing: 12) {
                                Label("\(viewModel.discoveredOffices.count) ПВЗ", systemImage: DashboardMapItem.Kind.office.systemImage)
                                    .foregroundStyle(DashboardMapItem.Kind.office.tint)
                                Label("\(totalDiscoveredOrdersCount) заказов", systemImage: "shippingbox.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption)

                            Text("На карте показываются все найденные ПВЗ с количеством заказов в каждой точке.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .onAppear(perform: updateMapCamera)
                        .onChange(of: mapItems.map(\.id)) { _, _ in
                            updateMapCamera()
                        }
                    }
                }

                Section("Профитные заказы") {
                    if viewModel.isLoading {
                        ProgressView("Загружаю заказы...")
                    } else if viewModel.topTasks.isEmpty {
                        Text("Подходящих задач пока нет")
                            .foregroundStyle(.secondary)
                    } else {
                        if !viewModel.selectedTaskUIDs.isEmpty {
                            Text("Выбранные задачи закреплены сверху, а ниже подтягиваются ближайшие по адресу доставки.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(profitableTaskBatches, id: \.office.id) { batch in
                            VStack(alignment: .leading, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(batch.office.addressName)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                    Text("Пачка: \(batch.tasks.count) заказ(а) • \(batch.batchCostRub, specifier: "%.2f") ₽")
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                }

                                ForEach(batch.tasks) { task in
                                    TaskCardView(
                                        task: task,
                                        isSelected: viewModel.selectedTaskUIDs.contains(task.uid),
                                        isRepeatedDestination: repeatedDestinationOfficeIDs.contains(task.srcOffice.id),
                                        onToggleSelection: { viewModel.toggleSelection(for: task.uid) }
                                    )
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if !viewModel.bookingResults.isEmpty {
                    Section("Результаты принятия") {
                        ForEach(viewModel.bookingResults) { result in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: result.isSuccess ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(result.isSuccess ? .green : .red)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Задача \(result.taskUID.prefix(8))...")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                    Text(result.message)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if !viewModel.repeatedDestinationOffices.isEmpty {
                    Section("Одинаковые точки (qty > 2)") {
                        ForEach(viewModel.repeatedDestinationOffices) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.officeName)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Text("Задач: \(item.tasksCount), суммарный qty: \(item.totalQty)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Точка доставки: \(item.destinationLabel)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("Доступные ПВЗ") {
                    if viewModel.isLoading {
                        ProgressView("Загружаю ПВЗ...")
                    } else if viewModel.activeOffices.isEmpty {
                        Text("Подходящих ПВЗ пока нет")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.activeOffices) { office in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(office.srcOffice.addressName)
                                    .font(.headline)
                                Text(
                                    "До ПВЗ: \(Text(office.distanceToOffice.metersText).fontWeight(.bold)) | До соседнего ПВЗ \(Text(office.nearestOfficeDistance.metersText).fontWeight(.bold))"
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

            }
            .navigationTitle("WB Courier Profit")
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await viewModel.bookSelectedTasks() }
                } label: {
                    HStack {
                        if viewModel.isBooking {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(acceptButtonTitle)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.selectedTaskUIDs.isEmpty || viewModel.isBooking)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .background(.ultraThinMaterial)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportSearchResponseJSON()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .disabled(viewModel.lastSearchResponseData == nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Выйти") {
                        session.logout()
                    }
                }
            }
            .alert("Экспорт JSON", isPresented: Binding(
                get: { exportStatusMessage != nil },
                set: { newValue in
                    if !newValue { exportStatusMessage = nil }
                }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportStatusMessage ?? "")
            }
            .sheet(item: $shareFileItem) { item in
                ShareSheet(items: [item.url])
            }
        }
    }

    private var profitableTaskBatches: [(
        office: SourceOffice,
        tasks: [CourierTask],
        batchCostRub: Double,
        selectionGroup: Int,
        selectionDistance: Double
    )] {
        let groupedByOffice = Dictionary(grouping: viewModel.topTasks, by: { $0.srcOffice.id })

        return groupedByOffice.compactMap { _, tasks in
            guard let office = tasks.first?.srcOffice else { return nil }
            let sortedTasks = viewModel.sortTasksForDisplay(tasks)
            let batchCostRub = sortedTasks.reduce(0) { $0 + $1.preliminaryCostRub }
            return (
                office: office,
                tasks: sortedTasks,
                batchCostRub: batchCostRub,
                selectionGroup: sortedTasks.first.map(viewModel.displayPriorityGroup(for:)) ?? .max,
                selectionDistance: sortedTasks.first.map(viewModel.displayDistanceToSelection(for:)) ?? .infinity
            )
        }
        .sorted { lhs, rhs in
            if lhs.selectionGroup != rhs.selectionGroup {
                return lhs.selectionGroup < rhs.selectionGroup
            }
            if lhs.selectionDistance != rhs.selectionDistance {
                return lhs.selectionDistance < rhs.selectionDistance
            }
            if lhs.batchCostRub == rhs.batchCostRub {
                if lhs.tasks.count == rhs.tasks.count {
                    return lhs.office.addressName < rhs.office.addressName
                }
                return lhs.tasks.count > rhs.tasks.count
            }
            return lhs.batchCostRub > rhs.batchCostRub
        }
    }

    private var selectedTasks: [CourierTask] {
        viewModel.topTasks.filter { viewModel.selectedTaskUIDs.contains($0.uid) }
    }

    private var repeatedDestinationOfficeIDs: Set<Int> {
        Set(viewModel.repeatedDestinationOffices.map(\.id))
    }

    private var officeMapItems: [DashboardMapItem] {
        let profitableOfficeIDs = Set(viewModel.topTasks.map { $0.srcOffice.id })
        return viewModel.discoveredOffices.map { office in
            DashboardMapItem(
                id: "office-\(office.id)",
                kind: .office,
                title: office.srcOffice.addressName,
                taskCount: office.taskCount,
                isProfitable: profitableOfficeIDs.contains(office.id),
                coordinate: CLLocationCoordinate2D(
                    latitude: office.srcOffice.addressLat,
                    longitude: office.srcOffice.addressLong
                )
            )
        }
    }

    private var totalDiscoveredOrdersCount: Int {
        viewModel.discoveredOffices.reduce(0) { $0 + $1.taskCount }
    }

    private var mapItems: [DashboardMapItem] {
        officeMapItems
    }

    private func updateMapCamera() {
        guard !mapItems.isEmpty else {
            mapPosition = .automatic
            return
        }

        if mapItems.count == 1, let coordinate = mapItems.first?.coordinate {
            mapPosition = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    latitudinalMeters: 2500,
                    longitudinalMeters: 2500
                )
            )
            return
        }

        var rect = MKMapRect.null
        for item in mapItems {
            let point = MKMapPoint(item.coordinate)
            let itemRect = MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0))
            rect = rect.isNull ? itemRect : rect.union(itemRect)
        }

        let widthPadding = max(rect.size.width * 0.35, 1200)
        let heightPadding = max(rect.size.height * 0.35, 1200)
        mapPosition = .rect(rect.insetBy(dx: -widthPadding, dy: -heightPadding))
    }

    private var acceptButtonTitle: String {
        let count = selectedTasks.count
        guard count > 0 else { return "Принять выбранные" }

        let totalReward = selectedTasks.reduce(0) { $0 + $1.preliminaryCostRub }
        let totalPossibleBonus = selectedTasks.reduce(0) { $0 + $1.possibleBonusRub }
        return String(
            format: "Принять выбранные (%d заказов • %.2f руб + %.2f возможный бонус)",
            count,
            totalReward,
            totalPossibleBonus
        )
    }

    private func exportSearchResponseJSON() {
        guard let data = viewModel.lastSearchResponseData else {
            exportStatusMessage = "Нет данных для экспорта. Сначала обновите выгодные заказы."
            return
        }

        do {
            let url = try writeJSONToDocuments(data: data, prefix: "search-response")
            shareFileItem = ShareFileItem(url: url)
        } catch {
            exportStatusMessage = "Не удалось сохранить JSON: \(error.localizedDescription)"
        }
    }

    private func writeJSONToDocuments(data: Data, prefix: String) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "\(prefix)-\(formatter.string(from: Date())).json"
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let fileURL = documentsURL.appendingPathComponent(filename)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

private struct DashboardMapItem: Identifiable, Hashable {
    enum Kind: Hashable {
        case office
        case task

        var systemImage: String {
            switch self {
            case .office:
                return "shippingbox.circle.fill"
            case .task:
                return "mappin.circle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .office:
                return .blue
            case .task:
                return .red
            }
        }
    }

    let id: String
    let kind: Kind
    let title: String
    let taskCount: Int
    let isProfitable: Bool
    let coordinate: CLLocationCoordinate2D

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: DashboardMapItem, rhs: DashboardMapItem) -> Bool {
        lhs.id == rhs.id
    }
}
