// Robot options offered by the connected Valetudo robot, grouped into categories, with
// their rows and detail view.

import SwiftUI

/// Category under which an option appears in the Options tab.
enum RobotOptionCategory: String, CaseIterable, Identifiable {
    case general
    case behavior
    case perception
    case dock
    case misc

    var id: Self { self }

    var title: String {
        switch self {
        case .general: String(localized: "robot.options.category.general", defaultValue: "General")
        case .behavior: String(localized: "robot.options.category.behavior", defaultValue: "Vacuum Behavior")
        case .perception: String(localized: "robot.options.category.perception", defaultValue: "Perception & Obstacles")
        case .dock: String(localized: "robot.options.category.dock", defaultValue: "Dock")
        case .misc: String(localized: "robot.options.category.misc", defaultValue: "Misc")
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape.fill"
        case .behavior: "point.bottomleft.forward.to.arrow.triangle.scurvepath"
        case .perception: "sensor.fill"
        case .dock: "house.fill"
        case .misc: "ellipsis.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .perception: SettingsTint.perception
        case .misc: SettingsTint.misc
        case .general, .behavior, .dock: SettingsTint.standard
        }
    }

}

/// A robot setting backed by a Valetudo capability; `id` is the capability name.
struct RobotOption: Identifiable, Hashable {
    /// How the option is controlled.
    enum Kind: Hashable {
        case toggle
        /// The allowed values come from `RobotConnection.selectionOptionValues`.
        case selection(field: String)
        case trigger(action: String)
        case volume
        case misc
    }

    let id: String
    let title: String
    let systemImage: String
    let kind: Kind
    let category: RobotOptionCategory
    let explanation: String?

    init(
        id: String,
        title: String,
        systemImage: String,
        kind: Kind,
        category: RobotOptionCategory = .general,
        explanation: String? = nil
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.kind = kind
        self.category = category
        self.explanation = explanation
    }

    /// Field in the capability's state that holds the current value.
    var valueField: String? {
        switch kind {
        case .toggle: "enabled"
        case .selection(let field): field
        case .volume: "value"
        case .trigger, .misc: nil
        }
    }

    static let locate = RobotOption(
        id: "LocateCapability",
        title: String(localized: "robot.locate", defaultValue: "Locate Robot"),
        systemImage: "location.fill",
        kind: .trigger(action: "locate"),
        explanation: String(
            localized: "robot.option.locate.explanation",
            defaultValue: "The robot will play a sound to announce its location."
        )
    )

    /// Runs a trigger and reports whether Valetudo accepted the command. Triggers such as
    /// locate or speaker test have no queryable state, so nothing is reloaded afterwards.
    func runTrigger(_ action: String, on connection: RobotConnection) async -> Bool {
        await connection.perform(action: action, capability: id)
        return connection.commandErrorMessage == nil
    }
}

/// All supported options of one category; options can be marked as favorites.
struct RobotOptionsView: View {
    @Bindable var connection: RobotConnection
    let category: RobotOptionCategory
    @StoredIDSet(.favoriteRobotOptions) private var favoriteIDs: Set<String>

    private var options: [RobotOption] {
        var result = category == .general && connection.controls.capabilities.contains(RobotOption.locate.id)
            ? [RobotOption.locate]
            : []
        result += connection.controls.capabilities
            .filter { Self.optionCapabilities.contains($0) && Self.category(for: $0) == category }
            .map(option(for:))
            .sorted { Self.isOrderedBefore($0, $1) }
        return result
    }

    /// Dock options related to each other stay together, each switch followed by its
    /// setting; all other options are sorted by title.
    private static let dockOptionOrder = [
        "AutoEmptyDockAutoEmptyIntervalControlCapability",
        "AutoEmptyDockAutoEmptyDurationControlCapability",
        "MopDockMopWashTemperatureControlCapability",
        "MopDockMopAutoDryingControlCapability",
        "MopDockMopDryingTimeControlCapability"
    ]

    private static func isOrderedBefore(_ lhs: RobotOption, _ rhs: RobotOption) -> Bool {
        let lhsIndex = dockOptionOrder.firstIndex(of: lhs.id) ?? dockOptionOrder.count
        let rhsIndex = dockOptionOrder.firstIndex(of: rhs.id) ?? dockOptionOrder.count
        if lhsIndex != rhsIndex {
            return lhsIndex < rhsIndex
        }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }

    private var readableOptionIDs: [String] {
        options.compactMap { option in
            option.id == RobotOption.locate.id ? nil : option.id
        }
    }

    private var selectionOptionIDs: [String] {
        options.compactMap { option in
            if case .selection = option.kind { option.id } else { nil }
        }
    }

    var body: some View {
        List {
            if options.isEmpty {
                ContentUnavailableView(
                    String(localized: "robot.options.empty.title", defaultValue: "No Robot Options"),
                    systemImage: "slider.horizontal.3"
                )
            } else {
                Section {
                    ForEach(options) { option in
                        optionLink(option)
                    }
                } footer: {
                    Text(String(
                        localized: "robot.options.favoriteHint",
                        defaultValue: "Touch and hold an option or swipe left to add it as a favorite."
                    ))
                }
            }
        }
        .navigationTitle(category.title)
        .accentBackButton()
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await connection.refresh()
            Task {
                await connection.refreshSelectionOptionValues(selectionOptionIDs)
                await connection.refreshRobotOptions(readableOptionIDs)
            }
        }
        .task {
            await connection.refreshRobotOptions(readableOptionIDs)
        }
    }

    /// Simple options are controlled inline; volume and other options open their detail view.
    @ViewBuilder
    private func optionLink(_ option: RobotOption) -> some View {
        Group {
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
        .favoriteActions(isFavorite: favoriteIDs.contains(option.id)) {
            favoriteIDs.toggle(option.id)
        }
    }

    private func displayValue(for option: RobotOption) -> String? {
        guard let field = option.valueField,
              let value = connection.robotOptionStates[option.id]?[field] else { return nil }
        return Self.displayText(for: value, option: option)
    }

    private func option(for capability: String) -> RobotOption {
        RobotOption(
            id: capability,
            title: Self.title(for: capability),
            systemImage: Self.image(for: capability),
            kind: Self.kind(for: capability),
            category: Self.category(for: capability),
            explanation: Self.explanation(for: capability)
        )
    }

    static func category(for capability: String) -> RobotOptionCategory {
        switch capability {
        case "KeyLockCapability":
            .general
        case "CollisionAvoidantNavigationControlCapability",
             "CleanRouteControlCapability",
             "FloorMaterialDirectionAwareNavigationControlCapability",
             "CarpetModeControlCapability",
             "CarpetSensorModeControlCapability",
             "MopExtensionControlCapability",
             "MopExtensionFurnitureLegHandlingControlCapability",
             "MopTwistControlCapability",
             "PersistentMapControlCapability":
            .behavior
        case "ObstacleAvoidanceControlCapability",
             "PetObstacleAvoidanceControlCapability",
             "CameraLightControlCapability":
            .perception
        case "AutoEmptyDockAutoEmptyIntervalControlCapability",
             "AutoEmptyDockAutoEmptyDurationControlCapability",
             "MopDockMopAutoDryingControlCapability",
             "MopDockMopDryingTimeControlCapability",
             "MopDockMopWashTemperatureControlCapability":
            .dock
        default:
            .misc
        }
    }

    static func explanation(for capability: String) -> String? {
        switch capability {
        case "AutoEmptyDockAutoEmptyIntervalControlCapability":
            String(localized: "robot.option.autoEmpty.explanation", defaultValue: "Select if and how often the dock should automatically empty the robot.")
        case "AutoEmptyDockAutoEmptyDurationControlCapability":
            String(localized: "robot.option.autoEmptyDuration.explanation", defaultValue: "Select how long the dock should empty the robot's dust bin.")
        case "CameraLightControlCapability":
            String(localized: "robot.option.cameraLight.explanation", defaultValue: "Illuminate dark areas to improve camera-based obstacle recognition.")
        case "CarpetModeControlCapability":
            String(localized: "robot.option.carpetMode.explanation", defaultValue: "Automatically recognize carpets and increase suction power.")
        case "CarpetSensorModeControlCapability":
            String(localized: "robot.option.carpetSensor.explanation", defaultValue: "Select what the robot should do when it detects carpet while mopping.")
        case "CleanRouteControlCapability":
            String(localized: "robot.option.cleanRoute.explanation", defaultValue: "Trade cleaning speed for thoroughness and vice versa.")
        case "CollisionAvoidantNavigationControlCapability":
            String(localized: "robot.option.collisionAvoidance.explanation", defaultValue: "Use a more conservative route to reduce collisions. This may cause missed spots.")
        case "DoNotDisturbCapability":
            String(localized: "robot.option.doNotDisturb.explanation", defaultValue: "Configure when the robot should avoid making sounds or starting automatic tasks.")
        case "FloorMaterialDirectionAwareNavigationControlCapability":
            String(localized: "robot.option.materialAlignedNavigation.explanation", defaultValue: "Align cleaning paths with the floor material direction configured for each room.")
        case "KeyLockCapability":
            String(localized: "robot.option.keyLock.explanation", defaultValue: "Prevent the robot from being operated using its physical buttons.")
        case "MopDockMopAutoDryingControlCapability":
            String(localized: "robot.option.autoDrying.explanation", defaultValue: "Automatically dry the mop pads after cleaning.")
        case "MopDockMopDryingTimeControlCapability":
            String(localized: "robot.option.dryingTime.explanation", defaultValue: "Select how long and how the dock should dry the mop pads.")
        case "MopDockMopWashTemperatureControlCapability":
            String(localized: "robot.option.washTemperature.explanation", defaultValue: "Select how much the dock should heat the water used to rinse the mop pads.")
        case "MopExtensionControlCapability":
            String(localized: "robot.option.mopExtension.explanation", defaultValue: "Extend the mop to clean closer to walls and furniture.")
        case "MopExtensionFurnitureLegHandlingControlCapability":
            String(localized: "robot.option.furnitureLegs.explanation", defaultValue: "Use the extending mop to clean close to table and chair legs.")
        case "MopTwistControlCapability":
            String(localized: "robot.option.mopTwist.explanation", defaultValue: "Twist the robot to mop closer to walls, furniture, and overhangs.")
        case "ObstacleAvoidanceControlCapability":
            String(localized: "robot.option.obstacleAvoidance.explanation", defaultValue: "Avoid obstacles using sensors such as lasers or cameras. This may produce false positives.")
        case "PetObstacleAvoidanceControlCapability":
            String(localized: "robot.option.petObstacleAvoidance.explanation", defaultValue: "Fine-tune obstacle avoidance for objects left by pets. This increases the general false-positive rate.")
        case "PersistentMapControlCapability":
            String(localized: "robot.option.persistentMap.explanation", defaultValue: "Keep and update the robot's map between cleaning runs.")
        case "SpeakerTestCapability":
            String(localized: "robot.option.speakerTest.explanation", defaultValue: "Play a test sound through the robot's speaker.")
        case "SpeakerVolumeControlCapability":
            String(localized: "robot.option.speakerVolume.explanation", defaultValue: "Adjust the volume of the robot's speaker.")
        case "VoicePackManagementCapability":
            String(localized: "robot.option.voicePack.explanation", defaultValue: "Manage the voice pack used for the robot's announcements.")
        default:
            nil
        }
    }

    static func title(for capability: String) -> String {
        switch capability {
        case "AutoEmptyDockAutoEmptyIntervalControlCapability": String(localized: "robot.option.autoEmpty", defaultValue: "Automatic Emptying")
        case "AutoEmptyDockAutoEmptyDurationControlCapability": String(localized: "robot.option.autoEmptyDuration", defaultValue: "Auto-Empty Duration")
        case "CameraLightControlCapability": String(localized: "robot.option.cameraLight", defaultValue: "Camera Light")
        case "CarpetModeControlCapability": String(localized: "robot.option.carpetMode", defaultValue: "Carpet Mode")
        case "CarpetSensorModeControlCapability": String(localized: "robot.option.carpetSensor", defaultValue: "Carpet Handling")
        case "CleanRouteControlCapability": String(localized: "robot.option.cleanRoute", defaultValue: "Cleaning Route")
        case "CollisionAvoidantNavigationControlCapability": String(localized: "robot.option.collisionAvoidance", defaultValue: "Collision Avoidance")
        case "DoNotDisturbCapability": String(localized: "robot.option.doNotDisturb", defaultValue: "Do Not Disturb")
        case "FloorMaterialDirectionAwareNavigationControlCapability": String(localized: "robot.option.materialAlignedNavigation", defaultValue: "Material-aligned Navigation")
        case "KeyLockCapability": String(localized: "robot.option.keyLock", defaultValue: "Button Lock")
        case "MopDockMopAutoDryingControlCapability": String(localized: "robot.option.autoDrying", defaultValue: "Automatic Mop Drying")
        case "MopDockMopDryingTimeControlCapability": String(localized: "robot.option.dryingTime", defaultValue: "Mop Drying Time")
        case "MopDockMopWashTemperatureControlCapability": String(localized: "robot.option.washTemperature", defaultValue: "Mop Wash Temperature")
        case "MopExtensionControlCapability": String(localized: "robot.option.mopExtension", defaultValue: "Mop Extension")
        case "MopExtensionFurnitureLegHandlingControlCapability": String(localized: "robot.option.furnitureLegs", defaultValue: "Furniture Leg Cleaning")
        case "MopTwistControlCapability": String(localized: "robot.option.mopTwist", defaultValue: "Mop Twist")
        case "ObstacleAvoidanceControlCapability": String(localized: "robot.option.obstacleAvoidance", defaultValue: "Obstacle Avoidance")
        case "PetObstacleAvoidanceControlCapability": String(localized: "robot.option.petObstacleAvoidance", defaultValue: "Pet Obstacle Avoidance")
        case "PersistentMapControlCapability": String(localized: "robot.option.persistentMap", defaultValue: "Persistent Map")
        case "SpeakerTestCapability": String(localized: "robot.option.speakerTest", defaultValue: "Speaker Test")
        case "SpeakerVolumeControlCapability": String(localized: "robot.option.speakerVolume", defaultValue: "Speaker Volume")
        case "VoicePackManagementCapability": String(localized: "robot.option.voicePack", defaultValue: "Voice Pack")
        default: capability.replacingOccurrences(of: "ControlCapability", with: "").replacingOccurrences(of: "Capability", with: "")
        }
    }

    static func image(for capability: String) -> String {
        switch capability {
        case "AutoEmptyDockAutoEmptyIntervalControlCapability":
            "arrow.up.trash"
        case "AutoEmptyDockAutoEmptyDurationControlCapability":
            "hourglass"
        case "CameraLightControlCapability":
            "bolt"
        case "CarpetModeControlCapability":
            "square.grid.3x3"
        case "CarpetSensorModeControlCapability":
            "square.grid.3x3"
        case "CleanRouteControlCapability":
            "point.bottomleft.forward.to.arrow.triangle.scurvepath"
        case "CollisionAvoidantNavigationControlCapability":
            "exclamationmark.triangle"
        case "DoNotDisturbCapability":
            "bell.slash"
        case "FloorMaterialDirectionAwareNavigationControlCapability":
            "arrow.triangle.turn.up.right.diamond"
        case "KeyLockCapability":
            "lock"
        case "MopDockMopAutoDryingControlCapability":
            "heat.waves"
        case "MopDockMopDryingTimeControlCapability":
            "timer"
        case "MopDockMopWashTemperatureControlCapability":
            "drop.degreesign"
        case "MopExtensionControlCapability":
            "drop.fill"
        case "MopExtensionFurnitureLegHandlingControlCapability":
            "table.furniture"
        case "MopTwistControlCapability":
            "robotic.vacuum.and.arrowtriangle.up"
        case "ObstacleAvoidanceControlCapability":
            "shoe"
        case "PetObstacleAvoidanceControlCapability":
            "pawprint"
        case "PersistentMapControlCapability":
            "map"
        case "SpeakerTestCapability":
            "speaker.wave.2"
        case "SpeakerVolumeControlCapability":
            "speaker.trianglebadge.exclamationmark"
        case "VoicePackManagementCapability":
            "waveform.mid"
        default:
            "slider.horizontal.3"
        }
    }

    static func kind(for capability: String) -> RobotOption.Kind {
        switch capability {
        case "AutoEmptyDockAutoEmptyIntervalControlCapability":
            .selection(field: "interval")
        case "AutoEmptyDockAutoEmptyDurationControlCapability", "MopDockMopDryingTimeControlCapability":
            .selection(field: "duration")
        case "CarpetSensorModeControlCapability":
            .selection(field: "mode")
        case "CleanRouteControlCapability":
            .selection(field: "route")
        case "MopDockMopWashTemperatureControlCapability":
            .selection(field: "temperature")
        case "SpeakerTestCapability":
            .trigger(action: "play_test_sound")
        case "SpeakerVolumeControlCapability":
            .volume
        case "DoNotDisturbCapability", "VoicePackManagementCapability":
            .misc
        default:
            .toggle
        }
    }

    /// Display text for an option value; volume is reported from 0 to 100.
    static func displayText(for value: RobotOptionValue, option: RobotOption) -> String {
        if case .volume = option.kind, let number = value.doubleValue {
            return (number / 100).formatted(.percent.precision(.fractionLength(0)))
        }
        if option.id == "CarpetSensorModeControlCapability" {
            return ValetudoDisplayText.text(for: value.rawValue, category: .carpetSensorMode)
        }
        if option.id == "MopDockMopDryingTimeControlCapability" {
            return dryingTimeText(for: value.rawValue)
        }
        if option.id == "AutoEmptyDockAutoEmptyDurationControlCapability", value.rawValue == "auto" {
            return String(localized: "robot.option.autoEmptyDuration.auto", defaultValue: "Automatic")
        }
        return ValetudoQuirkText.option(value.rawValue)
    }

    /// Drying times such as `3h` are formatted for the current locale; `cold` and `quiet`
    /// are drying modes rather than durations.
    private static func dryingTimeText(for rawValue: String) -> String {
        switch rawValue {
        case "cold":
            return String(localized: "robot.option.dryingTime.cold", defaultValue: "Cold Air")
        case "quiet":
            return String(localized: "robot.option.dryingTime.quiet", defaultValue: "Quiet")
        default:
            if rawValue.hasSuffix("h"), let hours = Int(rawValue.dropLast()) {
                return Duration.seconds(hours * 3600).formatted(.units(allowed: [.hours], width: .abbreviated))
            }
            return ValetudoQuirkText.option(rawValue)
        }
    }

    /// Capabilities the app presents as robot options.
    static let optionCapabilities: Set<String> = [
        "AutoEmptyDockAutoEmptyIntervalControlCapability",
        "AutoEmptyDockAutoEmptyDurationControlCapability",
        "CameraLightControlCapability",
        "CarpetModeControlCapability",
        "CarpetSensorModeControlCapability",
        "CleanRouteControlCapability",
        "CollisionAvoidantNavigationControlCapability",
        "DoNotDisturbCapability",
        "FloorMaterialDirectionAwareNavigationControlCapability",
        "KeyLockCapability",
        "MopDockMopAutoDryingControlCapability",
        "MopDockMopDryingTimeControlCapability",
        "MopDockMopWashTemperatureControlCapability",
        "MopExtensionControlCapability",
        "MopExtensionFurnitureLegHandlingControlCapability",
        "MopTwistControlCapability",
        "ObstacleAvoidanceControlCapability",
        "PetObstacleAvoidanceControlCapability",
        "PersistentMapControlCapability",
        "SpeakerTestCapability",
        "SpeakerVolumeControlCapability",
        "VoicePackManagementCapability"
    ]
}

/// Row that links to an option's detail view and shows its current value.
struct RobotOptionNavigationRow: View {
    let option: RobotOption
    let value: String?

    var body: some View {
        OptionRow(
            title: option.title,
            subtitle: option.explanation,
            systemImage: option.systemImage,
            tint: option.category.color
        ) {
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Row with a switch for an on/off option.
struct RobotOptionToggleRow: View {
    @Bindable var connection: RobotConnection
    let option: RobotOption
    @State private var isExecuting = false

    private var isEnabled: Bool {
        connection.robotOptionStates[option.id]?["enabled"]?.rawValue == "true"
    }

    var body: some View {
        OptionRow(
            title: option.title,
            subtitle: option.explanation,
            systemImage: option.systemImage,
            tint: option.category.color
        ) {
            Toggle(option.title, isOn: Binding(
                get: { isEnabled },
                set: { enabled in
                    Task { await setEnabled(enabled) }
                }
            ))
            .labelsHidden()
            .accessibilityLabel(option.title)
        }
        .disabled(isExecuting)
        .task {
            await connection.refreshRobotOptions([option.id])
        }
    }

    private func setEnabled(_ enabled: Bool) async {
        isExecuting = true
        await connection.perform(action: enabled ? "enable" : "disable", capability: option.id)
        if connection.commandErrorMessage == nil {
            await connection.refreshRobotOptions([option.id])
        }
        isExecuting = false
    }
}

/// Row with a menu for an option with a fixed set of values.
struct RobotOptionSelectionRow: View {
    @Bindable var connection: RobotConnection
    let option: RobotOption
    @State private var selectedValue = ""
    /// Suppresses sending while the current value is being loaded into the picker.
    @State private var isLoading = true
    @State private var isExecuting = false

    private var values: [String] {
        connection.selectionOptionValues[option.id] ?? []
    }

    var body: some View {
        if case let .selection(field) = option.kind {
            OptionRow(
                title: option.title,
                subtitle: option.explanation,
                systemImage: option.systemImage,
                tint: option.category.color
            ) {
                selectionPicker
            }
            .onChange(of: selectedValue) { _, value in
                guard !isLoading, !value.isEmpty else { return }
                Task { await setValue(value, field: field) }
            }
            .disabled(isExecuting)
            .task { await loadCurrentValue() }
        }
    }

    private var selectionPicker: some View {
        Picker(option.title, selection: $selectedValue) {
            ForEach(values, id: \.self) { value in
                Text(RobotOptionsView.displayText(for: .string(value), option: option)).tag(value)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityLabel(option.title)
    }

    private func loadCurrentValue() async {
        guard case let .selection(field) = option.kind else { return }
        async let supportedValues: Void = connection.refreshSelectionOptionValues([option.id])
        async let state: Void = connection.refreshRobotOptions([option.id])
        _ = await (supportedValues, state)
        if let value = connection.robotOptionStates[option.id]?[field]?.rawValue,
           values.contains(value) {
            selectedValue = value
        }
        isLoading = false
    }

    private func setValue(_ value: String, field: String) async {
        isExecuting = true
        await connection.setRobotOption(capability: option.id, field: field, value: value)
        isExecuting = false
    }
}

/// Row with a run button for a one-off action.
struct RobotOptionTriggerRow: View {
    @Bindable var connection: RobotConnection
    let option: RobotOption

    var body: some View {
        OptionRow(
            title: option.title,
            subtitle: option.explanation,
            systemImage: option.systemImage,
            tint: option.category.color
        ) {
            if case let .trigger(action) = option.kind {
                OptionRunButton(accessibilityLabel: option.title) {
                    await option.runTrigger(action, on: connection)
                }
            }
        }
    }
}

/// Hint for options the app cannot manage, with a link to the Valetudo web interface.
struct UnsupportedRobotOptionCard: View {
    let address: String

    /// Robot system options page of the Valetudo web interface.
    private var valetudoURL: URL? {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let addressWithScheme = trimmedAddress.contains("://") ? trimmedAddress : "http://\(trimmedAddress)"
        guard var components = URLComponents(string: addressWithScheme),
              components.host != nil else { return nil }
        components.fragment = "/options/robot/system"
        return components.url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(
                String(localized: "robot.option.voicePack.unsupported.title", defaultValue: "Not Yet Supported"),
                systemImage: "info.circle.fill"
            )
            .font(.headline)
            .foregroundStyle(AppTheme.accent)

            Text(String(
                localized: "robot.option.voicePack.unsupported.text",
                defaultValue: "This option cannot currently be managed through this app. Please use the Valetudo web app instead."
            ))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if let valetudoURL {
                Link(destination: valetudoURL) {
                    Label(
                        String(localized: "robot.option.voicePack.openValetudo", defaultValue: "Open Valetudo"),
                        systemImage: "arrow.up.right.square"
                    )
                }
            }
        }
        .padding(.vertical, 6)
    }
}

/// Detail view of an option with its explanation and control.
struct RobotOptionDetailView: View {
    @Bindable var connection: RobotConnection
    let option: RobotOption
    @State private var selectedValue = ""
    @State private var volume = 50.0
    @State private var isExecuting = false
    @State private var isLoadingCurrentValue = true

    private var currentValue: RobotOptionValue? {
        guard let field = option.valueField else { return nil }
        return connection.robotOptionStates[option.id]?[field]
    }

    private var selectionValues: [String] {
        connection.selectionOptionValues[option.id] ?? []
    }

    var body: some View {
        Form {
            if option.id == "DoNotDisturbCapability" {
                DoNotDisturbSections(connection: connection, explanation: option.explanation)
            } else if option.id == "VoicePackManagementCapability" {
                Section {
                    UnsupportedRobotOptionCard(address: connection.configuration.address)
                }
            } else {
                Section {
                    optionControl
                }
            }
        }
        .navigationTitle(String(localized: "common.option", defaultValue: "Option"))
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isExecuting)
        .task { await loadCurrentValue() }
    }

    @ViewBuilder
    private var optionControl: some View {
        switch option.kind {
        case .toggle:
            Toggle(option.title, isOn: Binding(
                get: { selectedValue == "enable" },
                set: { enabled in
                    guard !isLoadingCurrentValue else { return }
                    selectedValue = enabled ? "enable" : "disable"
                    Task { await execute(action: selectedValue) }
                }
            ))
        case let .selection(field):
            Picker(option.title, selection: $selectedValue) {
                ForEach(selectionValues, id: \.self) { value in
                    Text(RobotOptionsView.displayText(for: .string(value), option: option)).tag(value)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: selectedValue) { _, value in
                guard !isLoadingCurrentValue, !value.isEmpty, value != currentValue?.rawValue else { return }
                Task { await execute(field: field, value: value) }
            }
        case let .trigger(action):
            CompactActionButton(
                systemImage: "play.fill",
                title: String(localized: "common.run", defaultValue: "Run"),
                accessibilityLabel: option.title
            ) {
                await option.runTrigger(action, on: connection)
            }
        case .volume:
            VStack(alignment: .leading, spacing: 8) {
                Text(option.title)
                Slider(value: $volume, in: 0...100, step: 1) { editing in
                    guard !editing else { return }
                    Task { await executeVolume(Int(volume)) }
                }
                .accessibilityLabel(option.title)
            }
        case .misc:
            EmptyView()
        }
    }

    private func execute(action: String) async {
        isExecuting = true
        await connection.perform(action: action, capability: option.id)
        if connection.commandErrorMessage == nil {
            await connection.refreshRobotOptions([option.id])
        }
        isExecuting = false
    }

    private func execute(field: String, value: String) async {
        isExecuting = true
        await connection.setRobotOption(capability: option.id, field: field, value: value)
        isExecuting = false
    }

    private func executeVolume(_ volume: Int) async {
        isExecuting = true
        await connection.setSpeakerVolume(volume)
        isExecuting = false
    }

    private func loadCurrentValue() async {
        guard option.valueField != nil else { return }
        if case .selection = option.kind {
            await connection.refreshSelectionOptionValues([option.id])
        }
        await connection.refreshRobotOptions([option.id])

        switch option.kind {
        case .selection:
            if let value = currentValue?.rawValue, selectionValues.contains(value) {
                selectedValue = value
            }
        case .volume:
            if let value = currentValue?.doubleValue {
                volume = value
            }
        case .toggle:
            selectedValue = currentValue?.rawValue == "true" ? "enable" : "disable"
        case .trigger, .misc:
            break
        }
        isLoadingCurrentValue = false
    }
}
