// Setup of a Valetudo robot: automatic discovery on the local network and manual entry.

import Foundation
import SwiftUI

/// Robot setup as its own screen: without robots after onboarding, otherwise as a sheet
/// for adding further robots.
struct SetupView: View {
    /// Only set when adding further robots; without any robot, setup cannot be cancelled.
    var cancel: (() -> Void)?
    let completeSetup: (NewRobot) -> Void
    @State private var discovery = RobotDiscovery()

    var body: some View {
        NavigationStack {
            RobotSetupList(discovery: discovery, completeSetup: completeSetup, finish: cancel)
                .toolbar {
                    if let cancel {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .cancel, action: cancel)
                        }
                    }
                }
        }
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
    }
}

/// Navigation destinations within setup.
enum RobotSetupDestination: Hashable {
    case manual
    case discovered(DiscoveredRobot)
}

/// List of discovered robots plus manual entry. Shared by onboarding and `SetupView`;
/// the owner starts and stops discovery.
struct RobotSetupList: View {
    let discovery: RobotDiscovery
    let completeSetup: (NewRobot) -> Void
    /// Closes setup after an existing robot received a new address.
    var finish: (() -> Void)?
    @Environment(RobotStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var updatingRobotID: DiscoveredRobot.ID?
    @State private var errorMessage: String?
    /// Awaits confirmation before stored credentials are sent to a new address.
    @State private var pendingAddressChange: PendingAddressChange?

    var body: some View {
        Form {
            discoveredSection
            Section {
                NavigationLink(value: RobotSetupDestination.manual) {
                    OptionRow(
                        title: String(localized: "setup.manual.title", defaultValue: "Enter Address Manually"),
                        systemImage: "keyboard",
                        tint: SettingsTint.misc
                    )
                }
            } footer: {
                Text(String(
                    localized: "setup.manual.footer",
                    defaultValue: "Use this if your robot isn't found, for example because it's in a different network."
                ))
            }
        }
        .navigationTitle(String(localized: "setup.addRobot.title", defaultValue: "Add Robot"))
        .navigationDestination(for: RobotSetupDestination.self) { destination in
            switch destination {
            case .manual:
                RobotConnectionForm(discoveredRobot: nil, completeSetup: completeSetup)
            case .discovered(let robot):
                RobotConnectionForm(discoveredRobot: robot, completeSetup: completeSetup)
            }
        }
        .refreshable { discovery.restart() }
        .onChange(of: discovery.robots, initial: true) { _, robots in
            linkManuallyAddedRobots(robots)
        }
        .errorAlert(
            String(localized: "setup.connectionFailed.title", defaultValue: "Connection Failed"),
            message: $errorMessage
        )
        // The Bonjour ID is not secret; another device could use it to impersonate this
        // robot. The confirmation makes visible where the credentials are sent.
        .alert(
            String(
                localized: "setup.discovery.updateAddress.confirmation.title",
                defaultValue: "Change Address to \(pendingAddressChange?.newAddress ?? "")?"
            ),
            isPresented: Binding(
                get: { pendingAddressChange != nil },
                set: { if !$0 { pendingAddressChange = nil } }
            ),
            presenting: pendingAddressChange
        ) { change in
            Button(String(localized: "setup.discovery.updateAddress.confirmation.action", defaultValue: "Change")) {
                Task { await updateAddress(of: change.profile, to: change.robot) }
            }
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
        } message: { change in
            Text(String(
                localized: "setup.discovery.updateAddress.confirmation.message",
                defaultValue: "Kyklop will send your sign-in data to this address. Previously: \(change.oldAddress)"
            ))
        }
    }

    // MARK: - Discovered Robots

    @ViewBuilder
    private var discoveredSection: some View {
        Section {
            switch discovery.status {
            case .denied:
                statusMessage(
                    title: String(localized: "setup.discovery.denied.title", defaultValue: "No Local Network Access"),
                    message: String(
                        localized: "setup.discovery.denied.message",
                        defaultValue: "Kyklop can't find or reach your robot without local network access. Turn on Local Network for Kyklop in Settings."
                    ),
                    systemImage: "network.slash"
                )
                Button(String(localized: "setup.discovery.openSettings", defaultValue: "Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .noLocalNetwork:
                statusMessage(
                    title: String(localized: "setup.discovery.noWiFi.title", defaultValue: "No Wi-Fi Connection"),
                    message: String(
                        localized: "setup.discovery.noWiFi.message",
                        defaultValue: "Connect to the same Wi-Fi network as your robot to find it automatically."
                    ),
                    systemImage: "wifi.slash"
                )
            case .failed(let message):
                statusMessage(
                    title: String(localized: "setup.discovery.failed.title", defaultValue: "Search Unavailable"),
                    message: message,
                    systemImage: "exclamationmark.triangle"
                )
                Button(String(localized: "common.retry", defaultValue: "Try Again")) { discovery.restart() }
            case .idle, .searching:
                if discovery.robots.isEmpty {
                    emptySearchRows
                } else {
                    ForEach(discovery.robots) { robot in
                        robotRow(robot)
                    }
                }
            }
        } header: {
            HStack(spacing: 6) {
                Text(String(localized: "setup.discovery.section", defaultValue: "On This Network"))
                if discovery.status == .searching && !discovery.robots.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(String(localized: "setup.discovery.searching", defaultValue: "Searching for Robots…"))
                }
            }
        } footer: {
            Text(String(
                localized: "setup.discovery.footer",
                defaultValue: "Robot vacuums running Valetudo on your Wi-Fi appear here automatically."
            ))
        }
    }

    @ViewBuilder
    private var emptySearchRows: some View {
        if discovery.hasSearchedLongEnough {
            statusMessage(
                title: String(localized: "setup.discovery.empty.title", defaultValue: "No Robots Found"),
                message: String(
                    localized: "setup.discovery.empty.message",
                    defaultValue: "Make sure your robot is turned on and connected to the same Wi-Fi network."
                ),
                systemImage: "magnifyingglass"
            )
            Button(String(localized: "setup.discovery.searchAgain", defaultValue: "Search Again")) { discovery.restart() }
        } else {
            HStack(spacing: 12) {
                ProgressView()
                Text(String(localized: "setup.discovery.searching", defaultValue: "Searching for Robots…"))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Row for a discovered robot: already added, known under a new address, still
    /// resolving, or ready to set up.
    @ViewBuilder
    private func robotRow(_ robot: DiscoveredRobot) -> some View {
        let subtitle = robotSubtitle(robot)
        if let match = store.match(for: robot) {
            if match.addressMatches {
                OptionRow(title: robot.title, subtitle: subtitle, systemImage: "robotic.vacuum.fill") {
                    Label(String(localized: "setup.discovery.added", defaultValue: "Added"), systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                Button {
                    if store.configuration(for: match.robot).password.isEmpty {
                        Task { await updateAddress(of: match.robot, to: robot) }
                    } else {
                        pendingAddressChange = PendingAddressChange(profile: match.robot, robot: robot)
                    }
                } label: {
                    OptionRow(
                        title: store.title(for: match.robot),
                        subtitle: String(
                            localized: "setup.discovery.newAddress",
                            defaultValue: "New address found: \(robot.host ?? "")"
                        ),
                        systemImage: "robotic.vacuum.fill",
                        tint: .orange
                    ) {
                        if updatingRobotID == robot.id {
                            ProgressView()
                        } else {
                            Text(String(localized: "setup.discovery.updateAddress", defaultValue: "Update"))
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                }
                .tint(.primary)
                .disabled(updatingRobotID != nil)
                .accessibilityHint(String(
                    localized: "setup.discovery.updateAddress.hint",
                    defaultValue: "Saves the new address for this robot."
                ))
            }
        } else if robot.address == nil {
            OptionRow(title: robot.title, subtitle: subtitle, systemImage: "robotic.vacuum.fill") {
                ProgressView()
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(String(localized: "setup.discovery.resolving", defaultValue: "Determining Address…"))
        } else {
            NavigationLink(value: RobotSetupDestination.discovered(robot)) {
                OptionRow(title: robot.title, subtitle: subtitle, systemImage: "robotic.vacuum.fill")
            }
        }
    }

    private func robotSubtitle(_ robot: DiscoveredRobot) -> String {
        [robot.host, robot.version.map { "Valetudo \($0)" }]
            .compactMap(\.self)
            .joined(separator: " · ")
    }

    private func statusMessage(title: String, message: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions

    /// Adopts the new address of a known robot once it is reachable.
    private func updateAddress(of profile: RobotProfile, to robot: DiscoveredRobot) async {
        guard let address = robot.address else { return }
        updatingRobotID = robot.id
        defer { updatingRobotID = nil }
        let current = store.configuration(for: profile)
        let configuration = RobotConfiguration(address: address, username: current.username, password: current.password)
        do {
            try await configuration.verify()
            store.updateRobot(profile.id, configuration: configuration)
            store.select(profile.id)
            finish?()
        } catch {
            errorMessage = error.valetudoDisplayDescription
        }
    }

    /// Manually added robots receive their Valetudo ID once discovery finds them at their
    /// address, so they stay recognizable after an IP address change.
    private func linkManuallyAddedRobots(_ robots: [DiscoveredRobot]) {
        for robot in robots {
            guard let valetudoID = robot.valetudoID, let match = store.match(for: robot),
                  match.robot.valetudoID == nil else { continue }
            store.linkValetudoID(valetudoID, to: match.robot.id)
        }
    }
}

/// New address of a known robot that still needs to be confirmed.
private struct PendingAddressChange {
    let profile: RobotProfile
    let robot: DiscoveredRobot

    var newAddress: String { robot.host ?? robot.address ?? "" }
    var oldAddress: String { URL(string: profile.address)?.host() ?? profile.address }
}

/// Connection settings for a discovered or manually entered robot.
struct RobotConnectionForm: View {
    let discoveredRobot: DiscoveredRobot?
    let completeSetup: (NewRobot) -> Void
    @State private var address: String
    @State private var customName = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?
    @ScaledMetric(relativeTo: .title2) private var logoSize = 58.0

    init(discoveredRobot: DiscoveredRobot?, completeSetup: @escaping (NewRobot) -> Void) {
        self.discoveredRobot = discoveredRobot
        self.completeSetup = completeSetup
        _address = State(initialValue: discoveredRobot?.address ?? "")
    }

    private var configuration: RobotConfiguration {
        RobotConfiguration(enteredAddress: address, username: username, password: password)
    }

    var body: some View {
        Form {
            Section {
                header
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            RobotConnectionFields(address: $address, username: $username, password: $password) {
                Text(String(localized: "setup.network.footer", defaultValue: "The connection is made directly over your local network."))
            }
            Section {
                LabeledContent(String(localized: "robotInfo.name", defaultValue: "Name")) {
                    TextField(
                        discoveredRobot?.modelName ?? String(localized: "robotInfo.name.placeholder", defaultValue: "Unnamed"),
                        text: $customName
                    )
                    .multilineTextAlignment(.trailing)
                }
            } footer: {
                Text(String(
                    localized: "robot.connectionAndName.name.explanation",
                    defaultValue: "If you like, you can give your robot a name."
                ))
            }
            Section {
                Button { Task { await connect() } } label: {
                    // Plain Text instead of Label: inside a Form, Label reserves space for
                    // the icon column, which pushes the title off-center.
                    Text(String(localized: "setup.connect", defaultValue: "Connect"))
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .leading) {
                            if isConnecting {
                                ProgressView()
                            }
                        }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!configuration.isAddressValid || isConnecting)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
            .listRowBackground(Color.clear)
        }
        .navigationTitle(
            discoveredRobot?.title ?? String(localized: "setup.manual.navigationTitle", defaultValue: "Manual Setup")
        )
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isConnecting)
        .errorAlert(
            String(localized: "setup.connectionFailed.title", defaultValue: "Connection Failed"),
            message: $errorMessage
        )
    }

    @ViewBuilder
    private var header: some View {
        VStack(spacing: 14) {
            if let discoveredRobot {
                Image(systemName: "robotic.vacuum.fill")
                    .font(.system(size: logoSize * 0.6))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: logoSize, height: logoSize)
                    .accessibilityHidden(true)
                Text(discoveredRobot.title).font(.title2.bold())
                Text(String(
                    localized: "setup.discovered.instructions",
                    defaultValue: "Found on your network. If you've set up a sign-in for Valetudo, enter it below."
                ))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            } else {
                Image("kyklop_blue")
                    .resizable()
                    .scaledToFit()
                    .frame(width: logoSize, height: logoSize)
                    .accessibilityHidden(true)
                Text(String(localized: "setup.title", defaultValue: "Connect to Valetudo")).font(.title2.bold())
                Text(String(localized: "setup.address.instructions", defaultValue: "Enter the local address of your robot vacuum."))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func connect() async {
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        do {
            try await configuration.verify()
            completeSetup(NewRobot(
                configuration: configuration,
                customName: customName.trimmingCharacters(in: .whitespacesAndNewlines),
                // The ID only applies as long as the discovered address was not changed.
                valetudoID: configuration.address == discoveredRobot?.address ? discoveredRobot?.valetudoID : nil
            ))
        } catch { errorMessage = error.valetudoDisplayDescription }
    }
}

/// Input fields for address and sign-in, shared by setup and editing an existing robot.
struct RobotConnectionFields<Footer: View>: View {
    @Binding var address: String
    @Binding var username: String
    @Binding var password: String
    @ViewBuilder var footer: Footer

    var body: some View {
        Section {
            LabeledContent(String(localized: "robot.connectionAndName.address", defaultValue: "Address")) {
                TextField(String(localized: "setup.address.placeholder", defaultValue: "e.g. http://192.168.1.50"), text: $address)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }
        } header: {
            Text(String(localized: "setup.robot.section", defaultValue: "Robot"))
        } footer: {
            footer
        }
        Section {
            TextField(String(localized: "setup.username", defaultValue: "Username"), text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(String(localized: "setup.password", defaultValue: "Password"), text: $password)
                .textContentType(.password)
        } header: {
            Text(String(localized: "setup.credentials.section", defaultValue: "Sign-In (Optional)"))
        } footer: {
            // Valetudo only offers HTTP Basic Auth.
            Text(String(
                localized: "setup.credentials.footer",
                defaultValue: "Valetudo transmits the sign-in unencrypted. Use a password that you don't use anywhere else."
            ))
        }
    }
}

extension RobotConfiguration {
    /// Takes form input; address and user name are trimmed of surrounding whitespace.
    init(enteredAddress address: String, username: String, password: String) {
        self.init(
            address: address.trimmingCharacters(in: .whitespacesAndNewlines),
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password
        )
    }

    /// Credentials in the address (`http://user:pass@host`) are not allowed: the address is
    /// stored unencrypted in UserDefaults and used for the link to the web interface.
    var isAddressValid: Bool {
        guard let components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              components.host?.isEmpty == false,
              components.user == nil, components.password == nil else { return false }
        return true
    }

    /// Checks that the robot is reachable with these settings and sign-in succeeds.
    func verify() async throws {
        _ = try await ValetudoClient().fetchSnapshot(configuration: self)
    }
}

#Preview("Roboter hinzufügen") {
    SetupView(cancel: {}) { _ in }
        .environment(RobotStore())
}
