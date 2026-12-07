// Manages the configured robots and remembers which one is active.

import Foundation
import Observation
import UIKit

/// A configured robot. The ID is stable and keys all robot-specific settings, so a
/// changed address loses nothing.
struct RobotProfile: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var address: String
    var username: String
    /// System ID from Valetudo's Bonjour announcement. Recognizes the robot in automatic
    /// discovery even after its IP address has changed.
    var valetudoID: String?
}

/// Result of setting up a new robot.
struct NewRobot {
    let configuration: RobotConfiguration
    let customName: String
    var valetudoID: String?
}

/// Association of a discovered robot with an already configured one.
struct KnownRobotMatch {
    let robot: RobotProfile
    /// `false` if the robot was recognized by its ID but is stored under a different
    /// address, e.g. after DHCP assigned a new IP address.
    let addressMatches: Bool
}

/// Keys for settings stored per robot in UserDefaults.
enum RobotDefaultsKey: String, CaseIterable {
    case hiddenSegments = "hiddenSegmentIDs"
    case segmentSymbols = "segmentSymbolNames"
    case customName = "robotCustomName"
    case modelName = "robotModelName"
    case nextValetudoVersion = "nextValetudoVersion"
    case nextValetudoChangelog = "nextValetudoChangelog"
    case lastUpdateCheck = "lastValetudoUpdateCheck"
    case failedUpdateCheck = "failedValetudoUpdateCheck"
    case automaticUpdateCheck = "automaticValetudoUpdateCheck"
    case updateRestartPending = "valetudoUpdateRestartPending"
    case updateStartingVersion = "valetudoUpdateStartingVersion"
    case favoriteQuirks = "favoriteQuirkIDs"
    case favoriteRobotOptions = "favoriteRobotOptionIDs"
    case readEvents = "readEventKeys"
    case dismissedEvents = "dismissedEventKeys"
    case mapRotation = "mapRotationDegrees"
    case capabilities = "robotCapabilities"
    case selectedSegments = "selectedSegmentIDs"
    case cleaningIterations = "cleaningIterations"

    func key(for robotID: UUID) -> String {
        "\(rawValue).\(robotID.uuidString)"
    }

    /// Key for the active robot. Views read it when they are created; since the main
    /// interface is rebuilt when switching robots, it always matches.
    var keyForActiveRobot: String {
        let id = UserDefaults.standard.string(forKey: RobotStore.selectedRobotIDKey).flatMap(UUID.init(uuidString:))
        return id.map(key(for:)) ?? rawValue
    }

    /// Key used by the single-robot storage format: app-wide for the listed cases,
    /// otherwise suffixed with the Base64-encoded address.
    fileprivate func legacyKey(address: String) -> String {
        switch self {
        case .favoriteQuirks, .favoriteRobotOptions, .readEvents, .dismissedEvents, .mapRotation:
            return rawValue
        default:
            return "\(rawValue).\(Data(address.utf8).base64EncodedString())"
        }
    }
}

/// Stores robot profiles in UserDefaults and their passwords in the keychain.
@MainActor @Observable
final class RobotStore {
    private(set) var robots: [RobotProfile]
    private(set) var selectedRobotID: UUID?
    /// Increases with every change of connection settings so the main interface is
    /// rebuilt with the new configuration.
    private(set) var configurationRevision = 0
    var isAddingRobot = false
    /// Onboarding only appears for the very first setup; afterwards, having no robot
    /// opens robot setup directly.
    private(set) var hasCompletedOnboarding: Bool

    static let selectedRobotIDKey = "selectedRobotID"
    private static let robotsKey = "robotProfiles"
    private static let onboardingKey = "hasCompletedOnboarding"

    var selectedRobot: RobotProfile? {
        robots.first { $0.id == selectedRobotID }
    }

    init() {
        Self.migrateSingleRobotSetupIfNeeded()
        let defaults = UserDefaults.standard
        let storedRobots = defaults.data(forKey: Self.robotsKey)
        let decodedRobots = storedRobots.flatMap { try? JSONDecoder().decode([RobotProfile].self, from: $0) }
        let robots = decodedRobots ?? []
        self.robots = robots
        // Before the first unlock (e.g. during prewarming) the settings appear empty, so
        // cleanup only runs while protected data is available. If the stored list cannot
        // be decoded, passwords are left untouched as well.
        if UIApplication.shared.isProtectedDataAvailable, storedRobots == nil || decodedRobots != nil {
            CredentialStore.removeOrphanedPasswords(keeping: Set(robots.map(\.id)))
        }
        if UIApplication.shared.isProtectedDataAvailable {
            CredentialStore.restrictPasswordsToThisDevice()
        }
        selectedRobotID = defaults.string(forKey: Self.selectedRobotIDKey).flatMap(UUID.init(uuidString:))
        // Installations that already have a robot from before onboarding existed skip it.
        if !robots.isEmpty && !defaults.bool(forKey: Self.onboardingKey) {
            defaults.set(true, forKey: Self.onboardingKey)
        }
        hasCompletedOnboarding = defaults.bool(forKey: Self.onboardingKey)
        if selectedRobot == nil {
            select(robots.first?.id)
        }
    }

    func configuration(for robot: RobotProfile) -> RobotConfiguration {
        RobotConfiguration(address: robot.address, username: robot.username, password: CredentialStore.loadPassword(for: robot.id))
    }

    /// Name for the robot switcher: custom name, otherwise the last known model name.
    func title(for robot: RobotProfile) -> String {
        let defaults = UserDefaults.standard
        for key in [RobotDefaultsKey.customName, .modelName] {
            let name = defaults.string(forKey: key.key(for: robot.id))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !name.isEmpty { return name }
        }
        return String(localized: "robot.defaultName", defaultValue: "Robot Vacuum")
    }

    /// Adds a new robot and makes it the active one.
    func addRobot(_ newRobot: NewRobot) {
        let configuration = newRobot.configuration
        let robot = RobotProfile(
            id: UUID(),
            address: configuration.address,
            username: configuration.username,
            valetudoID: newRobot.valetudoID
        )
        CredentialStore.savePassword(configuration.password, for: robot.id)
        UserDefaults.standard.set(newRobot.customName, forKey: RobotDefaultsKey.customName.key(for: robot.id))
        robots.append(robot)
        saveRobots()
        completeOnboarding()
        select(robot.id)
    }

    /// Finds the configured robot for a discovered one: first by Valetudo ID, otherwise
    /// by host and port of the address.
    func match(for discovered: DiscoveredRobot) -> KnownRobotMatch? {
        let discoveredEndpoint = discovered.address.flatMap(Self.endpoint(of:))
        if let valetudoID = discovered.valetudoID,
           let robot = robots.first(where: { $0.valetudoID == valetudoID }) {
            // While the address is still being resolved, it counts as unchanged.
            let matches = discoveredEndpoint == nil || Self.endpoint(of: robot.address) == discoveredEndpoint
            return KnownRobotMatch(robot: robot, addressMatches: matches)
        }
        guard let discoveredEndpoint,
              let robot = robots.first(where: { Self.endpoint(of: $0.address) == discoveredEndpoint }) else { return nil }
        return KnownRobotMatch(robot: robot, addressMatches: true)
    }

    /// Stores the Valetudo ID of a manually configured robot once discovery finds it at
    /// its address.
    func linkValetudoID(_ valetudoID: String, to id: UUID) {
        guard let index = robots.firstIndex(where: { $0.id == id }),
              robots[index].valetudoID == nil else { return }
        robots[index].valetudoID = valetudoID
        saveRobots()
    }

    private func completeOnboarding() {
        guard !hasCompletedOnboarding else { return }
        hasCompletedOnboarding = true
        UserDefaults.standard.set(true, forKey: Self.onboardingKey)
    }

    /// Lowercased host and port (default 80/443), so `http://Robot` and
    /// `http://robot:80/` count as the same address.
    private static func endpoint(of address: String) -> String? {
        let value = address.contains("://") ? address : "http://\(address)"
        guard let components = URLComponents(string: value), let host = components.host?.lowercased(),
              !host.isEmpty else { return nil }
        let port = components.port ?? (components.scheme?.lowercased() == "https" ? 443 : 80)
        return "\(host):\(port)"
    }

    /// Changes a robot's connection settings. The ID stays the same so all
    /// robot-specific settings are kept.
    func updateRobot(_ id: UUID, configuration: RobotConfiguration) {
        guard let index = robots.firstIndex(where: { $0.id == id }) else { return }
        robots[index].address = configuration.address
        robots[index].username = configuration.username
        CredentialStore.savePassword(configuration.password, for: id)
        saveRobots()
        configurationRevision += 1
    }

    /// Removes a robot with its credentials and settings. If it was active, the next robot
    /// becomes active; without robots, setup appears again.
    func removeRobot(_ id: UUID) {
        CredentialStore.deletePassword(for: id)
        let defaults = UserDefaults.standard
        for key in RobotDefaultsKey.allCases {
            defaults.removeObject(forKey: key.key(for: id))
        }
        robots.removeAll { $0.id == id }
        saveRobots()
        if selectedRobotID == id {
            select(robots.first?.id)
        }
    }

    func select(_ id: UUID?) {
        // Store first, then publish: the rebuilt interface reads the active robot for its
        // settings keys directly from UserDefaults.
        UserDefaults.standard.set(id?.uuidString, forKey: Self.selectedRobotIDKey)
        selectedRobotID = id
    }

    private func saveRobots() {
        UserDefaults.standard.set(try? JSONEncoder().encode(robots), forKey: Self.robotsKey)
    }

    /// Migrates a setup stored in the single-robot format into a robot profile.
    private static func migrateSingleRobotSetupIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: robotsKey) == nil else { return }
        let address = defaults.string(forKey: "robotAddress") ?? ""
        guard defaults.bool(forKey: "hasCompletedSetup"), !address.isEmpty else { return }

        let robot = RobotProfile(id: UUID(), address: address, username: defaults.string(forKey: "robotUsername") ?? "")
        CredentialStore.migrateLegacyPassword(to: robot.id)
        for key in RobotDefaultsKey.allCases {
            let legacyKey = key.legacyKey(address: address)
            guard let value = defaults.object(forKey: legacyKey) else { continue }
            defaults.set(value, forKey: key.key(for: robot.id))
            defaults.removeObject(forKey: legacyKey)
        }
        defaults.set(try? JSONEncoder().encode([robot]), forKey: robotsKey)
        defaults.set(robot.id.uuidString, forKey: selectedRobotIDKey)
        for legacyKey in ["hasCompletedSetup", "robotAddress", "robotUsername"] {
            defaults.removeObject(forKey: legacyKey)
        }
    }
}
