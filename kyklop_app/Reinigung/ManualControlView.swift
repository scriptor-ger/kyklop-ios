// Manual control screen: live map in one half, joystick or direction pad in the other.

import SwiftUI

/// Drives the robot by hand. Manual control is only enabled once the user confirms it, and
/// stopped and disabled when the screen is left (back, tab change) or the app moves to the
/// background; afterwards it has to be confirmed again.
struct ManualControlView: View {
    @Bindable var connection: RobotConnection
    @State private var session: ManualControlSession
    @State private var store: ValetudoMapStore
    /// Whether the user has started manual control since the screen last appeared.
    @State private var isConfirmed = false
    /// Size of the whole screen; decides between portrait and landscape layout.
    @State private var containerSize: CGSize = .zero
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    private var isLandscape: Bool { containerSize.width > containerSize.height }

    init(connection: RobotConnection, kind: ManualControlSession.Kind) {
        self.connection = connection
        _session = State(initialValue: ManualControlSession(kind: kind, configuration: connection.configuration))
        _store = State(initialValue: ValetudoMapStore(configuration: connection.configuration))
    }

    var body: some View {
        let layout = isLandscape
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        layout {
            mapArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            controlArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            containerSize = size
        }
        .navigationTitle(String(localized: "manualControl.title", defaultValue: "Manual Control"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.start() }
        .onChange(of: scenePhase) { _, phase in
            // Inactive is skipped: it also occurs briefly, e.g. for Control Center.
            if phase == .background {
                isConfirmed = false
                endSession()
            }
        }
        // Covers going back as well as switching tabs, where the screen stays in the stack.
        .onDisappear {
            isConfirmed = false
            endSession()
        }
    }

    /// Ends manual control. The background task keeps the app running until the robot has
    /// received the stop; otherwise iOS could suspend the app first.
    private func endSession() {
        let session = session
        let connection = connection
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        func endBackgroundTask() {
            guard backgroundTask != .invalid else { return }
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "End manual control") {
            endBackgroundTask()
        }
        Task {
            await session.end()
            await connection.refresh()
            endBackgroundTask()
        }
    }

    // MARK: - Map

    @ViewBuilder
    private var mapArea: some View {
        Group {
            if let map = store.map {
                MapSceneView(
                    map: map.hidingSegments(connection.hiddenSegmentIDs),
                    segmentSymbols: connection.segmentSymbols
                )
            } else if store.isLoading {
                ProgressView(String(localized: "map.loading", defaultValue: "Loading Map…"))
            } else if let errorMessage = store.errorMessage {
                ConnectionUnavailableView(message: errorMessage)
            } else {
                ContentUnavailableView(String(localized: "map.unavailable.title", defaultValue: "No Map"), systemImage: "map")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MapPalette.palette(for: colorScheme).background.color)
        .clipped()
    }

    // MARK: - Controls

    @ViewBuilder
    private var controlArea: some View {
        if !isConfirmed {
            ContentUnavailableView {
                Label(
                    String(localized: "manualControl.start.title", defaultValue: "Start Manual Control?"),
                    systemImage: "dpad"
                )
            } description: {
                Text(String(localized: "manualControl.start.message", defaultValue: "The robot moves as soon as you use the controls. Make sure its surroundings are clear."))
            } actions: {
                Button(String(localized: "manualControl.start.button", defaultValue: "Start Control")) {
                    isConfirmed = true
                    Task { await session.start() }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if !session.isActive && !session.isStarting, let errorMessage = session.errorMessage {
            ContentUnavailableView {
                Label(
                    String(localized: "manualControl.unavailable.title", defaultValue: "Manual Control Unavailable"),
                    systemImage: "exclamationmark.triangle"
                )
            } description: {
                Text(errorMessage)
            } actions: {
                Button(String(localized: "common.retry", defaultValue: "Try Again")) {
                    Task { await session.start() }
                }
            }
        } else {
            VStack(spacing: 24) {
                switch session.kind {
                case .highResolution:
                    ManualControlJoystick(isEnabled: session.isActive) { session.setVector($0) }
                case .steps:
                    ManualControlPad(
                        supportedCommands: session.supportedCommands,
                        isEnabled: session.isActive
                    ) { session.setVector($0) }
                }

                VStack(spacing: 6) {
                    Text(hint)
                        .foregroundStyle(.secondary)
                    if let errorMessage = session.errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.footnote)
                .multilineTextAlignment(.center)
            }
            .padding()
        }
    }

    private var hint: String {
        switch session.kind {
        case .highResolution:
            String(localized: "manualControl.hint.joystick", defaultValue: "Drag the joystick to drive. Release it to stop.")
        case .steps:
            String(localized: "manualControl.hint.pad", defaultValue: "Hold a direction to move the robot.")
        }
    }
}

extension ManualMovementCommand {
    var title: String {
        switch self {
        case .forward: String(localized: "manualControl.forward", defaultValue: "Forward")
        case .backward: String(localized: "manualControl.backward", defaultValue: "Backward")
        case .rotateCounterclockwise: String(localized: "manualControl.turnLeft", defaultValue: "Turn Left")
        case .rotateClockwise: String(localized: "manualControl.turnRight", defaultValue: "Turn Right")
        }
    }

    var systemImage: String {
        switch self {
        case .forward: "arrow.up"
        case .backward: "arrow.down"
        case .rotateCounterclockwise: "arrow.counterclockwise"
        case .rotateClockwise: "arrow.clockwise"
        }
    }
}

/// Moves the robot briefly in one direction. Used by the VoiceOver actions, which cannot hold
/// a control.
@MainActor
private func sendImpulse(_ vector: ManualMovementVector, to onChange: @escaping (ManualMovementVector) -> Void) {
    Task {
        onChange(vector)
        try? await Task.sleep(for: .milliseconds(600))
        onChange(.zero)
    }
}

/// Joystick for continuous control: up drives forward, sideways turns. Releasing the knob
/// returns it to the center and stops the robot.
struct ManualControlJoystick: View {
    let isEnabled: Bool
    let onChange: (ManualMovementVector) -> Void

    @State private var knobOffset: CGSize = .zero
    @State private var isAtEdge = false
    /// Resets when the drag ends or is cancelled by the system, so the robot always stops.
    @GestureState private var isDragging = false

    private let diameter: CGFloat = 200
    private let knobDiameter: CGFloat = 76
    private var radius: CGFloat { (diameter - knobDiameter) / 2 }

    var body: some View {
        ZStack {
            Circle()
                .fill(.fill.tertiary)
            Circle()
                .strokeBorder(.separator)
            Circle()
                .fill(.tint)
                .frame(width: knobDiameter, height: knobDiameter)
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                .offset(knobOffset)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .gesture(drag, isEnabled: isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .onChange(of: isDragging) { _, dragging in
            if !dragging { release() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isAtEdge) { _, atEdge in atEdge }
        .accessibilityElement()
        .accessibilityLabel(String(localized: "manualControl.joystick", defaultValue: "Joystick"))
        .accessibilityActions {
            ForEach(ManualMovementCommand.allCases) { command in
                Button(command.title) {
                    sendImpulse(command.vector, to: onChange)
                }
            }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                var offset = value.translation
                let length = hypot(offset.width, offset.height)
                if length > radius {
                    offset = CGSize(width: offset.width / length * radius, height: offset.height / length * radius)
                }
                knobOffset = offset
                isAtEdge = length >= radius
                // 120 instead of the possible 180, as in Valetudo's web interface: turning
                // faster is hard to control.
                onChange(ManualMovementVector(velocity: -offset.height / radius, angle: offset.width / radius * 120))
            }
    }

    private func release() {
        withAnimation(.snappy) {
            knobOffset = .zero
        }
        isAtEdge = false
        onChange(.zero)
    }
}

/// Direction pad for step-wise control. Holding a direction repeats the step; directions the
/// robot does not support are disabled.
struct ManualControlPad: View {
    let supportedCommands: Set<ManualMovementCommand>
    let isEnabled: Bool
    let onChange: (ManualMovementVector) -> Void

    var body: some View {
        VStack(spacing: 12) {
            button(.forward)
            HStack(spacing: 12) {
                button(.rotateCounterclockwise)
                Color.clear
                    .frame(width: ManualControlPadButton.size, height: ManualControlPadButton.size)
                button(.rotateClockwise)
            }
            button(.backward)
        }
    }

    private func button(_ command: ManualMovementCommand) -> some View {
        ManualControlPadButton(
            command: command,
            isEnabled: isEnabled && supportedCommands.contains(command),
            onChange: onChange
        )
    }
}

private struct ManualControlPadButton: View {
    static let size: CGFloat = 72

    let command: ManualMovementCommand
    let isEnabled: Bool
    let onChange: (ManualMovementVector) -> Void

    /// Resets when the touch ends or is cancelled by the system, so the robot always stops.
    @GestureState private var isPressed = false

    var body: some View {
        Image(systemName: command.systemImage)
            .font(.title.weight(.semibold))
            .frame(width: Self.size, height: Self.size)
            .foregroundStyle(isPressed ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .background(isPressed ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .circle)
            .contentShape(.circle)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressed) { _, state, _ in
                        state = true
                    },
                isEnabled: isEnabled
            )
            .opacity(isEnabled ? 1 : 0.4)
            .onChange(of: isPressed) { _, pressed in
                onChange(pressed ? command.vector : .zero)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isPressed) { _, pressed in pressed }
            .accessibilityElement()
            .accessibilityLabel(command.title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                guard isEnabled else { return }
                sendImpulse(command.vector, to: onChange)
            }
    }
}

#Preview("Joystick") {
    ManualControlJoystick(isEnabled: true) { _ in }
        .padding()
}

#Preview("Direction Pad") {
    ManualControlPad(
        supportedCommands: [.forward, .backward, .rotateClockwise, .rotateCounterclockwise],
        isEnabled: true
    ) { _ in }
    .padding()
}
