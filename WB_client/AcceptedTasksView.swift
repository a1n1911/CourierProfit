import Combine
import CoreImage.CIFilterBuiltins
import MapKit
import SwiftUI
import UIKit

@MainActor
final class AcceptedTasksViewModel: ObservableObject {
    @Published var tasks: [AcceptedTaskResponse] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastAcceptedTasksResponseData: Data?

    private let networkManager: NetworkManager

    init(networkManager: NetworkManager) {
        self.networkManager = networkManager
    }

    func refresh() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            tasks = try await networkManager.getAcceptedTasks()
            lastAcceptedTasksResponseData = networkManager.latestResponseData(for: "/api/v1/delivery/tasks-get-by-assignee")
        } catch {
            tasks = []
            errorMessage = error.localizedDescription
            lastAcceptedTasksResponseData = nil
        }
    }
}

struct AcceptedTasksView: View {
    private struct ShareFileItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    @StateObject private var viewModel: AcceptedTasksViewModel
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var exportStatusMessage: String?
    @State private var shareFileItem: ShareFileItem?

    init(networkManager: NetworkManager) {
        _viewModel = StateObject(wrappedValue: AcceptedTasksViewModel(networkManager: networkManager))
    }

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.tasks.isEmpty {
                    ProgressView("Загружаю принятые заказы...")
                } else if let errorMessage = viewModel.errorMessage {
                    ContentUnavailableView(
                        "Не удалось загрузить",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                } else if viewModel.tasks.isEmpty {
                    ContentUnavailableView(
                        "Принятых заказов нет",
                        systemImage: "tray"
                    )
                } else {
                    List {
                        if !mapItems.isEmpty {
                            Section("Карта маршрутов") {
                                VStack(alignment: .leading, spacing: 12) {
                                    Map(position: $mapPosition) {
                                        UserAnnotation()

                                        ForEach(routePolylines) { route in
                                            MapPolyline(coordinates: route.coordinates)
                                                .stroke(
                                                    .orange,
                                                    style: StrokeStyle(lineWidth: 2.5, dash: [7, 5])
                                                )
                                        }

                                        ForEach(mapItems) { item in
                                            Marker(
                                                item.title,
                                                systemImage: item.kind.systemImage,
                                                coordinate: item.coordinate
                                            )
                                            .tint(item.kind.tint)
                                        }
                                    }
                                    .frame(height: 280)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                                    HStack(spacing: 12) {
                                        Label("\(officeMapItems.count) ПВЗ", systemImage: AcceptedTaskMapItem.Kind.office.systemImage)
                                            .foregroundStyle(AcceptedTaskMapItem.Kind.office.tint)
                                        Label("\(deliveryMapItems.count) доставок", systemImage: AcceptedTaskMapItem.Kind.delivery.systemImage)
                                            .foregroundStyle(AcceptedTaskMapItem.Kind.delivery.tint)
                                    }
                                    .font(.caption)

                                    Text("На карте показываются точки ПВЗ и адреса доставок для всех принятых заказов, где есть координаты.")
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

                        Section("Список заказов") {
                            ForEach(viewModel.tasks) { task in
                                VStack(alignment: .leading, spacing: 10) {
                                    AcceptedTaskRowView(task: task)
                                    AcceptedTaskQuickActionsView(task: task)
                                    NavigationLink {
                                        AcceptedTaskDetailsView(task: task)
                                    } label: {
                                        Label("Подробнее", systemImage: "chevron.right")
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Принятые заказы")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exportAcceptedTasksResponse()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .disabled(viewModel.lastAcceptedTasksResponseData == nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await viewModel.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(viewModel.isLoading)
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
            .task {
                guard viewModel.tasks.isEmpty else { return }
                await viewModel.refresh()
            }
            .refreshable {
                await viewModel.refresh()
            }
        }
    }

    private var officeMapItems: [AcceptedTaskMapItem] {
        let uniqueOffices = Dictionary(grouping: viewModel.tasks, by: { $0.srcOffice.id }).compactMap(\.value.first)

        return uniqueOffices.map { task in
            AcceptedTaskMapItem(
                id: "office-\(task.srcOffice.id)",
                kind: .office,
                sourceOfficeID: task.srcOffice.id,
                title: task.srcOffice.addressName,
                queueOrder: nil,
                coordinate: CLLocationCoordinate2D(
                    latitude: task.srcOffice.addressLat,
                    longitude: task.srcOffice.addressLong
                )
            )
        }
    }

    private var deliveryMapItems: [AcceptedTaskMapItem] {
        viewModel.tasks.flatMap { task -> [AcceptedTaskMapItem] in
            let suggestedOrder = suggestedDeliveryOrder(for: task)
            return task.deliveries.compactMap { delivery -> AcceptedTaskMapItem? in
                guard let latitude = delivery.addressLat, let longitude = delivery.addressLong else {
                    return nil
                }

                let addressTitle = delivery.addressName.isEmpty ? "Заказ #\(task.code)" : delivery.addressName
                let queueTitle: String
                if let order = suggestedOrder[delivery.uid] {
                    queueTitle = "\(order). \(addressTitle)"
                } else {
                    queueTitle = addressTitle
                }

                return AcceptedTaskMapItem(
                    id: "delivery-\(task.uid)-\(delivery.uid)",
                    kind: .delivery,
                    sourceOfficeID: task.srcOffice.id,
                    title: queueTitle,
                    queueOrder: suggestedOrder[delivery.uid],
                    coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                )
            }
        }
    }

    private var mapItems: [AcceptedTaskMapItem] {
        officeMapItems + deliveryMapItems
    }

    private var routePolylines: [AcceptedTaskRoutePolyline] {
        let officeByID = Dictionary(uniqueKeysWithValues: officeMapItems.map { ($0.sourceOfficeID, $0.coordinate) })

        return deliveryMapItems.compactMap { delivery in
            guard let sourceOfficeID = delivery.sourceOfficeID,
                  let officeCoordinate = officeByID[sourceOfficeID]
            else {
                return nil
            }

            return AcceptedTaskRoutePolyline(
                id: "route-\(sourceOfficeID)-\(delivery.id)",
                coordinates: [officeCoordinate, delivery.coordinate]
            )
        }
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

    private func exportAcceptedTasksResponse() {
        guard let data = viewModel.lastAcceptedTasksResponseData else {
            exportStatusMessage = "Нет данных для экспорта. Сначала обновите список заказов."
            return
        }

        do {
            let url = try writeJSONToDocuments(data: data, prefix: "accepted-tasks-response")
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

    private func suggestedDeliveryOrder(for task: AcceptedTaskResponse) -> [String: Int] {
        struct RoutePoint {
            let uid: String
            let coordinate: CLLocationCoordinate2D
        }

        var unvisited: [RoutePoint] = task.deliveries.compactMap { delivery in
            guard let lat = delivery.addressLat, let lon = delivery.addressLong else { return nil }
            return RoutePoint(uid: delivery.uid, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }

        guard !unvisited.isEmpty else { return [:] }

        var current = CLLocationCoordinate2D(
            latitude: task.srcOffice.addressLat,
            longitude: task.srcOffice.addressLong
        )
        var order: [String: Int] = [:]
        var rank = 1

        while !unvisited.isEmpty {
            let currentLocation = CLLocation(latitude: current.latitude, longitude: current.longitude)
            let nearestIndex = unvisited.enumerated().min { lhs, rhs in
                let lhsDistance = CLLocation(latitude: lhs.element.coordinate.latitude, longitude: lhs.element.coordinate.longitude)
                    .distance(from: currentLocation)
                let rhsDistance = CLLocation(latitude: rhs.element.coordinate.latitude, longitude: rhs.element.coordinate.longitude)
                    .distance(from: currentLocation)
                return lhsDistance < rhsDistance
            }!.offset

            let nextPoint = unvisited.remove(at: nearestIndex)
            order[nextPoint.uid] = rank
            rank += 1
            current = nextPoint.coordinate
        }

        return order
    }
}

private struct AcceptedTaskMapItem: Identifiable, Hashable {
    enum Kind: Hashable {
        case office
        case delivery

        var systemImage: String {
            switch self {
            case .office:
                return "shippingbox.circle.fill"
            case .delivery:
                return "mappin.circle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .office:
                return .blue
            case .delivery:
                return .red
            }
        }
    }

    let id: String
    let kind: Kind
    let sourceOfficeID: Int?
    let title: String
    let queueOrder: Int?
    let coordinate: CLLocationCoordinate2D

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: AcceptedTaskMapItem, rhs: AcceptedTaskMapItem) -> Bool {
        lhs.id == rhs.id
    }
}

private struct AcceptedTaskRoutePolyline: Identifiable {
    let id: String
    let coordinates: [CLLocationCoordinate2D]
}

private struct AcceptedTaskRowView: View {
    let task: AcceptedTaskResponse

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("#\(task.code)")
                    .font(.headline)
                Spacer()
                Text("ID: \(task.id)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let foreignLabel = task.foreignStatusLabel {
                        StatusPill(text: foreignLabel, tint: .orange)
                    }
                    if task.hasAtDoorDelivery {
                        StatusPill(text: "К двери", tint: .purple)
                    }
                    if task.hasDeliveryComment {
                        StatusPill(text: "Есть комментарий", tint: .teal)
                    }
                }
            }

            Text(task.srcOffice.addressName)
                .font(.subheadline)

            if let addressName = task.deliveries.first?.addressName, !addressName.isEmpty {
                Text("Адрес доставки: \(addressName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Text("Доставок: \(task.deliveriesCount)")
                Text("Позиций: \(task.positionsCount)")
                if let distance = task.distance {
                    Text("Дистанция: \(Text(distance.metersText).fontWeight(.bold))")
                }
                if let cost = task.preliminaryCostRub {
                    Text("Награда: \(cost, specifier: "%.2f") ₽")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let remainSeconds = task.remainSeconds {
                let remainMinutes = max(0, Int(ceil(Double(remainSeconds) / 60.0)))
                Text("Осталось: \(remainMinutes) минут")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let expireDT = task.expireDT {
                Text("Актуально до: \(expireDT)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AcceptedTaskQuickActionsView: View {
    @Environment(\.openURL) private var openURL
    let task: AcceptedTaskResponse
    @State private var isShowingBarcodes = false

    var body: some View {
        HStack(spacing: 8) {
            if let delivery = task.deliveries.first,
               let destination = YandexMapsDestination.make(
                   address: delivery.addressName,
                   latitude: delivery.addressLat,
                   longitude: delivery.addressLong
               )
            {
                quickActionButton(title: "Заказ", systemImage: "map", destination: destination)
            }

            if let destination = YandexMapsDestination.make(
                address: task.srcOffice.addressName,
                latitude: task.srcOffice.addressLat,
                longitude: task.srcOffice.addressLong
            ) {
                quickActionButton(title: "ПВЗ", systemImage: "shippingbox", destination: destination)
            }

            if !task.barcodes.isEmpty {
                Button {
                    isShowingBarcodes = true
                } label: {
                    Label("QR-коды", systemImage: "qrcode")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .font(.caption)
        .sheet(isPresented: $isShowingBarcodes) {
            NavigationStack {
                AcceptedTaskBarcodesView(taskCode: task.code, barcodes: task.barcodes)
            }
        }
    }

    private func quickActionButton(title: String, systemImage: String, destination: YandexMapsDestination) -> some View {
        Button {
            openURL(destination.appURL) { accepted in
                if !accepted {
                    openURL(destination.webURL)
                }
            }
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

private struct StatusPill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint)
    }
}

private struct AcceptedTaskDetailsView: View {
    @Environment(\.openURL) private var openURL
    let task: AcceptedTaskResponse

    var body: some View {
        List {
            Section("Заказ") {
                detailRow("Код", "#\(task.code)")
                detailRow("ID", String(task.id))
                if let foreignStatus = task.foreignTaskStatus, !foreignStatus.isEmpty {
                    detailRow("Внешний статус", foreignStatus)
                }
            }

            Section("Время") {
                if let expireDT = task.expireDT {
                    detailRow("Истекает", expireDT)
                }
                if let remainSeconds = task.remainSeconds {
                    let remainMinutes = max(0, Int(ceil(Double(remainSeconds) / 60.0)))
                    detailRow("Осталось:", "\(remainMinutes) минут")
                }
            }

            Section("Маршрут") {
                detailRow("ПВЗ", task.srcOffice.addressName)
                yandexMapsButton(
                    title: "Открыть ПВЗ в Яндекс Картах",
                    address: task.srcOffice.addressName,
                    latitude: task.srcOffice.addressLat,
                    longitude: task.srcOffice.addressLong
                )
                detailRow("Доставок", String(task.deliveriesCount))
                detailRow("Позиций", String(task.positionsCount))
                if let distance = task.distance {
                    boldValueDetailRow("Дистанция", "\(Int(distance)) м")
                }
            }

            Section("Экономика и груз") {
                if let cost = task.preliminaryCostRub {
                    detailRow("Награда", String(format: "%.2f ₽", cost))
                }
                boldValueDetailRow("Товары (сумма)", String(format: "%.2f ₽", task.positionsTotalCostRub))
                if let weight = task.weightDelivery {
                    boldValueDetailRow("Вес", String(format: "%.2f кг", weight / 1000.0))
                }
                if let paymentStatus = task.paymentStatusLabel {
                    detailRow("Оплата", paymentStatus.replacingOccurrences(of: "Оплата: ", with: ""))
                }
            }

            if !task.deliveries.isEmpty {
                Section("Доставки") {
                    ForEach(Array(task.deliveries.enumerated()), id: \.offset) { index, delivery in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Доставка \(index + 1)")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            detailRow("Адрес", delivery.addressName)
                            yandexMapsButton(
                                title: "Открыть заказ в Яндекс Картах",
                                address: delivery.addressName,
                                latitude: delivery.addressLat,
                                longitude: delivery.addressLong
                            )
                            if let customerName = delivery.customerName, !customerName.isEmpty {
                                detailRow("Клиент", customerName)
                            }
                            if let phoneURL = delivery.primaryPhoneCallURL,
                               let displayPhone = delivery.primaryPhoneDisplayNumber
                            {
                                HStack {
                                    Text("Телефон")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Link(destination: phoneURL) {
                                        Label(displayPhone, systemImage: "phone.fill")
                                            .labelStyle(.titleAndIcon)
                                    }
                                }
                                .font(.caption)
                            }
                            if let paymentStatus = delivery.visiblePaymentStatus {
                                detailRow("Оплата", paymentStatus)
                            }
                            if let atTheDoor = delivery.atTheDoor {
                                detailRow("Доставка", atTheDoor ? "До двери" : "До точки")
                            }
                            if let hourFrom = delivery.hourFrom, let hourTo = delivery.hourTo {
                                detailRow("Окно", "\(hourFrom):00 - \(hourTo):00")
                            }
                            if let comment = delivery.nonEmptyComment {
                                detailRow("Комментарий", comment)
                            }
                            if let queueOrder = suggestedDeliveryOrder(for: task)[delivery.uid] {
                                boldValueDetailRow("Очередь доставки", "\(queueOrder)")
                            }
                            let positionsCount = delivery.positions.count
                            detailRow("Позиций", "\(positionsCount)")
                            if positionsCount > 0 {
                                detailRow("Сумма товаров", String(format: "%.2f ₽", delivery.positionsTotalCostRub))
                                Divider()
                                ForEach(Array(delivery.positions.enumerated()), id: \.offset) { positionIndex, position in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(positionIndex + 1). \(position.title)")
                                            .font(.caption)
                                            .fontWeight(.medium)
                                        if let price = position.price {
                                            Text("Цена: \(price, specifier: "%.2f") ₽")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("#\(task.code)")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func detailRow(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder
    private func boldValueDetailRow(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value)
                .fontWeight(.bold)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder
    private func yandexMapsButton(title: String, address: String, latitude: Double?, longitude: Double?) -> some View {
        if let destination = YandexMapsDestination.make(address: address, latitude: latitude, longitude: longitude) {
            Button {
                openURL(destination.appURL) { accepted in
                    if !accepted {
                        openURL(destination.webURL)
                    }
                }
            } label: {
                Label(title, systemImage: "map")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
        }
    }

    private func suggestedDeliveryOrder(for task: AcceptedTaskResponse) -> [String: Int] {
        struct RoutePoint {
            let uid: String
            let coordinate: CLLocationCoordinate2D
        }

        var unvisited: [RoutePoint] = task.deliveries.compactMap { delivery in
            guard let lat = delivery.addressLat, let lon = delivery.addressLong else { return nil }
            return RoutePoint(uid: delivery.uid, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }

        guard !unvisited.isEmpty else { return [:] }

        var current = CLLocationCoordinate2D(
            latitude: task.srcOffice.addressLat,
            longitude: task.srcOffice.addressLong
        )
        var order: [String: Int] = [:]
        var rank = 1

        while !unvisited.isEmpty {
            let currentLocation = CLLocation(latitude: current.latitude, longitude: current.longitude)
            let nearestIndex = unvisited.enumerated().min { lhs, rhs in
                let lhsDistance = CLLocation(latitude: lhs.element.coordinate.latitude, longitude: lhs.element.coordinate.longitude)
                    .distance(from: currentLocation)
                let rhsDistance = CLLocation(latitude: rhs.element.coordinate.latitude, longitude: rhs.element.coordinate.longitude)
                    .distance(from: currentLocation)
                return lhsDistance < rhsDistance
            }!.offset

            let nextPoint = unvisited.remove(at: nearestIndex)
            order[nextPoint.uid] = rank
            rank += 1
            current = nextPoint.coordinate
        }

        return order
    }
}

private struct AcceptedTaskBarcodesView: View {
    @Environment(\.dismiss) private var dismiss
    let taskCode: String
    let barcodes: [String]

    var body: some View {
        List {
            ForEach(Array(barcodes.enumerated()), id: \.offset) { index, barcode in
                VStack(alignment: .leading, spacing: 8) {
                    Text("Код \(index + 1)")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    BarcodeQRCodeView(value: barcode)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("QR #\(taskCode)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Готово") {
                    dismiss()
                }
            }
        }
    }
}

private struct BarcodeQRCodeView: View {
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image = generateQRCode(from: value) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Text("Barcode: \(value)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 2)
    }

    private func generateQRCode(from value: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else {
            return nil
        }

        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) else {
            return nil
        }

        return UIImage(cgImage: cgImage)
    }
}

private struct YandexMapsDestination {
    let appURL: URL
    let webURL: URL

    static func make(address: String, latitude: Double?, longitude: Double?) -> YandexMapsDestination? {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let encodedAddress = trimmedAddress.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

        if let latitude, let longitude {
            let coordinate = "\(longitude),\(latitude)"
            let appURLString = "yandexmaps://maps.yandex.ru/?pt=\(coordinate)&z=16"
            let webURLString = "https://yandex.ru/maps/?pt=\(coordinate)&z=16"

            guard let appURL = URL(string: appURLString),
                  let webURL = URL(string: webURLString)
            else {
                return nil
            }

            return YandexMapsDestination(appURL: appURL, webURL: webURL)
        }

        guard !encodedAddress.isEmpty,
              let appURL = URL(string: "yandexmaps://maps.yandex.ru/?text=\(encodedAddress)"),
              let webURL = URL(string: "https://yandex.ru/maps/?text=\(encodedAddress)")
        else {
            return nil
        }

        return YandexMapsDestination(appURL: appURL, webURL: webURL)
    }
}
