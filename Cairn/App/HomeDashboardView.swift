import SwiftUI

struct HomeDashboardView: View {
    @EnvironmentObject private var controller: DashController
    @EnvironmentObject private var data: AppData
    @Binding var selectedTab: String

    private var latestRide: Ride? {
        data.rides.max { $0.date < $1.date }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    connectionCard
                    rideCard
                    quickActions
                    recentRideCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.06).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("REau")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .tracking(-1.2)
                Text("HIMALAYAN 450")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(2.2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "mountain.2.fill")
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(Color.orange)
                .frame(width: 54, height: 54)
                .background(.white.opacity(0.07), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.08), lineWidth: 1))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(.top, 8)
    }

    private var connectionCard: some View {
        Button { selectedTab = "dash" } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(connectionColor.opacity(0.14)).frame(width: 48, height: 48)
                    Image(systemName: controller.connState == .streaming ? "dot.radiowaves.left.and.right" : "bicycle")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(connectionColor)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("MOTORCYCLE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.5)
                        .foregroundStyle(.secondary)
                    Text(connectionLabel)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(
                LinearGradient(colors: [Color.white.opacity(0.09), Color.white.opacity(0.035)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Motorcycle connection: \(connectionLabel). Open connection screen.")
    }

    private var rideCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(controller.isRecordingRide ? "RIDE IN PROGRESS" : "RIDE STATUS",
                      systemImage: controller.isRecordingRide ? "record.circle.fill" : "location.circle")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(controller.isRecordingRide ? Color.orange : Color.secondary)
                Spacer()
                if controller.isRecordingRide {
                    Text("RECORDING")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1)
                        .foregroundStyle(.orange)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(controller.isRecordingRide
                     ? controller.currentRideDistanceKm.formatted(.number.precision(.fractionLength(1)))
                     : "—")
                    .font(.system(size: 54, weight: .light, design: .rounded))
                    .foregroundStyle(.white)
                Text("km")
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text(controller.isRecordingRide
                         ? durationString(controller.currentRideDurationSeconds)
                         : "No active ride")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                    Text(gpsDescription)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            if controller.isRecordingRide {
                Button {
                    controller.stopNavigation()
                } label: {
                    Label("End ride", systemImage: "stop.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.orange.opacity(0.85), in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Color(red: 0.18, green: 0.12, blue: 0.09),
                                    Color(red: 0.09, green: 0.085, blue: 0.09)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.orange.opacity(0.18), lineWidth: 1))
        .animation(.easeInOut(duration: 0.2), value: controller.isRecordingRide)
        .animation(.easeInOut(duration: 0.2), value: controller.currentRideDistanceKm)
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("YOUR RIDE")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.7)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                actionCard(title: "Navigate", subtitle: "Plan a route", icon: "location.north.fill",
                           tint: .cyan, tab: "navigate")
                actionCard(title: "My rides", subtitle: "\(data.rides.count) recorded",
                           icon: "point.bottomleft.forward.to.point.topright.scurvepath",
                           tint: .orange, tab: "rides")
            }
            HStack(spacing: 12) {
                actionCard(title: "My bike", subtitle: data.vehicles.first?.name ?? "Add motorcycle",
                           icon: "bicycle", tint: .green, tab: "garage")
                actionCard(title: "Fuel & costs", subtitle: "Track ownership",
                           icon: "fuelpump.fill", tint: .purple, tab: "fuel")
            }
        }
    }

    private func actionCard(title: String, subtitle: String, icon: String,
                            tint: Color, tab: String) -> some View {
        Button { selectedTab = tab } label: {
            VStack(alignment: .leading, spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .padding(14)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var recentRideCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("LAST RIDE")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.7)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("All rides") { selectedTab = "rides" }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange)
            }

            if let ride = latestRide {
                HStack(spacing: 14) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.orange)
                        .frame(width: 42, height: 42)
                        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(ride.distanceKm, specifier: "%.1f") km")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(ride.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(ride.averageSpeedKmh.map { String(format: "%.0f km/h avg", $0) } ?? "— avg")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Text("Your GPS-recorded rides will appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
    }

    private var connectionLabel: String {
        switch controller.connState {
        case .idle: return "Not connected"
        case .connecting: return "Connecting…"
        case .authenticating: return "Authenticating…"
        case .ready: return "Connected · ready"
        case .streaming: return "Connected · streaming"
        case .error: return "Connection error"
        }
    }

    private var connectionColor: Color {
        switch controller.connState {
        case .idle: return .secondary
        case .connecting, .authenticating: return .orange
        case .ready, .streaming: return .green
        case .error: return .red
        }
    }

    private var gpsDescription: String {
        guard let location = controller.lastLocation else { return "Waiting for GPS fix" }
        let age = Date().timeIntervalSince(location.timestamp)
        guard age <= 30 else { return "GPS fix is stale" }
        let accuracy = location.horizontalAccuracy >= 0
            ? "GPS ±\(Int(location.horizontalAccuracy)) m"
            : "GPS accuracy unavailable"
        return accuracy
    }

    private func durationString(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d", total / 3600, (total / 60) % 60)
    }
}
