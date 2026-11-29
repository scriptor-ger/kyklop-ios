// Main tab bar navigation for a connected robot.

import SwiftUI

/// The top-level tabs of the main interface.
enum MainTab: Hashable {
    case cleaning, routines, options
}

/// Owns the robot connection, refreshes it when the app becomes active and polls the
/// status while the robot needs it.
struct MainTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var connection: RobotConnection
    @Binding var selectedTab: MainTab
    let removeRobot: () -> Void

    /// Status polling only runs in the foreground and while the connection asks for it.
    private var shouldPollStatus: Bool {
        scenePhase == .active && connection.needsStatusPolling
    }

    init(robotID: UUID, configuration: RobotConfiguration, selectedTab: Binding<MainTab>, removeRobot: @escaping () -> Void) {
        _connection = State(initialValue: RobotConnection(robotID: robotID, configuration: configuration))
        _selectedTab = selectedTab
        self.removeRobot = removeRobot
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(String(localized: "tabs.cleaning", defaultValue: "Cleaning"), systemImage: "sparkles", value: .cleaning) {
                HomeView(connection: connection)
            }
            Tab(String(localized: "tabs.routines", defaultValue: "Routines"), systemImage: "calendar", value: .routines) {
                TimerListView(connection: connection)
            }
            Tab(String(localized: "tabs.robot", defaultValue: "Options"), systemImage: "gearshape.fill", value: .options) {
                RobotView(connection: connection, removeRobot: removeRobot)
            }
        }
        .commandErrorAlert(for: connection)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await connection.refresh()
        }
        .task(id: shouldPollStatus) {
            guard shouldPollStatus else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                await connection.refreshStatus()
            }
        }
    }
}
