// Prepares a Valetudo map once for drawing.
// The layer drawing order follows the Valetudo renderer.

import SwiftUI
import CoreGraphics

/// Map color palette, separate for light and dark mode.
/// Rooms are neutral; color only carries meaning:
/// accent for selection and active elements, red for restrictions.
nonisolated struct MapPalette {
    /// 8-bit RGB color, used directly when rasterizing the map image.
    struct RGB: Equatable {
        let r: UInt8
        let g: UInt8
        let b: UInt8

        init(_ hex: UInt32) {
            r = UInt8((hex >> 16) & 0xFF)
            g = UInt8((hex >> 8) & 0xFF)
            b = UInt8(hex & 0xFF)
        }

        private init(r: UInt8, g: UInt8, b: UInt8) {
            self.r = r
            self.g = g
            self.b = b
        }

        var color: Color {
            Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }

        /// Mixes the color with `other`; an `amount` of 0 keeps it unchanged, 1 yields `other`.
        func mixed(with other: RGB, amount: Double) -> RGB {
            func mix(_ a: UInt8, _ b: UInt8) -> UInt8 {
                UInt8(min(255, max(0, (Double(a) * (1 - amount) + Double(b) * amount).rounded())))
            }
            return RGB(r: mix(r, other.r), g: mix(g, other.g), b: mix(b, other.b))
        }
    }

    let background: RGB
    /// Detected floor that does not belong to any room.
    let floor: RGB
    let wall: RGB
    let room: RGB
    let selectedRoom: RGB
    let hiddenRoom: RGB
    let accent: RGB
    let red: RGB
    let orange: RGB
    let gray: RGB
    let path: RGB
    /// Fill of the charging station.
    let badge: RGB
    /// Tint for carpets: darkens in light mode, lightens in dark mode.
    let tint: RGB

    static let light = MapPalette(
        background: RGB(0xF2F2F7), floor: RGB(0xE5E5EA), wall: RGB(0x636366),
        room: RGB(0xFFFFFF),
        selectedRoom: RGB(0x007AFF).mixed(with: RGB(0xFFFFFF), amount: 0.6),
        hiddenRoom: RGB(0xEBEBF0),
        accent: RGB(0x007AFF), red: RGB(0xFF3B30), orange: RGB(0xFF9500), gray: RGB(0x8E8E93),
        path: RGB(0x007AFF), badge: RGB(0x000000),
        tint: RGB(0x000000)
    )

    static let dark = MapPalette(
        background: RGB(0x000000), floor: RGB(0x1C1C1E), wall: RGB(0x7C7C80),
        room: RGB(0x2C2C2E),
        selectedRoom: RGB(0x0A84FF).mixed(with: RGB(0x2C2C2E), amount: 0.45),
        hiddenRoom: RGB(0x232325),
        accent: RGB(0x0A84FF), red: RGB(0xFF453A), orange: RGB(0xFF9F0A), gray: RGB(0x8E8E93),
        path: RGB(0x0A84FF), badge: RGB(0x000000),
        tint: RGB(0xFFFFFF)
    )

    /// Fill color of a room; hidden takes precedence over selected.
    func roomFill(isSelected: Bool, isHidden: Bool) -> RGB {
        if isHidden { return hiddenRoom }
        if isSelected { return selectedRoom }
        return room
    }

    static func palette(for colorScheme: ColorScheme) -> MapPalette {
        colorScheme == .dark ? dark : light
    }
}

/// Draw-ready representation of a Valetudo map in map pixels.
/// One map pixel equals `pixelSize` centimeters; entities are converted while building.
struct MapScene {
    /// A room (Valetudo segment).
    struct Segment: Identifiable {
        let id: String
        let name: String?
        let symbolName: String
        /// Floor material as reported by Valetudo, e.g. `tile`, `wood_vertical` or `carpet`.
        let material: String?
        /// Center of mass of the room's pixels, used to place its label.
        var centroid: CGPoint
    }

    /// Obstacle detected by the robot. `imageID` refers to its photo, if one exists.
    struct Obstacle: Identifiable, Equatable {
        let id: Int
        let imageID: String?
        let label: String?
        let confidence: Double?
        let position: CGPoint
    }

    /// Polygon entity such as a restricted zone, carpet or ramp.
    struct Area {
        let type: String
        let points: [CGPoint]
    }

    /// Line entity such as a virtual wall, threshold or curtain.
    struct Line {
        let type: String
        let points: [CGPoint]
    }

    /// Point entity with an orientation in degrees, such as the robot or the charger.
    struct Marker {
        let type: String
        let position: CGPoint
        let angle: Double
    }

    /// Identity of the underlying map; changes with every map update.
    let key: String
    let pixelSize: Double
    /// Occupied area of the map in map pixels.
    let bounds: CGRect
    let segments: [Segment]
    let paths: [[CGPoint]]
    let predictedPaths: [[CGPoint]]
    let areas: [Area]
    let lines: [Line]
    let markers: [Marker]
    let obstacles: [Obstacle]
    let robot: Marker?
    let charger: Marker?

    private let originX: Int
    private let originY: Int
    private let width: Int
    private let height: Int
    /// Per pixel: 0 empty, 1 floor, 2 wall, 3 and above the index into `segments` plus 3.
    private let cells: [UInt16]

    private static let emptyCell: UInt16 = 0
    private static let floorCell: UInt16 = 1
    private static let wallCell: UInt16 = 2
    private static let firstSegmentCell: UInt16 = 3

    /// Identity for `key`: Valetudo's `nonce` if present, otherwise a hash of layers and entities.
    static func renderKey(for map: ValetudoMap) -> String {
        if let nonce = map.metaData.nonce, !nonce.isEmpty {
            return nonce
        }
        var hasher = Hasher()
        for layer in map.layers { hasher.combine(layer.id) }
        // Include positions so the robot and its path also move along without a `nonce`.
        for entity in map.entities {
            hasher.combine(entity.id)
            hasher.combine(entity.points)
        }
        return String(hasher.finalize())
    }

    /// Largest magnitude for coordinates and run lengths. Real maps stay far below it;
    /// the limit keeps all subsequent arithmetic free of overflows.
    private static let maxPixelValue = 1_000_000

    /// Yields the valid runs from `compressedPixels` as (x, y, length).
    /// Implausible values from a faulty or manipulated robot are skipped.
    private static func forEachRun(in pixels: [Int], _ body: (Int, Int, Int) -> Void) {
        let range = -maxPixelValue...maxPixelValue
        var index = 0
        while index + 2 < pixels.count {
            let startX = pixels[index], y = pixels[index + 1], runLength = pixels[index + 2]
            index += 3
            guard runLength > 0, runLength <= maxPixelValue,
                  range.contains(startX), range.contains(y) else { continue }
            body(startX, y, runLength)
        }
    }

    /// Center of mass of a room's pixels. Sums are stored as Double so that many runs
    /// cannot overflow them.
    private struct CentroidSum {
        private var sumX = 0.0, sumY = 0.0, count = 0.0

        mutating func add(startX: Int, y: Int, runLength: Int) {
            let length = Double(runLength)
            sumX += length * Double(startX) + length * (length - 1) / 2
            sumY += length * Double(y)
            count += length
        }

        var point: CGPoint? {
            count > 0 ? CGPoint(x: sumX / count + 0.5, y: sumY / count + 0.5) : nil
        }
    }

    /// Center of mass of a room in map pixels, without building the whole scene.
    static func segmentCentroid(_ id: String, in map: ValetudoMap) -> CGPoint? {
        guard let layer = map.layers.first(where: { $0.type == "segment" && $0.metaData.segmentId == id }) else { return nil }
        var centroid = CentroidSum()
        forEachRun(in: layer.compressedPixels) { startX, y, runLength in
            centroid.add(startX: startX, y: y, runLength: runLength)
        }
        return centroid.point
    }

    /// Builds the scene, or returns `nil` for an empty or implausibly large map.
    /// `segmentSymbols` contains manually chosen room symbols keyed by segment ID.
    static func build(from map: ValetudoMap, segmentSymbols: [String: String] = [:]) -> MapScene? {
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for layer in map.layers {
            forEachRun(in: layer.compressedPixels) { startX, y, runLength in
                minX = min(minX, startX)
                maxX = max(maxX, startX + runLength - 1)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard minX <= maxX, minY <= maxY else { return nil }

        let width = maxX - minX + 1
        let height = maxY - minY + 1
        guard width * height <= 16_000_000 else { return nil }

        var cells = [UInt16](repeating: emptyCell, count: width * height)
        var segments: [Segment] = []

        let orderedLayers = map.layers.sorted { layerOrder($0.type) < layerOrder($1.type) }
        for layer in orderedLayers {
            let cellValue: UInt16
            switch layer.type {
            case "floor":
                cellValue = floorCell
            case "wall":
                cellValue = wallCell
            case "segment":
                // More segments do not fit into the cell value; real maps have only a few.
                guard let segmentID = layer.metaData.segmentId,
                      segments.count < Int(UInt16.max - firstSegmentCell) else { continue }
                segments.append(Segment(
                    id: segmentID,
                    name: layer.metaData.name,
                    symbolName: SegmentSymbol.systemName(for: layer.metaData.name, custom: segmentSymbols[segmentID]),
                    material: layer.metaData.material,
                    centroid: .zero
                ))
                cellValue = firstSegmentCell + UInt16(segments.count - 1)
            default:
                continue
            }

            var centroid = CentroidSum()
            forEachRun(in: layer.compressedPixels) { startX, y, runLength in
                let rowOffset = (y - minY) * width - minX
                for x in startX..<(startX + runLength) {
                    cells[rowOffset + x] = cellValue
                }
                centroid.add(startX: startX, y: y, runLength: runLength)
            }

            if cellValue >= firstSegmentCell, let point = centroid.point {
                segments[segments.count - 1].centroid = point
            }
        }

        let pixelSize = map.pixelSize > 0 ? map.pixelSize : 5
        func points(of entity: MapEntity) -> [CGPoint] {
            stride(from: 0, to: entity.points.count - 1, by: 2).map {
                CGPoint(x: entity.points[$0] / pixelSize, y: entity.points[$0 + 1] / pixelSize)
            }
        }

        var paths: [[CGPoint]] = []
        var predictedPaths: [[CGPoint]] = []
        var areas: [Area] = []
        var lines: [Line] = []
        var markers: [Marker] = []
        var obstacles: [Obstacle] = []
        var robot: Marker?
        var charger: Marker?

        for entity in map.entities {
            let entityPoints = points(of: entity)
            switch entity.type {
            case "path":
                paths.append(entityPoints)
            case "predicted_path":
                predictedPaths.append(entityPoints)
            case "robot_position":
                if let position = entityPoints.first {
                    robot = Marker(type: entity.type, position: position, angle: entity.metaData?.angle ?? 0)
                }
            case "charger_location":
                if let position = entityPoints.first {
                    charger = Marker(type: entity.type, position: position, angle: entity.metaData?.angle ?? 0)
                }
            case "no_go_area", "no_mop_area", "active_zone", "carpet", "ramp":
                if entityPoints.count >= 3 { areas.append(Area(type: entity.type, points: entityPoints)) }
            case "virtual_wall", "threshold", "curtain":
                if entityPoints.count >= 2 { lines.append(Line(type: entity.type, points: entityPoints)) }
            case "go_to_target":
                if let position = entityPoints.first {
                    markers.append(Marker(type: entity.type, position: position, angle: 0))
                }
            case "obstacle":
                if let position = entityPoints.first {
                    obstacles.append(Obstacle(
                        id: obstacles.count,
                        imageID: entity.metaData?.id,
                        label: entity.metaData?.label,
                        confidence: entity.metaData?.confidence,
                        position: position
                    ))
                }
            default:
                break
            }
        }

        return MapScene(
            key: renderKey(for: map),
            pixelSize: pixelSize,
            bounds: CGRect(x: minX, y: minY, width: width, height: height),
            segments: segments,
            paths: paths,
            predictedPaths: predictedPaths,
            areas: areas,
            lines: lines,
            markers: markers,
            obstacles: obstacles,
            robot: robot,
            charger: charger,
            originX: minX,
            originY: minY,
            width: width,
            height: height,
            cells: cells
        )
    }

    /// Returns the segment under a point given in map pixels.
    func segmentID(at point: CGPoint) -> String? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let x = Int(floor(point.x)) - originX
        let y = Int(floor(point.y)) - originY
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let cell = cells[y * width + x]
        guard cell >= Self.firstSegmentCell else { return nil }
        return segments[Int(cell - Self.firstSegmentCell)].id
    }

    /// Rasterizes floor, walls and segments into an image. Rooms are neutral, selected ones get
    /// the accent color, hidden ones recede. Adjacent rooms are separated by a narrow gap in the
    /// background color, and the floor material appears as a very subtle pattern.
    func makeImage(palette: MapPalette, selectedSegmentIDs: Set<String>, hiddenSegmentIDs: Set<String> = []) -> CGImage? {
        let segmentColors: [MapPalette.RGB] = segments.map { segment in
            palette.roomFill(
                isSelected: selectedSegmentIDs.contains(segment.id),
                isHidden: hiddenSegmentIDs.contains(segment.id)
            )
        }
        let patternColors = segmentColors.map { $0.mixed(with: palette.wall, amount: 0.06) }
        // Carpets are tinted opaquely so neither the floor pattern nor the untinted room color shows through.
        let carpetColors = segmentColors.map { $0.mixed(with: palette.tint, amount: 0.2) }
        let segmentPatterns = segments.map { FloorPattern(material: $0.material) }
        let carpetMask = makeCarpetMask()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBufferPointer { buffer in
            for (index, cell) in cells.enumerated() where cell != Self.emptyCell {
                let rgb: MapPalette.RGB
                switch cell {
                case Self.floorCell: rgb = palette.floor
                case Self.wallCell: rgb = palette.wall
                default:
                    let column = index % width, row = index / width
                    if isRoomBoundary(cell, column: column, row: row) {
                        rgb = palette.background
                        break
                    }
                    let segmentIndex = Int(cell - Self.firstSegmentCell)
                    if carpetMask?[index] ?? false {
                        rgb = carpetColors[segmentIndex]
                    } else {
                        rgb = segmentPatterns[segmentIndex].marks(x: column + originX, y: row + originY)
                            ? patternColors[segmentIndex]
                            : segmentColors[segmentIndex]
                    }
                }
                let offset = index * 4
                buffer[offset] = rgb.r
                buffer[offset + 1] = rgb.g
                buffer[offset + 2] = rgb.b
                buffer[offset + 3] = 255
            }
        }

        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// Marks every pixel whose center lies inside a carpet area; `nil` if the map has no carpets.
    private func makeCarpetMask() -> [Bool]? {
        let carpets = areas.filter { $0.type == "carpet" }
        guard !carpets.isEmpty else { return nil }
        var mask = [Bool](repeating: false, count: width * height)
        for carpet in carpets {
            var path = Path()
            path.addLines(carpet.points)
            path.closeSubpath()
            let rect = path.boundingRect
            let minColumn = max(0, Int(floor(rect.minX)) - originX)
            let maxColumn = min(width - 1, Int(ceil(rect.maxX)) - originX)
            let minRow = max(0, Int(floor(rect.minY)) - originY)
            let maxRow = min(height - 1, Int(ceil(rect.maxY)) - originY)
            guard minColumn <= maxColumn, minRow <= maxRow else { continue }
            for row in minRow...maxRow {
                for column in minColumn...maxColumn {
                    let center = CGPoint(x: Double(column + originX) + 0.5, y: Double(row + originY) + 0.5)
                    if path.contains(center) { mask[row * width + column] = true }
                }
            }
        }
        return mask
    }

    /// A room pixel lies on the gap if another room starts to its left or above it.
    /// This leaves exactly one row of pixels between two rooms.
    private func isRoomBoundary(_ cell: UInt16, column: Int, row: Int) -> Bool {
        func isOtherRoom(_ other: UInt16) -> Bool {
            other >= Self.firstSegmentCell && other != cell
        }
        if column > 0, isOtherRoom(cells[row * width + column - 1]) { return true }
        if row > 0, isOtherRoom(cells[(row - 1) * width + column]) { return true }
        return false
    }

    /// Floor material pattern in map pixels (one pixel is usually 5 cm).
    /// Coordinates are absolute so the pattern stays continuous across room borders.
    private enum FloorPattern {
        case none, tile, woodHorizontal, woodVertical, carpet

        init(material: String?) {
            switch material {
            case "tile": self = .tile
            case "wood", "wood_horizontal": self = .woodHorizontal
            case "wood_vertical": self = .woodVertical
            case "carpet", "carpet_low", "carpet_high": self = .carpet
            default: self = .none
            }
        }

        func marks(x: Int, y: Int) -> Bool {
            switch self {
            case .none: false
            // Grout lines every 30 cm.
            case .tile: x % 6 == 0 || y % 6 == 0
            // Planks 20 cm wide.
            case .woodHorizontal: y % 4 == 0
            case .woodVertical: x % 4 == 0
            // Fine dots suggesting pile.
            case .carpet: x % 2 == 0 && y % 2 == 0
            }
        }
    }

    /// Drawing order of layer types: floor below segments, walls on top.
    private static func layerOrder(_ type: String) -> Int {
        switch type {
        case "floor": 0
        case "segment": 1
        case "wall": 2
        default: -1
        }
    }
}
