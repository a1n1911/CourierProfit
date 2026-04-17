import Combine
import CoreLocation
import Foundation

@MainActor
final class CourierDashboardViewModel: ObservableObject {
    struct BookingResult: Identifiable {
        let id = UUID()
        let taskUID: String
        let isSuccess: Bool
        let message: String
    }

    struct RepeatedDestinationOffice: Identifiable {
        let id: Int
        let officeName: String
        let totalQty: Int
        let destinationLabel: String
        let tasksCount: Int
    }

    @Published var activeOffices: [Office] = []
    @Published var discoveredOffices: [Office] = []
    @Published var topTasks: [CourierTask] = []
    @Published var selectedTaskUIDs: Set<String> = []
    @Published var bookingResults: [BookingResult] = []
    @Published var repeatedDestinationOffices: [RepeatedDestinationOffice] = []
    @Published var isLoading = false
    @Published var isBooking = false
    @Published var statusMessage: String?
    @Published var lastSearchResponseData: Data?
    @Published var filters: TaskFilters
    @Published var autoAcceptSettings: SearchAutoAcceptSettings

    private let networkManager: NetworkManager
    private let taskService: CourierTaskService
    private let searchPreferencesStore: SearchPreferencesStore
    private var cancellables = Set<AnyCancellable>()

    init(
        networkManager: NetworkManager,
        locationProvider: LocationProvider,
        searchPreferencesStore: SearchPreferencesStore? = nil
    ) {
        let searchPreferencesStore = searchPreferencesStore ?? SearchPreferencesStore()
        let savedState = searchPreferencesStore.load()
        self.networkManager = networkManager
        self.searchPreferencesStore = searchPreferencesStore
        filters = savedState.filters
        autoAcceptSettings = savedState.autoAcceptSettings
        taskService = CourierTaskService(networkManager: networkManager, locationProvider: locationProvider)
        bindPersistence()
    }

    convenience init(
        networkManager: NetworkManager,
        searchPreferencesStore: SearchPreferencesStore? = nil
    ) {
        self.init(
            networkManager: networkManager,
            locationProvider: LocationProvider(),
            searchPreferencesStore: searchPreferencesStore
        )
    }

    func refreshProfitableTasks() async {
        isLoading = true
        defer { isLoading = false }
        topTasks = []
        repeatedDestinationOffices = []

        do {
            let snapshot = try await taskService.loadTaskSnapshot(
                filters: filters,
                onProgress: { progress in
                    self.statusMessage = "Сканирую ПВЗ: \(progress.scannedOffices)/\(progress.totalOffices), найдено задач: \(progress.foundTasks)"
                },
                onUpdate: { update in
                    self.discoveredOffices = update.discoveredOffices
                    self.activeOffices = update.activeOffices
                    self.topTasks = update.tasks
                    self.selectedTaskUIDs = self.selectedTaskUIDs.intersection(Set(update.tasks.map(\.uid)))
                    self.statusMessage = "Сканирую ПВЗ: \(update.progress.scannedOffices)/\(update.progress.totalOffices), найдено задач: \(update.progress.foundTasks)"
                }
            )

            discoveredOffices = snapshot.discoveredOffices
            activeOffices = snapshot.activeOffices
            topTasks = snapshot.tasks
            lastSearchResponseData = networkManager.latestResponseData(for: "/api/v2/delivery/find-free-tasks-by-coords")
            selectedTaskUIDs = selectedTaskUIDs.intersection(Set(topTasks.map(\.uid)))
            let repeatedScopeOffices = filters.repeatedOnlyInRadius ? snapshot.activeOffices : snapshot.discoveredOffices
            var officeTasksCache = snapshot.officeTasksCache
            repeatedDestinationOffices = try await findRepeatedDestinationOffices(
                in: repeatedScopeOffices,
                cache: &officeTasksCache
            )
            statusMessage = "Найдено \(topTasks.count) выгодных задач"
        } catch {
            discoveredOffices = []
            activeOffices = []
            topTasks = []
            repeatedDestinationOffices = []
            lastSearchResponseData = nil
            statusMessage = "Ошибка загрузки: \(error.localizedDescription)"
        }
    }

    func toggleSelection(for uid: String) {
        if selectedTaskUIDs.contains(uid) {
            selectedTaskUIDs.remove(uid)
        } else {
            selectedTaskUIDs.insert(uid)
        }
    }

    func bookSelectedTasks() async {
        guard !selectedTaskUIDs.isEmpty else {
            statusMessage = "Сначала выберите задачи"
            return
        }
        let selected = topTasks.filter { selectedTaskUIDs.contains($0.uid) }
        await book(tasks: selected, statusPrefix: "Ручное принятие")
    }

    func autoAcceptTopTasks() async {
        guard !isLoading else {
            statusMessage = "Дождитесь завершения текущего поиска."
            return
        }

        guard !isBooking else {
            statusMessage = "Сейчас уже идет принятие заказов."
            return
        }

        isLoading = true
        defer { isLoading = false }

        topTasks = []
        repeatedDestinationOffices = []
        bookingResults = []

        let autoFilters = filters.applying(searchAutoAcceptSettings: autoAcceptSettings)

        do {
            let snapshot = try await taskService.loadTaskSnapshot(
                filters: autoFilters,
                onProgress: { progress in
                    self.statusMessage = "Автопринятие: сканирую ПВЗ \(progress.scannedOffices)/\(progress.totalOffices), найдено задач: \(progress.foundTasks)"
                },
                onUpdate: { update in
                    self.discoveredOffices = update.discoveredOffices
                    self.activeOffices = update.activeOffices
                    self.topTasks = update.tasks
                    self.statusMessage = "Автопринятие: сканирую ПВЗ \(update.progress.scannedOffices)/\(update.progress.totalOffices), найдено задач: \(update.progress.foundTasks)"
                }
            )

            discoveredOffices = snapshot.discoveredOffices
            activeOffices = snapshot.activeOffices
            topTasks = snapshot.tasks
            lastSearchResponseData = networkManager.latestResponseData(for: "/api/v2/delivery/find-free-tasks-by-coords")

            let tasksToBook = Array(snapshot.tasks.prefix(autoAcceptSettings.targetOrdersCount))
            selectedTaskUIDs = Set(tasksToBook.map(\.uid))

            guard !tasksToBook.isEmpty else {
                statusMessage = "Автопринятие: подходящих заказов не найдено."
                return
            }

            await book(
                tasks: tasksToBook,
                statusPrefix: "Автопринятие"
            )
        } catch {
            discoveredOffices = []
            activeOffices = []
            topTasks = []
            selectedTaskUIDs = []
            lastSearchResponseData = nil
            statusMessage = "Ошибка автопринятия: \(error.localizedDescription)"
        }
    }

    private func findRepeatedDestinationOffices(
        in offices: [Office],
        cache: inout [Int: [TaskDetailsResponse]]
    ) async throws -> [RepeatedDestinationOffice] {
        let candidates = offices.filter { office in
            office.tasks.reduce(0) { $0 + $1.qty } > 2
        }
        var result: [RepeatedDestinationOffice] = []

        for (index, office) in candidates.enumerated() {
            if index > 0 {
                try await Task.sleep(nanoseconds: 200_000_000)
            }

            let details: [TaskDetailsResponse]
            if let cached = cache[office.srcOffice.id] {
                details = cached
            } else {
                details = try await networkManager.findFreeTasksByOffice(officeID: office.srcOffice.id)
                cache[office.srcOffice.id] = details
            }

            guard details.count > 1 else { continue }

            let destinations = details.compactMap { detail -> (key: String, label: String)? in
                guard let dst = detail.deliveries.first?.dst else { return nil }
                return ("\(dst.refID)|\(dst.lat)|\(dst.long)", dst.addressStr)
            }
            guard !destinations.isEmpty else { continue }

            let uniqueKeys = Set(destinations.map(\.key))
            guard uniqueKeys.count == 1 else { continue }

            let totalQty = office.tasks.reduce(0) { $0 + $1.qty }
            let label = destinations.first?.label ?? "Неизвестный адрес"
            result.append(
                RepeatedDestinationOffice(
                    id: office.srcOffice.id,
                    officeName: office.srcOffice.addressName,
                    totalQty: totalQty,
                    destinationLabel: label,
                    tasksCount: details.count
                )
            )
        }

        return result.sorted { $0.totalQty > $1.totalQty }
    }

    func profitabilityScore(for task: CourierTask) -> Double {
        let baseScore = task.preliminaryCostRub * task.surgeValue
        guard task.nearestOfficeDistance.isFinite else { return baseScore }

        let normalizedDistance = min(task.nearestOfficeDistance, filters.maxDistanceBetweenOffices)
        let proximityBonus = max(0, filters.maxDistanceBetweenOffices - normalizedDistance) / max(filters.maxDistanceBetweenOffices, 1)
        return baseScore * (1 + proximityBonus)
    }

    func sortTasksForDisplay(_ tasks: [CourierTask]) -> [CourierTask] {
        guard !selectedTaskUIDs.isEmpty else {
            return tasks.sorted(by: taskDisplayComparator)
        }

        let selectedTasks = topTasks.filter { selectedTaskUIDs.contains($0.uid) }
        let originalOrder = Dictionary(uniqueKeysWithValues: topTasks.enumerated().map { ($1.uid, $0) })

        return tasks.sorted { lhs, rhs in
            let lhsGroup = selectionDisplayGroup(for: lhs, selectedTasks: selectedTasks)
            let rhsGroup = selectionDisplayGroup(for: rhs, selectedTasks: selectedTasks)
            if lhsGroup != rhsGroup {
                return lhsGroup < rhsGroup
            }

            let lhsDistance = selectionDistance(for: lhs, selectedTasks: selectedTasks)
            let rhsDistance = selectionDistance(for: rhs, selectedTasks: selectedTasks)
            if lhsDistance != rhsDistance {
                return lhsDistance < rhsDistance
            }

            if taskDisplayComparator(lhs, rhs) != taskDisplayComparator(rhs, lhs) {
                return taskDisplayComparator(lhs, rhs)
            }

            return (originalOrder[lhs.uid] ?? .max) < (originalOrder[rhs.uid] ?? .max)
        }
    }

    func displayPriorityGroup(for task: CourierTask) -> Int {
        let selectedTasks = topTasks.filter { selectedTaskUIDs.contains($0.uid) }
        return selectionDisplayGroup(for: task, selectedTasks: selectedTasks)
    }

    func displayDistanceToSelection(for task: CourierTask) -> Double {
        let selectedTasks = topTasks.filter { selectedTaskUIDs.contains($0.uid) }
        return selectionDistance(for: task, selectedTasks: selectedTasks)
    }

    private func taskDisplayComparator(_ lhs: CourierTask, _ rhs: CourierTask) -> Bool {
        if lhs.preliminaryCostRub == rhs.preliminaryCostRub {
            let lhsProfit = profitabilityScore(for: lhs)
            let rhsProfit = profitabilityScore(for: rhs)
            if lhsProfit == rhsProfit {
                return lhs.distanceToClient < rhs.distanceToClient
            }
            return lhsProfit > rhsProfit
        }
        return lhs.preliminaryCostRub > rhs.preliminaryCostRub
    }

    private func selectionDisplayGroup(for task: CourierTask, selectedTasks: [CourierTask]) -> Int {
        guard !selectedTasks.isEmpty else { return 2 }
        if selectedTaskUIDs.contains(task.uid) {
            return 0
        }
        if nearestSelectedDeliveryDistance(for: task, selectedTasks: selectedTasks) != nil {
            return 1
        }
        if selectedTasks.contains(where: { $0.srcOffice.id == task.srcOffice.id }) {
            return 2
        }
        return 3
    }

    private func selectionDistance(for task: CourierTask, selectedTasks: [CourierTask]) -> Double {
        guard !selectedTasks.isEmpty else { return .infinity }
        if selectedTaskUIDs.contains(task.uid) {
            return 0
        }
        if let deliveryDistance = nearestSelectedDeliveryDistance(for: task, selectedTasks: selectedTasks) {
            return deliveryDistance
        }
        if selectedTasks.contains(where: { $0.srcOffice.id == task.srcOffice.id }) {
            return task.distanceToClient
        }
        return .infinity
    }

    private func nearestSelectedDeliveryDistance(for task: CourierTask, selectedTasks: [CourierTask]) -> Double? {
        guard
            let taskLatitude = task.deliveryLatitude,
            let taskLongitude = task.deliveryLongitude
        else {
            return nil
        }

        let taskLocation = CLLocation(latitude: taskLatitude, longitude: taskLongitude)
        let distances = selectedTasks.compactMap { selectedTask -> Double? in
            guard selectedTask.uid != task.uid else { return nil }
            guard
                let selectedLatitude = selectedTask.deliveryLatitude,
                let selectedLongitude = selectedTask.deliveryLongitude
            else {
                return nil
            }
            return taskLocation.distance(
                from: CLLocation(latitude: selectedLatitude, longitude: selectedLongitude)
            )
        }

        return distances.min()
    }

    private func book(tasks: [CourierTask], statusPrefix: String) async {
        isBooking = true
        defer { isBooking = false }

        let outcomes = await taskService.assignTasks(tasks)
        let bookedCount = outcomes.filter(\.isSuccess).count
        let errorCount = outcomes.count - bookedCount
        if bookedCount > 0 {
            OrderAcceptanceNotifier.playSuccessSound()
        }
        bookingResults = outcomes.map {
            BookingResult(taskUID: $0.taskUID, isSuccess: $0.isSuccess, message: $0.message)
        }

        if errorCount == 0 {
            statusMessage = "\(statusPrefix): успешно забронировано \(bookedCount)"
        } else {
            statusMessage = "\(statusPrefix): забронировано \(bookedCount), ошибок \(errorCount)"
        }
    }

    private func bindPersistence() {
        Publishers.CombineLatest($filters, $autoAcceptSettings)
            .sink { [weak self] filters, autoAcceptSettings in
                self?.searchPreferencesStore.save(
                    filters: filters,
                    autoAcceptSettings: autoAcceptSettings
                )
            }
            .store(in: &cancellables)
    }
}
