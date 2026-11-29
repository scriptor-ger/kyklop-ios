// Draws the map into a SwiftUI canvas. Drawing only, no gestures.

import SwiftUI

/// Line with two end points in map pixels, e.g. the dividing line when splitting a room.
nonisolated struct MapLine: Equatable {
    var start: CGPoint
    var end: CGPoint

    var points: [CGPoint] { [start, end] }
}

/// Renders a `MapScene` through a `MapCamera`. The camera is animatable so fitting and
/// snapping run smoothly.
nonisolated struct MapCanvas: View, Animatable {
    var scene: MapScene
    var image: CGImage?
    var camera: MapCamera
    var palette: MapPalette
    var selectedSegmentIDs: Set<String>
    var hiddenSegmentIDs: Set<String>
    var enlargesRobot: Bool
    var showsRoomSymbols: Bool
    var showsRoomNames: Bool
    /// Shows the cleaning path and obstacles.
    var showsActivity = true
    /// Draft of a cleaning zone in map pixels, with handles at the corners.
    var zone: CGRect?
    /// Draft of a target point in map pixels.
    var target: CGPoint?
    /// Draft of a dividing line in map pixels, with handles at the ends.
    var splitLine: MapLine?
    /// Editable restrictions or annotations; when drawing, they replace entities of the same kind.
    var editableObjects: [MapEditableObject] = []
    /// Map entity types that are replaced by `editableObjects`.
    var editedObjectTypes: Set<String> = []
    var selectedObjectID: UUID?

    var animatableData: MapCamera.AnimatableData {
        get { camera.animatableData }
        set { camera.animatableData = newValue }
    }

    /// Handle radius in screen points.
    static let handleRadius: CGFloat = 9

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            var map = context
            map.concatenate(camera.transform(in: size))
            // Line widths are specified in screen points and converted to map pixels.
            let unit = 1 / max(camera.scale, 0.0001)

            drawLayers(in: &map)
            if showsActivity { drawPaths(in: &map, unit: unit) }
            drawAreas(in: &map, unit: unit)
            drawLines(in: &map, unit: unit)
            drawEditableObjects(in: &map, unit: unit)
            drawCharger(in: &map, unit: unit)
            drawMarkers(in: &map, unit: unit)
            if showsActivity { drawObstacles(in: &map, unit: unit) }
            drawDrafts(in: &map, unit: unit)
            drawLabels(in: &map, unit: unit)
            // The robot is drawn on top of everything else.
            drawRobot(in: &map)
        }
    }

    /// Corners clockwise from the top left; the index is used by handle gestures.
    static func corners(of rect: CGRect) -> [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
    }

    // MARK: - Layers

    private func drawLayers(in context: inout GraphicsContext) {
        guard let image else { return }
        let rect = scene.bounds
        context.withCGContext { cgContext in
            cgContext.saveGState()
            cgContext.interpolationQuality = .none
            // CGContext draws images with the y-axis pointing up; the canvas points down.
            cgContext.translateBy(x: rect.minX, y: rect.maxY)
            cgContext.scaleBy(x: 1, y: -1)
            cgContext.draw(image, in: CGRect(origin: .zero, size: rect.size))
            cgContext.restoreGState()
        }
    }

    private func drawPaths(in context: inout GraphicsContext, unit: CGFloat) {
        for points in scene.paths {
            context.stroke(
                polyline(points),
                with: .color(palette.path.color),
                style: StrokeStyle(lineWidth: 1.2 * unit, lineCap: .round, lineJoin: .round)
            )
        }
        for points in scene.predictedPaths {
            context.stroke(
                polyline(points),
                with: .color(palette.accent.color.opacity(0.8)),
                style: StrokeStyle(lineWidth: 1.5 * unit, lineCap: .round, lineJoin: .round, dash: [5 * unit, 4 * unit])
            )
        }
    }

    private func drawAreas(in context: inout GraphicsContext, unit: CGFloat) {
        for area in scene.areas where !editedObjectTypes.contains(area.type) {
            drawArea(type: area.type, points: area.points, in: &context, unit: unit)
        }
    }

    /// Restrictions are red and hatched, active zones use the accent color, everything else is neutral gray.
    private func drawArea(type: String, points: [CGPoint], in context: inout GraphicsContext, unit: CGFloat) {
        let path = polyline(points, closed: true)
        let red = palette.red.color, gray = palette.gray.color, accent = palette.accent.color
        switch type {
        case "no_go_area":
            context.fill(path, with: .color(red.opacity(0.06)))
            hatch(path, color: red.opacity(0.35), spacing: 7 * unit, ascending: true, lineWidth: 1 * unit, in: &context)
            context.stroke(path, with: .color(red.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5 * unit, lineJoin: .round))
        case "no_mop_area":
            context.fill(path, with: .color(red.opacity(0.04)))
            hatch(path, color: red.opacity(0.25), spacing: 10 * unit, ascending: false, lineWidth: 1 * unit, in: &context)
            context.stroke(
                path,
                with: .color(red.opacity(0.6)),
                style: StrokeStyle(lineWidth: 1.5 * unit, lineJoin: .round, dash: [4 * unit, 3 * unit])
            )
        case "active_zone":
            context.fill(path, with: .color(accent.opacity(0.15)))
            context.stroke(path, with: .color(accent.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5 * unit, lineJoin: .round))
        case "carpet":
            // Carpets are already rasterized opaquely into the map image.
            break
        default:
            context.fill(path, with: .color(gray.opacity(0.08)))
            context.stroke(
                path,
                with: .color(gray.opacity(0.6)),
                style: StrokeStyle(lineWidth: 1.5 * unit, lineJoin: .round, dash: [4 * unit, 3 * unit])
            )
        }
    }

    /// Hatches an area with diagonal lines. The lines are aligned to absolute map coordinates
    /// so the pattern does not jump when an area is moved.
    private func hatch(
        _ path: Path, color: Color, spacing: CGFloat, ascending: Bool, lineWidth: CGFloat,
        in context: inout GraphicsContext
    ) {
        let rect = path.boundingRect
        guard !rect.isEmpty, spacing > 0 else { return }
        // Limits the number of lines at high zoom.
        let step = max(spacing, (rect.width + rect.height) / 400)
        var lines = Path()
        var x = (floor((rect.minX - rect.height) / step)) * step
        while x <= rect.maxX {
            if ascending {
                lines.move(to: CGPoint(x: x, y: rect.maxY))
                lines.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            } else {
                lines.move(to: CGPoint(x: x, y: rect.minY))
                lines.addLine(to: CGPoint(x: x + rect.height, y: rect.maxY))
            }
            x += step
        }
        var layer = context
        layer.clip(to: path)
        layer.stroke(lines, with: .color(color), lineWidth: lineWidth)
    }

    private func drawLines(in context: inout GraphicsContext, unit: CGFloat) {
        for line in scene.lines where !editedObjectTypes.contains(line.type) {
            drawLine(type: line.type, points: line.points, in: &context, unit: unit)
        }
    }

    private func drawLine(type: String, points: [CGPoint], in context: inout GraphicsContext, unit: CGFloat) {
        let style: StrokeStyle
        let color: Color
        switch type {
        case "virtual_wall":
            color = palette.red.color.opacity(0.8)
            style = StrokeStyle(lineWidth: 4 * unit, lineCap: .round)
        case "threshold":
            color = palette.gray.color.opacity(0.8)
            style = StrokeStyle(lineWidth: 4 * unit, lineCap: .round)
        default:
            color = palette.gray.color.opacity(0.8)
            style = StrokeStyle(lineWidth: 3 * unit, lineCap: .round, dash: [4 * unit, 4 * unit])
        }
        context.stroke(polyline(points), with: .color(color), style: style)
    }

    /// Draws the editable objects in the map style; the selected one gets handles.
    private func drawEditableObjects(in context: inout GraphicsContext, unit: CGFloat) {
        for object in editableObjects {
            switch object.shape {
            case .line:
                drawLine(type: object.kind.rawValue, points: object.points, in: &context, unit: unit)
            case .rect:
                drawArea(type: object.kind.rawValue, points: object.points, in: &context, unit: unit)
            }
        }
        guard let selected = editableObjects.first(where: { $0.id == selectedObjectID }) else { return }
        if case .rect = selected.shape {
            context.stroke(
                polyline(selected.points, closed: true),
                with: .color(palette.accent.color.opacity(0.9)),
                style: StrokeStyle(lineWidth: 2 * unit, lineJoin: .round, dash: [4 * unit, 3 * unit])
            )
        }
        drawHandles(selected.points, in: &context, unit: unit)
    }

    private func drawMarkers(in context: inout GraphicsContext, unit: CGFloat) {
        for marker in scene.markers {
            let radius = (marker.type == "go_to_target" ? 8 : 6) * unit
            let circle = Path(ellipseIn: CGRect(
                x: marker.position.x - radius, y: marker.position.y - radius,
                width: radius * 2, height: radius * 2
            ))
            let color = marker.type == "go_to_target" ? Color.green : palette.gray.color
            context.fill(circle, with: .color(color))
            context.stroke(circle, with: .color(.white), lineWidth: 2 * unit)
        }
    }

    /// Radius of an obstacle marker in screen points; also the basis for its hit area.
    static let obstacleRadius: CGFloat = 11

    /// From this on-screen size of one meter in points, obstacles appear as badges.
    private static let obstacleBadgeMeterSize: CGFloat = 80

    /// Obstacles keep a constant screen size and stay upright. Zoomed out they are small orange dots;
    /// zoomed in they become an orange badge, with a camera symbol if a photo exists.
    private func drawObstacles(in context: inout GraphicsContext, unit: CGFloat) {
        let showsBadges = camera.scale * 100 / scene.pixelSize >= Self.obstacleBadgeMeterSize
        for obstacle in scene.obstacles {
            var layer = context
            layer.translateBy(x: obstacle.position.x, y: obstacle.position.y)
            layer.rotate(by: .radians(-camera.rotation))
            layer.scaleBy(x: unit, y: unit)

            guard showsBadges else {
                let radius: CGFloat = 4
                let dot = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
                layer.fill(dot, with: .color(palette.orange.color))
                layer.stroke(dot, with: .color(.white), lineWidth: 1.5)
                continue
            }

            let radius = Self.obstacleRadius
            let circle = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            layer.fill(circle, with: .color(palette.orange.color))
            layer.stroke(circle, with: .color(.white), lineWidth: 2)

            let symbol = layer.resolve(
                Text(Image(systemName: obstacle.imageID == nil ? "exclamationmark" : "camera.fill"))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
            )
            layer.draw(symbol, at: .zero)
        }
    }

    /// Actual robot radius in map pixels (21 cm).
    private var actualRobotRadius: CGFloat {
        21 / scene.pixelSize
    }

    /// Displayed robot radius; the large robot symbol option doubles it.
    private var robotRadius: CGFloat {
        actualRobotRadius * (enlargesRobot ? 2 : 1)
    }

    /// The charger is an upright rounded square with a fixed map size, slightly larger than
    /// the robot at actual size. The large robot symbol option does not change it.
    private func drawCharger(in context: inout GraphicsContext, unit: CGFloat) {
        guard let charger = scene.charger else { return }
        var layer = context
        layer.translateBy(x: charger.position.x, y: charger.position.y)
        layer.rotate(by: .radians(-camera.rotation))

        // With its blue and white rings, the robot extends to 1.21 times its radius.
        let halfSide = actualRobotRadius * 1.3
        let square = Path(
            roundedRect: CGRect(x: -halfSide, y: -halfSide, width: halfSide * 2, height: halfSide * 2),
            cornerRadius: halfSide * 0.35,
            style: .continuous
        )
        var shadowed = layer
        shadowed.addFilter(.shadow(color: .black.opacity(0.18), radius: 2 * unit, y: unit))
        shadowed.fill(square, with: .color(palette.badge.color))
        // Thin outline so the charger stays visible on a dark background.
        layer.stroke(square, with: .color(palette.gray.color.opacity(0.5)), lineWidth: 0.5 * unit)

        // The symbol is set in screen points and grows with the charger.
        layer.scaleBy(x: unit, y: unit)
        let bolt = layer.resolve(
            Text(Image(systemName: "bolt.fill"))
                .font(.system(size: halfSide * camera.scale, weight: .semibold))
                .foregroundStyle(.white)
        )
        layer.draw(bolt, at: .zero)
    }

    private func drawRobot(in context: inout GraphicsContext) {
        guard let robot = scene.robot else { return }
        let radius = robotRadius
        var layer = context
        layer.translateBy(x: robot.position.x, y: robot.position.y)
        layer.rotate(by: .degrees(robot.angle))

        let body = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        var shadowed = layer
        shadowed.addFilter(.shadow(color: .black.opacity(0.2), radius: 2, y: 1))
        shadowed.fill(body, with: .color(.white))
        // A white border of the same width surrounds the blue ring.
        let ringWidth = radius * 0.14
        let outerRadius = radius + ringWidth
        let outline = Path(ellipseIn: CGRect(x: -outerRadius, y: -outerRadius, width: outerRadius * 2, height: outerRadius * 2))
        layer.stroke(outline, with: .color(.white), lineWidth: ringWidth)
        layer.stroke(body, with: .color(palette.accent.color), lineWidth: ringWidth)

        // Robot heading: an arc at the front (negative y direction).
        var heading = Path()
        heading.addArc(center: .zero, radius: radius * 0.62, startAngle: .degrees(-150), endAngle: .degrees(-30), clockwise: false)
        layer.stroke(heading, with: .color(palette.accent.color), style: StrokeStyle(lineWidth: radius * 0.14, lineCap: .round))

        let sensor = Path(ellipseIn: CGRect(x: -radius * 0.2, y: -radius * 0.05, width: radius * 0.4, height: radius * 0.4))
        layer.stroke(sensor, with: .color(palette.accent.color), lineWidth: radius * 0.12)
    }

    /// Room labels with symbol and/or name, kept upright and at constant screen size.
    /// Unselected rooms are dimmed while a selection exists.
    private func drawLabels(in context: inout GraphicsContext, unit: CGFloat) {
        let hasSelection = !selectedSegmentIDs.isEmpty
        for segment in scene.segments {
            let isHidden = hiddenSegmentIDs.contains(segment.id)
            guard isHidden || showsRoomSymbols || (showsRoomNames && segment.name != nil) else { continue }
            var layer = context
            layer.translateBy(x: segment.centroid.x, y: segment.centroid.y)
            layer.rotate(by: .radians(-camera.rotation))
            layer.scaleBy(x: unit, y: unit)
            let isDimmed = isHidden || (hasSelection && !selectedSegmentIDs.contains(segment.id))
            layer.opacity = isDimmed ? 0.55 : 1

            let symbol = (isHidden || showsRoomSymbols) ? layer.resolve(
                Text(Image(systemName: isHidden ? "eye.slash" : segment.symbolName))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            ) : nil
            let symbolSize = symbol?.measure(in: CGSize(width: 100, height: 100)) ?? .zero

            let nameText = !isHidden && showsRoomNames ? segment.name.map {
                layer.resolve(Text($0).font(.caption2.weight(.semibold)).foregroundStyle(.white))
            } : nil
            let nameSize = nameText?.measure(in: CGSize(width: 140, height: 40)) ?? .zero

            let padding: CGFloat = 6
            let spacing: CGFloat = symbol != nil && nameText != nil ? 2 : 0
            let boxWidth = max(symbolSize.width, nameSize.width) + padding * 2
            let boxHeight = symbolSize.height + spacing + nameSize.height + padding * 2
            let box = CGRect(x: -boxWidth / 2, y: -boxHeight / 2, width: boxWidth, height: boxHeight)
            layer.fill(Path(roundedRect: box, cornerRadius: 9), with: .color(.black.opacity(0.58)))

            var contentY = box.minY + padding
            if let symbol {
                let symbolCenterY = contentY + symbolSize.height / 2
                layer.draw(symbol, at: CGPoint(x: 0, y: symbolCenterY))
                contentY += symbolSize.height + spacing
            }
            if let nameText {
                let nameCenterY = contentY + nameSize.height / 2
                layer.draw(nameText, at: CGPoint(x: 0, y: nameCenterY))
            }
        }
    }

    // MARK: - Drafts

    private func drawDrafts(in context: inout GraphicsContext, unit: CGFloat) {
        if let zone {
            let path = Path(zone)
            context.fill(path, with: .color(palette.accent.color.opacity(0.18)))
            context.stroke(
                path,
                with: .color(palette.accent.color.opacity(0.9)),
                style: StrokeStyle(lineWidth: 2 * unit, lineJoin: .round, dash: [4 * unit, 3 * unit])
            )
            drawHandles(Self.corners(of: zone), in: &context, unit: unit)
        }

        if let splitLine {
            context.stroke(
                polyline(splitLine.points),
                with: .color(.white),
                style: StrokeStyle(lineWidth: 5 * unit, lineCap: .round)
            )
            context.stroke(
                polyline(splitLine.points),
                with: .color(palette.accent.color),
                style: StrokeStyle(lineWidth: 2 * unit, lineCap: .round, dash: [4 * unit, 3 * unit])
            )
            drawHandles(splitLine.points, in: &context, unit: unit)
        }

        if let target {
            let radius = 9 * unit
            let marker = Path(ellipseIn: CGRect(x: target.x - radius, y: target.y - radius, width: radius * 2, height: radius * 2))
            context.fill(marker, with: .color(.green))
            context.stroke(marker, with: .color(.white), lineWidth: 2.5 * unit)
        }
    }

    private func drawHandles(_ points: [CGPoint], in context: inout GraphicsContext, unit: CGFloat) {
        let radius = Self.handleRadius * unit
        for point in points {
            let handle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            context.fill(handle, with: .color(.white))
            context.stroke(handle, with: .color(palette.accent.color), lineWidth: 3 * unit)
        }
    }

    private func polyline(_ points: [CGPoint], closed: Bool = false) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        if closed { path.closeSubpath() }
        return path
    }
}
