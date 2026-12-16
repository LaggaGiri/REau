import SwiftUI

// ── Garage ──────────────────────────────────────────────────────────────────
struct GarageView: View {
    @EnvironmentObject var data: AppData
    @State private var showAdd = false
    @State private var editing: Vehicle?

    private var activeOdometer: Double { data.vehicles.map(\.odometerKm).max() ?? 0 }

    var body: some View {
        NavigationStack {
            List {
                Section("Vehicles") {
                    ForEach(data.vehicles) { v in
                        Button { editing = v } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(v.name).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(Int(v.odometerKm)) km").foregroundStyle(.secondary)
                                }
                                ComplianceLabel(kind: "PUC", date: v.pucExpiry)
                                ComplianceLabel(kind: "Insurance", date: v.insuranceExpiry)
                            }
                        }
                    }
                }
                Section("Maintenance log") {
                    if data.maintenance.isEmpty {
                        Text("No entries yet.").foregroundStyle(.secondary)
                    }
                    ForEach(data.maintenance.sorted { $0.date > $1.date }) { m in
                        VStack(alignment: .leading) {
                            Text(m.item)
                            Text("\(Int(m.odometerKm)) km · \(m.date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                            if let interval = m.intervalKm {
                                let due = m.odometerKm + interval
                                let overdue = activeOdometer >= due
                                Text(overdue ? "⚠️ Service due (was \(Int(due)) km)" : "Next at \(Int(due)) km")
                                    .font(.caption2).foregroundStyle(overdue ? .orange : .secondary)
                            }
                            if !m.notes.isEmpty { Text(m.notes).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                    .onDelete { idx in
                        let sorted = data.maintenance.sorted { $0.date > $1.date }
                        idx.map { sorted[$0].id }.forEach { id in data.maintenance.removeAll { $0.id == id } }
                    }
                }
            }
            .navigationTitle("Garage")
            .toolbar { Button { showAdd = true } label: { Image(systemName: "plus") } }
            .sheet(isPresented: $showAdd) { AddMaintenanceSheet() }
            .sheet(item: $editing) { v in VehicleEditSheet(vehicle: v) }
        }
    }
}

struct ComplianceLabel: View {
    let kind: String
    let date: Date?
    var body: some View {
        if let date {
            let days = Calendar.current.dateComponents([.day], from: Date(), to: date).day ?? 0
            let color: Color = days < 0 ? .red : (days <= 14 ? .orange : .secondary)
            Text("\(kind): \(date.formatted(date: .abbreviated, time: .omitted))"
                 + (days < 0 ? " (expired)" : days <= 14 ? " (\(days)d)" : ""))
                .font(.caption2).foregroundStyle(color)
        }
    }
}

struct VehicleEditSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State var vehicle: Vehicle
    @State private var odo: String
    @State private var hasPUC: Bool
    @State private var hasIns: Bool

    init(vehicle: Vehicle) {
        _vehicle = State(initialValue: vehicle)
        _odo = State(initialValue: String(Int(vehicle.odometerKm)))
        _hasPUC = State(initialValue: vehicle.pucExpiry != nil)
        _hasIns = State(initialValue: vehicle.insuranceExpiry != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $vehicle.name)
                TextField("Odometer (km)", text: $odo).keyboardType(.numberPad)
                Toggle("Track PUC expiry", isOn: $hasPUC)
                if hasPUC {
                    DatePicker("PUC expires", selection: Binding(
                        get: { vehicle.pucExpiry ?? Date() },
                        set: { vehicle.pucExpiry = $0 }), displayedComponents: .date)
                }
                Toggle("Track insurance expiry", isOn: $hasIns)
                if hasIns {
                    DatePicker("Insurance expires", selection: Binding(
                        get: { vehicle.insuranceExpiry ?? Date() },
                        set: { vehicle.insuranceExpiry = $0 }), displayedComponents: .date)
                }
            }
            .navigationTitle(vehicle.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        vehicle.odometerKm = Double(odo) ?? vehicle.odometerKm
                        if !hasPUC { vehicle.pucExpiry = nil }
                        if !hasIns { vehicle.insuranceExpiry = nil }
                        data.updateVehicle(vehicle)
                        ReminderService.shared.reschedule(vehicles: data.vehicles)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct AddMaintenanceSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State private var item = "Chain lube"
    @State private var odo = ""
    @State private var notes = ""
    @State private var hasInterval = false
    @State private var interval = "5000"

    var body: some View {
        NavigationStack {
            Form {
                TextField("Item (e.g. Oil change)", text: $item)
                TextField("Odometer (km)", text: $odo).keyboardType(.numberPad)
                TextField("Notes", text: $notes)
                Toggle("Repeat at interval", isOn: $hasInterval)
                if hasInterval {
                    TextField("Interval (km)", text: $interval).keyboardType(.numberPad)
                }
            }
            .navigationTitle("Log maintenance")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        data.maintenance.append(MaintenanceLog(
                            item: item, odometerKm: Double(odo) ?? 0, notes: notes,
                            intervalKm: hasInterval ? Double(interval) : nil))
                        dismiss()
                    }.disabled(item.isEmpty)
                }
            }
        }
    }
}

// ── Fuel ────────────────────────────────────────────────────────────────────
struct FuelView: View {
    @EnvironmentObject var data: AppData
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            List {
                if let latest = data.mileages().first {
                    Section("Latest mileage") {
                        Text(String(format: "%.1f km/l", latest.kmPerL)).font(.title2.bold())
                    }
                }
                Section("Fill-ups") {
                    if data.fuel.isEmpty { Text("No fill-ups yet.").foregroundStyle(.secondary) }
                    ForEach(data.fuel.sorted { $0.date > $1.date }) { f in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(String(format: "%.2f L", f.liters))
                                Text("\(Int(f.odometerKm)) km · \(f.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "₹%.0f", f.cost)).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in
                        let sorted = data.fuel.sorted { $0.date > $1.date }
                        idx.map { sorted[$0].id }.forEach { id in data.fuel.removeAll { $0.id == id } }
                    }
                }
            }
            .navigationTitle("Fuel")
            .toolbar { Button { showAdd = true } label: { Image(systemName: "plus") } }
            .sheet(isPresented: $showAdd) { AddFuelSheet() }
        }
    }
}

struct AddFuelSheet: View {
    @EnvironmentObject var data: AppData
    @Environment(\.dismiss) private var dismiss
    @State private var liters = ""
    @State private var cost = ""
    @State private var odo = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Litres", text: $liters).keyboardType(.decimalPad)
                TextField("Cost", text: $cost).keyboardType(.decimalPad)
                TextField("Odometer (km)", text: $odo).keyboardType(.numberPad)
            }
            .navigationTitle("Add fill-up")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        data.fuel.append(FuelEntry(liters: Double(liters) ?? 0,
                                                   cost: Double(cost) ?? 0,
                                                   odometerKm: Double(odo) ?? 0))
                        dismiss()
                    }.disabled(liters.isEmpty || odo.isEmpty)
                }
            }
        }
    }
}

// ── Rides ───────────────────────────────────────────────────────────────────
struct RidesView: View {
    @EnvironmentObject var data: AppData
    var body: some View {
        NavigationStack {
            List {
                if data.rides.isEmpty {
                    Text("Start navigation to record GPS-based ride distance, duration, speed and route.")
                        .foregroundStyle(.secondary)
                }
                ForEach(data.rides.sorted { $0.date > $1.date }) { r in
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(String(format: "%.1f km · %.0f min", r.distanceKm, r.durationMin))
                                .font(.headline)
                            Text([
                                r.averageSpeedKmh.map { String(format: "%.0f km/h avg", $0) },
                                r.maxSpeedKmh.map { String(format: "%.0f km/h max", $0) }
                            ].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Text(r.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if let track = r.track, !track.isEmpty {
                            ShareLink(item: GPXExporter.document(for: r),
                                      subject: Text("REau GPS ride"),
                                      preview: SharePreview("Ride GPX")) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .accessibilityLabel("Export ride as GPX")
                        } else {
                            Text("No GPS track")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .navigationTitle("Rides")
        }
    }
}

// ── Settings ────────────────────────────────────────────────────────────────
struct SettingsView: View {
    @EnvironmentObject var data: AppData
    @AppStorage("allowExternalMapServices") private var allowExternalMapServices = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Reminders") {
                    Button("Enable expiry reminders") {
                        ReminderService.shared.requestAuthorization()
                        ReminderService.shared.reschedule(vehicles: data.vehicles)
                    }
                    Text("Get notified 7 days before PUC / insurance expiry (set the dates per vehicle in Garage).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("About") {
                    NavigationLink("About REau") {
                        AboutREauView()
                    }
                }
                Section("Privacy") {
                    Toggle("Allow online map services", isOn: $allowExternalMapServices)
                    Text("When enabled, place searches go to Apple Maps, route requests send GPS and destination coordinates to the public OSRM service, and map viewport requests go to OpenFreeMap. Ride records stay in this app's local storage.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Connectivity (free Apple team)") {
                    Text("Control plane uses unicast to 192.168.1.1:2000. Auto Wi-Fi join and "
                         + "broadcast need the paid Apple Developer Program (Hotspot + Multicast entitlements).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Status") {
                    Text("Ride recording and GPX export use real GPS fixes. TFT connection and streamed video still require validation on a physical motorcycle.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct AboutREauView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "mountain.2.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.bottom, 6)
                    Text("REau")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("Motorcycle navigation companion")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 12)

                VStack(alignment: .leading, spacing: 12) {
                    Label("Designed for Royal Enfield Himalayan 450", systemImage: "bicycle")
                    Label("Native SwiftUI for iPhone", systemImage: "iphone")
                    Label("App version \(version)", systemImage: "number")
                }
                .font(.subheadline)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Hardware status")
                        .font(.headline)
                    Text("The Tripper Dash connection is an independent community implementation. Authentication, controls and video streaming must be verified on the physical motorcycle and its firmware. REau does not control the ECU, engine or brakes.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Privacy")
                        .font(.headline)
                    Text("Ride data is stored locally on this iPhone. Online map search, routing and map tiles remain disabled until you opt in from Navigate or Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Link(destination: URL(string: "https://github.com/LaggaGiri/REau")!) {
                    Label("Source code and Apache 2.0 notices", systemImage: "chevron.left.forwardslash.chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }
            .padding(20)
        }
        .background(Color(red: 0.035, green: 0.045, blue: 0.06).ignoresSafeArea())
        .navigationTitle("About REau")
        .navigationBarTitleDisplayMode(.inline)
    }
}
