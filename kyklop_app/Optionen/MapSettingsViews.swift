// Map settings under Options → Map: how the map is displayed in the app, plus rarely used
// Valetudo actions (mapping pass, map reset).

import SwiftUI

/// How the map is displayed in the app. Symbol size and room labels apply to all robots,
/// rotation only to the active one because every home is oriented differently.
private struct MapDisplaySettingsSection: View {
    @AppStorage("mapEnlargesRobot") private var enlargesRobot = false
    /// Rooms show either symbols (`true`) or names (`false`).
    @AppStorage("mapShowsRoomSymbols") private var showsRoomSymbols = true
    /// Clockwise map rotation in degrees.
    @RobotStoredInt(.mapRotation) private var rotationDegrees = 0

    var body: some View {
        Section(String(localized: "map.display.title", defaultValue: "Map Display")) {
            Picker(String(localized: "map.editor.display.robotSymbol", defaultValue: "Robot Symbol"), selection: $enlargesRobot) {
                Text(String(localized: "map.editor.display.robotSymbol.normal", defaultValue: "Normal")).tag(false)
                Text(String(localized: "map.editor.display.robotSymbol.large", defaultValue: "Large")).tag(true)
            }
            .pickerStyle(.menu)

            Picker(String(localized: "map.editor.display.rooms", defaultValue: "Labels"), selection: $showsRoomSymbols) {
                Text(String(localized: "map.editor.display.rooms.names", defaultValue: "Names")).tag(false)
                Text(String(localized: "map.editor.display.rooms.symbols", defaultValue: "Symbols")).tag(true)
            }
            .pickerStyle(.menu)

            Picker(String(localized: "map.editor.display.rotation", defaultValue: "Rotation"), selection: $rotationDegrees) {
                ForEach([0, 90, 180, 270], id: \.self) { degrees in
                    Text(verbatim: "\(degrees)°").tag(degrees)
                }
            }
            .pickerStyle(.menu)
        }
    }
}

/// Map options: display settings first, followed by the Valetudo actions that affect the
/// robot's map as a whole.
struct RobotMapView: View {
    @Bindable var connection: RobotConnection
    @State private var showsResetConfirmation = false

    /// Capabilities of which at least one must be present to show the Valetudo section.
    static let capabilities: Set<String> = ["MappingPassCapability", "MapResetCapability"]

    private var capabilities: Set<String> { connection.controls.capabilities }

    var body: some View {
        Form {
            MapDisplaySettingsSection()

            if !Self.capabilities.isDisjoint(with: capabilities) {
                Section {
                    if capabilities.contains("MappingPassCapability") {
                        Button {
                            Task {
                                await connection.perform(action: "start_mapping", capability: "MappingPassCapability")
                            }
                        } label: {
                            Label(String(localized: "map.mappingPass.start", defaultValue: "Start Mapping Pass"), systemImage: "map.fill")
                        }
                        .disabled(connection.isSendingCommand)
                    }

                    if capabilities.contains("MapResetCapability") {
                        Button(role: .destructive) {
                            showsResetConfirmation = true
                        } label: {
                            Label(String(localized: "map.reset.action", defaultValue: "Reset Map"), systemImage: "trash")
                        }
                        .disabled(connection.isSendingCommand)
                    }
                } header: {
                    Text(String(localized: "map.valetudoOptions.section", defaultValue: "Valetudo Options"))
                } footer: {
                    if capabilities.contains("MappingPassCapability") {
                        Text(String(localized: "map.mappingPass.description", defaultValue: "The robot explores all reachable areas and creates a new map."))
                    }
                }
            }
        }
        .navigationTitle(String(localized: "robot.options.map", defaultValue: "Map"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            String(localized: "map.reset.confirmation.title", defaultValue: "Reset Map?"),
            isPresented: $showsResetConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "map.reset.action", defaultValue: "Reset Map"), role: .destructive) {
                Task { await connection.resetMap() }
            }
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "map.reset.confirmation.message", defaultValue: "Are you sure you want to reset the map? The existing map will be permanently deleted."))
        }
    }
}
