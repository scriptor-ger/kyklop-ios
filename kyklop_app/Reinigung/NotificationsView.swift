// Sheet opened from the home screen that lists the robot's notifications.

import SwiftUI

/// Lists Valetudo events. Read and deleted state is kept only in the app; deleting does not
/// remove the event on the robot.
struct NotificationsView: View {
    @Bindable var connection: RobotConnection
    @Environment(\.dismiss) private var dismiss
    @StoredIDSet(.readEvents) private var readKeys: Set<String>
    /// Events hidden in the app.
    @StoredIDSet(.dismissedEvents) private var dismissedKeys: Set<String>
    @State private var eventIDPendingDeletion: String?
    @State private var showsDeleteConfirmation = false
    /// Pending map change whose rejection awaits confirmation.
    @State private var mapChangeEventIDPendingRejection: String?
    @State private var answeringMapChangeEventID: String?

    private var events: [RobotEvent] {
        connection.events.filter { !dismissedKeys.contains($0.id) }
    }

    /// Only unanswered map changes of robots that support handling them can be answered.
    private func asksForMapChangeDecision(_ event: RobotEvent) -> Bool {
        event.kind == "PendingMapChangeValetudoEvent"
            && !event.processed
            && connection.controls.capabilities.contains("PendingMapChangeHandlingCapability")
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 12) {
                        eventRow(event)
                        if asksForMapChangeDecision(event) {
                            mapChangeActions(for: event)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button(String(localized: "common.delete", defaultValue: "Delete"), systemImage: "trash", role: .destructive) {
                            eventIDPendingDeletion = event.id
                            showsDeleteConfirmation = true
                        }
                    }
                }
            }
            .overlay {
                if connection.isLoadingEvents {
                    ProgressView()
                } else if let errorMessage = connection.eventsErrorMessage {
                    ContentUnavailableView(
                        String(localized: "notifications.loadError.title", defaultValue: "Could Not Load Notifications"),
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                } else if events.isEmpty {
                    ContentUnavailableView(String(localized: "notifications.empty.title", defaultValue: "No Notifications"), systemImage: "bell.slash")
                }
            }
            .navigationTitle(String(localized: "notifications.title", defaultValue: "Notifications"))
            .toolbar {
                // Refresh is not a cancellation action and therefore gets its own leading slot.
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await connection.refreshEvents() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel(String(localized: "common.refresh", defaultValue: "Refresh"))
                    .disabled(connection.isLoadingEvents)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(String(localized: "common.close", defaultValue: "Close"))
                }
            }
            .alert(String(localized: "notifications.delete.confirmation.title", defaultValue: "Delete Notification?"), isPresented: $showsDeleteConfirmation) {
                Button(String(localized: "common.delete", defaultValue: "Delete"), systemImage: "trash", role: .destructive) {
                    guard let eventIDPendingDeletion else { return }
                    dismissedKeys.insert(eventIDPendingDeletion)
                    self.eventIDPendingDeletion = nil
                }
                Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {
                    eventIDPendingDeletion = nil
                }
            } message: {
                Text(String(localized: "notifications.delete.confirmation.message", defaultValue: "The notification will be removed from this app."))
            }
            .alert(
                String(localized: "notifications.mapChange.reject.confirmation.title", defaultValue: "Discard New Map?"),
                isPresented: Binding(
                    get: { mapChangeEventIDPendingRejection != nil },
                    set: { if !$0 { mapChangeEventIDPendingRejection = nil } }
                )
            ) {
                Button(String(localized: "notifications.mapChange.reject", defaultValue: "Discard"), role: .destructive) {
                    guard let eventID = mapChangeEventIDPendingRejection else { return }
                    mapChangeEventIDPendingRejection = nil
                    Task { await answerMapChange(eventID: eventID, accept: false) }
                }
                Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {
                    mapChangeEventIDPendingRejection = nil
                }
            } message: {
                Text(String(
                    localized: "notifications.mapChange.reject.confirmation.message",
                    defaultValue: "The robot discards the new map and keeps the current one. This cannot be undone."
                ))
            }
            // The tab's alert cannot appear above this sheet.
            .commandErrorAlert(for: connection)
            .task {
                await connection.refreshEvents()
            }
        }
    }

    /// Tapping the text marks the notification as read.
    private func eventRow(_ event: RobotEvent) -> some View {
        Button {
            readKeys.insert(event.id)
        } label: {
            HStack(alignment: .top) {
                Image(systemName: readKeys.contains(event.id) ? "bell" : "bell.fill")
                    .foregroundStyle(readKeys.contains(event.id) ? Color.secondary : Color.primary)

                VStack(alignment: .leading) {
                    Text(notificationText(for: event))
                        .fontWeight(readKeys.contains(event.id) ? .regular : .semibold)

                    if let date = event.date {
                        Text(date, format: .dateTime.day().month().year().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(
            readKeys.contains(event.id)
                ? String(localized: "notifications.read", defaultValue: "Read")
                : String(localized: "notifications.unread", defaultValue: "Unread")
        )
        .accessibilityAction(
            named: String(localized: "common.delete", defaultValue: "Delete")
        ) {
            eventIDPendingDeletion = event.id
            showsDeleteConfirmation = true
        }
    }

    /// Accept and reject buttons; rejecting asks for confirmation first because it discards
    /// the new map.
    private func mapChangeActions(for event: RobotEvent) -> some View {
        HStack(spacing: 12) {
            Button(String(localized: "notifications.mapChange.accept", defaultValue: "Accept")) {
                Task { await answerMapChange(eventID: event.id, accept: true) }
            }
            .buttonStyle(.borderedProminent)

            Button(String(localized: "notifications.mapChange.reject", defaultValue: "Discard"), role: .destructive) {
                mapChangeEventIDPendingRejection = event.id
            }
            .buttonStyle(.bordered)

            if answeringMapChangeEventID == event.id {
                ProgressView()
            }
        }
        // Indented to the text so the buttons belong visibly to the notification.
        .padding(.leading, 28)
        .disabled(answeringMapChangeEventID != nil || connection.isSendingCommand)
    }

    private func answerMapChange(eventID: String, accept: Bool) async {
        answeringMapChangeEventID = eventID
        await connection.answerPendingMapChange(eventID: eventID, accept: accept)
        if connection.commandErrorMessage == nil {
            readKeys.insert(eventID)
        }
        answeringMapChangeEventID = nil
    }

    /// Localized text for the known Valetudo event classes; unknown events fall back to the
    /// text fields Valetudo sends, then to the class name.
    private func notificationText(for event: RobotEvent) -> String {
        switch event.kind {
        case "ConsumableDepletedValetudoEvent":
            let consumable = ValetudoDisplayText.consumableTitle(
                type: event.type ?? "",
                subtype: event.subType
            )
            return String(
                localized: "notifications.event.consumableDepleted",
                defaultValue: "Maintenance due: \(consumable). Reset the counter afterwards."
            )
        case "ErrorStateValetudoEvent":
            let message = event.message ?? String(
                localized: "notifications.event.unknownError",
                defaultValue: "Unknown error"
            )
            return String(
                localized: "notifications.event.error",
                defaultValue: "An error occurred: \(message)"
            )
        case "PendingMapChangeValetudoEvent":
            if event.processed {
                return String(
                    localized: "notifications.event.pendingMapChange.handled",
                    defaultValue: "The pending map change has been handled."
                )
            }
            return String(
                localized: "notifications.event.pendingMapChange.question",
                defaultValue: "A map change is pending. Do you want to accept the new map?"
            )
        case "DustBinFullValetudoEvent":
            return String(
                localized: "notifications.event.dustBinFull",
                defaultValue: "The dust bin is full. Please empty it."
            )
        case "MopAttachmentReminderValetudoEvent":
            return String(
                localized: "notifications.event.mopAttached",
                defaultValue: "The mop is still attached to the robot."
            )
        case "ValetudoUpdatedValetudoEvent":
            let previousVersion = event.previousVersion ?? "–"
            let newVersion = event.newVersion ?? "–"
            return String(
                localized: "notifications.event.valetudoUpdated",
                defaultValue: "Valetudo was successfully updated from \(previousVersion) to \(newVersion)."
            )
        case "ValetudoRuntimeErrorValetudoEvent":
            return event.description ?? event.reason ?? event.message ?? String(
                localized: "notifications.event.runtimeError",
                defaultValue: "Valetudo encountered an unexpected problem."
            )
        default:
            return event.message ?? event.description ?? event.reason ?? event.kind
        }
    }
}
