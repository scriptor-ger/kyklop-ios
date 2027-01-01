// Consumables, dock components and the robot status card with their overview screens.

import SwiftUI

/// List of the robot's consumables.
struct ConsumablesView: View {
    @Bindable var connection: RobotConnection
    var body: some View {
        List(connection.consumables) { item in
            NavigationLink {
                ConsumableDetailView(connection: connection, consumable: item)
            } label: {
                ConsumableRow(consumable: item)
            }
        }
        .navigationTitle(String(localized: "consumables.title", defaultValue: "Consumables"))
        .accentBackButton()
        .overlay { if connection.isLoadingConsumables { ProgressView() } else if connection.consumables.isEmpty { ContentUnavailableView(String(localized: "consumables.empty.title", defaultValue: "No Consumable Data"), systemImage: "wrench.and.screwdriver") } }
        .refreshable { await connection.refreshConsumables() }
        .task { await connection.refreshConsumables() }
    }
}

/// A consumable with icon, name and remaining life.
struct ConsumableRow: View {
    let consumable: RobotConsumable
    @ScaledMetric(relativeTo: .body) private var iconWidth = 30.0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: consumableImage(consumable))
                .foregroundStyle(AppTheme.accent)
                .frame(width: iconWidth)

            VStack(alignment: .leading, spacing: 8) {
                Text(consumableTitle(consumable))
                    .font(.body.weight(.medium))

                ConsumableProgressView(percentage: consumable.percentage)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Remaining life as percentage and progress bar; consumables without a percentage show a hint.
struct ConsumableProgressView: View {
    let percentage: Double?

    var body: some View {
        if let percentage {
            VStack(alignment: .trailing, spacing: 4) {
                Text(percentage, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                ProgressView(value: percentage, total: 1)
                    .tint(progressColor(for: percentage))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "consumables.remainingLife.accessibilityLabel", defaultValue: "Remaining Life"))
            .accessibilityValue(Text(percentage, format: .percent.precision(.fractionLength(0))))
        } else {
            Text(String(localized: "consumables.runtime.unavailable", defaultValue: "Runtime Unavailable"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Red at 10 % or less, orange at 25 % or less.
    private func progressColor(for percentage: Double) -> Color {
        if percentage <= 0.1 {
            return .red
        }
        if percentage <= 0.25 {
            return .orange
        }
        return AppTheme.accent
    }
}

/// Details of a consumable with the option to reset its counter after replacement.
struct ConsumableDetailView: View {
    @Bindable var connection: RobotConnection
    let consumable: RobotConsumable
    @State private var showsResetConfirmation = false
    var body: some View {
        List {
            Section {
                VStack(spacing: 16) {
                    Image(systemName: consumableImage(consumable))
                        .font(.largeTitle)
                        .foregroundStyle(AppTheme.accent)
                    Text(consumableTitle(consumable))
                        .font(.title2.bold())
                    ConsumableProgressView(percentage: consumable.percentage)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }

            let description = consumableDescription(consumable)
            let replacementNote = consumableReplacementNote(consumable)
            if description != nil || replacementNote != nil {
                Section(String(localized: "consumables.description.section", defaultValue: "Description")) {
                    if let description {
                        Text(description)
                    }
                    if let replacementNote {
                        Text(replacementNote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section(String(localized: "consumables.details.section", defaultValue: "Details")) {
                LabeledContent(
                    String(localized: "consumables.remaining", defaultValue: "Remaining"),
                    value: consumableDurationText(
                        value: consumable.remaining.value,
                        unit: consumable.remaining.unit
                    )
                )
                if let maxValue = consumable.maxValue {
                    LabeledContent(
                        String(localized: "consumables.maximum", defaultValue: "Maximum"),
                        value: consumableDurationText(
                            value: maxValue,
                            unit: consumable.remaining.unit
                        )
                    )
                }
            }

            Section {
                Button(String(localized: "consumables.reset.action", defaultValue: "Reset Counter"), role: .destructive) { showsResetConfirmation = true }
                    .disabled(connection.resettingConsumableID != nil)
            }
        }
        .navigationTitle(String(localized: "consumables.detail.title", defaultValue: "Consumable"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(String(localized: "consumables.reset.confirmation.title", defaultValue: "Reset Counter?"), isPresented: $showsResetConfirmation) {
            Button(String(localized: "common.reset", defaultValue: "Reset"), role: .destructive) { Task { await connection.resetConsumable(consumable) } }
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
        }
    }
}

/// A dock component with its state.
private struct StationStatusRow: View {
    let component: DockComponent

    var body: some View {
        LabeledContent {
            StatusConditionLabel(
                condition: StatusCondition(dockComponentValue: component.value),
                title: ValetudoDisplayText.text(for: component.value, category: .dockComponentValue)
            )
        } label: {
            Text(ValetudoDisplayText.text(for: component.type, category: .dockComponentType))
        }
        .accessibilityElement(children: .combine)
    }
}

/// State of consumables and dock components. Meaning is always conveyed by text and symbol;
/// color only adds emphasis and tints just the symbol so text contrast is preserved.
private enum StatusCondition: Equatable {
    case unavailable
    case unknown
    case okay
    case advisory
    case warning
    case critical

    init(dockComponentValue value: String) {
        self = switch value.lowercased() {
        case "ok": .okay
        case "empty": .warning
        case "missing", "full": .critical
        case "unknown": .unknown
        default: .advisory
        }
    }

    var color: Color {
        switch self {
        case .unavailable, .unknown:
            .gray
        case .okay:
            .green
        case .advisory, .warning:
            .orange
        case .critical:
            .red
        }
    }

    var systemImage: String {
        switch self {
        case .unavailable, .unknown:
            "questionmark.circle"
        case .okay:
            "checkmark.circle.fill"
        case .advisory:
            "info.circle.fill"
        case .warning:
            "exclamationmark.circle.fill"
        case .critical:
            "exclamationmark.triangle.fill"
        }
    }

    /// Short state text for overview rows; `nil` if no data is available.
    var title: String? {
        switch self {
        case .unavailable:
            nil
        case .unknown:
            String(localized: "valetudo.common.unknown", defaultValue: "Unknown")
        case .okay:
            String(localized: "status.condition.okay", defaultValue: "OK")
        case .advisory:
            String(localized: "status.condition.advisory", defaultValue: "Notice")
        case .warning:
            String(localized: "status.condition.warning", defaultValue: "Check")
        case .critical:
            String(localized: "status.condition.critical", defaultValue: "Needs Attention")
        }
    }

    var warningPriority: Int {
        switch self {
        case .critical:
            3
        case .warning:
            2
        case .advisory:
            1
        case .unavailable, .unknown, .okay:
            0
        }
    }
}

/// Combined state of all consumables, based on the one with the least remaining life.
private func consumableCondition(for consumables: [RobotConsumable]) -> StatusCondition {
    guard let minimum = consumables.compactMap(\.percentage).min() else {
        return .unavailable
    }
    if minimum <= 0.1 {
        return .critical
    }
    if minimum < 0.25 {
        return .warning
    }
    return .okay
}

/// State text with a colored symbol for the trailing edge of a row.
private struct StatusConditionLabel: View {
    let condition: StatusCondition
    var title: String? = nil

    var body: some View {
        if let title = title ?? condition.title {
            // Intentionally not a `Label`: in list rows a Label moves the separator to its
            // own title, so the separator would only start on the right.
            HStack(spacing: 6) {
                Image(systemName: condition.systemImage)
                    .foregroundStyle(condition.color)
                Text(title)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Combined state of all dock components: the most severe warning, otherwise unknown or okay.
private func stationCondition(for components: [DockComponent]?) -> StatusCondition {
    guard let components, !components.isEmpty else {
        return .unavailable
    }

    let conditions = components.map { StatusCondition(dockComponentValue: $0.value) }

    if let mostSevereWarning = conditions.max(by: { $0.warningPriority < $1.warningPriority }),
       mostSevereWarning.warningPriority > 0 {
        return mostSevereWarning
    }
    if conditions.contains(where: { $0 == .unknown }) {
        return .unknown
    }
    return .okay
}

/// The most severe warning across consumables and dock, or `nil` if everything is fine.
private func highestWarning(
    consumables: [RobotConsumable],
    dockComponents: [DockComponent]?
) -> StatusCondition? {
    let conditions = [
        consumableCondition(for: consumables),
        stationCondition(for: dockComponents)
    ]
    return conditions.max(by: { $0.warningPriority < $1.warningPriority })
        .flatMap { $0.warningPriority > 0 ? $0 : nil }
}

/// Robot details opened from the status card: current cleanup statistics, dock actions,
/// components and consumables.
struct RobotOverviewView: View {
    @Bindable var connection: RobotConnection

    private var hasStationComponents: Bool {
        !(connection.snapshot?.dockComponents.isEmpty ?? true)
    }

    private var supportsConsumables: Bool {
        connection.controls.capabilities.contains("ConsumableMonitoringCapability")
    }

    private var hasManualStationActions: Bool {
        !connection.controls.capabilities.isDisjoint(with: Self.manualStationActionCapabilities)
    }

    private static let manualStationActionCapabilities: Set<String> = [
        "AutoEmptyDockManualTriggerCapability",
        "MopDockCleanManualTriggerCapability",
        "MopDockDryManualTriggerCapability"
    ]

    private var dockStatus: String {
        connection.snapshot?.dockStatus?.lowercased() ?? "idle"
    }

    private var mopIsAttached: Bool {
        connection.snapshot?.mopAttached == true
    }

    private var manualControlKind: ManualControlSession.Kind? {
        ManualControlSession.Kind(capabilities: connection.controls.capabilities)
    }

    private var supportsCurrentStatistics: Bool {
        connection.isConnected && connection.controls.capabilities.contains("CurrentStatisticsCapability")
    }

    var body: some View {
        List {
            // Without a connection there are neither dock actions nor state data. Components
            // are listed under maintenance, so this section only appears with manual actions.
            if connection.isConnected, hasManualStationActions {
                Section(String(localized: "dock.title", defaultValue: "Dock")) {
                    stationActions
                }
            }

            if connection.isConnected, manualControlKind != nil || currentStatistics != nil {
                robotSection
            }

            // Maintenance concerns both robot and dock, so it follows both sections.
            if connection.isConnected, supportsConsumables || hasStationComponents {
                maintenanceSection
            }
        }
        .navigationTitle(connection.robotTitle)
        .accentBackButton()
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await connection.refresh()
            await connection.refreshConsumables()
            if supportsCurrentStatistics {
                await connection.refreshCurrentStatistics()
            }
        }
        .task {
            await connection.refreshConsumables()
        }
        // While the robot is cleaning the values keep changing, so they are reloaded
        // periodically; otherwise loading once is enough.
        .task(id: [supportsCurrentStatistics, connection.isRobotOperationActive]) {
            guard supportsCurrentStatistics else { return }
            repeat {
                await connection.refreshCurrentStatistics()
                guard connection.isRobotOperationActive else { return }
                try? await Task.sleep(for: .seconds(10))
            } while !Task.isCancelled
        }
    }

    /// Statistics of the running or last cleanup; `nil` while loading and if the robot
    /// provides no values. The count is left out: shown without a title it would be a bare
    /// number, and for a single cleanup it carries no information.
    private var currentStatistics: [RobotStatistic]? {
        guard supportsCurrentStatistics,
              let statistics = connection.currentStatistics?.filter({ $0.type != "count" }),
              !statistics.isEmpty else { return nil }
        return statistics
    }

    /// Everything concerning the robot itself, as opposed to the dock above.
    private var robotSection: some View {
        Section(String(localized: "robot.section", defaultValue: "Robot")) {
            if let manualControlKind {
                manualControlRow(kind: manualControlKind)
            }
            if let currentStatistics {
                currentStatisticsRow(currentStatistics)
            }
        }
    }

    /// Opens the control screen; not available while the robot is busy.
    private func manualControlRow(kind: ManualControlSession.Kind) -> some View {
        NavigationLink {
            ManualControlView(connection: connection, kind: kind)
        } label: {
            OptionRow(
                title: String(localized: "manualControl.title", defaultValue: "Manual Control"),
                subtitle: connection.isRobotOperationActive
                    ? String(
                        localized: "manualControl.unavailableWhileBusy",
                        defaultValue: "Not available while the robot is cleaning or driving."
                    )
                    : nil,
                systemImage: "dpad"
            ) {
                EmptyView()
            }
        }
        .disabled(connection.isRobotOperationActive)
    }

    /// The values are shown side by side; their units make them distinguishable, and
    /// VoiceOver reads each value with its title.
    private func currentStatisticsRow(_ statistics: [RobotStatistic]) -> some View {
        let title = connection.isRobotOperationActive
            ? String(localized: "robot.currentStatistics.running", defaultValue: "Current Cleanup")
            : String(localized: "robot.currentStatistics.last", defaultValue: "Last Cleanup")
        return OptionRow(title: title, systemImage: "stopwatch") {
            Text(statistics.map(\.formattedValue).joined(separator: " · "))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            statistics.map { "\($0.title) \($0.formattedValue)" }.formatted(.list(type: .and))
        )
    }

    private var maintenanceSection: some View {
        Section(String(localized: "robot.maintenance.section", defaultValue: "Maintenance")) {
            if supportsConsumables {
                NavigationLink {
                    ConsumablesView(connection: connection)
                } label: {
                    OptionRow(
                        title: String(localized: "consumables.title", defaultValue: "Consumables"),
                        systemImage: "wrench.and.screwdriver"
                    ) {
                        StatusConditionLabel(condition: consumableCondition(for: connection.consumables))
                    }
                }
            }

            if hasStationComponents {
                NavigationLink {
                    StationView(connection: connection)
                } label: {
                    OptionRow(
                        title: String(localized: "dock.components.navigation", defaultValue: "Station Components"),
                        systemImage: "house.fill"
                    ) {
                        StatusConditionLabel(condition: stationCondition(for: connection.snapshot?.dockComponents))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var stationActions: some View {
        if connection.controls.capabilities.contains("AutoEmptyDockManualTriggerCapability") {
            StationActionRow(
                title: String(localized: "dock.empty", defaultValue: "Empty"),
                systemImage: "arrow.up.trash",
                actionImage: "play.fill",
                actionAccessibilityLabel: String(localized: "dock.empty", defaultValue: "Empty"),
                isDisabled: connection.isSendingCommand
                    || !["idle", "pause"].contains(dockStatus)
                    || !connection.isDocked
            ) {
                await connection.perform(
                    action: "trigger",
                    capability: "AutoEmptyDockManualTriggerCapability"
                )
                return connection.commandErrorMessage == nil
            }
        }

        if connection.controls.capabilities.contains("MopDockCleanManualTriggerCapability") {
            let isCleaning = dockStatus == "cleaning"
            StationActionRow(
                title: String(localized: "dock.washMop", defaultValue: "Wash Mop"),
                systemImage: "drop.fill",
                actionImage: isCleaning ? "stop.fill" : "play.fill",
                actionAccessibilityLabel: isCleaning
                    ? String(localized: "dock.washMop.stop", defaultValue: "Stop Washing Mop")
                    : String(localized: "dock.washMop", defaultValue: "Wash Mop"),
                isDisabled: connection.isSendingCommand
                    || !["idle", "cleaning", "pause"].contains(dockStatus)
                    || !connection.isDocked
                    || !mopIsAttached
            ) {
                await connection.perform(
                    action: isCleaning ? "stop" : "start",
                    capability: "MopDockCleanManualTriggerCapability"
                )
                return connection.commandErrorMessage == nil
            }
        }

        if connection.controls.capabilities.contains("MopDockDryManualTriggerCapability") {
            let isDrying = dockStatus == "drying"
            StationActionRow(
                title: String(localized: "dock.dryMop", defaultValue: "Dry Mop"),
                systemImage: "heat.waves",
                actionImage: isDrying ? "stop.fill" : "play.fill",
                actionAccessibilityLabel: isDrying
                    ? String(localized: "dock.dryMop.stop", defaultValue: "Stop Drying Mop")
                    : String(localized: "dock.dryMop", defaultValue: "Dry Mop"),
                isDisabled: connection.isSendingCommand
                    || !["idle", "drying", "pause"].contains(dockStatus)
                    || !connection.isDocked
                    || !mopIsAttached
            ) {
                await connection.perform(
                    action: isDrying ? "stop" : "start",
                    capability: "MopDockDryManualTriggerCapability"
                )
                return connection.commandErrorMessage == nil
            }
        }
    }
}

/// States of all dock components.
struct StationView: View {
    @Bindable var connection: RobotConnection

    var body: some View {
        List {
            if let dockComponents = connection.snapshot?.dockComponents, !dockComponents.isEmpty {
                Section {
                    ForEach(dockComponents) { component in
                        StationStatusRow(component: component)
                            .listRowSeparator(.visible, edges: .bottom)
                    }
                }
            }
        }
        .navigationTitle(String(localized: "dock.components.section", defaultValue: "Components"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await connection.refresh()
        }
    }

}

/// A manually triggerable dock action, such as emptying or mop cleaning.
private struct StationActionRow: View {
    let title: String
    let systemImage: String
    let actionImage: String
    let actionAccessibilityLabel: String
    let isDisabled: Bool
    let action: () async -> Bool

    var body: some View {
        OptionRow(title: title, systemImage: systemImage) {
            CompactActionButton(
                systemImage: actionImage,
                accessibilityLabel: actionAccessibilityLabel,
                isDisabled: isDisabled
            ) {
                await action()
            }
        }
    }
}

/// Status summary at the top of the Cleaning tab: robot or dock activity, battery and the
/// most important maintenance warning.
struct RobotStatusCard: View {
    @Bindable var connection: RobotConnection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var generalWarning: StatusCondition? {
        highestWarning(
            consumables: connection.consumables,
            dockComponents: connection.snapshot?.dockComponents
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: connection.isConnected ? "checkmark.circle.fill" : "wifi.slash")
                    .font(.title)
                    .foregroundStyle(connection.isConnected ? .green : .red)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.robotTitle)
                        .font(.title2.bold())
                    Text(connection.isConnected ? String(localized: "connection.connected", defaultValue: "Connected") : String(localized: "connection.disconnected", defaultValue: "Not Connected"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            let statusLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 24))
            statusLayout {
                Label(
                    (Double(connection.snapshot?.batteryLevel ?? 0) / 100).formatted(.percent.precision(.fractionLength(0))),
                    systemImage: batteryImage(level: connection.snapshot?.batteryLevel ?? 0, state: connection.snapshot?.batteryState)
                )
                Label(
                    statusTitle(connection.snapshot?.status ?? "unknown", dockStatus: connection.snapshot?.dockStatus),
                    systemImage: statusImage(connection.snapshot?.status ?? "unknown", dockStatus: connection.snapshot?.dockStatus)
                )
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                }
                if connection.isRefreshing {
                    ProgressView()
                } else if let generalWarning {
                    // Kept in the card's secondary style; severity is conveyed by the symbol
                    // shape here, color is reserved for the maintenance details.
                    Image(systemName: generalWarning.systemImage)
                        .accessibilityLabel(String(localized: "robot.attention", defaultValue: "Attention Required"))
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    /// Dock activity takes precedence over the robot status, since the robot is docked then.
    private func statusTitle(_ status: String, dockStatus: String?) -> String {
        switch dockStatus?.lowercased() {
        case "drying", "cleaning": ValetudoDisplayText.text(for: dockStatus ?? "", category: .dockStatus)
        case "emptying": String(localized: "home.status.emptying", defaultValue: "Emptying Dustbin")
        case "pause": String(localized: "dock.status.paused", defaultValue: "Dock Operation Paused")
        case "error": String(localized: "dock.status.error", defaultValue: "Dock Error")
        default:
            switch status.lowercased() {
            case "docked": String(localized: "robot.status.docked", defaultValue: "Docked")
            case "cleaning", "segment_cleaning", "zone_cleaning", "spot_cleaning": String(localized: "home.status.cleaning", defaultValue: "Cleaning")
            case "paused", "error": ValetudoDisplayText.text(for: status, category: .robotStatus)
            case "returning": String(localized: "home.status.returning", defaultValue: "Returning to Dock")
            default: status == "unknown" ? String(localized: "valetudo.common.unknown", defaultValue: "Unknown") : ValetudoDisplayText.text(for: status, category: .robotStatus)
            }
        }
    }

    private func batteryImage(level: Int, state: String?) -> String {
        if state?.lowercased().contains("charg") == true { return "battery.100percent.bolt" }
        return switch level {
        case 95...: "battery.100percent"
        case 65...: "battery.75percent"
        case 35...: "battery.50percent"
        case 5...: "battery.25percent"
        default: "battery.0percent"
        }
    }

    private func statusImage(_ status: String, dockStatus: String?) -> String {
        switch dockStatus?.lowercased() {
        case "drying": "heat.waves"
        case "cleaning": "drop.fill"
        case "emptying": "arrow.up.trash.fill"
        case "pause": "pause.circle.fill"
        case "error": "exclamationmark.triangle.fill"
        default:
            switch status.lowercased() {
            case "cleaning", "segment_cleaning", "zone_cleaning", "spot_cleaning": "sparkles"
            case "paused": "pause.circle.fill"
            case "returning", "docked": "house.fill"
            case "error": "exclamationmark.triangle.fill"
            default: "circle.fill"
            }
        }
    }
}
