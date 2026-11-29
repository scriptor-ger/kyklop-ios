// Robot info screen: device information and statistics, renaming the robot, editing its
// connection settings and removing it from the app.

import SwiftUI

/// Device information, statistics and connection management for the active robot.
struct RobotAboutView: View {
    @Bindable var connection: RobotConnection
    let removeRobot: () -> Void

    /// Live values are only shown while connected; otherwise they could be stale.
    private var isConnected: Bool {
        connection.errorMessage == nil
    }

    /// Without a connection, `refreshTotalStatistics` returns an empty list and the
    /// section would show a loading indicator forever.
    private var hasStatistics: Bool {
        isConnected && connection.controls.capabilities.contains("TotalStatisticsCapability")
    }

    var body: some View {
        List {
            Section {
                LabeledContent(String(localized: "robotInfo.name", defaultValue: "Name")) {
                    TextField(String(localized: "robotInfo.name.placeholder", defaultValue: "Unnamed"), text: $connection.customName)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent(
                    String(localized: "robotInfo.model", defaultValue: "Model"),
                    value: (isConnected ? connection.robotInfo?.modelName : nil) ?? connection.lastKnownModelName ?? "–"
                )
                LabeledContent(
                    String(localized: "robotInfo.manufacturer", defaultValue: "Manufacturer"),
                    value: (isConnected ? connection.robotInfo?.manufacturer : nil) ?? "–"
                )
                NavigationLink {
                    RobotConnectionEditView(robotID: connection.robotID, original: connection.configuration)
                } label: {
                    LabeledContent(
                        String(localized: "robot.connectionAndName.address", defaultValue: "Address"),
                        value: connection.configuration.address
                    )
                }
                LabeledContent(
                    String(localized: "robotInfo.valetudoVersion", defaultValue: "Valetudo Version"),
                    value: (isConnected ? connection.valetudoVersion : nil) ?? "–"
                )
                Toggle(
                    String(localized: "robotInfo.automaticUpdateCheck", defaultValue: "Automatic Update Check"),
                    isOn: $connection.isAutomaticUpdateCheckEnabled
                )
            } footer: {
                Text(String(
                    localized: "robotInfo.automaticUpdateCheck.footer",
                    defaultValue: "If the app checks for updates automatically, your robot asks Valetudo's GitHub server once a month whether updates are available."
                ))
            }

            // The section is omitted if the robot provides no values.
            if hasStatistics, connection.totalStatistics?.isEmpty != true {
                Section(String(localized: "robotInfo.statistics.section", defaultValue: "Statistics")) {
                    if let statistics = connection.totalStatistics {
                        ForEach(statistics) { statistic in
                            LabeledContent(statisticTitle(statistic.type), value: statisticValue(statistic))
                        }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
            }

            RobotRemoveSection(removeRobot: removeRobot)
        }
        .navigationTitle(String(localized: "robotInfo.about", defaultValue: "Robot Info"))
        .navigationBarTitleDisplayMode(.inline)
        // Loading errors intentionally do not show an alert here: `refresh` only sets
        // `errorMessage`, and statistics load error-tolerantly.
        .refreshable {
            await connection.refresh()
            if hasStatistics {
                await connection.refreshTotalStatistics()
            }
        }
        // Runs again as soon as statistics become available, e.g. when the connection
        // returns; otherwise the loading indicator would remain.
        .task(id: hasStatistics) {
            if hasStatistics {
                await connection.refreshTotalStatistics()
            }
        }
    }

    private func statisticTitle(_ type: String) -> String {
        switch type {
        case "count": String(localized: "robotInfo.statistics.cleanups", defaultValue: "Cleanups")
        case "time": String(localized: "robotInfo.statistics.time", defaultValue: "Cleaning Time")
        case "area": String(localized: "robotInfo.statistics.area", defaultValue: "Cleaned Area")
        default: type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Valetudo reports time in seconds and area in square centimeters.
    private func statisticValue(_ statistic: RobotStatistic) -> String {
        switch statistic.type {
        case "count": statistic.value.formatted(.number.precision(.fractionLength(0)))
        case "time": Duration.seconds(statistic.value).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        case "area": Measurement(value: statistic.value / 10_000, unit: UnitArea.squareMeters).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
        )
        default: statistic.value.formatted()
        }
    }
}

/// Edits a robot's address and sign-in. Only settings that pass the connection check are
/// saved, as during initial setup.
private struct RobotConnectionEditView: View {
    let robotID: UUID
    /// The connection is recreated on every change, so its configuration always matches
    /// the stored one.
    let original: RobotConfiguration
    @Environment(RobotStore.self) private var store
    @State private var address: String
    @State private var username: String
    @State private var password: String
    @State private var isVerifying = false
    @State private var errorMessage: String?

    init(robotID: UUID, original: RobotConfiguration) {
        self.robotID = robotID
        self.original = original
        _address = State(initialValue: original.address)
        _username = State(initialValue: original.username)
        _password = State(initialValue: original.password)
    }

    private var configuration: RobotConfiguration {
        RobotConfiguration(enteredAddress: address, username: username, password: password)
    }

    var body: some View {
        Form {
            RobotConnectionFields(address: $address, username: $username, password: $password) {
                Text(String(
                    localized: "robotInfo.connection.staticAddress.footer",
                    defaultValue: "Tip: Assign a fixed IP address to the robot in your router so its address doesn't change."
                ))
            }
        }
        .navigationTitle(String(localized: "robot.connectionAndName.address", defaultValue: "Address"))
        .navigationBarTitleDisplayMode(.inline)
        // The view stays in place during verification so no result is applied unnoticed
        // after leaving it.
        .navigationBarBackButtonHidden(isVerifying)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isVerifying {
                    ProgressView()
                } else {
                    Button(role: .confirm) {
                        Task { await save() }
                    }
                    .disabled(!configuration.isAddressValid || configuration == original)
                }
            }
        }
        .errorAlert(
            String(localized: "setup.connectionFailed.title", defaultValue: "Connection Failed"),
            message: $errorMessage
        )
    }

    private func save() async {
        isVerifying = true
        errorMessage = nil
        defer { isVerifying = false }
        do {
            try await configuration.verify()
            // The main interface is then rebuilt with the new settings and returns
            // to the tab's root page.
            store.updateRobot(robotID, configuration: configuration)
        } catch {
            errorMessage = error.valetudoDisplayDescription
        }
    }
}

/// Removes the robot from the app after confirmation.
private struct RobotRemoveSection: View {
    let removeRobot: () -> Void
    @State private var showsRemoveConfirmation = false

    var body: some View {
        Section {
            Button(
                String(localized: "robotInfo.connection.remove", defaultValue: "Remove Robot"),
                role: .destructive
            ) {
                showsRemoveConfirmation = true
            }
        }
        // Same confirmation style as resetting a consumable and deleting a routine.
        .alert(
            String(localized: "robotInfo.connection.remove.confirmation.title", defaultValue: "Remove Robot?"),
            isPresented: $showsRemoveConfirmation
        ) {
            Button(String(localized: "common.remove", defaultValue: "Remove"), role: .destructive, action: removeRobot)
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(
                localized: "robotInfo.connection.remove.confirmation.message",
                defaultValue: "The robot's address, sign-in data and settings will be removed from this app."
            ))
        }
    }
}
