// Discovers Valetudo robots on the local network via Bonjour and resolves their addresses.

import dnssd
import Foundation
import Network
import Observation
import UIKit

/// A Valetudo robot announced on the network. Valetudo publishes `_valetudo._tcp` with a
/// TXT record containing ID, manufacturer, model and version.
struct DiscoveredRobot: Identifiable, Hashable, Sendable {
    /// Bonjour service name; unique within a domain.
    let id: String
    /// Stable system ID assigned by Valetudo (TXT `id`).
    let valetudoID: String?
    let friendlyName: String?
    let manufacturer: String?
    let model: String?
    let version: String?
    /// Resolved address in the setup format, e.g. `http://192.168.1.50`.
    var address: String?

    /// Display name: custom name from Valetudo, otherwise manufacturer and model, otherwise the service name.
    var title: String {
        if let friendlyName { return friendlyName }
        let modelName = [manufacturer, model].compactMap(\.self).joined(separator: " ")
        return modelName.isEmpty ? id : modelName
    }

    /// Model name as a suggestion for the robot name.
    var modelName: String? {
        model ?? friendlyName
    }

    /// Host part of the resolved address, e.g. for display in the list.
    var host: String? {
        address.flatMap { URLComponents(string: $0)?.host }
    }
}

/// Browses for Valetudo services, resolves their IPv4 addresses and reports local network
/// permission and connectivity state.
@MainActor @Observable
final class RobotDiscovery {
    /// Overall state of the search.
    enum Status: Equatable {
        /// The search has not been started yet.
        case idle
        case searching
        /// Access to the local network was denied.
        case denied
        /// The device is not connected to Wi-Fi or Ethernet.
        case noLocalNetwork
        case failed(String)
    }

    private(set) var status = Status.idle
    private(set) var robots: [DiscoveredRobot] = []
    /// Set after a few seconds without results so the interface shows "No robots found"
    /// instead of an endless search.
    private(set) var hasSearchedLongEnough = false

    private var browser: NWBrowser?
    private var pathMonitor: NWPathMonitor?
    /// Pending address resolutions keyed by service name.
    private var resolvers: [String: NWConnection] = [:]
    private var isBrowserDenied = false
    private var hasLocalNetwork = true
    private var browserError: String?
    private var searchTimeoutTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var didResignActiveDuringRequest = false

    private static let serviceType = "_valetudo._tcp"
    private static let resolveTimeout: Duration = .seconds(10)

    /// Starts the search. Repeated calls are harmless. The first start triggers the local
    /// network system prompt if the user has not decided yet.
    func start() {
        guard browser == nil else { return }
        isBrowserDenied = false
        browserError = nil
        startPathMonitor()
        startBrowser()
        restartSearchTimeout()
        updateStatus()
    }

    /// Stops the search. Found robots remain visible until the search restarts.
    func stop() {
        browser?.cancel()
        browser = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        resolvers.values.forEach { $0.cancel() }
        resolvers.removeAll()
        searchTimeoutTask?.cancel()
        restartTask?.cancel()
        status = .idle
    }

    /// Restarts the search and discards all previous results.
    func restart() {
        stop()
        robots.removeAll()
        start()
    }

    /// Starts the search and waits until the local network prompt has been answered. There is
    /// no API for the permission state (TN3179): the prompt briefly makes the app inactive, and
    /// afterwards the browser reports a denial via `kDNSServiceErr_PolicyDenied`. If no prompt
    /// appears, the decision was already made. Returns `true` if access is not denied.
    func requestLocalNetworkAccess() async -> Bool {
        didResignActiveDuringRequest = false
        let resignTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.willResignActiveNotification) {
                self?.didResignActiveDuringRequest = true
                break
            }
        }
        defer { resignTask.cancel() }

        start()
        let clock = ContinuousClock()
        let started = clock.now
        var becameActiveAt: ContinuousClock.Instant?

        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            if !robots.isEmpty { return true }

            let isActive = UIApplication.shared.applicationState == .active
            if didResignActiveDuringRequest {
                // After the prompt closes, wait briefly for the browser to report its result.
                guard isActive else { becameActiveAt = nil; continue }
                if becameActiveAt == nil { becameActiveAt = clock.now }
                if let becameActiveAt, clock.now - becameActiveAt > .seconds(1) { break }
            } else if clock.now - started > .seconds(2) {
                break
            }
        }
        return status != .denied
    }

    // MARK: - Browser

    private func startBrowser() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, browser === self.browser else { return }
                self.handleBrowserState(state)
            }
        }
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, browser === self.browser else { return }
                self.handleResults(results)
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    private func handleBrowserState(_ state: NWBrowser.State) {
        switch state {
        case .ready:
            isBrowserDenied = false
            browserError = nil
        case .waiting(let error):
            // With access denied, the browser waits and resumes on its own as soon as
            // access is allowed in Settings.
            isBrowserDenied = error.isLocalNetworkPolicyDenied
        case .failed(let error):
            isBrowserDenied = error.isLocalNetworkPolicyDenied
            if !isBrowserDenied {
                browserError = error.localizedDescription
            }
            scheduleRestart()
        case .cancelled, .setup:
            break
        @unknown default:
            break
        }
        updateStatus()
    }

    /// Rebuilds the robot list from the TXT records, keeping already resolved addresses and
    /// resolving new services.
    private func handleResults(_ results: Set<NWBrowser.Result>) {
        var updated: [DiscoveredRobot] = []
        for result in results {
            guard case .service(let name, _, _, _) = result.endpoint else { continue }
            var txt: [String: String] = [:]
            if case .bonjour(let record) = result.metadata {
                txt = record.dictionary
            }
            func value(_ key: String) -> String? {
                let value = txt[key]?.trimmingCharacters(in: .whitespacesAndNewlines)
                return value?.isEmpty == false ? value : nil
            }
            let existing = robots.first { $0.id == name }
            let robot = DiscoveredRobot(
                id: name,
                valetudoID: value("id"),
                friendlyName: value("name"),
                manufacturer: value("manufacturer"),
                model: value("model"),
                version: value("version"),
                address: existing?.address
            )
            updated.append(robot)
            if robot.address == nil && resolvers[name] == nil {
                resolve(result.endpoint, serviceName: name)
            }
        }
        // Stop resolving services that have disappeared.
        let names = Set(updated.map(\.id))
        for (name, connection) in resolvers where !names.contains(name) {
            connection.cancel()
            resolvers[name] = nil
        }
        robots = updated.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if !robots.isEmpty {
            searchTimeoutTask?.cancel()
        }
    }

    // MARK: - Resolving

    /// Determines a service's IPv4 address through a short TCP connection. Unlike IPv6
    /// link-local addresses, an IPv4 address stays valid without an interface scope and
    /// is human-readable.
    private func resolve(_ endpoint: NWEndpoint, serviceName: String) {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = false
        if let ipOptions = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ipOptions.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        resolvers[serviceName] = connection

        connection.stateUpdateHandler = { [weak self, weak connection] state in
            MainActor.assumeIsolated {
                guard let self, let connection, self.resolvers[serviceName] === connection else { return }
                switch state {
                case .ready:
                    if let address = connection.currentPath?.remoteEndpoint?.valetudoAddress,
                       let index = self.robots.firstIndex(where: { $0.id == serviceName }) {
                        self.robots[index].address = address
                    }
                    self.finishResolving(serviceName)
                case .failed:
                    self.finishResolving(serviceName)
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)

        Task { [weak self, weak connection] in
            try? await Task.sleep(for: Self.resolveTimeout)
            guard let self, let connection, self.resolvers[serviceName] === connection else { return }
            self.finishResolving(serviceName)
        }
    }

    private func finishResolving(_ serviceName: String) {
        resolvers[serviceName]?.cancel()
        resolvers[serviceName] = nil
    }

    // MARK: - Network State

    /// Tracks whether Wi-Fi or Ethernet is available, the only interfaces a robot on the
    /// local network can be reached through.
    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            MainActor.assumeIsolated {
                guard let self, let monitor, monitor === self.pathMonitor else { return }
                let hadLocalNetwork = self.hasLocalNetwork
                self.hasLocalNetwork = path.status == .satisfied
                    && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
                if self.hasLocalNetwork && !hadLocalNetwork {
                    self.restartSearchTimeout()
                }
                self.updateStatus()
            }
        }
        pathMonitor = monitor
        monitor.start(queue: .main)
    }

    private func updateStatus() {
        guard browser != nil else {
            status = .idle
            return
        }
        if isBrowserDenied {
            status = .denied
        } else if !hasLocalNetwork {
            status = .noLocalNetwork
        } else if let browserError {
            status = .failed(browserError)
        } else {
            status = .searching
        }
    }

    private func restartSearchTimeout() {
        searchTimeoutTask?.cancel()
        hasSearchedLongEnough = false
        searchTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.hasSearchedLongEnough = true
        }
    }

    /// A failed browser does not recover on its own, so it is restarted after a short pause.
    private func scheduleRestart() {
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.browser?.cancel()
            self.browser = nil
            self.startBrowser()
            self.updateStatus()
        }
    }
}

private extension NWError {
    /// Local network access denial surfaces as the DNS-SD error `kDNSServiceErr_PolicyDenied`.
    var isLocalNetworkPolicyDenied: Bool {
        if case .dns(let code) = self, Int(code) == kDNSServiceErr_PolicyDenied { return true }
        return false
    }
}

private extension NWEndpoint {
    /// Address in the setup format; port 80 is omitted as with manual entry.
    var valetudoAddress: String? {
        guard case .hostPort(let host, let port) = self else { return nil }
        let hostText: String
        switch host {
        case .ipv4(let address):
            hostText = address.rawValue.map(String.init).joined(separator: ".")
        case .name(let name, _):
            hostText = name
        case .ipv6:
            return nil
        @unknown default:
            return nil
        }
        return port.rawValue == 80 ? "http://\(hostText)" : "http://\(hostText):\(port.rawValue)"
    }
}
