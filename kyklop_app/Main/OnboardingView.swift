// First-run onboarding: welcome, local network access and adding the robot.

import SwiftUI

/// Guides through the very first setup.
struct OnboardingView: View {
    let completeSetup: (NewRobot) -> Void
    /// Type-erased path because `RobotSetupList` pushes its own destinations (`RobotSetupDestination`).
    @State private var path = NavigationPath()
    /// Shared discovery for network access and the robot list. It only starts on the second
    /// page so the system prompt does not appear without explanation.
    @State private var discovery = RobotDiscovery()

    /// Onboarding pages after the welcome page.
    enum Step: Hashable {
        case networkAccess
        case addRobot
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomePage { path.append(Step.networkAccess) }
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .networkAccess:
                        NetworkAccessPage(discovery: discovery) { path.append(Step.addRobot) }
                    case .addRobot:
                        RobotSetupList(discovery: discovery, completeSetup: completeSetup)
                            .onAppear { discovery.start() }
                    }
                }
        }
        .onDisappear { discovery.stop() }
    }
}

// MARK: - Pages

/// Page 1: introduces the app's main features.
private struct WelcomePage: View {
    let next: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var logoSize = 96.0

    var body: some View {
        OnboardingPage(
            title: String(localized: "onboarding.welcome.title", defaultValue: "Welcome to Kyklop"),
            subtitle: String(
                localized: "onboarding.welcome.subtitle",
                defaultValue: "Control your robot vacuum running Valetudo – directly and without the cloud."
            )
        ) {
            Image("kyklop_blue")
                .resizable()
                .scaledToFit()
                .frame(width: logoSize, height: logoSize)
                .accessibilityHidden(true)
        } content: {
            OnboardingFeatureRow(
                systemImage: "iphone",
                title: String(localized: "onboarding.feature.simple.title", defaultValue: "Simple and Free"),
                text: String(
                    localized: "onboarding.feature.simple.text",
                    defaultValue: "Use your Valetudo robot with this native iOS app."
                )
            )
            OnboardingFeatureRow(
                systemImage: "lock.shield.fill",
                title: String(localized: "onboarding.feature.private.title", defaultValue: "Local and Private"),
                text: String(
                    localized: "onboarding.feature.private.text",
                    defaultValue: "Kyklop communicates directly with your robot. Your data stays on your devices."
                )
            )
            OnboardingFeatureRow(
                systemImage: "star.fill",
                title: String(localized: "onboarding.feature.favorites.title", defaultValue: "Favorites and More"),
                text: String(
                    localized: "onboarding.feature.favorites.text",
                    defaultValue: "Save important functions as favorites – and use multiple robots in one app."
                )
            )
        } actions: {
            OnboardingPrimaryButton(title: String(localized: "onboarding.continue", defaultValue: "Continue")) {
                next()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Page 2: explains local network access and triggers the system prompt.
private struct NetworkAccessPage: View {
    let discovery: RobotDiscovery
    let next: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var isRequesting = false
    @State private var hasRequested = false
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 64.0

    /// Denial is tracked live: if access is granted later in Settings, discovery continues
    /// and the page lets the setup proceed.
    private var isDenied: Bool {
        hasRequested && discovery.status == .denied
    }

    var body: some View {
        OnboardingPage(
            title: String(localized: "onboarding.network.title", defaultValue: "Find Your Robot"),
            subtitle: String(
                localized: "onboarding.network.subtitle",
                defaultValue: "To find your robot automatically and connect to it, Kyklop needs access to your local network."
            )
        ) {
            Image(systemName: isDenied ? "network.slash" : "network")
                .font(.system(size: iconSize))
                .foregroundStyle(isDenied ? .secondary : AppTheme.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: iconSize * 1.5)
                .accessibilityHidden(true)
        } content: {
            if isDenied {
                OnboardingFeatureRow(
                    systemImage: "exclamationmark.triangle.fill",
                    title: String(localized: "onboarding.network.denied.title", defaultValue: "Access Not Allowed"),
                    text: String(
                        localized: "onboarding.network.denied.text",
                        defaultValue: "Without local network access, Kyklop can't reach your robot. Turn on Local Network for Kyklop in Settings."
                    ),
                    tint: .orange
                )
            } else {
                OnboardingFeatureRow(
                    systemImage: "hand.raised.fill",
                    title: String(localized: "onboarding.network.choice.title", defaultValue: "Your Choice"),
                    text: String(
                        localized: "onboarding.network.choice.text",
                        defaultValue: "iOS asks for your permission next. You can change it at any time in Settings."
                    )
                )
            }
        } actions: {
            if isDenied {
                OnboardingPrimaryButton(
                    title: String(localized: "setup.discovery.openSettings", defaultValue: "Open Settings")
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button(String(localized: "onboarding.network.continueAnyway", defaultValue: "Continue Without Search")) {
                    next()
                }
                .controlSize(.large)
            } else {
                OnboardingPrimaryButton(
                    title: String(localized: "onboarding.continue", defaultValue: "Continue"),
                    isLoading: isRequesting
                ) {
                    Task { await requestAccess() }
                }
            }
        }
        .animation(.default, value: isDenied)
    }

    private func requestAccess() async {
        // If access was already decided and allowed, continue without waiting.
        if hasRequested && discovery.status != .denied {
            next()
            return
        }
        isRequesting = true
        let isAllowed = await discovery.requestLocalNetworkAccess()
        isRequesting = false
        hasRequested = true
        if isAllowed { next() }
    }
}

// MARK: - Building Blocks

/// Shared layout of the onboarding pages: artwork, title, content and actions pinned to
/// the bottom. On wide displays the content stays at a readable width.
private struct OnboardingPage<Artwork: View, Content: View, Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let artwork: Artwork
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    private let maxContentWidth = 540.0

    var body: some View {
        ScrollView {
            VStack(spacing: 36) {
                VStack(spacing: 16) {
                    artwork
                    Text(title)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 24) {
                    content
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 48)
            .padding(.bottom, 24)
            .frame(maxWidth: maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 8) {
                actions
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
            .frame(maxWidth: maxContentWidth)
            .frame(maxWidth: .infinity)
        }
    }
}

/// Icon with a title and explanatory text.
private struct OnboardingFeatureRow: View {
    let systemImage: String
    let title: String
    let text: String
    var tint: Color = AppTheme.accent
    @ScaledMetric(relativeTo: .title) private var iconWidth = 44.0

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(tint)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Full-width prominent button that can show a progress indicator.
private struct OnboardingPrimaryButton: View {
    let title: String
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            ZStack {
                // The title stays in the layout during progress to keep the width stable.
                Text(title).opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView()
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .disabled(isLoading)
        .accessibilityLabel(title)
    }
}

#Preview("Onboarding") {
    OnboardingView { _ in }
        .environment(RobotStore())
}

#Preview("Netzwerkzugriff") {
    NavigationStack {
        NetworkAccessPage(discovery: RobotDiscovery()) {}
    }
}

#Preview("Onboarding AX3") {
    OnboardingView { _ in }
        .environment(RobotStore())
        .environment(\.dynamicTypeSize, .accessibility3)
}
