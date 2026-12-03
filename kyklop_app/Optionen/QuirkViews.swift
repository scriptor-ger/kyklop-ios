// Lists the robot's Valetudo quirks and lets them be changed directly.

import SwiftUI

/// All quirks, grouped into robot and dock.
struct AllQuirksView: View {
    @Bindable var connection: RobotConnection

    private var robotQuirks: [RobotQuirk] {
        connection.quirks.filter { !$0.belongsToStation }
    }

    private var stationQuirks: [RobotQuirk] {
        connection.quirks.filter(\.belongsToStation)
    }

    var body: some View {
        List {
            if !robotQuirks.isEmpty {
                QuirkSection(
                    title: String(localized: "quirks.robot.section", defaultValue: "Robot"),
                    quirks: robotQuirks,
                    connection: connection
                )
            }

            if !stationQuirks.isEmpty {
                QuirkSection(
                    title: String(localized: "quirks.dock.section", defaultValue: "Dock"),
                    quirks: stationQuirks,
                    connection: connection
                )
            }
        }
        .navigationTitle(String(localized: "quirks.title", defaultValue: "Quirks"))
        .overlay {
            if connection.isLoadingQuirks {
                ProgressView()
            } else if connection.quirks.isEmpty {
                ContentUnavailableView(
                    String(localized: "quirks.empty.title", defaultValue: "No Quirks"),
                    systemImage: "switch.2"
                )
            }
        }
        .refreshable { await connection.refreshQuirks() }
        .task { await connection.refreshQuirks() }
    }
}

/// A section of quirk rows that can be marked as favorites.
struct QuirkSection: View {
    let title: String
    let quirks: [RobotQuirk]
    @Bindable var connection: RobotConnection
    @StoredIDSet(.favoriteQuirks) private var favoriteIDs: Set<String>

    var body: some View {
        Section {
            ForEach(quirks) { quirk in
                QuirkRow(connection: connection, quirk: quirk)
                    .favoriteActions(isFavorite: favoriteIDs.contains(quirk.id)) {
                        favoriteIDs.toggle(quirk.id)
                    }
            }
        } header: {
            Text(title)
        } footer: {
            Text(String(
                localized: "robot.options.favoriteHint",
                defaultValue: "Touch and hold an option or swipe left to add it as a favorite."
            ))
        }
    }
}

/// A single quirk, shown as a run button, toggle or menu depending on its options.
struct QuirkRow: View {
    @Bindable var connection: RobotConnection
    let quirk: RobotQuirk
    @State private var isExecuting = false
    /// Local picker selection; falls back to the first option if Valetudo reports a value
    /// that is not among the options.
    @State private var selectedOption: String

    init(connection: RobotConnection, quirk: RobotQuirk) {
        self.connection = connection
        self.quirk = quirk
        _selectedOption = State(
            initialValue: quirk.options.contains(quirk.value)
                ? quirk.value
                : quirk.options.first ?? quirk.value
        )
    }

    private var title: String {
        ValetudoDisplayText.quirkTitle(id: quirk.id, fallbackTitle: quirk.title)
    }

    private var description: String? {
        quirk.description.isEmpty
            ? nil
            : ValetudoQuirkText.description(id: quirk.id, fallback: quirk.description)
    }

    var body: some View {
        OptionRow(
            title: title,
            subtitle: description,
            systemImage: quirkImage(quirk),
            tint: SettingsTint.quirk
        ) {
            control
        }
        .disabled(isExecuting)
        .onChange(of: quirk.value) { _, newValue in
            guard quirk.options.contains(newValue), selectedOption != newValue else { return }
            selectedOption = newValue
        }
    }

    @ViewBuilder
    private var control: some View {
        if quirk.isTrigger {
            OptionRunButton(accessibilityLabel: title) {
                await execute(quirk.triggerValue)
            }
        } else if let values = quirk.toggleValues {
            Toggle(title, isOn: Binding(
                get: { quirk.value == values.enabled },
                set: { enabled in
                    Task { await execute(enabled ? values.enabled : values.disabled) }
                }
            ))
            .labelsHidden()
            .accessibilityLabel(title)
        } else {
            Picker(
                String(localized: "quirks.action.select", defaultValue: "Select Action"),
                selection: $selectedOption
            ) {
                ForEach(quirk.options, id: \.self) { option in
                    Text(ValetudoQuirkText.option(option)).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityLabel(title)
            .onChange(of: selectedOption) { _, newValue in
                guard newValue != quirk.value else { return }
                Task { await execute(newValue) }
            }
        }
    }

    /// Returns whether Valetudo accepted the value.
    @discardableResult
    private func execute(_ value: String) async -> Bool {
        isExecuting = true
        await connection.setQuirk(quirk, value: value)
        if let refreshedQuirk = connection.quirks.first(where: { $0.id == quirk.id }),
           refreshedQuirk.options.contains(refreshedQuirk.value) {
            selectedOption = refreshedQuirk.value
        }
        isExecuting = false
        return connection.commandErrorMessage == nil
    }
}
