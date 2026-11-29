// Routine editor with its room, weekday and preset pickers.

import SwiftUI

/// Creates or edits a Valetudo timer. The draft is edited in local time and converted back
/// to UTC when saving; presets are edited as action parameters and stored as pre-actions.
struct TimerDetailView: View {
    @Bindable var connection: RobotConnection
    @Environment(\.dismiss) private var dismiss
    /// Working copy in local time with pre-action values moved into the action parameters.
    @State private var draft: RobotTimer
    @State private var isSaving = false
    @State private var showsDeleteConfirmation = false
    @State private var isDeleting = false
    let isNew: Bool
    init(connection: RobotConnection, timer: RobotTimer, isNew: Bool) {
        self.connection = connection

        var initialDraft = isNew ? timer : timer.convertedFromUTCToLocal()
        for preAction in initialDraft.preActions {
            switch preAction.type {
            case "operation_mode_control":
                initialDraft.action.params.operationMode = preAction.params.value
            case "fan_speed_control":
                initialDraft.action.params.fanSpeed = preAction.params.value
            case "water_usage_control":
                initialDraft.action.params.waterGrade = preAction.params.value
            default:
                break
            }
        }

        _draft = State(initialValue: initialDraft)
        self.isNew = isNew
    }

    var body: some View {
        Form {
            Section(String(localized: "routines.detail.section", defaultValue: "Routine")) {
                LabeledContent(String(localized: "common.name", defaultValue: "Name")) {
                    TextField("", text: Binding($draft.label, replacingNilWith: ""))
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel(String(localized: "common.name", defaultValue: "Name"))
                }
            }

            Section {
                Toggle(
                    String(localized: "routines.timer.active", defaultValue: "Timer Active"),
                    isOn: $draft.enabled
                )

                if draft.enabled {
                    DatePicker(
                        String(localized: "routines.startTime", defaultValue: "Start Time"),
                        selection: timeBinding,
                        displayedComponents: .hourAndMinute
                    )

                    NavigationLink {
                        TimerWeekdayPicker(selectedDays: $draft.dow)
                    } label: {
                        LabeledContent(
                            String(localized: "routines.repeat", defaultValue: "Repeat"),
                            value: weekdaySummary
                        )
                    }
                }
            } header: {
                Text(String(localized: "routines.timer.section", defaultValue: "Timer"))
            } footer: {
                if draft.enabled {
                    Text(ValetudoTimeZoneHint.text)
                }
            }
            if supportsRoomSelection {
                Section {
                    NavigationLink {
                        TimerRoomSelectionView(rooms: timerRooms, selectedIDs: Binding($draft.action.params.segmentIds, replacingNilWith: []))
                    } label: {
                        LabeledContent(String(localized: "routines.rooms.label", defaultValue: "Rooms"), value: timerRoomSummary)
                    }
                }
            }
            if hasPresetOptions || showsIterations {
                Section {
                    if supportsPreAction("operation_mode_control", options: connection.controls.operationModes) {
                        TimerPresetPicker(title: String(localized: "cleaning.operationMode", defaultValue: "Mode"), systemImage: "dial.medium", options: connection.controls.operationModes, selection: $draft.action.params.operationMode)
                    }
                    if supportsPreAction("fan_speed_control", options: connection.controls.fanSpeeds) {
                        TimerPresetPicker(title: String(localized: "cleaning.fanSpeed", defaultValue: "Suction Level"), systemImage: "fan.fill", options: connection.controls.fanSpeeds, selection: $draft.action.params.fanSpeed)
                    }
                    if supportsPreAction("water_usage_control", options: connection.controls.waterGrades) {
                        TimerPresetPicker(title: String(localized: "cleaning.waterLevel", defaultValue: "Water Level"), systemImage: "drop.fill", options: connection.controls.waterGrades, selection: $draft.action.params.waterGrade)
                    }
                    if showsIterations {
                        Stepper(String(localized: "routines.iterations", defaultValue: "Passes: \(iterationsBinding.wrappedValue)"), value: iterationsBinding, in: 1...maxIterations)
                    }
                } footer: {
                    if hasPresetOptions {
                        Text(String(localized: "routines.defaults.description", defaultValue: "Default uses the current settings from Home."))
                    }
                }
            }
            if !isNew {
                Section {
                    Button(String(localized: "routines.delete", defaultValue: "Delete Routine"), role: .destructive) {
                        showsDeleteConfirmation = true
                    }
                    .disabled(isDeleting)
                }
            }
        }
        .navigationTitle(isNew ? String(localized: "routines.add", defaultValue: "Add Routine") : String(localized: "routines.edit", defaultValue: "Edit Routine"))
        .accentBackButton()
        .navigationBarTitleDisplayMode(.inline)
        // The view is presented as a sheet; the tab view's alert cannot appear here.
        .commandErrorAlert(for: connection)
        .toolbar {
            // The system provides symbols, placement and localization of the cancel and confirm buttons.
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    dismiss()
                }
                .disabled(isSaving)
            }

            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    Task { await save() }
                }
                .disabled(isSaving)
            }
        }
        .alert(String(localized: "routines.delete.confirmation.title", defaultValue: "Delete Routine?"), isPresented: $showsDeleteConfirmation) {
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
            Button(String(localized: "common.delete", defaultValue: "Delete"), role: .destructive) {
                Task {
                    await deleteTimer()
                }
            }
        }
    }

    /// Room selection only if the robot knows rooms and offers routines for individual rooms.
    /// While the timer properties are not loaded, the room capability alone decides.
    private var supportsRoomSelection: Bool {
        connection.controls.capabilities.contains("MapSegmentationCapability")
            && connection.timerProperties?.supportedActions.contains("segment_cleanup") != false
    }

    /// Passes only apply to routines with selected rooms; for "All Rooms" `timerForAPI()`
    /// discards the value. Without at least two allowed passes, the stepper is omitted.
    private var showsIterations: Bool {
        supportsRoomSelection && !(draft.action.params.segmentIds ?? []).isEmpty && maxIterations >= 2
    }

    private var maxIterations: Int { connection.controls.maxSegmentIterations }

    /// A stored value above the robot's maximum is shown as the maximum.
    private var iterationsBinding: Binding<Int> {
        Binding {
            min(draft.action.params.iterations ?? 1, max(maxIterations, 1))
        } set: {
            draft.action.params.iterations = $0
        }
    }

    private var hasPresetOptions: Bool {
        supportsPreAction("operation_mode_control", options: connection.controls.operationModes)
            || supportsPreAction("fan_speed_control", options: connection.controls.fanSpeeds)
            || supportsPreAction("water_usage_control", options: connection.controls.waterGrades)
    }

    /// A preset appears only if the robot provides values for it and Valetudo allows it as
    /// a pre-action of a routine.
    private func supportsPreAction(_ type: String, options: [String]) -> Bool {
        !options.isEmpty && connection.timerProperties?.supportedPreActions.contains(type) != false
    }

    private var timerRooms: [TimerSegment] {
        connection.visibleSegments.map {
            TimerSegment(
                id: $0.id,
                name: $0.name ?? String(localized: "rooms.unnamed", defaultValue: "Room \($0.id)")
            )
        }
    }
    private var timerRoomSummary: String {
        let count = draft.action.params.segmentIds?.count ?? 0
        return count == 0
            ? String(localized: "rooms.all", defaultValue: "All Rooms")
            : String(localized: "selection.selectedCount", defaultValue: "\(count) Selected")
    }
    private var weekdaySummary: String {
        guard !draft.dow.isEmpty else {
            return String(localized: "routines.never", defaultValue: "Never")
        }

        return kyklop_app.weekdaySummary(draft.dow)
    }
    private var timeBinding: Binding<Date> { Binding { Calendar.current.date(bySettingHour: draft.hour, minute: draft.minute, second: 0, of: .now) ?? .now } set: { let parts = Calendar.current.dateComponents([.hour, .minute], from: $0); draft.hour = parts.hour ?? 0; draft.minute = parts.minute ?? 0 } }
    private func save() async {
        isSaving = true
        await connection.saveTimer(timerForAPI(), isNew: isNew)
        isSaving = false
        if connection.commandErrorMessage == nil {
            dismiss()
        }
    }

    private func deleteTimer() async {
        isDeleting = true
        await connection.deleteTimer(id: draft.id)
        isDeleting = false
        if connection.commandErrorMessage == nil {
            dismiss()
        }
    }

    /// Converts the draft into the form Valetudo expects: UTC time, `full_cleanup` without
    /// rooms or `segment_cleanup` with rooms, and presets as pre-actions.
    private func timerForAPI() -> RobotTimer {
        var timer = draft.convertedFromLocalToUTC()
        let segmentIDs = timer.action.params.segmentIds ?? []

        if segmentIDs.isEmpty {
            timer.action.type = "full_cleanup"
            timer.action.params.segmentIds = nil
            timer.action.params.iterations = nil
            timer.action.params.customOrder = nil
        } else {
            timer.action.type = "segment_cleanup"
            // Only clamp if the maximum is known; otherwise the stored value stays unchanged.
            if maxIterations >= 2, let iterations = timer.action.params.iterations {
                timer.action.params.iterations = min(iterations, maxIterations)
            }
        }

        timer.preActions = []
        appendPreAction(
            type: "operation_mode_control",
            value: timer.action.params.operationMode,
            to: &timer.preActions
        )
        appendPreAction(
            type: "fan_speed_control",
            value: timer.action.params.fanSpeed,
            to: &timer.preActions
        )
        appendPreAction(
            type: "water_usage_control",
            value: timer.action.params.waterGrade,
            to: &timer.preActions
        )

        timer.action.params.operationMode = nil
        timer.action.params.fanSpeed = nil
        timer.action.params.waterGrade = nil
        return timer
    }

    private func appendPreAction(
        type: String,
        value: String?,
        to preActions: inout [RobotTimerPreAction]
    ) {
        guard let value else { return }
        preActions.append(
            RobotTimerPreAction(
                type: type,
                params: RobotTimerPreActionParameters(value: value)
            )
        )
    }
}

/// A room offered in the routine's room selection.
struct TimerSegment: Identifiable { let id: String; let name: String }

/// Weekday selection in the order of the current calendar. Values use Valetudo's numbering
/// from 0 (Sunday) to 6 (Saturday).
struct TimerWeekdayPicker: View {
    @Binding var selectedDays: [Int]

    private var days: [(name: String, value: Int)] {
        let calendar = Calendar.current
        let firstIndex = calendar.firstWeekday - 1
        return (0..<7).map { offset in
            let day = (firstIndex + offset) % 7
            return (calendar.weekdaySymbols[day], day)
        }
    }

    var body: some View {
        List(days, id: \.value) { day in
            Button {
                toggle(day.value)
            } label: {
                SelectionRow(title: day.name, isSelected: selectedDays.contains(day.value))
            }
            .buttonStyle(.plain)
        }
        .navigationTitle(String(localized: "routines.repeat", defaultValue: "Repeat"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ day: Int) {
        if selectedDays.contains(day) {
            selectedDays.removeAll { $0 == day }
        } else {
            selectedDays.append(day)
        }
    }
}

/// Room selection for a routine; an empty selection means all rooms.
struct TimerRoomSelectionView: View {
    let rooms: [TimerSegment]
    @Binding var selectedIDs: [String]

    var body: some View {
        List {
            Button {
                selectedIDs.removeAll()
            } label: {
                SelectionRow(title: String(localized: "rooms.all", defaultValue: "All Rooms"), isSelected: selectedIDs.isEmpty)
            }
            .buttonStyle(.plain)

            ForEach(rooms.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { room in
                Button {
                    if selectedIDs.contains(room.id) {
                        selectedIDs.removeAll { $0 == room.id }
                    } else {
                        selectedIDs.append(room.id)
                    }
                } label: {
                    SelectionRow(title: room.name, isSelected: selectedIDs.contains(room.id))
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle(String(localized: "rooms.title", defaultValue: "Rooms"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Preset menu for a routine; `nil` keeps the robot's current setting.
struct TimerPresetPicker: View {
    let title: String
    let systemImage: String
    let options: [String]
    @Binding var selection: String?

    var body: some View {
        OptionRow(title: title, systemImage: systemImage) {
            Picker(title, selection: $selection) {
                Text(String(localized: "common.default", defaultValue: "Default"))
                    .tag(String?.none)
                ForEach(options, id: \.self) { option in
                    Text(presetDisplayText(option, systemImage: systemImage))
                        .tag(Optional(option))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel(title)
            .accessibilityValue(
                selection.map { presetDisplayText($0, systemImage: systemImage) }
                    ?? String(localized: "common.default", defaultValue: "Default")
            )
        }
    }
}
