// Shared UI helpers, display logic and binding extensions.

import SwiftUI

/// Chooses the SF Symbol for a room, either manually chosen or derived from its name.
enum SegmentSymbol {
    static let fallbackName = "square.split.bottomrightquarter.fill"

    /// Symbols that can be chosen manually for a room in editing mode.
    static let choices: [String] = [
        "sofa.fill",
        "cooktop.fill",
        "fork.knife",
        "bed.double.fill",
        "figure.child.circle.fill",
        "bathtub.fill",
        "shower.fill",
        "toilet.fill",
        "washer.fill",
        "lamp.desk.fill",
        "gamecontroller.fill",
        "person.circle.fill",
        "tv.fill",
        "books.vertical.fill",
        "dumbbell.fill",
        "tshirt.fill",
        "stairs",
        "car.fill",
        "door.garage.closed",
        "pawprint.fill",
        "leaf.fill",
        "archivebox.fill",
        "cabinet.fill",
        "wrench.and.screwdriver.fill",
        fallbackName
    ]

    /// A manually chosen symbol takes precedence over the name rules.
    static func systemName(for segmentName: String?, custom: String?) -> String {
        custom ?? systemName(for: segmentName)
    }

    /// Symbol derived from the room name, matched case- and diacritic-insensitively.
    static func systemName(for segmentName: String?) -> String {
        let name = (segmentName ?? "")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()

        return rules.first(where: { keyword, _ in name.contains(keyword) })?.1 ?? fallbackName
    }

    /// Word fragments for automatic symbol selection, German and English mixed. The first match
    /// wins, so specific terms come before general ones: first compound terms that would
    /// otherwise match one of their parts, last short fragments that easily occur by accident
    /// in other names. Fragments are lowercase and without umlauts, matching the name normalization.
    private static let rules: [(String, String)] = [
        // Compound terms
        ("waschkuche", "washer.fill"),
        ("guest toilet", "toilet.fill"),
        ("guest wc", "toilet.fill"),
        ("gaste-wc", "toilet.fill"),
        ("gaste wc", "toilet.fill"),
        ("gastewc", "toilet.fill"),
        ("guest bath", "bathtub.fill"),
        ("gastebad", "bathtub.fill"),
        ("kinderbad", "bathtub.fill"),
        ("kids bath", "bathtub.fill"),

        // General terms
        ("toilet", "toilet.fill"),
        ("arbeit", "lamp.desk.fill"),
        ("office", "lamp.desk.fill"),
        ("study", "lamp.desk.fill"),
        ("buro", "lamp.desk.fill"),
        ("gaming", "gamecontroller.fill"),
        ("spiel", "gamecontroller.fill"),
        ("game", "gamecontroller.fill"),
        ("schlaf", "bed.double.fill"),
        ("bett", "bed.double.fill"),
        ("kitchen", "cooktop.fill"),
        ("kuche", "cooktop.fill"),
        ("koch", "cooktop.fill"),
        ("nursery", "figure.child.circle.fill"),
        ("child", "figure.child.circle.fill"),
        ("kind", "figure.child.circle.fill"),
        ("living", "sofa.fill"),
        ("lounge", "sofa.fill"),
        ("wohn", "sofa.fill"),
        ("besuch", "person.circle.fill"),
        ("guest", "person.circle.fill"),
        ("gast", "person.circle.fill"),
        ("laundry", "washer.fill"),
        ("wasch", "washer.fill"),
        ("bath", "bathtub.fill"),

        // Short fragments
        ("bad", "bathtub.fill"),
        ("bed", "bed.double.fill"),
        ("kid", "figure.child.circle.fill"),
        ("klo", "toilet.fill"),
        ("wc", "toilet.fill")
    ]
}

extension View {
    /// Tints the back arrow of screens opened from here. Since iOS 26 the back arrow ignores
    /// the tint of the window and navigation bar; only a custom `backBarButtonItem` on the
    /// previous screen takes effect. Must be attached to the screen content inside the
    /// `NavigationStack`.
    func accentBackButton() -> some View {
        background {
            BackButtonTintSetter(color: UIColor(AppTheme.accent))
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

/// Invisible view controller that sets a tinted `backBarButtonItem` on its screen.
private struct BackButtonTintSetter: UIViewControllerRepresentable {
    let color: UIColor

    func makeUIViewController(context: Context) -> Controller {
        Controller(color: color)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.color = color
        controller.apply()
    }

    /// Child view controller that walks up to the screen in the navigation controller.
    final class Controller: UIViewController {
        var color: UIColor

        init(color: UIColor) {
            self.color = color
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        func apply() {
            // Find the screen that sits directly in the navigation controller.
            var screen: UIViewController? = self
            while let current = screen, !(current.parent is UINavigationController) {
                screen = current.parent
            }
            guard let navigationItem = screen?.navigationItem else { return }
            let item = navigationItem.backBarButtonItem ?? UIBarButtonItem()
            // Arrow only, like the system button: `backButtonDisplayMode` does not apply to a custom
            // button, hence an empty title (`nil` would yield "Back"). VoiceOver still announces
            // the previous screen.
            item.title = ""
            item.accessibilityLabel = navigationItem.title
            item.tintColor = color
            navigationItem.backBarButtonItem = item
        }
    }
}

/// Round symbol button with fixed dimensions so delete and close are the same size in all panels.
struct CircleIconButton: View {
    let title: String
    let systemImage: String
    var role: ButtonRole? = nil
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
    }
}

extension RobotQuirk {
    /// The on and off values if the quirk can be shown as a switch: quirks without options,
    /// quirks with exactly two on/off-like options, and Pre-Wet Mops with `wet` and `dry`.
    var toggleValues: (enabled: String, disabled: String)? {
        if id == "66adac0f-0a16-4049-b6ac-080ef702bb39",
           let wet = options.first(where: { $0.lowercased() == "wet" }),
           let dry = options.first(where: { $0.lowercased() == "dry" }) {
            return (wet, dry)
        }

        if options.isEmpty {
            return ("true", "false")
        }

        let enabledAliases = Set(["true", "enabled", "enable", "on", "active", "activate"])
        let disabledAliases = Set(["false", "disabled", "disable", "off", "inactive", "deactivate"])
        guard options.count == 2,
              let enabled = options.first(where: { enabledAliases.contains($0.lowercased()) }),
              let disabled = options.first(where: { disabledAliases.contains($0.lowercased()) }) else {
            return nil
        }
        return (enabled, disabled)
    }

    /// Valetudo marks one-off actions with the option `select_to_trigger`.
    var isTrigger: Bool {
        options.contains("select_to_trigger")
    }

    /// Value that runs the trigger.
    var triggerValue: String {
        if isTrigger {
            return options.first(where: { $0 != "select_to_trigger" }) ?? "trigger"
        }
        return options.first ?? (value == "true" ? "false" : "true")
    }

    var displayValue: String {
        isTrigger ? "" : ValetudoQuirkText.option(value)
    }

    /// Whether the quirk concerns the dock, guessed from its texts; the Water Hookup Test is
    /// assigned explicitly.
    var belongsToStation: Bool {
        if id == "86094736-d66e-40c3-807c-3f5ef33cbf09" {
            return true
        }

        let searchableText = "\(id) \(title) \(description)".lowercased()
        return ["dock", "station", "auto empty", "auto-empty", "mop wash", "mop dry", "dustbin"].contains {
            searchableText.contains($0)
        }
    }
}

extension RobotConsumable {
    /// Remaining life from 0 to 1; `nil` if Valetudo reports no maximum.
    var percentage: Double? {
        guard let maxValue, maxValue > 0 else { return nil }
        return min(max(remaining.value / maxValue, 0), 1)
    }
}

/// Symbol for a quirk, guessed from keywords in its ID and title.
func quirkImage(_ quirk: RobotQuirk) -> String {
    let value = (quirk.id + quirk.title).lowercased()

    return switch value {
    case _ where value.contains("volume"):
        "speaker.wave.2"
    case _ where value.contains("sound"):
        "speaker.wave.2"
    case _ where value.contains("led"):
        "lightbulb"
    case _ where value.contains("light"):
        "lightbulb"
    case _ where value.contains("dock"):
        "house"
    case _ where value.contains("mop"):
        "bubbles.and.sparkles"
    case _ where value.contains("carpet"):
        "square.grid.3x3"
    case _ where value.contains("fan"):
        "fan"
    default:
        "switch.2"
    }
}

/// Uniform presentation of a missing robot connection. `.fullScreen` uses the system
/// `ContentUnavailableView`; `.inline` provides compact rows for a `Section` inside a `List`.
/// Without `retry`, no action appears.
struct ConnectionUnavailableView: View {
    enum Style {
        case fullScreen
        /// Centered like `fullScreen`, but without its large padding, as a section in a list
        /// below other content.
        case section
        case inline
    }

    let message: String
    var style: Style = .fullScreen
    var retry: (() async -> Void)? = nil

    private var title: String {
        String(localized: "connection.disconnected", defaultValue: "Not Connected")
    }

    private var retryTitle: String {
        String(localized: "common.retry", defaultValue: "Try Again")
    }

    var body: some View {
        switch style {
        case .fullScreen:
            ContentUnavailableView {
                Label(title, systemImage: "wifi.slash")
            } description: {
                Text(message)
            } actions: {
                if let retry {
                    Button(retryTitle) {
                        Task { await retry() }
                    }
                }
            }
            // Intentionally aligned to the top instead of centered so the hint sits right below the title.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .section:
            // ContentUnavailableView brings padding meant for a whole screen that cannot be
            // reduced; this builds the same content with the system's fonts and colors.
            VStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .foregroundStyle(.secondary)
                if let retry {
                    Button(retryTitle) {
                        Task { await retry() }
                    }
                    .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        case .inline:
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: "wifi.slash")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            // VoiceOver reads title and error message together.
            .accessibilityElement(children: .combine)

            if let retry {
                Button(retryTitle) {
                    Task { await retry() }
                }
            }
        }
    }
}

/// Shared error alert. The message is set to `nil` when acknowledged. Alerts only appear in
/// the topmost presentation context, so sheets need their own attachment.
private struct ErrorAlert: ViewModifier {
    let title: String
    @Binding var message: String?

    func body(content: Content) -> some View {
        // The value is read in the body so Observation tracks its changes.
        let currentMessage = message
        content.alert(
            title,
            isPresented: Binding(
                get: { currentMessage != nil },
                set: { if !$0 { message = nil } }
            )
        ) {
            Button(String(localized: "common.ok", defaultValue: "OK"), role: .cancel) {}
        } message: {
            Text(currentMessage ?? String(localized: "error.unknown", defaultValue: "Unknown Error"))
        }
    }
}

extension View {
    func errorAlert(_ title: String, message: Binding<String?>) -> some View {
        modifier(ErrorAlert(title: title, message: message))
    }

    /// Alert for failed robot commands.
    func commandErrorAlert(for connection: RobotConnection) -> some View {
        errorAlert(
            String(localized: "error.commandFailed.title", defaultValue: "Command Failed"),
            message: Binding(
                get: { connection.commandErrorMessage },
                set: { if $0 == nil { connection.dismissCommandError() } }
            )
        )
    }
}

/// Colored rounded tile with a white symbol, as in the iOS Settings app.
struct SettingsIcon: View {
    let systemName: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var size = 28.0

    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.21, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Small star at the bottom-right corner of a `SettingsIcon` tile that marks favorites in lists.
/// Yellow instead of the accent color because many tiles use the accent color themselves; the
/// ring in the row color visually separates the star from the tile.
struct FavoriteBadge: View {
    @ScaledMetric(relativeTo: .body) private var size = 14.0

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: size * 0.62, weight: .bold))
            .foregroundStyle(.yellow)
            .frame(width: size, height: size)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
            .offset(x: size * 0.3, y: size * 0.3)
            .accessibilityHidden(true)
    }
}

/// Central definition of the app accent color.
enum AppTheme {
    static let accent = Color("AccentColor")
}

/// Central color assignment for the symbol tiles in list rows; rows use one of these colors
/// instead of their own literals.
enum SettingsTint {
    /// Cleaning, routines, dock and app settings.
    static let standard: Color = AppTheme.accent
    /// Perception and obstacle detection.
    static let perception: Color = .orange
    /// Robot quirks. Black in light mode; anthracite in dark mode so the tile stands out from
    /// the dark row background, like Apple's black tiles in the iOS Settings app.
    static let quirk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGray3 : .black
    })
    /// Other robot options.
    static let misc: Color = .gray
}

/// Shared list row of symbol tile, title, optional description and trailing content such as
/// a toggle, picker, button or value. At accessibility text sizes, the trailing content moves
/// below the text so neither title nor control is truncated.
struct OptionRow<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    var tint: Color = SettingsTint.standard
    @ViewBuilder let accessory: () -> Accessory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.showsFavoriteBadge) private var showsFavoriteBadge

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                label
                accessory()
            }
        } else {
            // The control keeps its ideal width so the text reliably wraps in the remaining
            // space and the row height does not shrink afterwards.
            HStack {
                label
                Spacer(minLength: 8)
                accessory()
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var label: some View {
        HStack {
            SettingsIcon(systemName: systemImage, color: tint)
                .overlay(alignment: .bottomTrailing) {
                    if showsFavoriteBadge {
                        FavoriteBadge()
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .accessibilityValue(
                        showsFavoriteBadge
                            ? String(localized: "options.favorite.badge", defaultValue: "Favorite")
                            : ""
                    )
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

extension OptionRow where Accessory == EmptyView {
    /// Row without trailing content, e.g. as the label of a NavigationLink.
    init(title: String, subtitle: String? = nil, systemImage: String, tint: Color = SettingsTint.standard) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage, tint: tint) {
            EmptyView()
        }
    }
}

#Preview("OptionRow") {
    OptionRowPreviewList()
}

#Preview("OptionRow Dark AX5") {
    OptionRowPreviewList()
        .environment(\.dynamicTypeSize, .accessibility5)
        .preferredColorScheme(.dark)
}

#Preview("OptionRow XXXL") {
    OptionRowPreviewList()
        .environment(\.dynamicTypeSize, .xxxLarge)
}

/// Sample rows for the previews of the shared row component.
// periphery:ignore - preview code; the states are only read through bindings.
private struct OptionRowPreviewList: View {
    @State private var isOn = true
    @State private var choice = "normal"

    var body: some View {
        List {
            Section("Zeilenvarianten") {
                OptionRow(
                    title: "Teppichmodus",
                    subtitle: "Teppiche automatisch erkennen und die Saugleistung erhöhen.",
                    systemImage: "square.grid.3x3"
                ) {
                    Toggle("Teppichmodus", isOn: $isOn)
                        .labelsHidden()
                }
                OptionRow(
                    title: "Reinigungsroute",
                    subtitle: "Zwischen schneller und gründlicher Reinigung abwägen.",
                    systemImage: "point.bottomleft.forward.to.arrow.triangle.scurvepath"
                ) {
                    Picker("Reinigungsroute", selection: $choice) {
                        Text("Schnell").tag("quick")
                        Text("Normal").tag("normal")
                        Text("Gründlich").tag("deep")
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                OptionRow(
                    title: "Roboter orten",
                    subtitle: "Der Roboter gibt einen Ton aus, um seinen Standort mitzuteilen.",
                    systemImage: "location.fill"
                ) {
                    OptionRunButton(accessibilityLabel: "Roboter orten") { true }
                }
                NavigationLink {
                    EmptyView()
                } label: {
                    OptionRow(title: "Bereich", systemImage: SegmentSymbol.fallbackName) {
                        Text("3 Räume")
                            .foregroundStyle(.secondary)
                    }
                }
                OptionRow(
                    title: "Sonderfunktionen",
                    systemImage: "switch.2",
                    tint: SettingsTint.quirk
                )
                OptionRow(
                    title: "Station",
                    subtitle: "Bereit",
                    systemImage: "house.fill"
                )
            }
        }
    }
}

/// Action button that shows the progress of a command itself: a spinner during the request,
/// then briefly a checkmark with haptic feedback. Valetudo reports no state for triggers such
/// as "Locate Robot", so the successful response serves as confirmation. The action returns
/// `true` if the command was accepted; errors are still shown by the command alert.
struct CompactActionButton: View {
    private enum Phase {
        case idle
        case running
        case succeeded
    }

    let systemImage: String
    var title: String?
    let accessibilityLabel: String
    var isDisabled = false
    let action: () async -> Bool
    @State private var phase = Phase.idle

    var body: some View {
        Button {
            Task { await run() }
        } label: {
            HStack(spacing: 8) {
                Group {
                    switch phase {
                    case .idle:
                        Image(systemName: systemImage)
                    case .running:
                        ProgressView()
                    case .succeeded:
                        Image(systemName: "checkmark")
                    }
                }
                .font(.title2)
                .frame(minWidth: 28, minHeight: 28)

                if let title {
                    Text(title)
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(AppTheme.accent)
        .disabled(isDisabled || phase != .idle)
        .sensoryFeedback(.success, trigger: phase) { _, newPhase in
            newPhase == .succeeded
        }
        .accessibilityLabel(accessibilityLabel)
    }

    private func run() async {
        guard phase == .idle else { return }
        phase = .running
        if await action() {
            phase = .succeeded
            try? await Task.sleep(for: .seconds(1.5))
        }
        phase = .idle
    }
}

/// Play button for running a trigger or routine.
struct OptionRunButton: View {
    let accessibilityLabel: String
    let action: () async -> Bool

    var body: some View {
        CompactActionButton(
            systemImage: "play.fill",
            accessibilityLabel: accessibilityLabel,
            action: action
        )
    }
}

/// Localized consumable name.
func consumableTitle(_ item: RobotConsumable) -> String {
    ValetudoDisplayText.consumableTitle(type: item.type, subtype: item.subType)
}
/// What a consumable is and where it is typically located; `nil` if no description exists.
func consumableDescription(_ item: RobotConsumable) -> String? {
    ValetudoDisplayText.consumableDescription(type: item.type, subtype: item.subType)
}

/// Hint that cleaning may be enough instead of replacing; `nil` for cleaning reminders and refills.
func consumableReplacementNote(_ item: RobotConsumable) -> String? {
    ValetudoDisplayText.consumableReplacementNote(type: item.type)
}
/// Symbol for a consumable, guessed from its type and subtype.
func consumableImage(_ consumable: RobotConsumable) -> String {
    let value = "\(consumable.type) \(consumable.subType ?? "")".lowercased()

    if value.contains("sensor") {
        return "sensor.fill"
    }
    if value.contains("filter") {
        return "aqi.medium"
    }
    if ["mop", "water", "tank", "detergent"].contains(where: value.contains) {
        return "drop.fill"
    }
    return "bubbles.and.sparkles.fill"
}

/// Display text for a preset value; the preset kind is identified by its row symbol.
func presetDisplayText(_ value: String, systemImage: String) -> String {
    let category: ValetudoValueCategory = switch systemImage {
    case "dial.medium": .operationMode
    case "fan.fill": .fanSpeed
    default: .waterGrade
    }
    return ValetudoDisplayText.text(for: value, category: category)
}

/// Remaining consumable time as hours, or days and hours above 24 hours. Valetudo reports
/// the value in the given unit; unknown units are treated as hours.
func consumableDurationText(value: Double, unit: String) -> String {
    let hours: Double

    switch unit.lowercased() {
    case "millisecond", "milliseconds":
        hours = value / 3_600_000
    case "second", "seconds":
        hours = value / 3_600
    case "minute", "minutes":
        hours = value / 60
    case "day", "days":
        hours = value * 24
    default:
        hours = value
    }

    let wholeHours = max(Int(hours.rounded(.down)), 0)
    guard wholeHours > 24 else {
        return wholeHours == 1
            ? String(localized: "duration.oneHour", defaultValue: "1 hour")
            : String(localized: "duration.hours", defaultValue: "\(wholeHours) hours")
    }

    let days = wholeHours / 24
    let remainingHours = wholeHours % 24
    let dayText = days == 1
        ? String(localized: "duration.oneDay", defaultValue: "1 day")
        : String(localized: "duration.days", defaultValue: "\(days) days")
    let hourText = remainingHours == 1
        ? String(localized: "duration.oneHour", defaultValue: "1 hour")
        : String(localized: "duration.hours", defaultValue: "\(remainingHours) hours")
    return "\(dayText), \(hourText)"
}

/// Valetudo stores times in UTC; the app converts them using today's offset. After a daylight
/// saving time change, routines and Do Not Disturb therefore shift by one hour.
enum ValetudoTimeZoneHint {
    static var text: String {
        String(
            localized: "common.utcHint",
            defaultValue: "Valetudo stores times in UTC. After the switch to or from daylight saving time, the time shifts by one hour."
        )
    }
}

extension RobotTimer {
    /// Template for a new routine: inactive, 10:00, full cleaning.
    static var new: RobotTimer {
        RobotTimer(
            id: UUID().uuidString,
            label: nil,
            enabled: false,
            dow: [],
            hour: 10,
            minute: 0,
            action: .init(
                type: "full_cleanup",
                params: .init(
                    segmentIds: [],
                    iterations: 1,
                    customOrder: false,
                    operationMode: nil,
                    fanSpeed: nil,
                    waterGrade: nil
                )
            ),
            preActions: []
        )
    }

    func convertedFromUTCToLocal() -> RobotTimer {
        shifted(by: TimeZone.current.secondsFromGMT() / 60)
    }

    func convertedFromLocalToUTC() -> RobotTimer {
        shifted(by: -(TimeZone.current.secondsFromGMT() / 60))
    }

    /// Shifts time and weekdays by the offset, moving weekdays when the time crosses midnight.
    private func shifted(by offsetMinutes: Int) -> RobotTimer {
        var result = self
        let shiftedMinutes = hour * 60 + minute + offsetMinutes
        let dayOffset = Int(floor(Double(shiftedMinutes) / 1_440))
        let normalizedMinutes = ((shiftedMinutes % 1_440) + 1_440) % 1_440

        result.hour = normalizedMinutes / 60
        result.minute = normalizedMinutes % 60
        result.dow = dow.map { (($0 + dayOffset) % 7 + 7) % 7 }
        return result
    }
}

/// Bindings that present an optional value as non-optional, using a fallback for `nil`.
extension Binding where Value == String {
    init(_ source: Binding<String?>, replacingNilWith fallback: String) { self.init { source.wrappedValue ?? fallback } set: { source.wrappedValue = $0.isEmpty ? nil : $0 } }
}
extension Binding where Value == Int {
    init(_ source: Binding<Int?>, replacingNilWith fallback: Int) { self.init { source.wrappedValue ?? fallback } set: { source.wrappedValue = $0 } }
}
extension Binding where Value == [String] {
    init(_ source: Binding<[String]?>, replacingNilWith fallback: [String]) { self.init { source.wrappedValue ?? fallback } set: { source.wrappedValue = $0 } }
}

extension View {
    /// Exposes the selection state to VoiceOver as trait and value.
    func selectionAccessibility(isSelected: Bool) -> some View {
        accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityValue(
                isSelected
                    ? String(localized: "selection.selected", defaultValue: "Selected")
                    : String(localized: "selection.notSelected", defaultValue: "Not Selected")
            )
    }
}

/// Persists a set of IDs of the active robot in UserDefaults as a "|"-separated string.
/// Favorites and read state are shared by several views, so the storage format is only
/// defined here.
@propertyWrapper
struct StoredIDSet: DynamicProperty {
    @AppStorage private var rawValue: String

    init(_ key: RobotDefaultsKey) {
        _rawValue = AppStorage(wrappedValue: "", key.keyForActiveRobot)
    }

    var wrappedValue: Set<String> {
        get { Set(rawValue.split(separator: "|").map(String.init)) }
        nonmutating set { rawValue = newValue.sorted().joined(separator: "|") }
    }
}

/// Integer setting of the active robot, e.g. the map rotation.
@propertyWrapper
struct RobotStoredInt: DynamicProperty {
    @AppStorage private var value: Int

    init(wrappedValue: Int, _ key: RobotDefaultsKey) {
        _value = AppStorage(wrappedValue: wrappedValue, key.keyForActiveRobot)
    }

    var wrappedValue: Int {
        get { value }
        nonmutating set { value = newValue }
    }

    var projectedValue: Binding<Int> { $value }
}

extension Set {
    /// Removes the element if present, otherwise inserts it.
    mutating func toggle(_ member: Element) {
        if contains(member) {
            remove(member)
        } else {
            insert(member)
        }
    }
}

/// Label of the favorite action, shared by swipe, accessibility and toolbar.
func favoriteActionTitle(isFavorite: Bool) -> String {
    isFavorite
        ? String(localized: "quirks.favorite.remove", defaultValue: "Remove Favorite")
        : String(localized: "quirks.favorite.add", defaultValue: "Favorite")
}

/// Short summary of a routine's weekdays (0 = Sunday), in calendar order. Three or more
/// consecutive days are shown as a range, e.g. "Mon - Wed, Sat".
func weekdaySummary(_ days: [Int], calendar: Calendar = .current) -> String {
    let symbols = calendar.shortWeekdaySymbols
    let selectedDays = Set(days.map { min(max($0, 0), 6) })
    let firstIndex = calendar.firstWeekday - 1
    let orderedDays = (0..<7).map { (firstIndex + $0) % 7 }

    // Collect consecutive runs of selected days within the calendar week.
    var runs: [[Int]] = []
    var currentRun: [Int] = []
    for day in orderedDays {
        if selectedDays.contains(day) {
            currentRun.append(day)
        } else if !currentRun.isEmpty {
            runs.append(currentRun)
            currentRun = []
        }
    }
    if !currentRun.isEmpty {
        runs.append(currentRun)
    }

    return runs
        .map { run -> String in
            guard run.count > 2, let first = run.first, let last = run.last else {
                return run.map { symbols[$0] }.joined(separator: ", ")
            }
            return "\(symbols[first]) - \(symbols[last])"
        }
        .joined(separator: ", ")
}

extension EnvironmentValues {
    /// Shows the favorite badge on the symbol tile in `OptionRow`.
    @Entry var showsFavoriteBadge = false
}

extension View {
    /// Adds or removes a favorite via context menu (long press) and as a shortcut by swiping
    /// left, never by full swipe. The equivalent accessibility action makes it reachable without
    /// gestures. `showsBadge` marks favorites in lists with a star on the symbol tile; in the
    /// favorites list itself it would be redundant.
    func favoriteActions(
        isFavorite: Bool,
        showsBadge: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        let title = favoriteActionTitle(isFavorite: isFavorite)
        let systemImage = isFavorite ? "star.slash" : "star"
        return environment(\.showsFavoriteBadge, showsBadge && isFavorite)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(title, systemImage: systemImage, action: action)
                    .tint(isFavorite ? .gray : AppTheme.accent)
            }
            .contextMenu {
                Button(title, systemImage: systemImage, action: action)
            }
            .accessibilityAction(named: title, action)
    }
}
