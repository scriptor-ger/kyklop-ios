// Map endpoints of the Valetudo API and the store that keeps the current map up to date
// through server-sent events.

import Foundation
import Observation

/// A virtual wall as used by `CombinedVirtualRestrictionsCapability`.
struct ValetudoVirtualWall: Codable, Sendable, Identifiable, Equatable {
    var points: ValetudoLinePoints
    var id: String { "wall-\(points.pA.x)-\(points.pA.y)-\(points.pB.x)-\(points.pB.y)" }
}

/// Start and end point of a line in centimeters.
struct ValetudoLinePoints: Codable, Sendable, Equatable {
    var pA: MapCoordinate
    var pB: MapCoordinate
}

/// A rectangular restricted zone; `type` is e.g. `regular` or `mop`.
struct ValetudoRestrictedZone: Codable, Sendable, Identifiable, Equatable {
    var points: CleaningZonePoints
    var type: String
    var id: String { "\(type)-\(points.pA.x)-\(points.pA.y)-\(points.pC.x)-\(points.pC.y)" }
}

/// All virtual walls and restricted zones; Valetudo replaces the complete set on every write.
struct ValetudoVirtualRestrictions: Codable, Sendable, Equatable {
    var virtualWalls: [ValetudoVirtualWall]
    var restrictedZones: [ValetudoRestrictedZone]
}

/// A map annotation such as a carpet, threshold or ramp.
struct ValetudoMapAnnotation: Codable, Sendable, Identifiable, Equatable {
    var type: String
    var points: [MapCoordinate]
    var id: String { "\(type)-\(points.map { "\($0.x),\($0.y)" }.joined(separator: "-"))" }
}

/// Restricted zone types the robot supports.
struct VirtualRestrictionProperties: Codable, Sendable {
    let supportedRestrictedZoneTypes: [String]
}

/// Annotation types the robot supports.
struct MapAnnotationProperties: Codable, Sendable {
    let supportedAnnotationTypes: [String]
}

/// Floor materials the robot supports for segments.
struct SegmentMaterialProperties: Codable, Sendable {
    let supportedMaterials: [String]
}

/// Map endpoints. Requests go through `ValetudoHTTP` like all others.
extension ValetudoClient {
    func fetchMap(configuration: RobotConfiguration) async throws -> ValetudoMap {
        // The map can be several megabytes and needs more time than other responses.
        try await ValetudoHTTP.get("api/v2/robot/state/map", configuration: configuration, timeout: 60)
    }

    func joinSegments(_ firstID: String, _ secondID: String, configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(
            "api/v2/robot/capabilities/MapSegmentEditCapability",
            method: "PUT",
            body: JoinSegmentsRequest(action: "join_segments", segmentAId: firstID, segmentBId: secondID),
            configuration: configuration
        )
    }

    func splitSegment(_ id: String, from start: MapCoordinate, to end: MapCoordinate, configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(
            "api/v2/robot/capabilities/MapSegmentEditCapability",
            method: "PUT",
            body: SplitSegmentRequest(action: "split_segment", segmentId: id, pA: start, pB: end),
            configuration: configuration
        )
    }

    func renameSegment(_ id: String, name: String, configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(
            "api/v2/robot/capabilities/MapSegmentRenameCapability",
            method: "PUT",
            body: RenameSegmentRequest(action: "rename_segment", segmentId: id, name: name),
            configuration: configuration
        )
    }

    func setSegmentMaterial(_ id: String, material: String, configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(
            "api/v2/robot/capabilities/MapSegmentMaterialControlCapability",
            method: "PUT",
            body: SegmentMaterialRequest(action: "set_material", segmentId: id, material: material),
            configuration: configuration
        )
    }

    func virtualRestrictionProperties(configuration: RobotConfiguration) async throws -> VirtualRestrictionProperties {
        try await ValetudoHTTP.get("api/v2/robot/capabilities/CombinedVirtualRestrictionsCapability/properties", configuration: configuration)
    }

    /// Replaces all virtual walls and restricted zones at once.
    func setVirtualRestrictions(_ restrictions: ValetudoVirtualRestrictions, configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(
            "api/v2/robot/capabilities/CombinedVirtualRestrictionsCapability",
            method: "PUT",
            body: restrictions,
            configuration: configuration
        )
    }

    /// Replaces all map annotations at once.
    func setMapAnnotations(_ annotations: [ValetudoMapAnnotation], configuration: RobotConfiguration) async throws {
        try await ValetudoHTTP.sendJSON(
            "api/v2/robot/capabilities/MapAnnotationsCapability",
            method: "PUT",
            body: annotations,
            configuration: configuration
        )
    }

    func mapAnnotationProperties(configuration: RobotConfiguration) async throws -> MapAnnotationProperties {
        try await ValetudoHTTP.get("api/v2/robot/capabilities/MapAnnotationsCapability/properties", configuration: configuration)
    }

    func segmentMaterialProperties(configuration: RobotConfiguration) async throws -> SegmentMaterialProperties {
        try await ValetudoHTTP.get("api/v2/robot/capabilities/MapSegmentMaterialControlCapability/properties", configuration: configuration)
    }

    /// Photo of a detected obstacle as JPEG or PNG data.
    func obstacleImage(id: String, configuration: RobotConfiguration) async throws -> Data {
        try await ValetudoHTTP.send(ValetudoHTTP.request(
            path: "api/v2/robot/capabilities/ObstacleImagesCapability/img/\(id)",
            configuration: configuration,
            timeout: 60
        ))
    }

    /// Streams every map from Valetudo's `MapUpdated` server-sent events. If an event's payload
    /// cannot be decoded, the map is fetched separately instead.
    func mapEvents(configuration: RobotConfiguration) -> AsyncThrowingStream<ValetudoMap, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // The stream stays silent while the map does not change, e.g. while docked.
                    var request = try ValetudoHTTP.request(path: "api/v2/robot/state/map/sse", configuration: configuration, timeout: 300)
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let bytes = try await ValetudoHTTP.bytes(for: request)
                    var event = ""
                    var dataLines: [String] = []
                    // `bytes.lines` is not used because it skips empty lines,
                    // which mark the end of an event in SSE.
                    for try await line in Self.sseLines(bytes) {
                        try Task.checkCancellation()
                        if line.isEmpty {
                            if event == "MapUpdated", let data = dataLines.joined(separator: "\n").data(using: .utf8),
                               let map = try? JSONDecoder().decode(ValetudoMap.self, from: data) {
                                continuation.yield(map)
                            } else if event == "MapUpdated" {
                                continuation.yield(try await fetchMap(configuration: configuration))
                            }
                            event = ""
                            dataLines.removeAll(keepingCapacity: true)
                        } else if line.hasPrefix("event:") {
                            event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                        }
                    }
                    continuation.finish()
                } catch {
                    // Without forwarding the error, the stream would never end and never reconnect.
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Splits the byte stream into lines, including empty ones.
    private static func sseLines(_ bytes: URLSession.AsyncBytes) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var buffer: [UInt8] = []
                    for try await byte in bytes {
                        if byte == UInt8(ascii: "\n") {
                            if buffer.last == UInt8(ascii: "\r") { buffer.removeLast() }
                            continuation.yield(String(decoding: buffer, as: UTF8.self))
                            buffer.removeAll(keepingCapacity: true)
                        } else {
                            buffer.append(byte)
                        }
                    }
                    if !buffer.isEmpty { continuation.yield(String(decoding: buffer, as: UTF8.self)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Body of `MapSegmentEditCapability` for joining two segments.
private struct JoinSegmentsRequest: Encodable {
    let action: String
    let segmentAId: String
    let segmentBId: String
    enum CodingKeys: String, CodingKey {
        case action
        case segmentAId = "segment_a_id"
        case segmentBId = "segment_b_id"
    }
}

/// Body of `MapSegmentEditCapability` for splitting a segment along a line in centimeters.
private struct SplitSegmentRequest: Encodable {
    let action: String
    let segmentId: String
    let pA: MapCoordinate
    let pB: MapCoordinate
    enum CodingKeys: String, CodingKey { case action, pA, pB; case segmentId = "segment_id" }
}

/// Body of `MapSegmentRenameCapability`.
private struct RenameSegmentRequest: Encodable {
    let action: String
    let segmentId: String
    let name: String
    enum CodingKeys: String, CodingKey { case action, name; case segmentId = "segment_id" }
}

/// Body of `MapSegmentMaterialControlCapability`.
private struct SegmentMaterialRequest: Encodable {
    let action: String
    let segmentId: String
    let material: String
    enum CodingKeys: String, CodingKey { case action, material; case segmentId = "segment_id" }
}

/// Loads the map once and then keeps it current via the event stream, reconnecting with
/// exponential backoff after errors.
@MainActor @Observable
final class ValetudoMapStore {
    private(set) var map: ValetudoMap?
    private(set) var capabilities: Set<String> = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let configuration: RobotConfiguration
    private let client = ValetudoClient()
    /// Reports every new map so derived data such as the room list stays in sync.
    private let onMapChange: (ValetudoMap) -> Void

    init(configuration: RobotConfiguration, onMapChange: @escaping (ValetudoMap) -> Void = { _ in }) {
        self.configuration = configuration
        self.onMapChange = onMapChange
    }

    /// Loads map and capabilities, then listens for updates until the task is cancelled.
    /// `onInitialLoad` runs once after the first map has been applied.
    func start(onInitialLoad: (() async -> Void)? = nil) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            async let map = client.fetchMap(configuration: configuration)
            async let capabilities = client.fetchCapabilities(configuration: configuration)
            self.capabilities = try await capabilities
            await apply(try await map)
            errorMessage = nil
            await onInitialLoad?()
            await listenForUpdates()
        } catch is CancellationError {
        } catch {
            errorMessage = error.valetudoDisplayDescription
        }
    }

    func refresh() async {
        do { await apply(try await client.fetchMap(configuration: configuration)); errorMessage = nil }
        catch { errorMessage = error.valetudoDisplayDescription }
    }

    private func listenForUpdates() async {
        var delay = 1.0
        while !Task.isCancelled {
            do {
                for try await updatedMap in client.mapEvents(configuration: configuration) {
                    await apply(updatedMap)
                    errorMessage = nil
                    delay = 1
                }
                delay = 1
            } catch is CancellationError { return }
            catch let error as URLError where error.code == .timedOut {
                // No update within the timeout: the map is idle, so reconnect immediately.
                continue
            } catch {
                errorMessage = error.valetudoDisplayDescription
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 30)
            }
        }
    }

    private func apply(_ updatedMap: ValetudoMap) async {
        map = updatedMap
        onMapChange(updatedMap)
    }
}
