// Data models and endpoints of the Valetudo API, the shared connection state and the
// keychain storage for passwords.

import Foundation
import Observation
import Security

/// Address and sign-in for one robot.
struct RobotConfiguration: Equatable, Sendable {
    let address: String
    let username: String
    let password: String
}

/// Current robot state assembled from the attributes of `/api/v2/robot/state/attributes`.
struct RobotSnapshot: Sendable {
    let batteryLevel: Int
    let status: String
    /// Additional status flag such as `resumable`.
    let statusFlag: String?
    let batteryState: String?
    /// Selected preset values keyed by preset type, e.g. `fan_speed`.
    let selectedPresets: [String: String]
    let dockStatus: String?
    let dockComponents: [DockComponent]
    let mopAttached: Bool
}

/// State of a dock component such as the dust bag or a water tank.
struct DockComponent: Identifiable, Sendable {
    let type: String
    let value: String
    var id: String { type }
}

/// Capabilities and preset values the robot offers.
struct RobotControls: Sendable {
    let capabilities: Set<String>
    let operationModes: [String]
    let fanSpeeds: [String]
    let waterGrades: [String]
    /// Maximum number of passes for room and zone cleaning; 1 as long as Valetudo reports none.
    var maxSegmentIterations = 1
    var maxZoneIterations = 1

    static let empty = RobotControls(capabilities: [], operationModes: [], fanSpeeds: [], waterGrades: [])
}

/// Allowed passes from the properties of `MapSegmentationCapability` and `ZoneCleaningCapability`.
private struct CleaningIterationProperties: Decodable, Sendable {
    struct Range: Decodable, Sendable { let min: Int; let max: Int }
    let iterationCount: Range
}

/// Do Not Disturb period as provided by `DoNotDisturbCapability`. Valetudo stores the times in UTC.
struct DoNotDisturbConfiguration: Codable, Sendable, Equatable {
    struct Time: Codable, Sendable, Equatable {
        var hour: Int
        var minute: Int
    }

    var enabled: Bool
    var start: Time
    var end: Time

    private enum CodingKeys: String, CodingKey { case enabled, start, end }

    func convertedFromUTCToLocal() -> Self { shifted(by: TimeZone.current.secondsFromGMT() / 60) }
    func convertedFromLocalToUTC() -> Self { shifted(by: -(TimeZone.current.secondsFromGMT() / 60)) }

    /// Shifts both times by the offset, wrapping around midnight.
    private func shifted(by offsetMinutes: Int) -> Self {
        func shift(_ time: Time) -> Time {
            let minutes = ((time.hour * 60 + time.minute + offsetMinutes) % 1_440 + 1_440) % 1_440
            return Time(hour: minutes / 60, minute: minutes % 60)
        }
        return Self(enabled: enabled, start: shift(start), end: shift(end))
    }
}

/// Properties of selection options. Valetudo names the value list differently per capability.
struct SelectionOptionProperties: Decodable, Sendable {
    let supportedModes: [String]?
    let supportedIntervals: [String]?
    let supportedRoutes: [String]?
    let supportedTemperatures: [String]?
    let supportedDurations: [String]?

    var supportedValues: [String] {
        supportedModes ?? supportedIntervals ?? supportedRoutes ?? supportedTemperatures ?? supportedDurations ?? []
    }
}

/// A value in a capability's state; Valetudo uses booleans, numbers or strings depending on the capability.
enum RobotOptionValue: Decodable, Sendable, Equatable {
    case boolean(Bool)
    case number(Double)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .boolean(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    var rawValue: String {
        switch self {
        case .boolean(let value):
            value ? "true" : "false"
        case .number(let value):
            value.formatted(.number.precision(.fractionLength(0...2)))
        case .string(let value):
            value
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let value): value
        case .string(let value): Double(value)
        case .boolean: nil
        }
    }
}

/// Body of `SpeakerVolumeControlCapability`; the volume ranges from 0 to 100.
private struct SpeakerVolumeRequest: Encodable, Sendable {
    let action = "set_volume"
    let value: Int
}

/// Manufacturer and model from `/api/v2/robot`.
struct RobotInfo: Decodable, Sendable {
    let manufacturer: String
    let modelName: String
}

/// A total or current statistic; `type` is `count`, `time` (seconds) or `area` (square centimeters).
struct RobotStatistic: Decodable, Identifiable, Sendable {
    let type: String
    let value: Double

    var id: String { type }

    var title: String {
        switch type {
        case "count": String(localized: "robotInfo.statistics.cleanups", defaultValue: "Cleanups")
        case "time": String(localized: "robotInfo.statistics.time", defaultValue: "Cleaning Time")
        case "area": String(localized: "robotInfo.statistics.area", defaultValue: "Cleaned Area")
        default: type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Valetudo reports time in seconds and area in square centimeters.
    var formattedValue: String {
        switch type {
        case "count": value.formatted(.number.precision(.fractionLength(0)))
        case "time": Duration.seconds(value).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        case "area": Measurement(value: value / 10_000, unit: UnitArea.squareMeters).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
        )
        default: value.formatted()
        }
    }
}

/// Answer to an event that asks for a decision, e.g. `PendingMapChangeValetudoEvent`.
private struct EventInteractionRequest: Encodable, Sendable {
    let interaction: String
}

/// Response of `/api/v2/valetudo/version`.
private struct ValetudoVersion: Decodable, Sendable {
    let release: String
}

/// State of Valetudo's updater; `kind` is the state class name from `__class`.
struct ValetudoUpdaterState: Decodable, Sendable {
    let kind: String
    let busy: Bool
    let currentVersion: String?
    let version: String?
    let changelog: String?
    let message: String?

    /// An update was found and waits for approval to download.
    var updateAvailable: Bool {
        kind == "ValetudoUpdaterApprovalPendingState" && version != nil
    }

    private enum CodingKeys: String, CodingKey {
        case kind = "__class"
        case busy, currentVersion, version, changelog, message
    }
}

/// Updater command such as `check`, `download` or `apply`.
private struct ValetudoUpdaterAction: Encodable {
    let action: String
}

/// Errors of the update check via the robot's updater.
private enum ValetudoUpdaterCheckError: LocalizedError {
    case disabled
    case timeout
    case failed(String?)

    var errorDescription: String? {
        switch self {
        case .disabled: String(localized: "updater.error.disabled", defaultValue: "The updater is disabled on the robot.")
        case .timeout: String(localized: "updater.error.checkTimeout", defaultValue: "The update check took too long.")
        case .failed(let message): message ?? String(localized: "updater.error.checkFailed", defaultValue: "The update check failed.")
        }
    }
}

/// A point on the map in centimeters, as used by the Valetudo API.
struct MapCoordinate: Codable, Sendable, Equatable {
    let x: Double
    let y: Double
}

/// A rectangular cleaning zone.
struct CleaningZone: Codable, Sendable {
    let points: CleaningZonePoints
}

/// The four corners of a rectangle, clockwise from the top left.
struct CleaningZonePoints: Codable, Sendable, Equatable {
    let pA: MapCoordinate
    let pB: MapCoordinate
    let pC: MapCoordinate
    let pD: MapCoordinate
}

/// Room of the current map as provided by `MapSegmentationCapability`.
struct RobotSegment: Decodable, Identifiable, Sendable {
    let id: String
    let name: String?
}

/// A Valetudo timer. Time and weekdays are in UTC as stored by Valetudo.
struct RobotTimer: Codable, Identifiable, Sendable {
    var id: String
    var label: String?
    var enabled: Bool
    /// Weekdays from 0 (Sunday) to 6 (Saturday).
    var dow: [Int]
    var hour: Int
    var minute: Int
    var action: RobotTimerAction
    var preActions: [RobotTimerPreAction]

    private enum CodingKeys: String, CodingKey {
        case id, label, enabled, dow, hour, minute, action
        case preActions = "pre_actions"
    }
}

/// What the timer runs: `full_cleanup` or `segment_cleanup`.
struct RobotTimerAction: Codable, Sendable {
    var type: String
    var params: RobotTimerActionParameters
}

/// Parameters of a timer action. The preset fields are only used while editing and are sent
/// to Valetudo as pre-actions instead.
struct RobotTimerActionParameters: Codable, Sendable {
    var segmentIds: [String]?
    var iterations: Int?
    var customOrder: Bool?
    var operationMode: String?
    var fanSpeed: String?
    var waterGrade: String?

    private enum CodingKeys: String, CodingKey {
        case segmentIds = "segment_ids"
        case iterations
        case customOrder = "custom_order"
        case operationMode, fanSpeed, waterGrade
    }
}

/// A preset applied before the timer action runs, e.g. `fan_speed_control`.
struct RobotTimerPreAction: Codable, Sendable {
    var type: String
    var params: RobotTimerPreActionParameters
}

/// The preset value a pre-action applies.
struct RobotTimerPreActionParameters: Codable, Sendable { var value: String? }

/// Timer actions and pre-actions the robot supports.
struct RobotTimerProperties: Decodable, Sendable {
    let supportedActions: [String]
    let supportedPreActions: [String]
}

/// A robot-specific setting from `QuirksCapability`. Decoding is lenient so a single
/// malformed quirk does not break the whole list.
struct RobotQuirk: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let description: String
    let value: String
    let options: [String]

    private enum CodingKeys: String, CodingKey { case id, title, description, value, options }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? values.decode(String.self, forKey: .id)) ?? UUID().uuidString
        title = (try? values.decode(String.self, forKey: .title)) ?? id
        description = (try? values.decode(String.self, forKey: .description)) ?? ""
        value = (try? values.decode(String.self, forKey: .value)) ?? ""
        options = (try? values.decode([String].self, forKey: .options)) ?? []
    }
}

/// A consumable with its remaining life; `maxValue` comes from the capability properties.
struct RobotConsumable: Decodable, Identifiable, Sendable {
    let type: String
    let subType: String?
    let remaining: ConsumableRemaining
    let maxValue: Double?
    var id: String { "\(type)-\(subType ?? "")" }
}

/// Remaining life in the unit Valetudo reports, e.g. `minutes`.
struct ConsumableRemaining: Decodable, Sendable {
    let value: Double
    let unit: String
}

/// Properties of `ConsumableMonitoringCapability`.
private struct ConsumableProperties: Decodable, Sendable {
    let availableConsumables: [ConsumableMetadata]
}

/// Maximum value of a consumable; matched to its state via type and subtype.
private struct ConsumableMetadata: Decodable, Sendable {
    let type: String
    let subType: String?
    let maxValue: Double?

    var id: String { "\(type)-\(subType ?? "")" }
}

/// A Valetudo event; `kind` is the event class name from `__class`.
struct RobotEvent: Decodable, Identifiable, Sendable {
    let id: String
    let timestamp: String
    let type: String?
    let subType: String?
    let kind: String
    let message: String?
    let description: String?
    let reason: String?
    let processed: Bool
    let previousVersion: String?
    let newVersion: String?

    var date: Date? {
        try? Date(timestamp, strategy: .iso8601)
    }

    private enum CodingKeys: String, CodingKey {
        case kind = "__class"
        case id, timestamp, type, subType, message, description, reason, processed, previousVersion, newVersion
    }
}

/// Valetudo returns events as an object keyed by ID; a plain array is accepted as well.
private struct RobotEventCollection: Decodable {
    let events: [RobotEvent]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let eventsByID = try? container.decode([String: RobotEvent].self) {
            events = Array(eventsByID.values)
        } else {
            events = try container.decode([RobotEvent].self)
        }
    }
}

extension Error {
    /// The robot was unreachable, e.g. because the device is not on the home network.
    var isValetudoConnectionFailure: Bool {
        guard let urlError = self as? URLError else { return false }
        return [
            .notConnectedToInternet,
            .networkConnectionLost,
            .cannotFindHost,
            .cannotConnectToHost,
            .dnsLookupFailed,
            .timedOut
        ].contains(urlError.code)
    }

    /// Error text for display. For connection failures the app cannot tell whether the device
    /// is outside the home network or the robot itself is unreachable, so the hint names both.
    var valetudoDisplayDescription: String {
        if isValetudoConnectionFailure {
            return String(
                localized: "error.connection.homeNetwork",
                defaultValue: "The robot can't be reached. Make sure you're connected to your home network and the robot is turned on."
            )
        }

        return localizedDescription
    }
}

/// Errors while talking to the Valetudo API.
enum ValetudoConnectionError: LocalizedError {
    case invalidAddress
    case invalidResponse
    case authenticationRequired
    case serverError(Int)
    case missingBatteryState

    var errorDescription: String? {
        switch self {
        case .invalidAddress: String(localized: "error.connection.invalidAddress", defaultValue: "The address is invalid.")
        case .invalidResponse: String(localized: "error.connection.invalidResponse", defaultValue: "The robot returned an invalid response.")
        case .authenticationRequired: String(localized: "error.connection.authentication", defaultValue: "The username or password is incorrect.")
        case .serverError(let statusCode): String(localized: "error.connection.httpStatus", defaultValue: "The robot responded with HTTP status \(statusCode).")
        case .missingBatteryState: String(localized: "error.connection.missingBattery", defaultValue: "Valetudo did not provide a battery level.")
        }
    }
}

/// Endpoints of the Valetudo REST API (`/api/v2`). Requests go through `ValetudoHTTP`.
struct ValetudoClient: Sendable {
    /// Reads the state attributes with the short status timeout. Without a battery attribute
    /// the response does not count as a valid robot state.
    func fetchSnapshot(configuration: RobotConfiguration) async throws -> RobotSnapshot {
        let attributes: [StateAttribute] = try await get(
            "api/v2/robot/state/attributes",
            configuration: configuration,
            timeout: ValetudoHTTP.statusTimeout
        )
        guard let battery = attributes.first(where: { $0.kind == "BatteryStateAttribute" }),
              let batteryLevel = battery.level else { throw ValetudoConnectionError.missingBatteryState }
        let status = attributes.first(where: { $0.kind == "StatusStateAttribute" })

        let presets: [String: String] = Dictionary(uniqueKeysWithValues: attributes.compactMap { attribute -> (String, String)? in
            guard attribute.kind == "PresetSelectionStateAttribute", let type = attribute.type,
                  let value = attribute.value else { return nil }
            return (type, value)
        })
        let components = attributes.compactMap { attribute -> DockComponent? in
            guard attribute.kind == "DockComponentStateAttribute", let type = attribute.type,
                  let value = attribute.value else { return nil }
            return DockComponent(type: type, value: value)
        }
        return RobotSnapshot(
            batteryLevel: min(max(batteryLevel, 0), 100),
            status: status?.value ?? "unknown",
            statusFlag: status?.flag,
            batteryState: battery.flag,
            selectedPresets: presets,
            dockStatus: attributes.first(where: { $0.kind == "DockStatusStateAttribute" })?.value,
            dockComponents: components,
            mopAttached: attributes.first {
                $0.kind == "AttachmentStateAttribute" && $0.type == "mop"
            }?.attached == true
        )
    }

    /// Loads capabilities, then preset lists and pass limits of the supported capabilities in parallel.
    func fetchControls(configuration: RobotConfiguration) async throws -> RobotControls {
        let capabilities = try await fetchCapabilities(configuration: configuration)
        async let modes = fetchPresetsIfAvailable("OperationModeControlCapability", capabilities: capabilities, configuration: configuration)
        async let fans = fetchPresetsIfAvailable("FanSpeedControlCapability", capabilities: capabilities, configuration: configuration)
        async let water = fetchPresetsIfAvailable("WaterUsageControlCapability", capabilities: capabilities, configuration: configuration)
        async let segmentIterations = fetchMaxIterationsIfAvailable("MapSegmentationCapability", capabilities: capabilities, configuration: configuration)
        async let zoneIterations = fetchMaxIterationsIfAvailable("ZoneCleaningCapability", capabilities: capabilities, configuration: configuration)
        var controls = try await RobotControls(capabilities: capabilities, operationModes: modes, fanSpeeds: fans, waterGrades: water)
        controls.maxSegmentIterations = await segmentIterations
        controls.maxZoneIterations = await zoneIterations
        return controls
    }

    /// Older Valetudo versions report no passes; the limit then stays at one.
    private func fetchMaxIterationsIfAvailable(_ capability: String, capabilities: Set<String>, configuration: RobotConfiguration) async -> Int {
        guard capabilities.contains(capability),
              let properties: CleaningIterationProperties = try? await get("api/v2/robot/capabilities/\(capability)/properties", configuration: configuration)
        else { return 1 }
        return max(properties.iterationCount.max, 1)
    }

    func fetchCapabilities(configuration: RobotConfiguration) async throws -> Set<String> {
        let list: [String] = try await get("api/v2/robot/capabilities", configuration: configuration)
        return Set(list)
    }

    /// Rooms without the full map; sufficient for selection lists and full cleaning.
    func fetchSegments(configuration: RobotConfiguration) async throws -> [RobotSegment] {
        try await get("api/v2/robot/capabilities/MapSegmentationCapability", configuration: configuration)
    }

    func fetchRobotInfo(configuration: RobotConfiguration) async throws -> RobotInfo {
        try await get("api/v2/robot", configuration: configuration)
    }

    func fetchValetudoVersion(configuration: RobotConfiguration) async throws -> String {
        let version: ValetudoVersion = try await get("api/v2/valetudo/version", configuration: configuration)
        return version.release
    }

    func fetchUpdaterState(configuration: RobotConfiguration) async throws -> ValetudoUpdaterState {
        try await get("api/v2/updater/state", configuration: configuration)
    }

    func performUpdaterAction(_ action: String, configuration: RobotConfiguration) async throws {
        try await sendJSON(
            "api/v2/updater",
            method: "PUT",
            body: ValetudoUpdaterAction(action: action),
            configuration: configuration
        )
    }

    func fetchTotalStatistics(configuration: RobotConfiguration) async throws -> [RobotStatistic] {
        try await get("api/v2/robot/capabilities/TotalStatisticsCapability", configuration: configuration)
    }

    /// Statistics of the running or most recently finished cleanup.
    func fetchCurrentStatistics(configuration: RobotConfiguration) async throws -> [RobotStatistic] {
        try await get("api/v2/robot/capabilities/CurrentStatisticsCapability", configuration: configuration)
    }

    /// Valetudo returns timers as an object keyed by ID.
    func fetchTimers(configuration: RobotConfiguration) async throws -> [RobotTimer] {
        let timers: [String: RobotTimer] = try await get("api/v2/timers", configuration: configuration)
        return timers.values.sorted {
            ($0.hour, $0.minute, $0.id) < ($1.hour, $1.minute, $1.id)
        }
    }

    func fetchTimerProperties(configuration: RobotConfiguration) async throws -> RobotTimerProperties {
        try await get("api/v2/timers/properties", configuration: configuration)
    }

    func fetchQuirks(configuration: RobotConfiguration) async throws -> [RobotQuirk] {
        try await get("api/v2/robot/capabilities/QuirksCapability", configuration: configuration)
    }

    /// Current state of a capability, e.g. `enabled` or `mode`.
    func fetchRobotOptionState(capability: String, configuration: RobotConfiguration) async throws -> [String: RobotOptionValue] {
        try await get("api/v2/robot/capabilities/\(capability)", configuration: configuration)
    }

    func fetchSelectionOptionValues(capability: String, configuration: RobotConfiguration) async throws -> [String] {
        let properties: SelectionOptionProperties = try await get(
            "api/v2/robot/capabilities/\(capability)/properties",
            configuration: configuration
        )
        return properties.supportedValues
    }

    /// Consumable states combined with the maximum values from the capability properties.
    /// The properties are optional; without them, no percentage can be computed.
    func fetchConsumables(configuration: RobotConfiguration) async throws -> [RobotConsumable] {
        async let consumables: [RobotConsumable] = get(
            "api/v2/robot/capabilities/ConsumableMonitoringCapability",
            configuration: configuration
        )
        async let properties: ConsumableProperties? = try? get(
            "api/v2/robot/capabilities/ConsumableMonitoringCapability/properties",
            configuration: configuration
        )

        let states = try await consumables
        let maximumValues = await properties?.availableConsumables.reduce(into: [String: Double]()) { values, metadata in
            values[metadata.id] = metadata.maxValue
        } ?? [:]

        return states.map { consumable in
            RobotConsumable(
                type: consumable.type,
                subType: consumable.subType,
                remaining: consumable.remaining,
                maxValue: maximumValues[consumable.id]
            )
        }
    }

    /// Events sorted newest first.
    func fetchEvents(configuration: RobotConfiguration) async throws -> [RobotEvent] {
        let collection: RobotEventCollection = try await get("api/v2/events", configuration: configuration)
        return collection.events.sorted { $0.timestamp > $1.timestamp }
    }

    /// Answers an event that asks for a decision; `interaction` is `yes` or `no`.
    func interactWithEvent(id: String, interaction: String, configuration: RobotConfiguration) async throws {
        try await sendJSON(
            "api/v2/events/\(id)/interact",
            method: "PUT",
            body: EventInteractionRequest(interaction: interaction),
            configuration: configuration
        )
    }

    func selectPreset(_ preset: String, capability: String, configuration: RobotConfiguration) async throws {
        try await sendJSON("api/v2/robot/capabilities/\(capability)/preset", method: "PUT", body: ["name": preset], configuration: configuration)
    }

    func perform(action: String, capability: String, configuration: RobotConfiguration) async throws {
        try await sendJSON("api/v2/robot/capabilities/\(capability)", method: "PUT", body: ["action": action], configuration: configuration)
    }

    func setRobotOption(capability: String, field: String, value: String, configuration: RobotConfiguration) async throws {
        try await sendJSON(
            "api/v2/robot/capabilities/\(capability)",
            method: "PUT",
            body: [field: value],
            configuration: configuration
        )
    }

    func setSpeakerVolume(_ value: Int, configuration: RobotConfiguration) async throws {
        try await sendJSON(
            "api/v2/robot/capabilities/SpeakerVolumeControlCapability",
            method: "PUT",
            body: SpeakerVolumeRequest(value: value),
            configuration: configuration
        )
    }

    func fetchDoNotDisturb(configuration: RobotConfiguration) async throws -> DoNotDisturbConfiguration {
        try await get("api/v2/robot/capabilities/DoNotDisturbCapability", configuration: configuration)
    }

    func setDoNotDisturb(_ dnd: DoNotDisturbConfiguration, configuration: RobotConfiguration) async throws {
        try await sendJSON("api/v2/robot/capabilities/DoNotDisturbCapability", method: "PUT", body: dnd, configuration: configuration)
    }

    func cleanSegments(_ ids: [String], iterations: Int, configuration: RobotConfiguration) async throws {
        let body = SegmentCleaningCommand(action: "start_segment_action", segmentIds: ids, iterations: iterations)
        try await sendJSON("api/v2/robot/capabilities/MapSegmentationCapability", method: "PUT", body: body, configuration: configuration)
    }

    func cleanZone(_ zone: CleaningZone, iterations: Int, configuration: RobotConfiguration) async throws {
        let body = ZoneCleaningCommand(action: "start_zones_action", zones: [zone], iterations: iterations)
        try await sendJSON("api/v2/robot/capabilities/ZoneCleaningCapability", method: "PUT", body: body, configuration: configuration)
    }

    func goTo(_ coordinate: MapCoordinate, configuration: RobotConfiguration) async throws {
        try await sendJSON("api/v2/robot/capabilities/GoToLocationCapability", method: "PUT", body: GoToCommand(action: "goto", coordinates: coordinate), configuration: configuration)
    }

    func setQuirk(id: String, value: String, configuration: RobotConfiguration) async throws {
        try await sendJSON(
            "api/v2/robot/capabilities/QuirksCapability",
            method: "PUT",
            body: ["id": id, "value": value],
            configuration: configuration
        )
    }

    /// Creates a timer with POST or updates an existing one with PUT.
    func saveTimer(_ timer: RobotTimer, isNew: Bool, configuration: RobotConfiguration) async throws {
        let path = isNew ? "api/v2/timers" : "api/v2/timers/\(timer.id)"
        let body = TimerWriteRequest(timer: timer)
        try await sendJSON(path, method: isNew ? "POST" : "PUT", body: body, configuration: configuration)
    }

    func deleteTimer(id: String, configuration: RobotConfiguration) async throws {
        _ = try await ValetudoHTTP.send(ValetudoHTTP.request(path: "api/v2/timers/\(id)", method: "DELETE", configuration: configuration))
    }

    func executeTimer(id: String, configuration: RobotConfiguration) async throws {
        try await sendJSON(
            "api/v2/timers/\(id)/action",
            method: "PUT",
            body: ["action": "execute_now"],
            configuration: configuration
        )
    }

    /// The consumable is addressed by type and, if present, subtype in the path.
    func resetConsumable(_ consumable: RobotConsumable, configuration: RobotConfiguration) async throws {
        var path = "api/v2/robot/capabilities/ConsumableMonitoringCapability/\(consumable.type)"
        if let subType = consumable.subType {
            path += "/\(subType)"
        }
        try await sendJSON(path, method: "PUT", body: ["action": "reset"], configuration: configuration)
    }

    private func fetchPresetsIfAvailable(_ capability: String, capabilities: Set<String>, configuration: RobotConfiguration) async throws -> [String] {
        guard capabilities.contains(capability) else { return [] }
        return try await get("api/v2/robot/capabilities/\(capability)/presets", configuration: configuration)
    }

    private func get<Response: Decodable>(
        _ path: String,
        configuration: RobotConfiguration,
        timeout: TimeInterval = ValetudoHTTP.defaultTimeout
    ) async throws -> Response {
        try await ValetudoHTTP.get(path, configuration: configuration, timeout: timeout)
    }

    private func sendJSON<Body: Encodable>(_ path: String, method: String, body: Body, configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(path, method: method, body: body, configuration: configuration)
    }
}

/// A state attribute; `kind` is the attribute class name from `__class`.
private struct StateAttribute: Decodable {
    let kind: String
    let type: String?
    let level: Int?
    let value: String?
    let flag: String?
    let attached: Bool?
    private enum CodingKeys: String, CodingKey { case kind = "__class"; case type, level, value, flag, attached }
}

/// Body of `MapSegmentationCapability` for cleaning rooms.
private struct SegmentCleaningCommand: Encodable {
    let action: String
    let segmentIds: [String]
    let iterations: Int

    private enum CodingKeys: String, CodingKey {
        case action
        case segmentIds = "segment_ids"
        case iterations
    }
}
/// Body of `ZoneCleaningCapability`.
private struct ZoneCleaningCommand: Encodable { let action: String; let zones: [CleaningZone]; let iterations: Int }
/// Body of `GoToLocationCapability`.
private struct GoToCommand: Encodable { let action: String; let coordinates: MapCoordinate }

/// Timer body for writing: without ID, and without parameters Valetudo does not accept for
/// the respective action.
private struct TimerWriteRequest: Encodable {
    let label: String?
    let enabled: Bool
    let dow: [Int]
    let hour: Int
    let minute: Int
    let action: RobotTimerAction
    let preActions: [RobotTimerPreAction]

    private enum CodingKeys: String, CodingKey {
        case label, enabled, dow, hour, minute, action
        case preActions = "pre_actions"
    }

    init(timer: RobotTimer) {
        label = timer.label
        enabled = timer.enabled
        dow = timer.dow
        hour = timer.hour
        minute = timer.minute

        var normalizedAction = timer.action
        if normalizedAction.type == "full_cleanup" {
            normalizedAction.params.segmentIds = nil
            normalizedAction.params.iterations = nil
            normalizedAction.params.customOrder = nil
        }
        normalizedAction.params.operationMode = nil
        normalizedAction.params.fanSpeed = nil
        normalizedAction.params.waterGrade = nil
        action = normalizedAction
        preActions = timer.preActions
    }
}

/// Shared state of the connection to one robot: status, capabilities, lists and settings.
/// One instance exists per main interface and is recreated when switching robots.
@MainActor @Observable
final class RobotConnection {
    private(set) var snapshot: RobotSnapshot?
    /// Capabilities are cached per robot so dependent controls appear before the first request.
    private(set) var controls = RobotControls.empty {
        didSet {
            UserDefaults.standard.set(controls.capabilities.sorted(), forKey: RobotDefaultsKey.capabilities.key(for: robotID))
        }
    }
    /// The robot's rooms. Only `ValetudoMapStore` loads the full map, when it is displayed.
    private(set) var segments: [RobotSegment] = []
    private(set) var robotInfo: RobotInfo? {
        didSet {
            guard let modelName = robotInfo?.modelName.trimmingCharacters(in: .whitespacesAndNewlines),
                  !modelName.isEmpty else { return }
            lastKnownModelName = modelName
            UserDefaults.standard.set(modelName, forKey: RobotDefaultsKey.modelName.key(for: robotID))
        }
    }
    /// Cached model name, shown while the robot is unreachable.
    private(set) var lastKnownModelName: String?
    private(set) var valetudoVersion: String?
    /// Version of a found update; cached because Valetudo keeps it only until the robot restarts.
    private(set) var nextValetudoVersion: String?
    private(set) var nextValetudoChangelog: String?
    private(set) var updaterState: ValetudoUpdaterState?
    private(set) var isCheckingForUpdate = false
    private(set) var isInstallingUpdate = false
    /// Set after an update was installed until the robot reports a new version.
    private(set) var isWaitingForUpdateRestart = false
    private(set) var updaterErrorMessage: String?
    private var updateStartingVersion: String?
    /// Start of the running update; limits the wait for the restart.
    private var updateRestartPendingSince: Date?
    /// If the robot restarts with the old version after a failed update, the version never
    /// changes; after this timeout the wait counts as finished.
    private static let updateRestartTimeout: TimeInterval = 15 * 60
    private(set) var timers: [RobotTimer] = []
    private(set) var timerProperties: RobotTimerProperties?
    private(set) var quirks: [RobotQuirk] = []
    private(set) var robotOptionStates: [String: [String: RobotOptionValue]] = [:]
    /// Values of selection options supported by the robot, keyed by capability.
    private(set) var selectionOptionValues: [String: [String]] = [:]
    private(set) var consumables: [RobotConsumable] = []
    private(set) var events: [RobotEvent] = []
    /// `nil` as long as the statistics have never been loaded.
    private(set) var totalStatistics: [RobotStatistic]?
    /// Statistics of the running or last cleanup; `nil` as long as they have never been loaded.
    private(set) var currentStatistics: [RobotStatistic]?
    private(set) var isRefreshing = false
    private var isRefreshingDetails = false
    private(set) var isSendingCommand = false
    private(set) var isLoadingTimers = false
    private(set) var isLoadingQuirks = false
    private(set) var isLoadingConsumables = false
    private(set) var isLoadingEvents = false
    private(set) var eventsErrorMessage: String?
    private(set) var resettingConsumableID: String?
    /// Connection error; set while the robot is unreachable.
    private(set) var errorMessage: String?
    /// Error of the last failed command, shown as an alert.
    private(set) var commandErrorMessage: String?
    /// Selected rooms; persisted per robot across app launches.
    var selectedSegmentIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(selectedSegmentIDs).sorted(), forKey: RobotDefaultsKey.selectedSegments.key(for: robotID)) }
    }
    /// Requested passes; clamped to the mode's maximum when starting (`cleaningIterations(for:)`).
    var cleaningIterations: Int {
        didSet { UserDefaults.standard.set(cleaningIterations, forKey: RobotDefaultsKey.cleaningIterations.key(for: robotID)) }
    }
    /// `nil` as long as the period has not been loaded. Times in local time.
    private(set) var doNotDisturb: DoNotDisturbConfiguration?
    /// Rooms hidden in the app; hiding also removes them from the selection.
    private(set) var hiddenSegmentIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(hiddenSegmentIDs).sorted(), forKey: hiddenSegmentsDefaultsKey)
            selectedSegmentIDs.subtract(hiddenSegmentIDs)
        }
    }
    /// Manually chosen room symbols keyed by segment ID; they override the name rules.
    private(set) var segmentSymbols: [String: String] {
        didSet { UserDefaults.standard.set(segmentSymbols, forKey: segmentSymbolsDefaultsKey) }
    }
    var cleaningSelectionMode = MapSelectionMode.rooms
    var selectedZoneStart: MapCoordinate?
    var selectedZoneEnd: MapCoordinate?
    var selectedTarget: MapCoordinate?

    var customName: String {
        didSet { UserDefaults.standard.set(customName, forKey: customNameDefaultsKey) }
    }
    /// Lets the robot ask its update provider (GitHub) for new Valetudo versions once a month;
    /// the app itself only talks to the robot. Off by default so the robot does not connect
    /// to the outside without consent.
    var isAutomaticUpdateCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(
                isAutomaticUpdateCheckEnabled,
                forKey: RobotDefaultsKey.automaticUpdateCheck.key(for: robotID)
            )
        }
    }

    /// ID of the robot in `RobotStore`; key for all robot-specific settings.
    let robotID: UUID
    let configuration: RobotConfiguration
    private let client = ValetudoClient()

    private var hiddenSegmentsDefaultsKey: String {
        RobotDefaultsKey.hiddenSegments.key(for: robotID)
    }

    private var segmentSymbolsDefaultsKey: String {
        RobotDefaultsKey.segmentSymbols.key(for: robotID)
    }

    private var customNameDefaultsKey: String {
        RobotDefaultsKey.customName.key(for: robotID)
    }

    init(robotID: UUID, configuration: RobotConfiguration) {
        self.robotID = robotID
        self.configuration = configuration
        let key = RobotDefaultsKey.hiddenSegments.key(for: robotID)
        hiddenSegmentIDs = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        selectedSegmentIDs = Set(UserDefaults.standard.stringArray(forKey: RobotDefaultsKey.selectedSegments.key(for: robotID)) ?? [])
        cleaningIterations = max(UserDefaults.standard.integer(forKey: RobotDefaultsKey.cleaningIterations.key(for: robotID)), 1)
        segmentSymbols = UserDefaults.standard.dictionary(forKey: RobotDefaultsKey.segmentSymbols.key(for: robotID)) as? [String: String] ?? [:]
        // Last known capabilities, so dependent links do not only appear after loading.
        // The preset lists follow with the next successful request.
        let cachedCapabilities = UserDefaults.standard.stringArray(forKey: RobotDefaultsKey.capabilities.key(for: robotID)) ?? []
        controls = RobotControls(capabilities: Set(cachedCapabilities), operationModes: [], fanSpeeds: [], waterGrades: [])
        customName = UserDefaults.standard.string(forKey: RobotDefaultsKey.customName.key(for: robotID)) ?? ""
        isAutomaticUpdateCheckEnabled = UserDefaults.standard.bool(forKey: RobotDefaultsKey.automaticUpdateCheck.key(for: robotID))
        lastKnownModelName = UserDefaults.standard.string(forKey: RobotDefaultsKey.modelName.key(for: robotID))
        nextValetudoVersion = UserDefaults.standard.string(forKey: RobotDefaultsKey.nextValetudoVersion.key(for: robotID))
        nextValetudoChangelog = UserDefaults.standard.string(forKey: RobotDefaultsKey.nextValetudoChangelog.key(for: robotID))
        // The older storage format kept only `true` here; without a timestamp the wait counts as finished.
        updateRestartPendingSince = UserDefaults.standard.object(forKey: RobotDefaultsKey.updateRestartPending.key(for: robotID)) as? Date
        isWaitingForUpdateRestart = updateRestartPendingSince != nil
        updateStartingVersion = UserDefaults.standard.string(forKey: RobotDefaultsKey.updateStartingVersion.key(for: robotID))
        if !isWaitingForUpdateRestart {
            finishWaitingForUpdateRestart()
        }
    }

    /// Custom name, otherwise the current or last known model name.
    var displayName: String? {
        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }

        let currentModelName = robotInfo?.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let currentModelName, !currentModelName.isEmpty { return currentModelName }

        let cachedModelName = lastKnownModelName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return cachedModelName?.isEmpty == false ? cachedModelName : nil
    }

    /// Name for headings: custom name, otherwise model name, otherwise a generic placeholder.
    var robotTitle: String {
        displayName ?? String(localized: "robot.defaultName", defaultValue: "Robot Vacuum")
    }

    var visibleSegments: [RobotSegment] {
        segments.filter { !hiddenSegmentIDs.contains($0.id) }
    }

    var visibleSegmentIDs: Set<String> {
        Set(visibleSegments.map(\.id))
    }

    func setSegment(_ id: String, hidden: Bool) {
        if hidden {
            hiddenSegmentIDs.insert(id)
        } else {
            hiddenSegmentIDs.remove(id)
        }
    }

    /// Maximum passes in the given mode; below 2, the selection is not offered.
    func maxCleaningIterations(for mode: MapSelectionMode) -> Int {
        switch mode {
        case .rooms: controls.maxSegmentIterations
        case .zone: controls.maxZoneIterations
        case .point: 1
        }
    }

    /// Passes a cleaning in the given mode actually starts with.
    func cleaningIterations(for mode: MapSelectionMode) -> Int {
        min(cleaningIterations, maxCleaningIterations(for: mode))
    }

    /// Sets a room's symbol; `nil` returns to the automatic name rules.
    func setSegment(_ id: String, symbol: String?) {
        segmentSymbols[id] = symbol
    }

    private static let activeRobotStatuses: Set<String> = [
        "cleaning",
        "segment_cleaning",
        "zone_cleaning",
        "spot_cleaning",
        "returning",
        "moving"
    ]
    private static let activeDockStatuses: Set<String> = ["cleaning", "drying", "emptying", "pause"]

    var isConnected: Bool { snapshot != nil && errorMessage == nil }
    var isRobotOperationActive: Bool {
        Self.activeRobotStatuses.contains(snapshot?.status.lowercased() ?? "")
    }
    var isDocked: Bool {
        snapshot?.status.lowercased() == "docked"
    }
    var isValetudoUpdateAvailable: Bool {
        nextValetudoVersion != nil
    }
    /// Status is polled while the robot or the dock is busy.
    var needsStatusPolling: Bool {
        isRobotOperationActive || Self.activeDockStatuses.contains((snapshot?.dockStatus ?? "").lowercased())
    }

    /// Loads the status and, in the background, the details. Errors only set `errorMessage`.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            snapshot = try await client.fetchSnapshot(configuration: configuration)
            // Without the capability list (first launch, nothing cached) almost all controls
            // are missing. If fetching it fails, the robot therefore counts as unreachable.
            if controls.capabilities.isEmpty {
                controls = try await client.fetchControls(configuration: configuration)
            }
            errorMessage = nil
            Task { await refreshDetails() }
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            errorMessage = error.valetudoDisplayDescription
        }
    }

    /// Lightweight status refresh used for polling.
    func refreshStatus() async {
        guard !isRefreshing else { return }
        // Without the capability list, a status-only request would hide the error from `refresh`.
        guard !controls.capabilities.isEmpty else {
            await refresh()
            return
        }
        do {
            snapshot = try await client.fetchSnapshot(configuration: configuration)
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            errorMessage = error.valetudoDisplayDescription
        }
    }

    /// Loads controls, rooms, robot info and version, finishes a pending update wait and runs
    /// the automatic update check.
    private func refreshDetails() async {
        guard !isRefreshingDetails else { return }
        isRefreshingDetails = true
        defer { isRefreshingDetails = false }

        async let controls = try? client.fetchControls(configuration: configuration)
        async let info = try? client.fetchRobotInfo(configuration: configuration)
        async let version = try? client.fetchValetudoVersion(configuration: configuration)

        if let controls = await controls { self.controls = controls }
        await refreshSegments()
        if let info = await info { self.robotInfo = info }
        if let version = await version {
            self.valetudoVersion = version
            if isWaitingForUpdateRestart, version != updateStartingVersion {
                finishWaitingForUpdateRestart()
            }
        }
        if isWaitingForUpdateRestart, !isInstallingUpdate,
           let since = updateRestartPendingSince,
           Date().timeIntervalSince(since) > Self.updateRestartTimeout {
            finishWaitingForUpdateRestart()
        }
        if !isWaitingForUpdateRestart {
            await checkForValetudoUpdateIfNeeded()
        }
    }

    func refreshSegments() async {
        guard controls.capabilities.contains("MapSegmentationCapability") else {
            segments = []
            return
        }
        if let segments = try? await client.fetchSegments(configuration: configuration) {
            self.segments = segments
            removeStaleSelectedSegments()
        }
    }

    /// Takes the rooms from a freshly loaded map. Valetudo applies changes such as a rename with a
    /// slight delay; the map receives them via live update, and this way the room list does too.
    func updateSegments(from map: ValetudoMap) {
        segments = map.layers.compactMap { layer in
            guard layer.type == "segment", let id = layer.metaData.segmentId else { return nil }
            return RobotSegment(id: id, name: layer.metaData.name)
        }
        removeStaleSelectedSegments()
    }

    /// The stored selection may contain rooms that no longer exist after joining or splitting.
    private func removeStaleSelectedSegments() {
        guard !segments.isEmpty else { return }
        let stale = selectedSegmentIDs.subtracting(segments.map(\.id))
        if !stale.isEmpty { selectedSegmentIDs.subtract(stale) }
    }

    func refreshTimers() async { await load(\.isLoadingTimers) { self.timers = try await self.client.fetchTimers(configuration: self.configuration); self.timerProperties = try? await self.client.fetchTimerProperties(configuration: self.configuration) } }
    func refreshQuirks() async { await load(\.isLoadingQuirks) { self.quirks = try await self.client.fetchQuirks(configuration: self.configuration) } }

    /// Loads the states of the given options in parallel; failed requests keep their previous state.
    func refreshRobotOptions(_ capabilities: [String]) async {
        let client = self.client
        let configuration = self.configuration
        let states = await withTaskGroup(of: (String, [String: RobotOptionValue]?).self) { group in
            for capability in capabilities {
                group.addTask {
                    let state = try? await client.fetchRobotOptionState(capability: capability, configuration: configuration)
                    return (capability, state)
                }
            }

            var result: [String: [String: RobotOptionValue]] = [:]
            for await (capability, state) in group {
                if let state {
                    result[capability] = state
                }
            }
            return result
        }

        robotOptionStates.merge(states) { _, refreshed in refreshed }
    }

    /// Loads the value lists of selection options. Capabilities the robot lacks are skipped;
    /// on failure, the previous list is kept.
    func refreshSelectionOptionValues(_ capabilities: [String]) async {
        let client = self.client
        let configuration = self.configuration
        let supported = capabilities.filter { controls.capabilities.contains($0) }
        let values = await withTaskGroup(of: (String, [String]?).self) { group in
            for capability in supported {
                group.addTask {
                    let values = try? await client.fetchSelectionOptionValues(capability: capability, configuration: configuration)
                    return (capability, values)
                }
            }

            var result: [String: [String]] = [:]
            for await (capability, values) in group {
                if let values {
                    result[capability] = values
                }
            }
            return result
        }

        selectionOptionValues.merge(values) { _, refreshed in refreshed }
    }
    func refreshConsumables() async {
        guard controls.capabilities.contains("ConsumableMonitoringCapability") else {
            consumables = []
            return
        }
        await load(\.isLoadingConsumables) { self.consumables = try await self.client.fetchConsumables(configuration: self.configuration) }
    }
    func refreshEvents() async {
        guard !isLoadingEvents else { return }
        isLoadingEvents = true
        eventsErrorMessage = nil
        defer { isLoadingEvents = false }
        do {
            events = try await client.fetchEvents(configuration: configuration)
        } catch {
            eventsErrorMessage = error.valetudoDisplayDescription
        }
    }

    func refreshTotalStatistics() async {
        guard controls.capabilities.contains("TotalStatisticsCapability") else {
            totalStatistics = []
            return
        }
        // On failure the previous statistics remain; without any, they count as empty so no
        // loading indicator gets stuck.
        totalStatistics = (try? await client.fetchTotalStatistics(configuration: configuration)) ?? totalStatistics ?? []
    }

    func refreshCurrentStatistics() async {
        guard controls.capabilities.contains("CurrentStatisticsCapability") else {
            currentStatistics = []
            return
        }
        // Same error handling as the total statistics.
        currentStatistics = (try? await client.fetchCurrentStatistics(configuration: configuration)) ?? currentStatistics ?? []
    }

    /// Accepts or rejects a pending map change via its event. Rejecting discards the new map.
    func answerPendingMapChange(eventID: String, accept: Bool) async {
        await sendCommand {
            try await self.client.interactWithEvent(
                id: eventID,
                interaction: accept ? "yes" : "no",
                configuration: self.configuration
            )
        }
        await refreshEvents()
    }

    /// Automatic update check, at most every seven days (after a failure once a day) and only if
    /// enabled for this robot.
    func checkForValetudoUpdateIfNeeded() async {
        guard isAutomaticUpdateCheckEnabled else { return }
        // Valetudo only checks while the robot is docked; otherwise the attempt follows on a
        // later refresh.
        guard isDocked else { return }
        let defaults = UserDefaults.standard
        if let lastCheck = defaults.object(forKey: RobotDefaultsKey.lastUpdateCheck.key(for: robotID)) as? Date,
           let nextCheck = Calendar.current.date(byAdding: .day, value: 7, to: lastCheck),
           nextCheck > Date() {
            return
        }
        // A failed attempt is only repeated after a day, so that e.g. a disabled updater is not
        // asked again on every refresh.
        let failedCheckKey = RobotDefaultsKey.failedUpdateCheck.key(for: robotID)
        if let failedCheck = defaults.object(forKey: failedCheckKey) as? Date,
           let nextAttempt = Calendar.current.date(byAdding: .day, value: 1, to: failedCheck),
           nextAttempt > Date() {
            return
        }
        await checkForValetudoUpdate()
        if updaterErrorMessage != nil {
            defaults.set(Date(), forKey: failedCheckKey)
        }
        // The automatic check runs in the background; its error should not appear later as an
        // alert in the update view.
        updaterErrorMessage = nil
    }

    func checkForValetudoUpdate() async {
        guard !isCheckingForUpdate, !isInstallingUpdate else { return }
        // Valetudo rejects the check outside the dock with an English message; the app does not
        // ask at all then and explains it itself.
        guard isDocked else {
            updaterErrorMessage = Self.updaterNotDockedMessage
            return
        }
        isCheckingForUpdate = true
        updaterErrorMessage = nil
        defer { isCheckingForUpdate = false }

        do {
            let state = try await runUpdaterCheck()
            nextValetudoVersion = state.updateAvailable ? state.version : nil
            nextValetudoChangelog = state.updateAvailable ? state.changelog : nil
            let defaults = UserDefaults.standard
            defaults.set(nextValetudoVersion, forKey: RobotDefaultsKey.nextValetudoVersion.key(for: robotID))
            defaults.set(nextValetudoChangelog, forKey: RobotDefaultsKey.nextValetudoChangelog.key(for: robotID))
            defaults.set(Date(), forKey: RobotDefaultsKey.lastUpdateCheck.key(for: robotID))
            defaults.removeObject(forKey: RobotDefaultsKey.failedUpdateCheck.key(for: robotID))
        } catch {
            updaterErrorMessage = error.valetudoDisplayDescription
        }
    }

    private static var updaterNotDockedMessage: String {
        String(localized: "updater.error.notDocked", defaultValue: "Updates are only possible while the robot is in its dock.")
    }

    /// Lets the robot's updater check for an update. The robot itself asks its update provider
    /// (releases or nightly); the app only talks to the robot. Valetudo never checks on its own;
    /// an update already found remains until the robot's next restart.
    private func runUpdaterCheck() async throws -> ValetudoUpdaterState {
        var state = try await client.fetchUpdaterState(configuration: configuration)
        updaterState = state
        switch state.kind {
        case "ValetudoUpdaterApprovalPendingState":
            return state
        case "ValetudoUpdaterDisabledState":
            throw ValetudoUpdaterCheckError.disabled
        case "ValetudoUpdaterIdleState", "ValetudoUpdaterErrorState", "ValetudoUpdaterNoUpdateRequiredState":
            break
        default:
            // Download or installation is already running; a check is not possible then.
            return state
        }

        // Valetudo responds immediately and keeps checking in the background.
        try await client.performUpdaterAction("check", configuration: configuration)
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(500))
            state = try await client.fetchUpdaterState(configuration: configuration)
            updaterState = state
            guard !state.busy else { continue }
            switch state.kind {
            case "ValetudoUpdaterApprovalPendingState", "ValetudoUpdaterNoUpdateRequiredState":
                return state
            case "ValetudoUpdaterErrorState":
                throw ValetudoUpdaterCheckError.failed(state.message)
            default:
                continue
            }
        }
        throw ValetudoUpdaterCheckError.timeout
    }

    /// Re-checks, downloads and applies the update, then waits for the robot to restart with
    /// the new version. The waiting state survives app restarts.
    func installValetudoUpdate() async {
        guard isValetudoUpdateAvailable, !isInstallingUpdate else { return }
        guard isDocked else {
            updaterErrorMessage = Self.updaterNotDockedMessage
            return
        }
        isInstallingUpdate = true
        isWaitingForUpdateRestart = true
        updateStartingVersion = valetudoVersion
        updateRestartPendingSince = Date()
        updaterErrorMessage = nil
        let defaults = UserDefaults.standard
        defaults.set(updateRestartPendingSince, forKey: RobotDefaultsKey.updateRestartPending.key(for: robotID))
        defaults.set(updateStartingVersion, forKey: RobotDefaultsKey.updateStartingVersion.key(for: robotID))
        var updateWasHandedOff = false
        defer {
            isInstallingUpdate = false
            if !updateWasHandedOff {
                finishWaitingForUpdateRestart()
            }
        }

        do {
            guard try await runUpdaterCheck().updateAvailable else {
                // The robot no longer knows an update, e.g. because it has been installed in the meantime.
                nextValetudoVersion = nil
                nextValetudoChangelog = nil
                defaults.removeObject(forKey: RobotDefaultsKey.nextValetudoVersion.key(for: robotID))
                defaults.removeObject(forKey: RobotDefaultsKey.nextValetudoChangelog.key(for: robotID))
                updaterErrorMessage = String(
                    localized: "updater.noneKnown.message",
                    defaultValue: "No update is known."
                )
                return
            }

            try await client.performUpdaterAction("download", configuration: configuration)

            for _ in 0..<120 {
                try await Task.sleep(for: .seconds(1))
                let state = try await client.fetchUpdaterState(configuration: configuration)
                updaterState = state

                if state.kind == "ValetudoUpdaterErrorState" {
                    updaterErrorMessage = state.message
                    return
                }
                if state.kind == "ValetudoUpdaterApplyPendingState" {
                    try await client.performUpdaterAction("apply", configuration: configuration)
                    updateWasHandedOff = true
                    nextValetudoVersion = nil
                    nextValetudoChangelog = nil
                    defaults.removeObject(forKey: RobotDefaultsKey.nextValetudoVersion.key(for: robotID))
                    defaults.removeObject(forKey: RobotDefaultsKey.nextValetudoChangelog.key(for: robotID))
                    defaults.removeObject(forKey: RobotDefaultsKey.lastUpdateCheck.key(for: robotID))
                    return
                }
            }

            updaterErrorMessage = String(
                localized: "updater.error.downloadTimeout",
                defaultValue: "The update download took too long."
            )
        } catch {
            updaterErrorMessage = error.valetudoDisplayDescription
        }
    }

    /// Loads the period and converts it to local time.
    func refreshDoNotDisturb() async {
        if let configuration = try? await client.fetchDoNotDisturb(configuration: configuration) {
            doNotDisturb = configuration.convertedFromUTCToLocal()
        }
    }

    /// Expects times in local time and sends them to Valetudo in UTC.
    func setDoNotDisturb(_ dnd: DoNotDisturbConfiguration) async {
        await sendCommand {
            try await self.client.setDoNotDisturb(dnd.convertedFromLocalToUTC(), configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }
        await refreshDoNotDisturb()
    }

    func selectPreset(_ preset: String, capability: String) async { await sendCommand { try await self.client.selectPreset(preset, capability: capability, configuration: self.configuration) } }

    func setRobotOption(capability: String, field: String, value: String) async {
        await sendCommand {
            try await self.client.setRobotOption(
                capability: capability,
                field: field,
                value: value,
                configuration: self.configuration
            )
        }
        guard commandErrorMessage == nil else { return }
        await refreshRobotOptions([capability])
    }

    func setSpeakerVolume(_ value: Int) async {
        await sendCommand {
            try await self.client.setSpeakerVolume(value, configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }
        await refreshRobotOptions(["SpeakerVolumeControlCapability"])
    }

    /// Sends a capability action. For actions that change the robot or dock status, the status
    /// is polled briefly so the interface reflects the change right away.
    func perform(action: String, capability: String) async {
        let previousStatus = snapshot?.status
        let previousDockStatus = snapshot?.dockStatus
        await sendCommand {
            try await self.client.perform(action: action, capability: capability, configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }

        let basicActions = ["start", "pause", "stop", "home"]
        let dockCapabilities = [
            "AutoEmptyDockManualTriggerCapability",
            "MopDockCleanManualTriggerCapability",
            "MopDockDryManualTriggerCapability"
        ]
        let changesRobotStatus = capability == "BasicControlCapability" && basicActions.contains(action)
        let changesDockStatus = dockCapabilities.contains(capability)
        guard changesRobotStatus || changesDockStatus else { return }

        await waitForSnapshotChange(
            previousRobotStatus: previousStatus,
            previousDockStatus: previousDockStatus,
            checksRobotStatus: changesRobotStatus,
            checksDockStatus: changesDockStatus
        )
    }
    func cleanSegments(_ ids: [String]) async {
        let previousStatus = snapshot?.status
        let iterations = cleaningIterations(for: .rooms)
        await sendCommand {
            try await self.client.cleanSegments(ids, iterations: iterations, configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }
        await waitForRobotStatusChange(from: previousStatus)
    }

    func cleanZone(_ zone: CleaningZone) async {
        let previousStatus = snapshot?.status
        let iterations = cleaningIterations(for: .zone)
        await sendCommand {
            try await self.client.cleanZone(zone, iterations: iterations, configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }
        await waitForRobotStatusChange(from: previousStatus)
    }

    func goTo(_ coordinate: MapCoordinate) async {
        let previousStatus = snapshot?.status
        await sendCommand {
            try await self.client.goTo(coordinate, configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }
        await waitForRobotStatusChange(from: previousStatus)
    }

    // Map editing always runs with an open `ValetudoMapStore`. Its map updates keep the room
    // list current via `updateSegments(from:)`; an immediate request here could still return
    // the state before the change.

    func renameSegment(_ id: String, name: String) async {
        await sendCommand {
            try await self.client.renameSegment(id, name: name, configuration: self.configuration)
        }
    }

    func joinSegments(_ firstID: String, _ secondID: String) async {
        await sendCommand {
            try await self.client.joinSegments(firstID, secondID, configuration: self.configuration)
        }
    }

    func splitSegment(_ id: String, from start: MapCoordinate, to end: MapCoordinate) async {
        await sendCommand {
            try await self.client.splitSegment(id, from: start, to: end, configuration: self.configuration)
        }
    }

    func setSegmentMaterial(_ id: String, material: String) async {
        await sendCommand {
            try await self.client.setSegmentMaterial(id, material: material, configuration: self.configuration)
        }
    }

    func setVirtualRestrictions(_ restrictions: ValetudoVirtualRestrictions) async {
        await sendCommand {
            try await self.client.setVirtualRestrictions(restrictions, configuration: self.configuration)
        }
    }

    func setMapAnnotations(_ annotations: [ValetudoMapAnnotation]) async {
        await sendCommand {
            try await self.client.setMapAnnotations(annotations, configuration: self.configuration)
        }
    }

    /// Deletes the map. Segment IDs are reassigned afterwards, so hidden and selected rooms as
    /// well as chosen symbols lose their meaning and are reset.
    func resetMap() async {
        await sendCommand {
            try await self.client.perform(action: "reset", capability: "MapResetCapability", configuration: self.configuration)
            await self.refreshSegments()
        }
        guard commandErrorMessage == nil else { return }
        hiddenSegmentIDs.removeAll()
        segmentSymbols.removeAll()
        selectedSegmentIDs.removeAll()
    }

    /// Starts the cleaning configured under Area: all or selected rooms, a zone or a target.
    func startConfiguredCleaning() async {
        switch cleaningSelectionMode {
        case .rooms:
            if selectedSegmentIDs.isEmpty {
                await startWholeApartmentCleaning()
            } else {
                await startSelectedCleaning()
            }
        case .zone:
            guard let start = selectedZoneStart, let end = selectedZoneEnd else { return }
            let zone = CleaningZone(points: .init(
                pA: start,
                pB: .init(x: end.x, y: start.y),
                pC: end,
                pD: .init(x: start.x, y: end.y)
            ))
            await cleanZone(zone)
        case .point:
            guard let target = selectedTarget else { return }
            await goTo(target)
        }
    }

    func setQuirk(_ quirk: RobotQuirk, value: String) async {
        await sendCommand {
            try await self.client.setQuirk(id: quirk.id, value: value, configuration: self.configuration)
        }
        guard commandErrorMessage == nil else { return }
        await refreshQuirks()
    }
    func saveTimer(_ timer: RobotTimer, isNew: Bool) async { await sendCommand { try await self.client.saveTimer(timer, isNew: isNew, configuration: self.configuration); await self.refreshTimers() } }
    func deleteTimer(id: String) async { await sendCommand { try await self.client.deleteTimer(id: id, configuration: self.configuration); await self.refreshTimers() } }
    func executeTimer(id: String) async {
        let previousStatus = snapshot?.status
        await sendCommand {
            try await self.client.executeTimer(id: id, configuration: self.configuration)
        }

        guard commandErrorMessage == nil else { return }
        await waitForRobotStatusChange(from: previousStatus, attempts: 4)
    }
    func resetConsumable(_ consumable: RobotConsumable) async {
        resettingConsumableID = consumable.id
        defer { resettingConsumableID = nil }
        await sendCommand { try await self.client.resetConsumable(consumable, configuration: self.configuration); await self.refreshConsumables() }
    }
    /// Cleans the selected rooms, excluding hidden ones.
    func startSelectedCleaning() async {
        guard !selectedSegmentIDs.isEmpty else { return }
        await cleanSegments(Array(selectedSegmentIDs.subtracting(hiddenSegmentIDs)))
    }

    /// Full cleaning has no passes. If rooms are hidden or several passes are chosen, all visible
    /// rooms are therefore started as a room cleaning.
    func startWholeApartmentCleaning() async {
        let segmentIDs = visibleSegmentIDs
        if hiddenSegmentIDs.isEmpty, cleaningIterations(for: .rooms) == 1 || segmentIDs.isEmpty {
            await perform(action: "start", capability: "BasicControlCapability")
        } else {
            guard !segmentIDs.isEmpty else { return }
            await cleanSegments(Array(segmentIDs))
        }
    }

    private func finishWaitingForUpdateRestart() {
        isWaitingForUpdateRestart = false
        updateStartingVersion = nil
        updateRestartPendingSince = nil
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: RobotDefaultsKey.updateRestartPending.key(for: robotID))
        defaults.removeObject(forKey: RobotDefaultsKey.updateStartingVersion.key(for: robotID))
    }

    private func waitForRobotStatusChange(from previousStatus: String?, attempts: Int = 8) async {
        await waitForSnapshotChange(
            previousRobotStatus: previousStatus,
            previousDockStatus: nil,
            checksRobotStatus: true,
            checksDockStatus: false,
            attempts: attempts
        )
    }

    /// Polls the status every 500 ms until the observed status changes or the attempts run out.
    private func waitForSnapshotChange(
        previousRobotStatus: String?,
        previousDockStatus: String?,
        checksRobotStatus: Bool,
        checksDockStatus: Bool,
        attempts: Int = 8
    ) async {
        for _ in 0..<attempts {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            guard let refreshedSnapshot = try? await client.fetchSnapshot(configuration: configuration) else { continue }
            snapshot = refreshedSnapshot
            if checksRobotStatus && refreshedSnapshot.status != previousRobotStatus { return }
            if checksDockStatus && refreshedSnapshot.dockStatus != previousDockStatus { return }
        }
    }

    /// Discards the last reported command error after the user acknowledged it.
    func dismissCommandError() {
        commandErrorMessage = nil
    }

    /// Discards the last reported updater error after the user acknowledged it.
    func dismissUpdaterError() {
        updaterErrorMessage = nil
    }

    /// Runs one command at a time, refreshes the status afterwards and reports errors as a
    /// command alert.
    private func sendCommand(_ operation: () async throws -> Void) async {
        guard !isSendingCommand else { return }
        isSendingCommand = true
        commandErrorMessage = nil
        defer { isSendingCommand = false }
        do { try await operation(); snapshot = try? await client.fetchSnapshot(configuration: configuration) }
        catch {
            commandErrorMessage = error.valetudoDisplayDescription
            // Without a connection, the views switch to "Not Connected" immediately instead of
            // showing the last state until the next status request.
            if error.isValetudoConnectionFailure {
                errorMessage = error.valetudoDisplayDescription
            }
        }
    }

    // Background loading errors intentionally do not trigger a command alert; the affected
    // lists stay empty and the connection error is shown inline.
    private func load(_ keyPath: ReferenceWritableKeyPath<RobotConnection, Bool>, operation: () async throws -> Void) async {
        guard !self[keyPath: keyPath] else { return }
        self[keyPath: keyPath] = true
        defer { self[keyPath: keyPath] = false }
        try? await operation()
    }
}

/// Stores robot passwords in the keychain, one entry per robot ID.
enum CredentialStore {
    private static let service = "valetudo_app.robot"
    /// Account of the single password used by the single-robot storage format.
    private static let legacyAccount = "password"

    private static func account(for robotID: UUID) -> String {
        "password.\(robotID.uuidString)"
    }

    static func savePassword(_ password: String, for robotID: UUID) {
        save(password, account: account(for: robotID))
    }

    static func loadPassword(for robotID: UUID) -> String {
        load(account: account(for: robotID))
    }

    static func deletePassword(for robotID: UUID) {
        delete(account: account(for: robotID))
    }

    /// Moves the password of the single-robot storage format to the given robot.
    static func migrateLegacyPassword(to robotID: UUID) {
        save(load(account: legacyAccount), account: account(for: robotID))
        delete(account: legacyAccount)
    }

    /// Deletes passwords that belong to no configured robot. iOS does not remove keychain entries
    /// when the app is deleted, but it does remove the robot list.
    static func removeOrphanedPasswords(keeping robotIDs: Set<UUID>) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let attributes = items as? [[String: Any]] else { return }
        let knownAccounts = Set(robotIDs.map { account(for: $0) })
        for account in attributes.compactMap({ $0[kSecAttrAccount as String] as? String })
        where !knownAccounts.contains(account) {
            delete(account: account)
        }
    }

    /// Passwords are only readable while the device is unlocked and do not move to other
    /// devices via backups.
    private static let accessibility = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

    /// Switches entries that still have the default protection to device-bound protection.
    static func restrictPasswordsToThisDevice() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemUpdate(query as CFDictionary, [kSecAttrAccessible as String: accessibility] as CFDictionary)
    }

    /// Updates an existing entry instead of deleting it first, so the previous password survives
    /// if saving fails. An empty password deletes the entry.
    private static func save(_ password: String, account: String) {
        guard !password.isEmpty, let data = password.data(using: .utf8) else {
            delete(account: account)
            return
        }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: accessibility]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.merge(attributes) { $1 }
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    private static func load(account: String) -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func delete(account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
    }
}
