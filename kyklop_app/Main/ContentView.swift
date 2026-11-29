// Root view that switches between onboarding, setup and the main interface.

import SwiftUI

/// Shows the main interface for the selected robot, or onboarding/setup while no robot exists.
struct ContentView: View {
    @State private var store = RobotStore()
    // periphery:ignore - passed to MainTabView as a binding.
    /// Kept here so the selected tab survives when the main interface is rebuilt.
    @State private var selectedTab = MainTab.cleaning

    var body: some View {
        Group {
            if let robot = store.selectedRobot {
                MainTabView(
                    robotID: robot.id,
                    configuration: store.configuration(for: robot),
                    selectedTab: $selectedTab,
                    removeRobot: { store.removeRobot(robot.id) }
                )
                // Switching robots or changing connection settings rebuilds the interface:
                // a new connection and every tab back on its root page, while the
                // selected tab is kept.
                .id("\(robot.id)-\(store.configurationRevision)")
                .sheet(isPresented: $store.isAddingRobot) {
                    SetupView(cancel: { store.isAddingRobot = false }) { newRobot in
                        store.addRobot(newRobot)
                        store.isAddingRobot = false
                    }
                }
            } else if store.hasCompletedOnboarding {
                SetupView { newRobot in
                    store.addRobot(newRobot)
                }
            } else {
                OnboardingView { newRobot in
                    store.addRobot(newRobot)
                }
            }
        }
        .environment(store)
    }
}

#Preview { ContentView() }
