import Foundation
import CoreLocation

// ── Standalone-feature models (OpenDash parity, no bike dependency) ──────────
struct Vehicle: Codable, Identifiable {
    var id = UUID()
    var name: String
    var odometerKm: Double = 0
    var pucExpiry: Date? = nil
    var insuranceExpiry: Date? = nil
}

struct MaintenanceLog: Codable, Identifiable {
    var id = UUID()
    var item: String
    var odometerKm: Double
    var date: Date = Date()
    var notes: String = ""
    var intervalKm: Double? = nil      // if set, next service due at odometerKm + intervalKm
}

struct FuelEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date = Date()
    var liters: Double
    var cost: Double
    var odometerKm: Double
}

struct Ride: Codable, Identifiable {
    var id = UUID()
    var date: Date = Date()
    var distanceKm: Double
    var durationMin: Double
    var averageSpeedKmh: Double?
    var maxSpeedKmh: Double?
    var track: [RideTrackPoint]?
}

/// A real Core Location fix saved into a ride. Missing route data in older rides
/// remains nil so existing JSON records continue decoding.
struct RideTrackPoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let date: Date
}

/// Records only validated Core Location fixes; it never generates simulated values.
final class RideRecorder {
    private(set) var isRecording = false
    private var startedAt: Date?
    private var previousFix: CLLocation?
    private var lastSavedPoint: RideTrackPoint?
    private var distanceMeters = 0.0
    private var maximumSpeedMetersPerSecond = 0.0
    private var points: [RideTrackPoint] = []

    var distanceKm: Double { distanceMeters / 1000 }
    var maximumSpeedKmh: Double { maximumSpeedMetersPerSecond * 3.6 }

    func start(at date: Date = Date()) {
        startedAt = date
        previousFix = nil
        lastSavedPoint = nil
        distanceMeters = 0
        maximumSpeedMetersPerSecond = 0
        points = []
        isRecording = true
    }

    func record(_ location: CLLocation, now: Date = Date()) {
        guard isRecording,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= 50,
              location.timestamp <= now.addingTimeInterval(5),
              now.timeIntervalSince(location.timestamp) <= 30,
              CLLocationCoordinate2DIsValid(location.coordinate) else { return }

        let point = RideTrackPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            date: location.timestamp
        )

        if let previousFix {
            let elapsed = location.timestamp.timeIntervalSince(previousFix.timestamp)
            let segmentMeters = location.distance(from: previousFix)
            // Reject duplicate/out-of-order fixes and implausible GPS jumps.
            guard elapsed > 0, elapsed <= 60, segmentMeters <= elapsed * 80 + 100 else { return }

            // A small deadband reduces stationary GPS drift in trip distance.
            if segmentMeters >= max(3, location.horizontalAccuracy * 0.15) {
                distanceMeters += segmentMeters
            }

            if location.speed >= 0, location.speed <= 80 {
                maximumSpeedMetersPerSecond = max(maximumSpeedMetersPerSecond, location.speed)
            }

            if let lastSavedPoint {
                let savedLocation = CLLocation(
                    coordinate: CLLocationCoordinate2D(
                        latitude: lastSavedPoint.latitude,
                        longitude: lastSavedPoint.longitude
                    ),
                    altitude: 0,
                    horizontalAccuracy: 0,
                    verticalAccuracy: 0,
                    timestamp: lastSavedPoint.date
                )
                if location.distance(from: savedLocation) >= 10 ||
                    location.timestamp.timeIntervalSince(lastSavedPoint.date) >= 10 {
                    points.append(point)
                    self.lastSavedPoint = point
                }
            } else {
                points.append(point)
                lastSavedPoint = point
            }
        } else {
            points.append(point)
            lastSavedPoint = point
        }

        previousFix = location
    }

    @discardableResult
    func stop(at date: Date = Date()) -> Ride? {
        guard isRecording, let startedAt else { return nil }
        isRecording = false

        let durationSeconds = max(0, date.timeIntervalSince(startedAt))
        guard durationSeconds >= 1, !points.isEmpty else {
            clear()
            return nil
        }

        let durationMinutes = durationSeconds / 60
        let averageKmh = durationSeconds > 0 ? distanceKm / (durationSeconds / 3600) : 0
        let ride = Ride(
            date: startedAt,
            distanceKm: distanceKm,
            durationMin: durationMinutes,
            averageSpeedKmh: averageKmh,
            maxSpeedKmh: maximumSpeedKmh,
            track: points
        )
        clear()
        return ride
    }

    private func clear() {
        startedAt = nil
        previousFix = nil
        lastSavedPoint = nil
        points = []
        distanceMeters = 0
        maximumSpeedMetersPerSecond = 0
    }
}

enum GPXExporter {
    static func document(for ride: Ride) -> String {
        let formatter = ISO8601DateFormatter()
        let trackPoints = (ride.track ?? []).map { point in
            """
                <trkpt lat="\(point.latitude)" lon="\(point.longitude)">
                  <time>\(formatter.string(from: point.date))</time>
                </trkpt>
            """
        }.joined(separator: "\n")

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="REau" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata><time>\(formatter.string(from: ride.date))</time></metadata>
          <trk><name>REau Ride</name><trkseg>
        \(trackPoints)
          </trkseg></trk>
        </gpx>
        """
    }
}

enum ExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case fuel, repairs, accessories, gear, food, stays, transport, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .fuel: return "fuelpump"
        case .repairs: return "wrench.and.screwdriver"
        case .accessories: return "bag"
        case .gear: return "helmet"            // falls back to a generic glyph if unavailable
        case .food: return "fork.knife"
        case .stays: return "bed.double"
        case .transport: return "car"
        case .other: return "ellipsis.circle"
        }
    }
}

struct Expense: Codable, Identifiable {
    var id = UUID()
    var date: Date = Date()
    var category: ExpenseCategory
    var amount: Double
    var note: String = ""
}

/// Local-first store (JSON in Documents) — the GRDB/Firebase layer from the plan
/// replaces this later; for now it gives the standalone features real persistence.
final class AppData: ObservableObject {
    @Published var vehicles: [Vehicle] { didSet { save() } }
    @Published var maintenance: [MaintenanceLog] { didSet { save() } }
    @Published var fuel: [FuelEntry] { didSet { save() } }
    @Published var rides: [Ride] { didSet { save() } }
    @Published var expenses: [Expense] { didSet { save() } }

    private struct Container: Codable {
        var vehicles: [Vehicle] = []
        var maintenance: [MaintenanceLog] = []
        var fuel: [FuelEntry] = []
        var rides: [Ride] = []
        var expenses: [Expense] = []
    }

    private static var url: URL {
        let manager = FileManager.default
        let directory = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("REau", isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)

        // Preserve the previous Documents-based store when upgrading, then keep
        // ride routes in app-local storage excluded from device backups.
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        var mutableDirectory = directory
        try? mutableDirectory.setResourceValues(directoryValues)

        let destination = directory.appendingPathComponent("appdata.json")
        let legacy = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("appdata.json")
        if !manager.fileExists(atPath: destination.path), manager.fileExists(atPath: legacy.path) {
            try? manager.copyItem(at: legacy, to: destination)
        }
        return destination
    }

    init() {
        let c = Self.loadContainer()
        vehicles = c.vehicles
        maintenance = c.maintenance
        fuel = c.fuel
        rides = c.rides
        expenses = c.expenses
        if vehicles.isEmpty {
            vehicles = [Vehicle(name: "Himalayan 450"), Vehicle(name: "Guerrilla 450")]
        }
    }

    // ── Helpers ────────────────────────────────────────────────────────────
    func updateVehicle(_ v: Vehicle) {
        if let i = vehicles.firstIndex(where: { $0.id == v.id }) { vehicles[i] = v }
    }

    /// Mileage (km/l) between consecutive fill-ups, latest first.
    func mileages() -> [(date: Date, kmPerL: Double)] {
        let sorted = fuel.sorted { $0.odometerKm < $1.odometerKm }
        var out: [(Date, Double)] = []
        guard sorted.count > 1 else { return [] }
        for i in 1..<sorted.count {
            let dist = sorted[i].odometerKm - sorted[i - 1].odometerKm
            if dist > 0, sorted[i].liters > 0 { out.append((sorted[i].date, dist / sorted[i].liters)) }
        }
        return out.reversed()
    }

    /// Expenses, optionally limited to the current calendar month.
    func expenseList(thisMonthOnly: Bool) -> [Expense] {
        guard thisMonthOnly else { return expenses.sorted { $0.date > $1.date } }
        let cal = Calendar.current
        return expenses
            .filter { cal.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            .sorted { $0.date > $1.date }
    }

    func expenseTotal(thisMonthOnly: Bool) -> Double {
        expenseList(thisMonthOnly: thisMonthOnly).reduce(0) { $0 + $1.amount }
    }

    func expenseByCategory(thisMonthOnly: Bool) -> [(ExpenseCategory, Double)] {
        let list = expenseList(thisMonthOnly: thisMonthOnly)
        return ExpenseCategory.allCases.compactMap { cat in
            let total = list.filter { $0.category == cat }.reduce(0) { $0 + $1.amount }
            return total > 0 ? (cat, total) : nil
        }
    }

    private func save() {
        let c = Container(vehicles: vehicles, maintenance: maintenance, fuel: fuel, rides: rides, expenses: expenses)
        if let data = try? JSONEncoder().encode(c) { try? data.write(to: Self.url, options: .atomic) }
    }

    private static func loadContainer() -> Container {
        guard let data = try? Data(contentsOf: url),
              let c = try? JSONDecoder().decode(Container.self, from: data) else { return Container() }
        return c
    }
}
