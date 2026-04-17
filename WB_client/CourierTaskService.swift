import CoreLocation
import Foundation

struct CourierTaskSnapshot {
    let searchLocation: CLLocation
    let discoveredOffices: [Office]
    let activeOffices: [Office]
    let officeTasksCache: [Int: [TaskDetailsResponse]]
    let tasks: [CourierTask]
}

struct CourierTaskScanProgress {
    let scannedOffices: Int
    let totalOffices: Int
    let foundTasks: Int
}

struct CourierTaskScanUpdate {
    let discoveredOffices: [Office]
    let activeOffices: [Office]
    let tasks: [CourierTask]
    let progress: CourierTaskScanProgress
}

struct TaskBookingOutcome: Identifiable {
    let id = UUID()
    let taskUID: String
    let isSuccess: Bool
    let message: String
    let sourceAddress: String
    let destinationAddress: String
    let weightKg: Double
    let costRub: Double

    var routeText: String {
        "\(sourceAddress) - \(destinationAddress)"
    }
}

@MainActor
final class CourierTaskService {
    private let networkManager: NetworkManager
    private let locationProvider: LocationProvider

    init(networkManager: NetworkManager, locationProvider: LocationProvider) {
        self.networkManager = networkManager
        self.locationProvider = locationProvider
        self.locationProvider.requestLocation()
    }

    func loadTaskSnapshot(
        filters: TaskFilters,
        zone: DeliveryZone? = nil,
        onProgress: ((CourierTaskScanProgress) -> Void)? = nil,
        onUpdate: ((CourierTaskScanUpdate) -> Void)? = nil
    ) async throws -> CourierTaskSnapshot {
        let searchLocation = try await resolveSearchLocation(for: zone)
        networkManager.updateCoordinates(
            lat: searchLocation.coordinate.latitude,
            lon: searchLocation.coordinate.longitude
        )

        let officesResponse = try await networkManager.findFreeTasksByCoords(
            lat: searchLocation.coordinate.latitude,
            lon: searchLocation.coordinate.longitude
        )

        let offices = officesResponse.map { office in
            let officeLocation = CLLocation(
                latitude: office.srcOffice.addressLat,
                longitude: office.srcOffice.addressLong
            )
            return Office(
                srcOffice: office.srcOffice,
                tasks: office.tasks,
                distanceToOffice: officeLocation.distance(from: searchLocation),
                nearestOfficeDistance: .infinity
            )
        }

        let officesWithTasks = offices.filter { $0.taskCount > 0 }
        let officesInScope = officesWithTasks.filter { office in
            office.distanceToOffice <= filters.officeRadiusMeters &&
                (zone?.contains(
                    latitude: office.srcOffice.addressLat,
                    longitude: office.srcOffice.addressLong
                ) ?? true)
        }

        let activeOffices = annotateNearestOfficeDistance(for: officesInScope)
            .filter { office in
                !office.nearestOfficeDistance.isFinite ||
                    office.nearestOfficeDistance <= filters.maxDistanceBetweenOffices
            }

        var officeTasksCache: [Int: [TaskDetailsResponse]] = [:]
        var filteredTasks: [CourierTask] = []
        onUpdate?(
            CourierTaskScanUpdate(
                discoveredOffices: officesWithTasks,
                activeOffices: activeOffices,
                tasks: [],
                progress: CourierTaskScanProgress(
                    scannedOffices: 0,
                    totalOffices: activeOffices.count,
                    foundTasks: 0
                )
            )
        )

        for (index, office) in activeOffices.enumerated() {
            if index > 0 {
                try await Task.sleep(nanoseconds: 300_000_000)
            }

            let officeTasks = try await loadTasks(for: office, cache: &officeTasksCache)
            let mappedTasks = officeTasks.compactMap { task in
                self.mapTask(task, office: office, filters: filters)
            }

            filteredTasks.append(contentsOf: mappedTasks)
            let progress = CourierTaskScanProgress(
                scannedOffices: index + 1,
                totalOffices: activeOffices.count,
                foundTasks: filteredTasks.count
            )
            onProgress?(progress)
            onUpdate?(
                CourierTaskScanUpdate(
                    discoveredOffices: officesWithTasks,
                    activeOffices: activeOffices,
                    tasks: sortedTasks(filteredTasks, filters: filters),
                    progress: progress
                )
            )
        }

        return CourierTaskSnapshot(
            searchLocation: searchLocation,
            discoveredOffices: officesWithTasks,
            activeOffices: activeOffices,
            officeTasksCache: officeTasksCache,
            tasks: sortedTasks(filteredTasks, filters: filters)
        )
    }

    func loadTasks(
        for office: Office,
        cache: inout [Int: [TaskDetailsResponse]]
    ) async throws -> [TaskDetailsResponse] {
        if let cached = cache[office.srcOffice.id] {
            return cached
        }

        let details = try await networkManager.findFreeTasksByOffice(officeID: office.srcOffice.id)
        cache[office.srcOffice.id] = details
        return details
    }

    func assignTasks(_ tasks: [CourierTask], fallbackLocation: CLLocation? = nil) async -> [TaskBookingOutcome] {
        if let location = locationProvider.currentLocation ?? locationProvider.lastKnownLocation ?? fallbackLocation {
            networkManager.updateCoordinates(
                lat: location.coordinate.latitude,
                lon: location.coordinate.longitude
            )
        }

        var results: [TaskBookingOutcome] = []

        for task in tasks {
            do {
                let response = try await networkManager.assignTask(uid: task.uid)
                let rvPart = response.rv.map { " (rv: \($0))" } ?? ""
                results.append(
                    TaskBookingOutcome(
                        taskUID: task.uid,
                        isSuccess: true,
                        message: "Принят до \(response.expireDT)\(rvPart)",
                        sourceAddress: task.srcOffice.addressName,
                        destinationAddress: task.deliveryAddress ?? "Адрес не указан",
                        weightKg: task.weightKg,
                        costRub: task.preliminaryCostRub
                    )
                )
                let randomNs = UInt64.random(in: 1_500_000_000 ... 3_000_000_000)
                try await Task.sleep(nanoseconds: randomNs)
            } catch {
                results.append(
                    TaskBookingOutcome(
                        taskUID: task.uid,
                        isSuccess: false,
                        message: error.localizedDescription,
                        sourceAddress: task.srcOffice.addressName,
                        destinationAddress: task.deliveryAddress ?? "Адрес не указан",
                        weightKg: task.weightKg,
                        costRub: task.preliminaryCostRub
                    )
                )
            }
        }

        return results
    }

    func fetchAcceptedTaskCount() async throws -> Int {
        try await networkManager.getAcceptedTasks().count
    }

    private func resolveSearchLocation(for zone: DeliveryZone?) async throws -> CLLocation {
        if let zone, zone.isValidPolygon, let centroid = zone.centroid {
            return CLLocation(latitude: centroid.latitude, longitude: centroid.longitude)
        }

        return try await currentUserLocationOrThrow()
    }

    private func currentUserLocationOrThrow() async throws -> CLLocation {
        if let location = locationProvider.currentLocation {
            return location
        }
        if let location = locationProvider.lastKnownLocation {
            return location
        }

        if locationProvider.authorizationStatus == .denied || locationProvider.authorizationStatus == .restricted {
            throw NSError(
                domain: "Location",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Доступ к геолокации запрещен. Разрешите геолокацию для приложения в настройках iOS."]
            )
        }

        locationProvider.requestLocation()

        for _ in 0 ..< 20 {
            try await Task.sleep(nanoseconds: 500_000_000)
            if let location = locationProvider.currentLocation ?? locationProvider.lastKnownLocation {
                return location
            }
        }

        throw NSError(
            domain: "Location",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Не удалось получить текущую геопозицию. Проверьте доступ к геолокации в настройках."]
        )
    }

    private func mapTask(_ task: TaskDetailsResponse, office: Office, filters: TaskFilters) -> CourierTask? {
        let firstDelivery = task.deliveries.first?.dst
        let possibleBonusRub = task.salaryOffers
            .flatMap(\.bonuses)
            .filter { !$0.isApplied }
            .reduce(0) { $0 + $1.priceRub }

        let courierTask = CourierTask(
            uid: task.uid,
            srcOffice: task.srcOffice,
            distanceToOffice: office.distanceToOffice,
            nearestOfficeDistance: office.nearestOfficeDistance,
            distanceToClient: task.distance,
            deliveryAddress: firstDelivery?.addressStr,
            deliveryLatitude: firstDelivery?.lat,
            deliveryLongitude: firstDelivery?.long,
            weightDeliveryGrams: task.weightDelivery,
            preliminaryCostRub: task.preliminaryCostRub,
            surgeValue: task.surgeValue,
            possibleBonusRub: possibleBonusRub,
            etaSeconds: task.etaSeconds
        )

        let minWeightKg = filters.minWeightGrams / 1000.0
        let maxWeightKg = filters.maxWeightGrams / 1000.0

        if courierTask.weightKg < minWeightKg || courierTask.weightKg > maxWeightKg {
            return nil
        }

        guard courierTask.distanceToClient <= filters.maxDistanceToClient else {
            return nil
        }

        guard courierTask.preliminaryCostRub >= filters.minRewardRub else {
            return nil
        }

        if courierTask.nearestOfficeDistance.isFinite &&
            courierTask.nearestOfficeDistance > filters.maxDistanceBetweenOffices {
            return nil
        }

        return courierTask
    }

    private func sortedTasks(_ tasks: [CourierTask], filters: TaskFilters) -> [CourierTask] {
        Array(
            tasks
                .sorted { lhs, rhs in
                    let lhsProfit = profitabilityScore(for: lhs, filters: filters)
                    let rhsProfit = profitabilityScore(for: rhs, filters: filters)

                    if lhsProfit == rhsProfit {
                        if lhs.nearestOfficeDistance == rhs.nearestOfficeDistance {
                            if lhs.distanceToOffice == rhs.distanceToOffice {
                                return lhs.distanceToClient < rhs.distanceToClient
                            }
                            return lhs.distanceToOffice < rhs.distanceToOffice
                        }
                        return lhs.nearestOfficeDistance < rhs.nearestOfficeDistance
                    }

                    return lhsProfit > rhsProfit
                }
                .prefix(filters.topN)
        )
    }

    private func profitabilityScore(for task: CourierTask, filters: TaskFilters) -> Double {
        let baseScore = task.preliminaryCostRub * task.surgeValue
        guard task.nearestOfficeDistance.isFinite else { return baseScore }

        let normalizedDistance = min(task.nearestOfficeDistance, filters.maxDistanceBetweenOffices)
        let denominator = max(filters.maxDistanceBetweenOffices, 1)
        let proximityBonus = max(0, filters.maxDistanceBetweenOffices - normalizedDistance) / denominator
        return baseScore * (1 + proximityBonus)
    }

    private func annotateNearestOfficeDistance(for offices: [Office]) -> [Office] {
        offices.map { office in
            let officeLocation = CLLocation(
                latitude: office.srcOffice.addressLat,
                longitude: office.srcOffice.addressLong
            )
            let nearestDistance = offices
                .filter { $0.id != office.id }
                .map {
                    CLLocation(
                        latitude: $0.srcOffice.addressLat,
                        longitude: $0.srcOffice.addressLong
                    ).distance(from: officeLocation)
                }
                .min() ?? .infinity

            return Office(
                srcOffice: office.srcOffice,
                tasks: office.tasks,
                distanceToOffice: office.distanceToOffice,
                nearestOfficeDistance: nearestDistance
            )
        }
    }
}
