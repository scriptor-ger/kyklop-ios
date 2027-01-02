// Manual control: Valetudo endpoints and the session that drives the robot while the control
// screen is open. Sending follows Valetudo's web interface: while the control is held, the
// current movement is repeated every 250 ms, and releasing it sends a stop.

import Foundation
import Observation

/// Movement as `HighResolutionManualControlCapability` expects it: `velocity` from -1
/// (backward) to 1 (forward), `angle` from -180 to 180 as turning rate, positive turning
/// clockwise.
nonisolated struct ManualMovementVector: Encodable, Sendable, Equatable {
    let velocity: Double
    let angle: Double

    static let zero = ManualMovementVector(velocity: 0, angle: 0)

    /// Clamps to the range Valetudo accepts; it rejects values outside with an error.
    init(velocity: Double, angle: Double) {
        self.velocity = (min(max(velocity, -1), 1) * 100).rounded() / 100
        self.angle = min(max(angle, -180), 180).rounded()
    }

    var isZero: Bool { self == .zero }
}

/// Discrete steps of `ManualControlCapability`.
enum ManualMovementCommand: String, CaseIterable, Identifiable, Sendable {
    case forward
    case backward
    case rotateCounterclockwise = "rotate_counterclockwise"
    case rotateClockwise = "rotate_clockwise"

    var id: Self { self }

    /// The same direction as a vector; turning uses 120 like Valetudo's web interface.
    var vector: ManualMovementVector {
        switch self {
        case .forward: ManualMovementVector(velocity: 1, angle: 0)
        case .backward: ManualMovementVector(velocity: -1, angle: 0)
        case .rotateCounterclockwise: ManualMovementVector(velocity: 0, angle: -120)
        case .rotateClockwise: ManualMovementVector(velocity: 0, angle: 120)
        }
    }

    /// Step for a vector. Driving takes precedence over turning, with the same thresholds as
    /// Valetudo's web interface; `nil` if the direction is not supported.
    init?(vector: ManualMovementVector, supported: Set<ManualMovementCommand>) {
        let candidate: ManualMovementCommand? = if vector.velocity > 0.3 {
            .forward
        } else if vector.velocity < -0.3 {
            .backward
        } else if vector.angle > 30 {
            .rotateClockwise
        } else if vector.angle < -30 {
            .rotateCounterclockwise
        } else {
            nil
        }
        guard let candidate, supported.contains(candidate) else { return nil }
        self = candidate
    }
}

/// Directions a robot with `ManualControlCapability` supports.
struct ManualControlProperties: Decodable, Sendable {
    let supportedMovementCommands: [String]
}

private nonisolated struct ManualControlActionRequest: Encodable, Sendable {
    let action: String
}

private nonisolated struct ManualVectorMoveRequest: Encodable, Sendable {
    var action = "move"
    let vector: ManualMovementVector
}

private nonisolated struct ManualCommandMoveRequest: Encodable, Sendable {
    var action = "move"
    let movementCommand: String
}

/// Manual control endpoints. Requests go through `ValetudoHTTP` like all others.
extension ValetudoClient {
    func setManualControl(enabled: Bool, capability: String, configuration: RobotConfiguration) async throws {
        try await putManualControl(
            capability,
            body: ManualControlActionRequest(action: enabled ? "enable" : "disable"),
            configuration: configuration
        )
    }

    func moveManually(_ vector: ManualMovementVector, configuration: RobotConfiguration) async throws {
        try await putManualControl(
            "HighResolutionManualControlCapability",
            body: ManualVectorMoveRequest(vector: vector),
            configuration: configuration,
            // A hanging move would hold back the following ones, including the stop.
            timeout: ValetudoHTTP.statusTimeout
        )
    }

    func moveManually(_ command: ManualMovementCommand, configuration: RobotConfiguration) async throws {
        try await putManualControl(
            "ManualControlCapability",
            body: ManualCommandMoveRequest(movementCommand: command.rawValue),
            configuration: configuration,
            timeout: ValetudoHTTP.statusTimeout
        )
    }

    func manualControlProperties(configuration: RobotConfiguration) async throws -> ManualControlProperties {
        try await ValetudoHTTP.get("api/v2/robot/capabilities/ManualControlCapability/properties", configuration: configuration)
    }

    private func putManualControl<Body: Encodable & Sendable>(
        _ capability: String,
        body: Body,
        configuration: RobotConfiguration,
        timeout: TimeInterval = ValetudoHTTP.defaultTimeout
    ) async throws {
        var request = try ValetudoHTTP.request(
            path: "api/v2/robot/capabilities/\(capability)",
            method: "PUT",
            configuration: configuration,
            timeout: timeout
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await ValetudoHTTP.send(request)
    }
}

/// Enables manual control, repeats the current movement while a control is held and stops
/// and disables it again. Requests run strictly one after another, so a stop can never
/// overtake a move that is still on its way.
@MainActor @Observable
final class ManualControlSession {
    enum Kind {
        /// Continuous driving with a joystick.
        case highResolution
        /// Single steps with a direction pad.
        case steps

        /// The robot's kind of manual control; continuous wins if both are reported.
        init?(capabilities: Set<String>) {
            if capabilities.contains("HighResolutionManualControlCapability") {
                self = .highResolution
            } else if capabilities.contains("ManualControlCapability") {
                self = .steps
            } else {
                return nil
            }
        }

        var capability: String {
            switch self {
            case .highResolution: "HighResolutionManualControlCapability"
            case .steps: "ManualControlCapability"
            }
        }
    }

    let kind: Kind
    private(set) var isActive = false
    private(set) var isStarting = false
    /// Error of enabling or of the last move; cleared by the next successful request.
    private(set) var errorMessage: String?
    private(set) var supportedCommands = Set(ManualMovementCommand.allCases)

    private let configuration: RobotConfiguration
    private let client = ValetudoClient()
    private var vector = ManualMovementVector.zero
    /// Whether the screen wants manual control; closing during `start()` disables it again.
    private var wantsActive = false
    /// Whether the robot may have manual control enabled. Also true after a failed enable
    /// request, as the robot can have received it without the answer arriving.
    private var mayBeEnabled = false
    private var startup: Task<Void, Never>?
    private var repeater: Task<Void, Never>?
    private var lastRequest: Task<Void, Never>?

    private static let repeatInterval: Duration = .milliseconds(250)
    private static let disableAttempts = 3

    init(kind: Kind, configuration: RobotConfiguration) {
        self.kind = kind
        self.configuration = configuration
    }

    func start() async {
        wantsActive = true
        guard !isActive, !isStarting else { return }
        isStarting = true
        errorMessage = nil
        let task = Task { await enable() }
        startup = task
        await task.value
    }

    private func enable() async {
        // A disable request from leaving the screen before must not overtake the enable request.
        await lastRequest?.value
        errorMessage = nil
        do {
            if kind == .steps {
                let properties = try await client.manualControlProperties(configuration: configuration)
                supportedCommands = Set(properties.supportedMovementCommands.compactMap(ManualMovementCommand.init(rawValue:)))
            }
            if wantsActive {
                mayBeEnabled = true
                try await client.setManualControl(enabled: true, capability: kind.capability, configuration: configuration)
                isActive = wantsActive
            }
        } catch {
            errorMessage = error.valetudoDisplayDescription
        }
        isStarting = false
        if !wantsActive {
            await disable()
        }
    }

    /// Sets the movement of the control; a zero vector stops the robot.
    func setVector(_ newVector: ManualMovementVector) {
        guard isActive else { return }
        vector = newVector
        if newVector.isZero {
            guard repeater != nil else { return }
            stopRepeating()
        } else if repeater == nil {
            repeater = Task { [weak self] in
                while let self, !Task.isCancelled {
                    await self.enqueueMove(self.vector).value
                    try? await Task.sleep(for: Self.repeatInterval)
                }
            }
        }
    }

    /// Stops the robot and disables manual control. Safe to call repeatedly.
    func end() async {
        wantsActive = false
        vector = .zero
        if isStarting {
            // `enable()` disables manual control again once its request has finished.
            await startup?.value
            return
        }
        guard mayBeEnabled else { return }
        isActive = false
        stopRepeating()
        await disable()
    }

    /// Ends the repetition; continuous control also needs an explicit stop.
    private func stopRepeating() {
        repeater?.cancel()
        repeater = nil
        if kind == .highResolution {
            enqueue { client, configuration in
                try await client.moveManually(.zero, configuration: configuration)
            }
        }
    }

    /// Retries on failure, as the robot would otherwise stay in manual control.
    private func disable() async {
        guard mayBeEnabled else { return }
        mayBeEnabled = false
        let capability = kind.capability
        let attempts = Self.disableAttempts
        await enqueue { client, configuration in
            for attempt in 1...attempts {
                do {
                    try await client.setManualControl(enabled: false, capability: capability, configuration: configuration)
                    return
                } catch {
                    if attempt == attempts { throw error }
                    try await Task.sleep(for: .seconds(1))
                }
            }
        }.value
    }

    private func enqueueMove(_ vector: ManualMovementVector) -> Task<Void, Never> {
        switch kind {
        case .highResolution:
            return enqueue { client, configuration in
                try await client.moveManually(vector, configuration: configuration)
            }
        case .steps:
            guard let command = ManualMovementCommand(vector: vector, supported: supportedCommands) else {
                return Task {}
            }
            return enqueue { client, configuration in
                try await client.moveManually(command, configuration: configuration)
            }
        }
    }

    /// Runs the request after all previously queued ones.
    @discardableResult
    private func enqueue(
        _ operation: @escaping @Sendable (ValetudoClient, RobotConfiguration) async throws -> Void
    ) -> Task<Void, Never> {
        let previous = lastRequest
        let client = client
        let configuration = configuration
        let task = Task { [weak self] in
            await previous?.value
            do {
                try await operation(client, configuration)
                self?.errorMessage = nil
            } catch {
                self?.errorMessage = error.valetudoDisplayDescription
            }
        }
        lastRequest = task
        return task
    }
}
