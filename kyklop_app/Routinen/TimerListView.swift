// Routines tab: the list of Valetudo timers and their row view.

import SwiftUI

/// Lists all timers sorted by their next weekday and time, with actions to run, edit,
/// toggle and delete them.
struct TimerListView: View {
    @Bindable var connection: RobotConnection
    @State private var showsNewTimer = false
    @State private var selectedTimer: RobotTimer?
    @State private var timerPendingDeletion: RobotTimer?

    var body: some View {
        NavigationStack {
            Group {
                if let errorMessage = connection.errorMessage {
                    ConnectionUnavailableView(message: errorMessage) {
                        await connection.refresh()
                    }
                } else {
                    List {
                        Section {
                            ForEach(sortedTimers) { timer in
                                HStack {
                                    Button {
                                        selectedTimer = timer
                                    } label: {
                                        TimerRow(timer: timer)
                                    }
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    OptionRunButton(
                                        accessibilityLabel: String(localized: "routines.runNow", defaultValue: "Run Now")
                                    ) {
                                        await connection.executeTimer(id: timer.id)
                                        return connection.commandErrorMessage == nil
                                    }
                                }
                                // No destructive role, so the row stays visible until deletion is confirmed.
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(deleteTitle, systemImage: "trash") {
                                        timerPendingDeletion = timer
                                    }
                                    .tint(.red)
                                }
                                .contextMenu {
                                    timerContextMenu(for: timer)
                                }
                            }
                        } footer: {
                            if !connection.timers.isEmpty {
                                Text(String(
                                    localized: "routines.hint",
                                    defaultValue: "Touch and hold a routine to edit it, or swipe left to delete it."
                                ))
                            }
                        }
                    }
                    .overlay {
                        if connection.isLoadingTimers {
                            ProgressView()
                        } else if connection.timers.isEmpty {
                            ContentUnavailableView(
                                String(localized: "routines.empty.title", defaultValue: "No Routines"),
                                systemImage: "clock.badge.xmark",
                                description: Text(String(localized: "routines.empty.description", defaultValue: "Create a schedule for regular cleanups."))
                            )
                        }
                    }
                }
            }
            .navigationTitle(String(localized: "routines.title", defaultValue: "Routines"))
            .toolbar {
                RobotSwitcherToolbarItem(connection: connection)
                if connection.errorMessage == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showsNewTimer = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel(String(localized: "routines.add", defaultValue: "Add Routine"))
                    }
                }
            }
            .refreshable {
                await connection.refresh()
                await connection.refreshTimers()
            }
            .task {
                await connection.refreshTimers()
            }
            .sheet(isPresented: $showsNewTimer) {
                NavigationStack {
                    TimerDetailView(connection: connection, timer: .new, isNew: true)
                }
            }
            .sheet(item: $selectedTimer) { timer in
                NavigationStack {
                    TimerDetailView(connection: connection, timer: timer, isNew: false)
                }
            }
            .alert(
                String(localized: "routines.delete.confirmation.title", defaultValue: "Delete Routine?"),
                isPresented: Binding(
                    get: { timerPendingDeletion != nil },
                    set: { if !$0 { timerPendingDeletion = nil } }
                ),
                presenting: timerPendingDeletion
            ) { timer in
                Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
                Button(deleteTitle, role: .destructive) {
                    Task {
                        await connection.deleteTimer(id: timer.id)
                    }
                }
            }
        }
    }

    private var deleteTitle: String {
        String(localized: "common.delete", defaultValue: "Delete")
    }

    @ViewBuilder
    private func timerContextMenu(for timer: RobotTimer) -> some View {
        Button(String(localized: "common.edit", defaultValue: "Edit"), systemImage: "pencil") {
            selectedTimer = timer
        }

        // Without weekdays the routine counts as "No Timer" anyway; activating it would have no effect.
        if !timer.dow.isEmpty {
            Button(
                timer.enabled
                    ? String(localized: "routines.deactivate", defaultValue: "Deactivate")
                    : String(localized: "routines.activate", defaultValue: "Activate"),
                systemImage: timer.enabled ? "repeat.badge.xmark" : "repeat"
            ) {
                var updatedTimer = timer
                updatedTimer.enabled.toggle()
                Task {
                    await connection.saveTimer(updatedTimer, isNew: false)
                }
            }
        }

        Button(deleteTitle, systemImage: "trash", role: .destructive) {
            timerPendingDeletion = timer
        }
        // Otherwise the app tint colors the symbol instead of red.
        .tint(.red)
    }

    private var sortedTimers: [RobotTimer] {
        connection.timers.sorted {
            sortKey(for: $0) < sortKey(for: $1)
        }
    }

    /// Sorts by first local weekday (Monday first), then time; inactive timers go last.
    /// Valetudo numbers weekdays from 0 (Sunday) to 6 (Saturday).
    private func sortKey(for timer: RobotTimer) -> (Int, Int, Int, String) {
        let localTimer = timer.convertedFromUTCToLocal()
        guard localTimer.enabled, !localTimer.dow.isEmpty else {
            return (8, 0, 0, localTimer.id)
        }
        let firstWeekday = localTimer.dow
            .map { min(max($0, 0), 6) }
            .map { $0 == 0 ? 7 : $0 }
            .min() ?? 8

        return (firstWeekday, localTimer.hour, localTimer.minute, localTimer.id)
    }
}

/// A timer row showing name, weekdays and local time. Valetudo stores timers in UTC.
struct TimerRow: View {
    let timer: RobotTimer

    var body: some View {
        let localTimer = timer.convertedFromUTCToLocal()
        let hasActiveTimer = localTimer.enabled && !localTimer.dow.isEmpty

        HStack(spacing: 12) {
            SettingsIcon(
                systemName: hasActiveTimer ? "repeat" : "repeat.badge.xmark",
                color: hasActiveTimer ? .green : .gray
            )

            VStack(alignment: .leading, spacing: 6) {
                let name = localTimer.label ?? String(localized: "routines.defaultName", defaultValue: "Routine")
                // Formatted via Date so 12-hour locales are displayed correctly.
                let time = (Calendar.current.date(bySettingHour: localTimer.hour, minute: localTimer.minute, second: 0, of: .now) ?? .now)
                    .formatted(date: .omitted, time: .shortened)

                Text(verbatim: name)
                    .font(.headline.bold())

                if hasActiveTimer {
                    let days = daySummary(localTimer.dow)
                    Text(verbatim: "\(days) | \(time)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        // Keeps VoiceOver from reading the separator.
                        .accessibilityLabel(Text(verbatim: "\(days), \(time)"))
                } else {
                    Text(String(localized: "routines.manual", defaultValue: "No Timer"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            hasActiveTimer
                ? daySummary(localTimer.dow)
                : String(localized: "routines.manual", defaultValue: "No Timer")
        )
    }

    private func daySummary(_ days: [Int]) -> String {
        guard !days.isEmpty else {
            return String(localized: "routines.manual", defaultValue: "No Timer")
        }

        return weekdaySummary(days)
    }
}
