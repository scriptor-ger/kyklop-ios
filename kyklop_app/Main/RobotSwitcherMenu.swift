// Top-leading menu on the tab root pages that switches the active robot or adds another one.

import SwiftUI

/// Places the robot switcher menu in the leading toolbar position.
struct RobotSwitcherToolbarItem: ToolbarContent {
    let connection: RobotConnection

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            RobotSwitcherMenu(connection: connection)
        }
    }
}

/// Lists all saved robots with their host and offers adding a new one.
private struct RobotSwitcherMenu: View {
    @Environment(RobotStore.self) private var store
    let connection: RobotConnection

    /// Checked for the active robot; tapping selects it, deselecting is not supported.
    private func isSelected(_ robotID: UUID) -> Binding<Bool> {
        Binding(get: { store.selectedRobotID == robotID }, set: { if $0 { store.select(robotID) } })
    }

    var body: some View {
        Menu {
            // Toggles instead of a Picker: only toggles show the second text as a subtitle.
            // The address distinguishes robots of the same model that have no custom name.
            Section {
                ForEach(store.robots) { robot in
                    Toggle(isOn: isSelected(robot.id)) {
                        Text(robot.id == connection.robotID ? connection.robotTitle : store.title(for: robot))
                        Text(URL(string: robot.address)?.host() ?? robot.address)
                    }
                }
            }

            Button {
                store.isAddingRobot = true
            } label: {
                Label(String(localized: "robots.add", defaultValue: "Add Robot"), systemImage: "plus")
            }
        } label: {
            Image("kyklop.robot")
        }
        .accessibilityLabel(String(localized: "robots.title", defaultValue: "Robots"))
        .accessibilityValue(connection.robotTitle)
    }
}
