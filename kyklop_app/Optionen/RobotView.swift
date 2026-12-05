// Options tab: favorite options and quirks, links to all robot options, and app information.

import SwiftUI

/// Root page of the Options tab.
struct RobotView: View {
    @Bindable var connection: RobotConnection
    @State private var showsUpdate = false
    @StoredIDSet(.favoriteQuirks) private var favoriteQuirkIDs: Set<String>
    @StoredIDSet(.favoriteRobotOptions) private var favoriteOptionIDs: Set<String>
    let removeRobot: () -> Void

    private var favoriteQuirks: [RobotQuirk] {
        connection.quirks.filter { favoriteQuirkIDs.contains($0.id) }
    }

    /// Options the robot supports, with Locate first.
    private var availableRobotOptions: [RobotOption] {
        var result = connection.controls.capabilities.contains(RobotOption.locate.id) ? [RobotOption.locate] : []
        result += connection.controls.capabilities
            .filter { RobotOptionsView.optionCapabilities.contains($0) }
            .map {
                RobotOption(
                    id: $0,
                    title: RobotOptionsView.title(for: $0),
                    systemImage: RobotOptionsView.image(for: $0),
                    kind: RobotOptionsView.kind(for: $0),
                    category: RobotOptionsView.category(for: $0),
                    explanation: RobotOptionsView.explanation(for: $0)
                )
            }
        return result
    }

    private var favoriteRobotOptions: [RobotOption] {
        availableRobotOptions
            .filter { favoriteOptionIDs.contains($0.id) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var hasFavorites: Bool {
        !favoriteQuirks.isEmpty || !favoriteRobotOptions.isEmpty
    }

    private var availableOptionCategories: [RobotOptionCategory] {
        RobotOptionCategory.allCases.filter { category in
            (category == .general && connection.controls.capabilities.contains(RobotOption.locate.id)) ||
                connection.controls.capabilities.contains { capability in
                RobotOptionsView.optionCapabilities.contains(capability) &&
                    RobotOptionsView.category(for: capability) == category
            }
        }
    }

    private var isConnected: Bool {
        connection.errorMessage == nil
    }

    var body: some View {
        NavigationStack {
            List {
                if isConnected && hasFavorites {
                    Section(String(localized: "robot.favorites.section", defaultValue: "Favorites")) {
                        ForEach(favoriteRobotOptions) { option in
                            favoriteOptionRow(option)
                                .favoriteActions(isFavorite: true, showsBadge: false) {
                                    favoriteOptionIDs.remove(option.id)
                                }
                        }

                        ForEach(favoriteQuirks) { quirk in
                            favoriteQuirkRow(quirk)
                                .favoriteActions(isFavorite: true, showsBadge: false) {
                                    favoriteQuirkIDs.remove(quirk.id)
                                }
                        }
                    }
                }

                // Without a connection, the section only contains the link to Robot Info.
                Section {
                    if isConnected {
                        ForEach(availableOptionCategories) { category in
                            NavigationLink {
                                RobotOptionsView(connection: connection, category: category)
                            } label: {
                                OptionRow(
                                    title: category.title,
                                    systemImage: category.systemImage,
                                    tint: category.color
                                )
                            }
                        }

                        if connection.controls.capabilities.contains("QuirksCapability") {
                            NavigationLink {
                                AllQuirksView(connection: connection)
                            } label: {
                                OptionRow(
                                    title: String(localized: "robot.quirks.openAll", defaultValue: "Quirks"),
                                    systemImage: "switch.2",
                                    tint: SettingsTint.quirk
                                )
                            }
                        }

                        NavigationLink {
                            RobotMapView(connection: connection)
                        } label: {
                            OptionRow(
                                title: String(localized: "robot.options.map", defaultValue: "Map"),
                                systemImage: "map.fill"
                            )
                        }
                    }

                    NavigationLink {
                        RobotAboutView(connection: connection, removeRobot: removeRobot)
                    } label: {
                        OptionRow(
                            title: String(localized: "robotInfo.about", defaultValue: "Robot Info"),
                            systemImage: "info.circle"
                        )
                    }
                } header: {
                    if isConnected {
                        Text(String(localized: "robot.allOptions.section", defaultValue: "Robot Options"))
                    }
                }

                // Legal information stays reachable without a connection.
                Section(String(localized: "robot.kyklop.section", defaultValue: "Kyklop")) {
                    NavigationLink {
                        PrivacyPolicyView()
                    } label: {
                        OptionRow(
                            title: String(localized: "legal.privacy.title", defaultValue: "Privacy"),
                            systemImage: "hand.raised.fill"
                        )
                    }

                    NavigationLink {
                        LegalNoticeView()
                    } label: {
                        OptionRow(
                            title: String(localized: "legal.notice.title", defaultValue: "Legal Notice"),
                            systemImage: "doc.text.fill"
                        )
                    }

                    NavigationLink {
                        LicensesView()
                    } label: {
                        OptionRow(
                            title: String(localized: "legal.licenses.title", defaultValue: "Licenses"),
                            systemImage: "checkmark.seal.fill"
                        )
                    }
                }

                // Without a connection, the links above stay usable so "Remove Robot" and the
                // legal information remain reachable. The message follows them in the same list
                // instead of covering them.
                if let errorMessage = connection.errorMessage {
                    Section {
                        ConnectionUnavailableView(message: errorMessage, style: .section) {
                            await connection.refresh()
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle(String(localized: "robot.title", defaultValue: "Options"))
            .accentBackButton()
            .toolbar {
                RobotSwitcherToolbarItem(connection: connection)
                if isConnected {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showsUpdate = true
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .accessibilityLabel(
                            connection.isValetudoUpdateAvailable
                                ? String(localized: "updater.available", defaultValue: "Update Available")
                                : String(localized: "updater.title", defaultValue: "Valetudo Update")
                        )
                    }
                }
            }
            .refreshable {
                await connection.refresh()
                Task { await connection.refreshQuirks() }
            }
            .task {
                await connection.refreshQuirks()
                await connection.refreshRobotOptions(favoriteRobotOptions.filter { $0.valueField != nil }.map(\.id))
            }
            .sheet(isPresented: $showsUpdate) {
                NavigationStack {
                    ValetudoUpdateView(connection: connection)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button {
                                    showsUpdate = false
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .accessibilityLabel(String(localized: "common.close", defaultValue: "Close"))
                            }
                        }
                }
            }
        }
    }

    /// Simple options are controlled inline; volume and other options open their detail view.
    @ViewBuilder
    private func favoriteOptionRow(_ option: RobotOption) -> some View {
        switch option.kind {
        case .toggle:
            RobotOptionToggleRow(connection: connection, option: option)
        case .selection:
            RobotOptionSelectionRow(connection: connection, option: option)
        case .trigger:
            RobotOptionTriggerRow(connection: connection, option: option)
        case .volume, .misc:
            NavigationLink {
                RobotOptionDetailView(connection: connection, option: option)
            } label: {
                RobotOptionNavigationRow(option: option, value: displayValue(for: option))
            }
        }
    }

    private func favoriteQuirkRow(_ quirk: RobotQuirk) -> some View {
        QuirkRow(connection: connection, quirk: quirk)
    }

    private func displayValue(for option: RobotOption) -> String? {
        guard let field = option.valueField,
              let value = connection.robotOptionStates[option.id]?[field] else { return nil }
        return RobotOptionsView.displayText(for: value, option: option)
    }
}

