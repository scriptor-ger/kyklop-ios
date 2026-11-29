// Cleaning tab home screen: robot status, presets, area selection and cleaning controls.

import SwiftUI

/// Root page of the Cleaning tab. Which control buttons appear depends on the status
/// Valetudo reports.
struct HomeView: View {
    @Bindable var connection: RobotConnection
    @State private var showsNotifications = false
    @State private var isStartingCleaning = false
    @StoredIDSet(.readEvents) private var readEventKeys: Set<String>
    @StoredIDSet(.dismissedEvents) private var dismissedEventKeys: Set<String>

    private var hasNotifications: Bool { connection.events.contains { !readEventKeys.contains($0.id) && !dismissedEventKeys.contains($0.id) } }
    private var robotStatus: String { connection.snapshot?.status.lowercased() ?? "unknown" }
    private var isResumable: Bool { connection.snapshot?.statusFlag?.lowercased() == "resumable" }
    private var canStart: Bool { ["idle", "docked", "paused", "error"].contains(robotStatus) }
    private var canPause: Bool { connection.isRobotOperationActive }
    private var canStop: Bool { robotStatus != "unknown" && (isResumable || (robotStatus != "idle" && robotStatus != "docked")) }
    private var canReturnToDock: Bool { ["idle", "error", "paused"].contains(robotStatus) }
    /// After a pause or error, the start button resumes the current cleaning.
    private var startsByResuming: Bool { isResumable || ["paused", "error"].contains(robotStatus) }
    /// Show a title only if the start button is the only button and starts a new cleaning.
    private var showsStartTitle: Bool { !startsByResuming && !canPause && !canStop && !canReturnToDock }

    var body: some View {
        NavigationStack {
            Group {
                if let errorMessage = connection.errorMessage {
                    ConnectionUnavailableView(message: errorMessage) {
                        await connection.refresh()
                    }
                } else {
                    homeList
                }
            }
            .navigationTitle(String(localized: "cleaning.title", defaultValue: "Cleaning"))
            .accentBackButton()
            .toolbar {
                RobotSwitcherToolbarItem(connection: connection)
                ToolbarItem(placement: .primaryAction) {
                    Button { showsNotifications = true } label: {
                        Image(systemName: hasNotifications ? "bell.badge" : "bell")
                    }
                    .accessibilityLabel(String(localized: "notifications.title", defaultValue: "Notifications"))
                }
            }
            .task {
                await connection.refreshEvents()
            }
            // On first launch the capabilities are not cached yet; once they are loaded,
            // consumables are fetched as well.
            .task(id: connection.controls.capabilities.contains("ConsumableMonitoringCapability")) {
                await connection.refreshConsumables()
            }
            .sheet(isPresented: $showsNotifications) {
                NotificationsView(connection: connection)
            }
        }
    }

    private var homeList: some View {
        List {
            Section {
                statusCard
            }

            // An empty section would only show its header.
            if hasPresetOptions {
                presetSection
            }

            Section {
                areaLink
            }

            Section {
                VStack(spacing: 12) {
                    cleaningActions
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if showsContextualStationStatus {
                Section(String(localized: "dock.title", defaultValue: "Dock")) {
                    contextualStationRow
                }
            }
        }
        .refreshable {
            await connection.refresh()
            Task { await connection.refreshEvents() }
        }
    }

    private var hasPresetOptions: Bool {
        let controls = connection.controls
        return !controls.operationModes.isEmpty || !controls.fanSpeeds.isEmpty || !controls.waterGrades.isEmpty
    }

    private var presetSection: some View {
        Section(String(localized: "cleaning.options.title", defaultValue: "Options")) {
            PresetPicker(
                title: String(localized: "cleaning.operationMode", defaultValue: "Mode"),
                systemImage: "dial.medium",
                options: connection.controls.operationModes,
                selection: connection.snapshot?.selectedPresets["operation_mode"]
            ) {
                await connection.selectPreset($0, capability: "OperationModeControlCapability")
            }
            PresetPicker(
                title: String(localized: "cleaning.fanSpeed", defaultValue: "Suction Level"),
                systemImage: "fan.fill",
                options: connection.controls.fanSpeeds,
                selection: connection.snapshot?.selectedPresets["fan_speed"]
            ) {
                await connection.selectPreset($0, capability: "FanSpeedControlCapability")
            }
            PresetPicker(
                title: String(localized: "cleaning.waterLevel", defaultValue: "Water Level"),
                systemImage: "drop.fill",
                options: connection.controls.waterGrades,
                selection: connection.snapshot?.selectedPresets["water_grade"]
            ) {
                await connection.selectPreset($0, capability: "WaterUsageControlCapability")
            }
        }
    }

    @ViewBuilder
    private var statusCard: some View {
        // Without a connection the detail view has nothing to show, so there is no link.
        if connection.isConnected {
            NavigationLink {
                RobotOverviewView(connection: connection)
            } label: {
                RobotStatusCard(connection: connection)
                    .contentShape(Rectangle())
            }
        } else {
            RobotStatusCard(connection: connection)
        }
    }

    private var areaLink: some View {
        NavigationLink {
            HomeRoomSelectionView(connection: connection)
        } label: {
            OptionRow(
                title: String(localized: "cleaning.area.title", defaultValue: "Area"),
                systemImage: SegmentSymbol.fallbackName
            ) {
                Text(cleaningSelectionSummary)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Drops the start button's title if the buttons do not fit side by side.
    private var cleaningActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                cleaningActionButtons(showsTitle: showsStartTitle)
            }
            HStack(spacing: 12) {
                cleaningActionButtons(showsTitle: false)
            }
        }
    }

    @ViewBuilder
    private func cleaningActionButtons(showsTitle: Bool) -> some View {
        if canStart {
            Button {
                Task {
                    isStartingCleaning = true
                    if startsByResuming {
                        await connection.perform(action: "start", capability: "BasicControlCapability")
                    } else {
                        await startConfiguredCleaning()
                    }
                    isStartingCleaning = false
                }
            } label: {
                HStack(spacing: 8) {
                    if isStartingCleaning {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.title2)
                    }
                    if showsTitle {
                        Text(startButtonTitle)
                            .font(.caption.bold())
                    }
                }
                .font(showsTitle ? .title2 : .title)
                .frame(maxWidth: .infinity, minHeight: 28)
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityLabel(startButtonTitle)
            .disabled(connection.isSendingCommand || isStartingCleaning)
        }
        if canPause {
            actionButton(title: String(localized: "cleaning.pause", defaultValue: "Pause"), image: "pause.fill", action: "pause", capability: "BasicControlCapability")
        } else if canStop {
            actionButton(title: String(localized: "cleaning.stop", defaultValue: "Stop"), image: "stop.fill", action: "stop", capability: "BasicControlCapability")
        }
        if canPause && canStop {
            actionButton(title: String(localized: "cleaning.stop", defaultValue: "Stop"), image: "stop.fill", action: "stop", capability: "BasicControlCapability")
        }
        if canReturnToDock {
            actionButton(title: String(localized: "cleaning.returnToDock", defaultValue: "Dock"), image: "house.fill", action: "home", capability: "BasicControlCapability")
        }
    }

    private var startButtonTitle: String {
        if isStartingCleaning {
            return String(localized: "cleaning.starting", defaultValue: "Starting…")
        }
        return startsByResuming
            ? String(localized: "cleaning.resume", defaultValue: "Resume")
            : String(localized: "cleaning.start", defaultValue: "Start")
    }

    /// Area and, from two passes on, their count, e.g. "3 Rooms · 2×".
    private var cleaningSelectionSummary: String {
        let iterations = connection.cleaningIterations(for: connection.cleaningSelectionMode)
        let hasArea = connection.cleaningSelectionMode != .zone || connection.selectedZoneStart != nil
        guard iterations > 1, hasArea else { return cleaningAreaSummary }
        return String(
            localized: "cleaning.area.summaryWithIterations",
            defaultValue: "\(cleaningAreaSummary) · \(CleaningIterationsMenu.title(for: iterations))"
        )
    }

    private var cleaningAreaSummary: String {
        switch connection.cleaningSelectionMode {
        case .rooms:
            return connection.selectedSegmentIDs.isEmpty
                ? String(localized: "rooms.all", defaultValue: "All Rooms")
                : String(localized: "rooms.selectedCount", defaultValue: "\(connection.selectedSegmentIDs.count) Rooms")
        case .zone:
            return connection.selectedZoneStart == nil ? String(localized: "cleaning.zone.none", defaultValue: "No Zone") : String(localized: "cleaning.zone", defaultValue: "Zone")
        case .point:
            return connection.selectedTarget == nil ? String(localized: "cleaning.target.none", defaultValue: "No Target") : String(localized: "cleaning.target", defaultValue: "Target")
        }
    }

    private func startConfiguredCleaning() async {
        await connection.startConfiguredCleaning()
    }

    private func actionButton(title: String, image: String, action: String, capability: String) -> some View {
        Button {
            Task { await connection.perform(action: action, capability: capability) }
        } label: {
            Image(systemName: image)
                .font(.title)
                .frame(maxWidth: .infinity, minHeight: 28)
                .padding(.vertical, 8)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityLabel(title)
        .disabled(connection.isSendingCommand)
    }

    private var dockStatus: String {
        connection.snapshot?.dockStatus?.lowercased() ?? "idle"
    }

    /// Dock status is shown only while the dock is busy and the robot is not cleaning.
    private var showsContextualStationStatus: Bool {
        !canPause && ["cleaning", "drying", "emptying", "pause", "error"].contains(dockStatus)
    }

    @ViewBuilder
    private var contextualStationRow: some View {
        let capabilities = connection.controls.capabilities
        HStack {
            Label(stationStatusTitle(dockStatus), systemImage: stationStatusImage(dockStatus))
            Spacer()
            if dockStatus == "cleaning", capabilities.contains("MopDockCleanManualTriggerCapability") {
                CompactActionButton(
                    systemImage: "stop.fill",
                    accessibilityLabel: String(localized: "cleaning.stop", defaultValue: "Stop"),
                    isDisabled: connection.isSendingCommand
                ) {
                    await connection.perform(
                        action: "stop",
                        capability: "MopDockCleanManualTriggerCapability"
                    )
                    return connection.commandErrorMessage == nil
                }
            } else if dockStatus == "drying", capabilities.contains("MopDockDryManualTriggerCapability") {
                CompactActionButton(
                    systemImage: "stop.fill",
                    accessibilityLabel: String(localized: "cleaning.stop", defaultValue: "Stop"),
                    isDisabled: connection.isSendingCommand
                ) {
                    await connection.perform(
                        action: "stop",
                        capability: "MopDockDryManualTriggerCapability"
                    )
                    return connection.commandErrorMessage == nil
                }
            }
        }
    }

}
