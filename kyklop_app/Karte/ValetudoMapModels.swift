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

    /// Copy of the map in which the given rooms do not exist: their segment layers are removed,
    /// and so are wall pixels that border only these rooms. Walls shared with a visible room or
    /// with floor stay. Because the scene bounds are derived from the remaining pixels, hidden
    /// rooms at the edge no longer count when the map is fitted and centered.
    /// The result is cached for the last map, since views call this on every update.
    func hidingSegments(_ segmentIDs: Set<String>) -> ValetudoMap {
        guard !segmentIDs.isEmpty else { return self }
        let cacheKey = HiddenSegmentsCacheKey(renderKey: MapScene.renderKey(for: self), segmentIDs: segmentIDs)
        if let cached = Self.hiddenSegmentsCache, cached.key == cacheKey {
            return cached.map
        }
        let isHidden = { (layer: MapLayer) in
            layer.type == "segment" && layer.metaData.segmentId.map(segmentIDs.contains) == true
        }
        let hiddenLayers = layers.filter(isHidden)
        guard !hiddenLayers.isEmpty else { return self }
        let remainingLayers = layers.filter { !isHidden($0) }
        let walls = HiddenRoomWalls(hiddenLayers: hiddenLayers, visibleLayers: remainingLayers.filter { $0.type != "wall" })
        let result = ValetudoMap(
            size: size,
            pixelSize: pixelSize,
            layers: remainingLayers.map { $0.type == "wall" ? walls.removingHiddenRoomWalls(from: $0) : $0 },
            entities: entities,
            // The nonce identifies the scene; without this suffix, changing the hidden rooms
            // would keep showing the previously built scene.
            metaData: MapMetadata(
                nonce: metaData.nonce.map { "\($0)-hidden-\(segmentIDs.sorted().joined(separator: ","))" },
                mapId: metaData.mapId,
                version: metaData.version
            )
        )
        Self.hiddenSegmentsCache = (cacheKey, result)
        return result
    }

    private struct HiddenSegmentsCacheKey: Equatable {
        let renderKey: String
        let segmentIDs: Set<String>
    }

    private static var hiddenSegmentsCache: (key: HiddenSegmentsCacheKey, map: ValetudoMap)?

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

/// Finds the wall pixels that border only hidden rooms. A wall pixel counts as bordering an
/// area if that area lies within `reach` pixels; this also covers walls that are several pixels
/// thick or separated from the floor by a small gap. Only the surroundings of the hidden rooms
/// are examined, since walls farther away cannot border them.
private struct HiddenRoomWalls {
    static let reach = 3

    private let originX: Int
    private let originY: Int
    private let width: Int
    private let height: Int
    /// Pixels within `reach` of a hidden room, or `nil` if there is nothing to remove.
    private let nearHidden: [Bool]?
    private let nearVisible: [Bool]

    init(hiddenLayers: [MapLayer], visibleLayers: [MapLayer]) {
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for layer in hiddenLayers {
            MapScene.forEachRun(in: layer.compressedPixels) { startX, y, runLength in
                minX = min(minX, startX)
                maxX = max(maxX, startX + runLength - 1)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        // Walls within reach of a hidden room are candidates; visible areas within reach of a
        // candidate decide whether it stays, hence twice the reach.
        let margin = 2 * Self.reach
        originX = minX == Int.max ? 0 : minX - margin
        originY = minY == Int.max ? 0 : minY - margin
        width = minX == Int.max ? 0 : maxX - minX + 1 + 2 * margin
        height = minY == Int.max ? 0 : maxY - minY + 1 + 2 * margin
        guard width > 0, height > 0, width * height <= 16_000_000 else {
            nearHidden = nil
            nearVisible = []
            return
        }

        var hidden = [Bool](repeating: false, count: width * height)
        var visible = [Bool](repeating: false, count: width * height)
        for layer in hiddenLayers {
            Self.mark(layer, in: &hidden, originX: originX, originY: originY, width: width, height: height)
        }
        for layer in visibleLayers {
            Self.mark(layer, in: &visible, originX: originX, originY: originY, width: width, height: height)
        }
        nearHidden = Self.dilated(hidden, width: width, height: height, radius: Self.reach)
        nearVisible = Self.dilated(visible, width: width, height: height, radius: Self.reach)
    }

    /// The wall layer without the pixels that border only hidden rooms.
    func removingHiddenRoomWalls(from layer: MapLayer) -> MapLayer {
        guard let nearHidden else { return layer }
        var pixels: [Int] = []
        pixels.reserveCapacity(layer.compressedPixels.count)
        MapScene.forEachRun(in: layer.compressedPixels) { startX, y, runLength in
            var runStart: Int?
            for x in startX..<(startX + runLength) {
                let localX = x - originX, localY = y - originY
                let isInside = localX >= 0 && localX < width && localY >= 0 && localY < height
                let index = localY * width + localX
                let removes = isInside && nearHidden[index] && !nearVisible[index]
                if removes {
                    if let start = runStart {
                        pixels += [start, y, x - start]
                        runStart = nil
                    }
                } else if runStart == nil {
                    runStart = x
                }
            }
            if let start = runStart {
                pixels += [start, y, startX + runLength - start]
            }
        }
        return MapLayer(type: layer.type, compressedPixels: pixels, metaData: layer.metaData)
    }

    private static func mark(_ layer: MapLayer, in mask: inout [Bool], originX: Int, originY: Int, width: Int, height: Int) {
        MapScene.forEachRun(in: layer.compressedPixels) { startX, y, runLength in
            let localY = y - originY
            guard localY >= 0, localY < height else { return }
            let from = max(startX - originX, 0)
            let to = min(startX + runLength - originX, width)
            guard from < to else { return }
            for localX in from..<to {
                mask[localY * width + localX] = true
            }
        }
    }

    /// Grows the marked pixels by `radius` in every direction (a square neighborhood):
    /// first along the rows, then along the columns, with a sliding count per pass.
    private static func dilated(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        func pass(_ source: [Bool], lines: Int, length: Int, index: (Int, Int) -> Int) -> [Bool] {
            var result = [Bool](repeating: false, count: source.count)
            for line in 0..<lines {
                var count = 0
                for position in 0..<min(radius, length) where source[index(line, position)] {
                    count += 1
                }
                for position in 0..<length {
                    let entering = position + radius
                    if entering < length, source[index(line, entering)] { count += 1 }
                    let leaving = position - radius - 1
                    if leaving >= 0, source[index(line, leaving)] { count -= 1 }
                    result[index(line, position)] = count > 0
                }
            }
            return result
        }
        let rows = pass(mask, lines: height, length: width) { row, column in row * width + column }
        return pass(rows, lines: width, length: height) { column, row in row * width + column }
    }
}

/// A pixel layer such as floor, wall or segment.
struct MapLayer: Codable, Identifiable, Sendable {
    let type: String
    /// Run-length encoded pixels as repeating triples of x, y and run length.
    let compressedPixels: [Int]
    let metaData: MapLayerMetadata

    var id: String { "\(type)-\(metaData.segmentId ?? "")-\(compressedPixels.hashValue)" }

    private enum CodingKeys: String, CodingKey { case type, compressedPixels, metaData }

    init(type: String, compressedPixels: [Int], metaData: MapLayerMetadata) {
        self.type = type
        self.compressedPixels = compressedPixels
        self.metaData = metaData
    }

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
