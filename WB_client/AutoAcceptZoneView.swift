import MapKit
import SwiftUI

struct AutoAcceptZoneView: View {
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var isFavoriteZoneFieldFocused: Bool
    @StateObject private var locationProvider: LocationProvider
    @StateObject private var viewModel: AutoAcceptZoneViewModel
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var selectedOfficeID: String?

    init(networkManager: NetworkManager) {
        let sharedLocationProvider = LocationProvider()
        _locationProvider = StateObject(wrappedValue: sharedLocationProvider)
        _viewModel = StateObject(
            wrappedValue: AutoAcceptZoneViewModel(
                networkManager: networkManager,
                locationProvider: sharedLocationProvider,
                favoriteZonesStore: FavoriteZonesStore()
            )
        )
    }

    var body: some View {
        NavigationStack {
            List {
                zoneSection
                favoriteZonesSection
                filtersSection
                actionSection
                candidatesSection
                statusSection
                bookingResultsSection
                officesSection
            }
            .navigationTitle("Зона и автопринятие")
            .onAppear {
                locationProvider.requestLocation()
                viewModel.setScreenVisible(true)
                viewModel.setAppActive(scenePhase == .active)
                updateMapCamera()
            }
            .onDisappear {
                isFavoriteZoneFieldFocused = false
                viewModel.setScreenVisible(false)
            }
            .onChange(of: scenePhase) { _, newValue in
                viewModel.setAppActive(newValue == .active)
            }
            .onChange(of: mapCameraChangeToken) { _, _ in
                updateMapCamera()
            }
            .onChange(of: currentLocationToken) { _, _ in
                guard viewModel.zone.points.isEmpty, officeMapItems.isEmpty, taskMapItems.isEmpty else {
                    return
                }
                updateMapCamera()
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        isFavoriteZoneFieldFocused = false
                    }
                }
            }
        }
    }

    private var zoneSection: some View {
        Section("Зона ПВЗ") {
            VStack(alignment: .leading, spacing: 12) {
                zoneMapView
                zoneCountersView
                Text("Тап по карте добавляет вершину. После замыкания контура автопринятие будет искать ПВЗ внутри выбранной зоны.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                zoneButtonsView
            }
            .padding(.vertical, 4)
        }
    }

    private var filtersSection: some View {
        Section("Фильтры и лимиты") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Макс. до адреса, м") {
                        TextField("1000", value: $viewModel.settings.maxDistanceToClient, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 120)
                    }
                    Slider(value: $viewModel.settings.maxDistanceToClient, in: 100 ... 5000, step: 50)
                }

                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Макс. вес, г") {
                        TextField("11000", value: $viewModel.settings.maxWeightGrams, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 120)
                    }
                    Slider(value: $viewModel.settings.maxWeightGrams, in: 1000 ... 30000, step: 250)
                }

                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Мин. награда, ₽") {
                        TextField("90", value: $viewModel.settings.minRewardRub, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 120)
                    }
                    Slider(value: $viewModel.settings.minRewardRub, in: 50 ... 500, step: 5)
                }

                LabeledContent("Добрать заказов") {
                    Stepper(value: $viewModel.settings.targetOrdersCount, in: 1 ... 50) {
                        Text("\(viewModel.settings.targetOrdersCount)")
                    }
                    .frame(width: 160)
                }

                LabeledContent("Интервал проверки, сек") {
                    Stepper(value: $viewModel.settings.pollingIntervalSeconds, in: 5 ... 60, step: 1) {
                        Text("\(Int(viewModel.settings.pollingIntervalSeconds))")
                    }
                    .frame(width: 160)
                }
            }
        }
    }

    private var favoriteZonesSection: some View {
        Section("Избранные зоны") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField("Название зоны", text: $viewModel.favoriteZoneName)
                        .textFieldStyle(.roundedBorder)
                        .focused($isFavoriteZoneFieldFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            isFavoriteZoneFieldFocused = false
                        }

                    Button("Сохранить") {
                        isFavoriteZoneFieldFocused = false
                        viewModel.saveCurrentZoneToFavorites()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!viewModel.zone.isValidPolygon)
                }

                if viewModel.favoriteZones.isEmpty {
                    Text("Сохраненных зон пока нет.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.favoriteZones) { favoriteZone in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(favoriteZone.name)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Text("\(favoriteZone.pointsCount) точек • сохранено \(favoriteZone.createdAt.formatted(date: .numeric, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button("Применить") {
                                viewModel.applyFavoriteZone(favoriteZone)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                if let index = viewModel.favoriteZones.firstIndex(where: { $0.id == favoriteZone.id }) {
                                    viewModel.deleteFavoriteZones(at: IndexSet(integer: index))
                                }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    private var actionSection: some View {
        Section {
            HStack(spacing: 12) {
                Button("Обновить кандидатов") {
                    Task { await viewModel.refreshCandidates() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isLoading || !viewModel.zone.isValidPolygon)

                if viewModel.settings.isEnabled {
                    Button("Остановить автопринятие") {
                        viewModel.toggleAutoAccept()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .disabled(!viewModel.zone.isValidPolygon)
                } else {
                    Button("Запустить автопринятие") {
                        viewModel.toggleAutoAccept()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(!viewModel.zone.isValidPolygon)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var candidatesSection: some View {
        Section("Подходящие заказы") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    if viewModel.isLoading || viewModel.isBooking {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Text(candidateSectionSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.candidateTasks.isEmpty {
                    Text(emptyCandidatesMessage)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(groupedCandidateTasks, id: \.office.id) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(group.office.addressName) • \(group.tasks.count) шт.")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)

                            ForEach(group.tasks) { task in
                                AutoAcceptTaskRow(task: task)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Button("Принять все") {
                        Task { await viewModel.acceptAllCandidates() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isBooking || viewModel.candidateTasks.isEmpty)
                    .padding(.top, 4)
                }
            }
        }
    }

    private var statusSection: some View {
        Section("Статус") {
            Text(viewModel.statusMessage)
                .font(.footnote)

            if let lastRefreshDate = viewModel.lastRefreshDate {
                Text("Последнее обновление: \(lastRefreshDate.formatted(date: .omitted, time: .standard))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var bookingResultsSection: some View {
        if !viewModel.bookingResults.isEmpty {
            Section("Результаты автопринятия") {
                Text("Сумма заказов: \(totalBookedCostRub, specifier: "%.2f") ₽")
                    .font(.subheadline)
                    .fontWeight(.semibold)

                ForEach(viewModel.bookingResults) { result in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: result.isSuccess ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(result.isSuccess ? .green : .red)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.routeText)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text("Вес: \(result.weightKg, specifier: "%.2f") кг • Стоимость: \(result.costRub, specifier: "%.2f") ₽")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(result.message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var officesSection: some View {
        Section("ПВЗ в зоне") {
            if viewModel.activeOffices.isEmpty {
                Text("После замыкания зоны и обновления здесь появятся ПВЗ.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.activeOffices) { office in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(office.srcOffice.addressName)
                            .font(.headline)
                        Text("\(office.taskCount) заказов • до центра поиска \(office.distanceToOffice.metersText)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var zoneMapView: some View {
        MapReader { proxy in
            Map(position: $mapPosition) {
                if !isMapSimplifiedForAutoAccept {
                    UserAnnotation()
                }

                if viewModel.zone.isValidPolygon {
                    MapPolygon(coordinates: viewModel.zone.coordinates)
                        .foregroundStyle(.blue.opacity(0.18))

                    MapPolyline(coordinates: closedZoneCoordinates)
                        .stroke(.blue, lineWidth: 3)
                } else if viewModel.zone.points.count >= 2 {
                    MapPolyline(coordinates: viewModel.zone.coordinates)
                        .stroke(.blue, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                }

                if !isMapSimplifiedForAutoAccept {
                    ForEach(Array(viewModel.zone.points.enumerated()), id: \.element.id) { index, point in
                        Annotation("Точка \(index + 1)", coordinate: point.coordinate) {
                            ZStack {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 28, height: 28)
                                Circle()
                                    .stroke(.blue, lineWidth: 2)
                                    .frame(width: 28, height: 28)
                                Text("\(index + 1)")
                                    .font(.caption2)
                                    .fontWeight(.bold)
                            }
                        }
                    }
                }

                ForEach(officeMapItems) { item in
                    let isSelected = selectedOfficeID == item.id

                    ForEach(polylinesForOffice(item.id)) { route in
                        MapPolyline(coordinates: route.coordinates)
                            .stroke(
                                .orange,
                                style: StrokeStyle(lineWidth: 2.5, dash: [7, 5])
                            )
                    }

                    if isMapSimplifiedForAutoAccept {
                        Annotation(item.title, coordinate: item.coordinate) {
                            Image(systemName: "shippingbox.circle.fill")
                                .font(.title2)
                                .foregroundStyle(isSelected ? .orange : .blue)
                                .padding(4)
                                .background(.ultraThinMaterial, in: Circle())
                                .onTapGesture {
                                    toggleOfficeSelection(item.id)
                                }
                        }
                    } else {
                        Annotation(item.title, coordinate: item.coordinate) {
                            OfficeCountAnnotationView(title: item.title, taskCount: item.taskCount)
                                .overlay {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(.orange, lineWidth: 2)
                                    }
                                }
                                .onTapGesture {
                                    toggleOfficeSelection(item.id)
                                }
                        }
                    }
                }

                if !isMapSimplifiedForAutoAccept {
                    ForEach(taskMapItems) { item in
                        Marker(item.title, systemImage: "mappin.circle.fill", coordinate: item.coordinate)
                            .tint(.red)
                    }
                }
            }
            .simultaneousGesture(mapTapGesture(proxy: proxy))
            .frame(height: 360)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var zoneCountersView: some View {
        HStack(spacing: 12) {
            Label("\(viewModel.activeOffices.count) ПВЗ", systemImage: "shippingbox.circle.fill")
                .foregroundStyle(.blue)
            Label("\(viewModel.candidateTasks.count) кандидатов", systemImage: "mappin.circle.fill")
                .foregroundStyle(.red)
            Label("\(viewModel.acceptedOrdersCount) занято", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
        .font(.caption)
    }

    private var zoneButtonsView: some View {
        HStack(spacing: 10) {
            Button("Замкнуть контур") {
                viewModel.closeZone()
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.zone.points.count < 3 || viewModel.zone.isClosed)

            Button("Очистить") {
                viewModel.clearZone()
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.zone.points.isEmpty)
        }
    }

    private var officeMapItems: [AutoAcceptOfficeMapItem] {
        viewModel.activeOffices.map { office in
            AutoAcceptOfficeMapItem(
                id: "office-\(office.id)",
                sourceOfficeID: office.id,
                title: office.srcOffice.addressName,
                taskCount: office.taskCount,
                coordinate: CLLocationCoordinate2D(
                    latitude: office.srcOffice.addressLat,
                    longitude: office.srcOffice.addressLong
                )
            )
        }
    }

    private var taskMapItems: [AutoAcceptTaskMapItem] {
        viewModel.candidateTasks.compactMap { task in
            guard let latitude = task.deliveryLatitude, let longitude = task.deliveryLongitude else {
                return nil
            }

            let title = task.deliveryAddress.flatMap { $0.isEmpty ? nil : $0 }
                ?? "Заказ \(task.uid.prefix(8))"

            return AutoAcceptTaskMapItem(
                id: "task-\(task.uid)",
                sourceOfficeID: task.srcOffice.id,
                title: title,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            )
        }
    }

    private var groupedCandidateTasks: [(office: SourceOffice, tasks: [CourierTask])] {
        let groupedByOffice = Dictionary(grouping: viewModel.candidateTasks, by: { $0.srcOffice.id })

        return groupedByOffice.compactMap { _, tasks in
            guard let office = tasks.first?.srcOffice else { return nil }
            return (office: office, tasks: tasks)
        }
        .sorted { lhs, rhs in
            lhs.office.addressName < rhs.office.addressName
        }
    }

    private var candidateSectionSubtitle: String {
        if viewModel.settings.isEnabled {
            return "Автопринятие активно: список обновляется каждые \(Int(viewModel.settings.pollingIntervalSeconds)) сек и меняется по мере проверки зоны."
        }

        if viewModel.isLoading {
            return "Идет загрузка кандидатов из выделенной зоны."
        }

        return "Список показывает подходящие заказы по текущей зоне и фильтрам."
    }

    private var emptyCandidatesMessage: String {
        if viewModel.isLoading || viewModel.isBooking {
            return "Загружаю подходящие заказы..."
        }

        if viewModel.settings.isEnabled {
            return "Подходящих заказов пока нет. Автопринятие продолжит проверку по таймеру."
        }

        return "Кандидатов пока нет. Нажмите «Обновить кандидатов», чтобы загрузить список."
    }

    private var closedZoneCoordinates: [CLLocationCoordinate2D] {
        guard
            let first = viewModel.zone.coordinates.first,
            viewModel.zone.isValidPolygon
        else {
            return viewModel.zone.coordinates
        }

        return viewModel.zone.coordinates + [first]
    }

    private var mapCameraChangeToken: String {
        let officeIDs = officeMapItems.map(\.id).joined(separator: ",")
        return "\(officeIDs)|\(viewModel.zone.isClosed)"
    }

    private var currentLocationToken: String {
        guard let coordinate = locationProvider.currentLocation?.coordinate else {
            return "no-location"
        }

        return "\(coordinate.latitude),\(coordinate.longitude)"
    }

    private var isMapSimplifiedForAutoAccept: Bool {
        viewModel.settings.isEnabled
    }

    private func updateMapCamera() {
        let coordinates = officeMapItems.map(\.coordinate) + taskMapItems.map(\.coordinate) + viewModel.zone.coordinates

        guard !coordinates.isEmpty else {
            if let location = locationProvider.currentLocation ?? locationProvider.lastKnownLocation {
                mapPosition = .region(
                    MKCoordinateRegion(
                        center: location.coordinate,
                        latitudinalMeters: 2500,
                        longitudinalMeters: 2500
                    )
                )
            } else {
                mapPosition = .userLocation(followsHeading: false, fallback: .automatic)
            }
            return
        }

        if coordinates.count == 1, let coordinate = coordinates.first {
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
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            let itemRect = MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0))
            rect = rect.isNull ? itemRect : rect.union(itemRect)
        }

        let widthPadding = max(rect.size.width * 0.35, 1200)
        let heightPadding = max(rect.size.height * 0.35, 1200)
        mapPosition = .rect(rect.insetBy(dx: -widthPadding, dy: -heightPadding))
    }

    private func mapTapGesture(proxy: MapProxy) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                selectedOfficeID = nil
                guard !isMapSimplifiedForAutoAccept else { return }
                guard !viewModel.zone.isClosed else { return }
                guard let coordinate = proxy.convert(value.location, from: .local) else {
                    return
                }
                viewModel.addZonePoint(coordinate)
            }
    }

    private func toggleOfficeSelection(_ officeID: String) {
        if selectedOfficeID == officeID {
            selectedOfficeID = nil
        } else {
            selectedOfficeID = officeID
        }
    }

    private func polylinesForOffice(_ officeID: String) -> [OfficeRoutePolyline] {
        guard selectedOfficeID == officeID else { return [] }
        guard let officeItem = officeMapItems.first(where: { $0.id == officeID }) else { return [] }
        let selectedSourceOfficeID = officeItem.sourceOfficeID

        return taskMapItems
            .filter { $0.sourceOfficeID == selectedSourceOfficeID }
            .map { task in
                OfficeRoutePolyline(
                    id: "\(officeID)-\(task.id)",
                    coordinates: [officeItem.coordinate, task.coordinate]
                )
            }
    }

    private var totalBookedCostRub: Double {
        viewModel.bookingResults
            .filter(\.isSuccess)
            .reduce(0) { $0 + $1.costRub }
    }
}

private struct AutoAcceptOfficeMapItem: Identifiable {
    let id: String
    let sourceOfficeID: Int
    let title: String
    let taskCount: Int
    let coordinate: CLLocationCoordinate2D
}

private struct AutoAcceptTaskMapItem: Identifiable {
    let id: String
    let sourceOfficeID: Int
    let title: String
    let coordinate: CLLocationCoordinate2D
}

private struct OfficeRoutePolyline: Identifiable {
    let id: String
    let coordinates: [CLLocationCoordinate2D]
}

private struct AutoAcceptTaskRow: View {
    let task: CourierTask

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(task.deliveryAddress ?? "Заказ \(task.uid.prefix(8))")
                .font(.subheadline)
                .fontWeight(.medium)

            Text(
                "До адреса \(task.distanceToClient.metersText) • \(task.weightKg, specifier: "%.2f") кг • \(task.preliminaryCostRub, specifier: "%.2f") ₽"
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            if let etaText = task.etaText {
                Text("ETA: \(etaText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
