// Editable map objects: virtual walls, no-go and no-mop areas, and annotations such as
// thresholds, curtains and ramps. Objects are kept in map pixels and only converted to
// Valetudo coordinates (centimeters) when saving.

import SwiftUI

/// The layer being edited in the map editor.
enum MapEditingLayer: String, CaseIterable, Identifiable {
    case rooms, restrictions, annotations

    var id: Self { self }

    var title: String {
        switch self {
        case .rooms: String(localized: "rooms.title", defaultValue: "Rooms")
        case .restrictions: String(localized: "map.editor.restrictions", defaultValue: "Restrictions")
        case .annotations: String(localized: "map.editor.annotations", defaultValue: "Map Annotations")
        }
    }

    var objectKinds: [MapObjectKind] {
        switch self {
        case .rooms: []
        case .restrictions: [.virtualWall, .noGoArea, .noMopArea]
        case .annotations: [.threshold, .curtain, .ramp]
        }
    }
}

/// One-time request to insert a new object. The ID ensures each request is carried out
/// only once, even if `onChange` reports it several times.
struct MapInsertionRequest: Equatable {
    let id = UUID()
    let kind: MapObjectKind
}

/// Kind of map object. The raw value is the entity type in the Valetudo map.
enum MapObjectKind: String, CaseIterable, Identifiable {
    case virtualWall = "virtual_wall"
    case noGoArea = "no_go_area"
    case noMopArea = "no_mop_area"
    case threshold
    case curtain
    case ramp

    var id: Self { self }

    var isLine: Bool {
        switch self {
        case .virtualWall, .threshold, .curtain: true
        case .noGoArea, .noMopArea, .ramp: false
        }
    }

    var title: String {
        switch self {
        case .virtualWall: String(localized: "map.editor.wall", defaultValue: "Virtual Wall")
        case .noGoArea: String(localized: "map.editor.noGo", defaultValue: "No-Go Area")
        case .noMopArea: String(localized: "map.editor.noMop", defaultValue: "No-Mop Area")
        case .threshold: String(localized: "map.editor.threshold", defaultValue: "Threshold")
        case .curtain: String(localized: "map.editor.curtain", defaultValue: "Curtain")
        case .ramp: String(localized: "map.editor.ramp", defaultValue: "Ramp")
        }
    }

    var systemImage: String {
        switch self {
        case .virtualWall: "line.diagonal"
        case .noGoArea: "nosign"
        case .noMopArea: "drop.degreesign.slash"
        case .threshold: "door.left.hand.open"
        case .curtain: "curtains.open"
        case .ramp: "arrow.up.right"
        }
    }

    /// Zone type in `CombinedVirtualRestrictionsCapability`; only for areas.
    var restrictedZoneType: String? {
        switch self {
        case .noGoArea: "regular"
        case .noMopArea: "mop"
        default: nil
        }
    }
}

/// A map object in map pixels. Lines have two end points, areas are axis-aligned rectangles.
nonisolated struct MapEditableObject: Identifiable, Equatable {
    enum Shape: Equatable {
        case line(MapLine)
        case rect(CGRect)
    }

    let id: UUID
    var kind: MapObjectKind
    var shape: Shape

    init(id: UUID = UUID(), kind: MapObjectKind, shape: Shape) {
        self.id = id
        self.kind = kind
        self.shape = shape
    }

    /// Outline used for drawing and hit testing.
    var points: [CGPoint] {
        switch shape {
        case let .line(line): line.points
        case let .rect(rect): MapCanvas.corners(of: rect)
        }
    }

    func offsetBy(_ delta: CGSize) -> MapEditableObject {
        var copy = self
        switch shape {
        case let .line(line):
            copy.shape = .line(MapLine(
                start: CGPoint(x: line.start.x + delta.width, y: line.start.y + delta.height),
                end: CGPoint(x: line.end.x + delta.width, y: line.end.y + delta.height)
            ))
        case let .rect(rect):
            copy.shape = .rect(rect.offsetBy(dx: delta.width, dy: delta.height))
        }
        return copy
    }
}

/// Unsaved state of a layer's objects. It is only sent to Valetudo on save, because Valetudo
/// accepts restrictions and annotations only as a complete set.
struct MapObjectDraft {
    let layer: MapEditingLayer
    /// State as last loaded or saved; compared against `objects` to detect changes.
    private(set) var original: [MapEditableObject]
    var objects: [MapEditableObject]
    /// Annotations of kinds the editor does not handle; they are saved back unchanged so nothing is lost.
    let preservedAnnotations: [ValetudoMapAnnotation]

    var hasChanges: Bool { objects != original }

    init(layer: MapEditingLayer, map: ValetudoMap, supportedAnnotationTypes: [String]) {
        let pixelSize = map.pixelSize > 0 ? map.pixelSize : 5
        let kinds = Set(layer.objectKinds.map(\.rawValue))
        var objects: [MapEditableObject] = []
        var preserved: [ValetudoMapAnnotation] = []

        for entity in map.entities {
            let points = stride(from: 0, to: entity.points.count - 1, by: 2).map {
                CGPoint(x: entity.points[$0] / pixelSize, y: entity.points[$0 + 1] / pixelSize)
            }
            if kinds.contains(entity.type), let kind = MapObjectKind(rawValue: entity.type) {
                if kind.isLine, points.count >= 2 {
                    objects.append(MapEditableObject(kind: kind, shape: .line(MapLine(start: points[0], end: points[1]))))
                } else if !kind.isLine, points.count >= 3 {
                    objects.append(MapEditableObject(kind: kind, shape: .rect(Self.boundingRect(of: points))))
                }
            } else if layer == .annotations, supportedAnnotationTypes.contains(entity.type) {
                preserved.append(ValetudoMapAnnotation(
                    type: entity.type,
                    points: stride(from: 0, to: entity.points.count - 1, by: 2).map {
                        MapCoordinate(x: entity.points[$0], y: entity.points[$0 + 1])
                    }
                ))
            }
        }

        self.layer = layer
        self.original = objects
        self.objects = objects
        self.preservedAnnotations = preserved
    }

    /// Whether the map contains the same objects in content, regardless of their IDs.
    func matchesContent(of other: MapObjectDraft) -> Bool {
        original.map(\.kind) == other.original.map(\.kind)
            && original.map(\.shape) == other.original.map(\.shape)
            && preservedAnnotations == other.preservedAnnotations
    }

    /// Adopts the saved objects as the new baseline. Coordinates are rounded to whole
    /// centimeters so they match the map Valetudo delivers afterwards.
    mutating func commit(pixelSize: Double) {
        func snapped(_ point: CGPoint) -> CGPoint {
            let coordinate = Self.coordinate(point, pixelSize: pixelSize)
            return CGPoint(x: coordinate.x / pixelSize, y: coordinate.y / pixelSize)
        }
        objects = objects.map { object in
            var copy = object
            switch object.shape {
            case let .line(line):
                copy.shape = .line(MapLine(start: snapped(line.start), end: snapped(line.end)))
            case let .rect(rect):
                let origin = snapped(CGPoint(x: rect.minX, y: rect.minY))
                let corner = snapped(CGPoint(x: rect.maxX, y: rect.maxY))
                copy.shape = .rect(CGRect(x: origin.x, y: origin.y, width: corner.x - origin.x, height: corner.y - origin.y))
            }
            return copy
        }
        original = objects
    }

    /// Walls and zones of this draft in centimeters, ready for `setVirtualRestrictions`.
    func virtualRestrictions(pixelSize: Double) -> ValetudoVirtualRestrictions {
        var walls: [ValetudoVirtualWall] = []
        var zones: [ValetudoRestrictedZone] = []
        for object in objects {
            switch object.shape {
            case let .line(line) where object.kind == .virtualWall:
                walls.append(ValetudoVirtualWall(points: ValetudoLinePoints(
                    pA: Self.coordinate(line.start, pixelSize: pixelSize),
                    pB: Self.coordinate(line.end, pixelSize: pixelSize)
                )))
            case let .rect(rect):
                guard let type = object.kind.restrictedZoneType else { continue }
                let corners = MapCanvas.corners(of: rect).map { Self.coordinate($0, pixelSize: pixelSize) }
                zones.append(ValetudoRestrictedZone(
                    points: CleaningZonePoints(pA: corners[0], pB: corners[1], pC: corners[2], pD: corners[3]),
                    type: type
                ))
            default:
                continue
            }
        }
        return ValetudoVirtualRestrictions(virtualWalls: walls, restrictedZones: zones)
    }

    /// Edited annotations plus the preserved ones, in centimeters.
    func annotations(pixelSize: Double) -> [ValetudoMapAnnotation] {
        objects.map { object in
            ValetudoMapAnnotation(
                type: object.kind.rawValue,
                points: object.points.map { Self.coordinate($0, pixelSize: pixelSize) }
            )
        } + preservedAnnotations
    }

    /// Converts map pixels to whole centimeters.
    private static func coordinate(_ point: CGPoint, pixelSize: Double) -> MapCoordinate {
        MapCoordinate(x: (point.x * pixelSize).rounded(), y: (point.y * pixelSize).rounded())
    }

    private static func boundingRect(of points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        return CGRect(x: minX, y: minY, width: (xs.max() ?? minX) - minX, height: (ys.max() ?? minY) - minY)
    }
}
