// Editor for the robot's Do Not Disturb period.

import SwiftUI

/// Sections for `RobotOptionDetailView`. Changes are debounced briefly before they are sent,
/// so spinning the time wheel does not send every intermediate value.
struct DoNotDisturbSections: View {
    @Bindable var connection: RobotConnection
    let explanation: String?
    @State private var draft: DoNotDisturbConfiguration?
    @State private var isLoading = true

    var body: some View {
        Group {
            if let draft {
                editor(for: draft)
            } else if isLoading {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            } else {
                Section {
                    ConnectionUnavailableView(
                        message: String(
                            localized: "robot.option.doNotDisturb.loadFailed",
                            defaultValue: "Do Not Disturb could not be loaded."
                        ),
                        style: .inline
                    ) {
                        await load()
                    }
                }
            }
        }
        .task { await load() }
        .task(id: draft) {
            guard let draft, draft != connection.doNotDisturb else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await connection.setDoNotDisturb(draft)
        }
    }

    @ViewBuilder
    private func editor(for configuration: DoNotDisturbConfiguration) -> some View {
        Section {
            Toggle(
                String(localized: "robot.option.doNotDisturb", defaultValue: "Do Not Disturb"),
                isOn: Binding {
                    draft?.enabled ?? false
                } set: {
                    draft?.enabled = $0
                }
            )
        } footer: {
            if let explanation {
                Text(explanation)
            }
        }

        if configuration.enabled {
            Section {
                DatePicker(
                    String(localized: "robot.option.doNotDisturb.start", defaultValue: "Start"),
                    selection: timeBinding(\.start),
                    displayedComponents: .hourAndMinute
                )
                DatePicker(
                    String(localized: "robot.option.doNotDisturb.end", defaultValue: "End"),
                    selection: timeBinding(\.end),
                    displayedComponents: .hourAndMinute
                )
            } footer: {
                // A period spanning midnight is the normal case, not an input error.
                let overnight = endsNextDay(configuration)
                    ? String(localized: "robot.option.doNotDisturb.overnight", defaultValue: "Ends the following day.")
                    : nil
                Text([overnight, ValetudoTimeZoneHint.text].compactMap(\.self).joined(separator: " "))
            }
        }
    }

    private func load() async {
        isLoading = true
        await connection.refreshDoNotDisturb()
        draft = connection.doNotDisturb
        isLoading = false
    }

    /// An end time at or before the start time means the period ends on the following day.
    private func endsNextDay(_ configuration: DoNotDisturbConfiguration) -> Bool {
        (configuration.end.hour, configuration.end.minute) <= (configuration.start.hour, configuration.start.minute)
    }

    /// Bridges an hour/minute value of the draft to the `Date` a `DatePicker` expects.
    private func timeBinding(_ keyPath: WritableKeyPath<DoNotDisturbConfiguration, DoNotDisturbConfiguration.Time>) -> Binding<Date> {
        Binding {
            let time = draft?[keyPath: keyPath] ?? .init(hour: 0, minute: 0)
            return Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: .now) ?? .now
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            draft?[keyPath: keyPath] = .init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
        }
    }
}
