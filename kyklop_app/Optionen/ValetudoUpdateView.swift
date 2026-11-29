// Shows available Valetudo updates and starts their installation.

import SwiftUI

/// Valetudo updater: current and next version, changelog, check and install.
struct ValetudoUpdateView: View {
    @Bindable var connection: RobotConnection
    /// Set when an installation is started from this view and reset when the view disappears.
    @State private var showsUpdateInProgressMessage = false
    @State private var showsInstallConfirmation = false

    var body: some View {
        List {
            Section {
                LabeledContent(
                    String(localized: "updater.currentVersion", defaultValue: "Current Version"),
                    value: connection.valetudoVersion ?? "–"
                )
                LabeledContent(
                    String(localized: "updater.nextVersion", defaultValue: "Next Update Step"),
                    value: connection.nextValetudoVersion ?? "–"
                )
            } header: {
                Text(String(localized: "updater.versions.section", defaultValue: "Versions"))
            } footer: {
                Text(String(
                    localized: "updater.versions.footer",
                    defaultValue: "When you check for updates, your robot asks Valetudo's GitHub server whether updates are available. The robot must be in its dock."
                ))
            }

            if showsUpdateInProgressMessage && connection.isWaitingForUpdateRestart {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        ProgressView()

                        Text(String(
                            localized: "updater.install.waiting",
                            defaultValue: "The update is being performed. Please close this view and wait until your robot has restarted. During the update, the app may display outdated information."
                        ))
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if connection.isValetudoUpdateAvailable {
                Section {
                    Text(String(
                        localized: "updater.changelog.warning",
                        defaultValue: "Each update can require troubleshooting. Make sure that you've read the changelog to be aware of possible breaking changes."
                    ))

                    // The changelog comes from the robot itself; a link to the GitHub
                    // release page would not fit nightly builds, which have none.
                    if let changelog = connection.nextValetudoChangelog,
                       !changelog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        NavigationLink {
                            ValetudoChangelogView(changelog: changelog)
                        } label: {
                            Label(
                                String(localized: "updater.changelog.open", defaultValue: "View Changelog"),
                                systemImage: "doc.text"
                            )
                        }
                    }
                }

                Section {
                    UpdateActionButton(
                        title: LocalizedStringResource(
                            "updater.install.action",
                            defaultValue: "Update Now"
                        ),
                        systemImage: "arrow.down.circle.fill",
                        isWorking: connection.isInstallingUpdate
                    ) {
                        showsInstallConfirmation = true
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            } else {
                // The message stays visible during the check, with the spinner to its right.
                Section {
                    HStack {
                        Text(String(
                            localized: "updater.noneKnown.message",
                            defaultValue: "No update is known."
                        ))
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 8)

                        if connection.isCheckingForUpdate {
                            ProgressView()
                                .accessibilityLabel(String(localized: "updater.check.action", defaultValue: "Check for Updates"))
                        }
                    }
                }
            }
        }
        .navigationTitle(String(localized: "updater.title", defaultValue: "Valetudo Update"))
        .navigationBarTitleDisplayMode(.inline)
        // An update cannot be undone, so it asks for confirmation first, as when
        // removing a robot.
        .alert(installConfirmationTitle, isPresented: $showsInstallConfirmation) {
            Button(String(localized: "updater.install.confirmation.action", defaultValue: "Update")) {
                showsUpdateInProgressMessage = true
                Task { await connection.installValetudoUpdate() }
            }
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(
                localized: "updater.install.confirmation.message",
                defaultValue: "Your robot downloads and installs the update and then restarts. This can't be undone."
            ))
        }
        .errorAlert(
            String(localized: "updater.title", defaultValue: "Valetudo Update"),
            message: Binding(
                get: { connection.updaterErrorMessage },
                set: { if $0 == nil { connection.dismissUpdaterError() } }
            )
        )
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Task { await connection.checkForValetudoUpdate() }
                } label: {
                    if connection.isCheckingForUpdate {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .accessibilityLabel(String(localized: "updater.check.action", defaultValue: "Check for Updates"))
                .disabled(connection.isCheckingForUpdate || connection.isInstallingUpdate)
            }
        }
        .onDisappear {
            showsUpdateInProgressMessage = false
        }
    }

    private var installConfirmationTitle: String {
        if let version = connection.nextValetudoVersion {
            String(localized: "updater.install.confirmation.title", defaultValue: "Update to Version \(version)?")
        } else {
            String(localized: "updater.install.confirmation.titleWithoutVersion", defaultValue: "Install Update?")
        }
    }
}

/// Shows the changelog the robot provides for the update. Valetudo writes it in Markdown;
/// SwiftUI only renders inline Markdown, so headings and list items are detected line by line.
private struct ValetudoChangelogView: View {
    let changelog: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(changelog.components(separatedBy: .newlines).enumerated()), id: \.offset) { _, line in
                    ChangelogLine(line: line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .textSelection(.enabled)
        .navigationTitle(String(localized: "updater.changelog.title", defaultValue: "Changelog"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One changelog line rendered as heading, list item or paragraph.
private struct ChangelogLine: View {
    let line: String

    var body: some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") {
            Text(Self.inlineMarkdown(String(trimmed.drop { $0 == "#" })))
                .font(.headline)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
        } else if let item = Self.listItem(trimmed) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "•")
                    .accessibilityHidden(true)
                Text(Self.inlineMarkdown(item))
            }
            // Indented sub-items remain recognizable as such.
            .padding(.leading, line.prefix { $0 == " " }.count >= 2 ? 20 : 0)
        } else if !trimmed.isEmpty {
            Text(Self.inlineMarkdown(trimmed))
        }
    }

    /// The item text if the line starts with a Markdown list marker.
    private static func listItem(_ line: String) -> String? {
        for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count))
        }
        return nil
    }

    /// Bold, italic, code and links; unparseable Markdown appears as plain text.
    private static func inlineMarkdown(_ text: String) -> AttributedString {
        let text = text.trimmingCharacters(in: .whitespaces)
        return (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}

/// Full-width prominent button that shows a spinner while working.
private struct UpdateActionButton: View {
    let title: LocalizedStringResource
    let systemImage: String
    let isWorking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isWorking {
                    Label {
                        Text(title)
                    } icon: {
                        ProgressView()
                    }
                } else {
                    Label(title, systemImage: systemImage)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isWorking)
    }
}
