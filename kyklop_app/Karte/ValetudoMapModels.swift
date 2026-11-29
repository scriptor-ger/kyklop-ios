// Decodable models of the map returned by the Valetudo API (`/api/v2/robot/state/map`).

import Foundation

/// The robot's map. Decoding is lenient: missing or malformed fields fall back to defaults
/// so a partially unexpected map from another Valetudo version still renders.
struct ValetudoMap: Codable, Sendable {
    /// Map size in centimeters.
    let size: MapCoordinate
    /// Edge length of one map pixel in centimeters.
    let pixelSize: Double
    let layers: [MapLayer]
    let entities: [MapEntity]
    let metaData: MapMetadata

    /// Copy of the map without the segment layers of the given segment IDs.
    func hidingSegments(_ segmentIDs: Set<String>) -> ValetudoMap {
        guard !segmentIDs.isEmpty else { return self }
        return ValetudoMap(
            size: size,
            pixelSize: pixelSize,
            layers: layers.filter { layer in
                guard layer.type == "segment", let segmentID = layer.metaData.segmentId else { return true }
                return !segmentIDs.contains(segmentID)
            },
            entities: entities,
            metaData: metaData
        )
    }

    private enum CodingKeys: String, CodingKey { case size, pixelSize, layers, entities, metaData }

    init(size: MapCoordinate, pixelSize: Double, layers: [MapLayer], entities: [MapEntity], metaData: MapMetadata) {
        self.size = size
        self.pixelSize = pixelSize
        self.layers = layers
        self.entities = entities
        self.metaData = metaData
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        size = (try? values.decode(MapCoordinate.self, forKey: .size)) ?? .init(x: 0, y: 0)
        pixelSize = (try? values.decode(Double.self, forKey: .pixelSize)) ?? 5
        layers = (try? values.decode([MapLayer].self, forKey: .layers)) ?? []
        entities = (try? values.decode([MapEntity].self, forKey: .entities)) ?? []
        metaData = (try? values.decode(MapMetadata.self, forKey: .metaData)) ?? .empty
    }
}

/// Map-level metadata.
struct MapMetadata: Codable, Sendable {
    let nonce: String?
    let mapId: String?
    let version: Int?

    static let empty = MapMetadata(nonce: nil, mapId: nil, version: nil)
}

/// A pixel layer such as floor, wall or segment.
struct MapLayer: Codable, Identifiable, Sendable {
    let type: String
    /// Run-length encoded pixels as repeating triples of x, y and run length.
    let compressedPixels: [Int]
    let metaData: MapLayerMetadata

    var id: String { "\(type)-\(metaData.segmentId ?? "")-\(compressedPixels.hashValue)" }

    private enum CodingKeys: String, CodingKey { case type, compressedPixels, metaData }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        type = (try? values.decode(String.self, forKey: .type)) ?? "unknown"
        compressedPixels = (try? values.decode([Int].self, forKey: .compressedPixels)) ?? []
        metaData = (try? values.decode(MapLayerMetadata.self, forKey: .metaData)) ?? .empty
    }
}

/// Layer metadata. Valetudo sends `segmentId` as a string or a number depending on the robot,
/// and some versions name the floor material `floorMaterial` instead of `material`.
struct MapLayerMetadata: Codable, Sendable {
    let segmentId: String?
    let name: String?
    let active: Bool?
    let material: String?

    static let empty = MapLayerMetadata(segmentId: nil, name: nil, active: nil, material: nil)

    private enum CodingKeys: String, CodingKey { case segmentId, name, active, material, floorMaterial }

    init(segmentId: String?, name: String?, active: Bool?, material: String?) {
        self.segmentId = segmentId
        self.name = name
        self.active = active
        self.material = material
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let string = try? values.decode(String.self, forKey: .segmentId) {
            segmentId = string
        } else if let number = try? values.decode(Int.self, forKey: .segmentId) {
            segmentId = String(number)
        } else {
            segmentId = nil
        }
        name = try? values.decode(String.self, forKey: .name)
        active = try? values.decode(Bool.self, forKey: .active)
        material = (try? values.decode(String.self, forKey: .material))
            ?? (try? values.decode(String.self, forKey: .floorMaterial))
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(segmentId, forKey: .segmentId)
        try values.encodeIfPresent(name, forKey: .name)
        try values.encodeIfPresent(active, forKey: .active)
        try values.encodeIfPresent(material, forKey: .material)
    }
}

/// A vector entity such as the robot position, the path or a restricted zone.
struct MapEntity: Codable, Identifiable, Sendable {
    /// Valetudo class name from the `__class` field, e.g. `PointMapEntity` or `PolygonMapEntity`.
    let kind: String
    let type: String
    /// Flat list of alternating x and y coordinates in centimeters.
    let points: [Double]
    let metaData: MapEntityMetadata?

    var id: String { "\(kind)-\(type)-\(points.map { String($0) }.joined(separator: ","))" }

    private enum CodingKeys: String, CodingKey { case kind = "__class"; case type, points, metaData }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? values.decode(String.self, forKey: .kind)) ?? "UnknownMapEntity"
        type = (try? values.decode(String.self, forKey: .type)) ?? "unknown"
        points = (try? values.decode([Double].self, forKey: .points)) ?? []
        metaData = try? values.decode(MapEntityMetadata.self, forKey: .metaData)
    }
}

/// Optional entity details, used for the robot angle and for detected obstacles.
struct MapEntityMetadata: Codable, Sendable {
    let angle: Double?
    let label: String?
    let description: String?
    let image: String?
    let confidence: Double?
    let id: String?
}
