// Interactive map: dragging, pinch zoom, double-tap zoom, tap selection, and handles for
// zone, target, split line and editable objects. Rotation comes from the map settings.

import SwiftUI

/// Selection kind for cleaning. Kept in the connection state.
enum MapSelectionMode: String, CaseIterable, Identifiable {
    case rooms, zone, point

    var id: Self { self }

    var title: String {
        switch self {
        case .rooms: String(localized: "rooms.title", defaultValue: "Rooms")
        case .zone: String(localized: "cleaning.zones", defaultValue: "Zones")
        case .point: String(localized: "cleaning.target", defaultValue: "Target")
        }
    }
}

/// Builds the scene and the rasterized image from the map and passes both to the interactive map,
/// so the scene is only recomputed on map updates, not on every gesture.
struct MapSceneView: View {
    let map: ValetudoMap
    var selectedSegmentIDs: Set<String> = []
    var hiddenSegmentIDs: Set<String> = []
    /// Manually chosen room symbols keyed by segment ID.
    var segmentSymbols: [String: String] = [:]
    var mode: MapSelectionMode = .rooms
    var zone: Binding<CGRect?> = .constant(nil)
    var target: Binding<CGPoint?> = .constant(nil)
    var splitLine: Binding<MapLine?> = .constant(nil)
    /// Editable objects; `nil` while no restrictions or annotations are being edited.
    var objects: Binding<[MapEditableObject]>? = nil
    var editedObjectTypes: Set<String> = []
    var selectedObjectID: Binding<UUID?> = .constant(nil)
    /// Requests a new object in the center of the viewport.
    var insertionRequest: MapInsertionRequest? = nil
    var onSegmentTapped: (String) -> Void = { _ in }
    /// Makes obstacles tappable; `nil` keeps them display-only.
    var onObstacleTapped: ((MapScene.Obstacle) -> Void)? = nil
    /// Shows the cleaning path and obstacles; hidden in editing mode.
    var showsActivity = true
    /// Viewport insets that stay free when fitting, e.g. under an overlaid panel.
    var fitInsets = EdgeInsets()
    /// Cleaning passes; `nil` hides the selection, as does a maximum below 2.
    var iterations: Binding<Int>? = nil
    var maxIterations = 1

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("mapEnlargesRobot") private var enlargesRobot = false
    /// Rooms show either symbols or names.
    @AppStorage("mapShowsRoomSymbols") private var showsRoomSymbols = true
    @State private var scene: MapScene?
    @State private var image: CGImage?

    // The fields of both keys are only read through the synthesized Equatable comparison.
    /// Re-rasterization of the image when the scene, color scheme or room states change.
    private struct ImageKey: Equatable {
        // periphery:ignore
        let sceneKey: String
        // periphery:ignore
        let colorScheme: ColorScheme
        // periphery:ignore
        let selectedSegmentIDs: Set<String>
        // periphery:ignore
        let hiddenSegmentIDs: Set<String>
    }

    /// Rebuild of the scene on map updates or changed room symbols.
    private struct SceneKey: Equatable {
        // periphery:ignore
        let renderKey: String
        // periphery:ignore
        let segmentSymbols: [String: String]
    }

    private var sceneKey: SceneKey {
        SceneKey(renderKey: MapScene.renderKey(for: map), segmentSymbols: segmentSymbols)
    }

    private var imageKey: ImageKey? {
        scene.map {
            ImageKey(sceneKey: $0.key, colorScheme: colorScheme, selectedSegmentIDs: selectedSegmentIDs, hiddenSegmentIDs: hiddenSegmentIDs)
        }
    }

    var body: some View {
        Group {
            if let scene {
                InteractiveMapView(
                    scene: scene,
                    image: image,
                    palette: MapPalette.palette(for: colorScheme),
                    selectedSegmentIDs: selectedSegmentIDs,
                    hiddenSegmentIDs: hiddenSegmentIDs,
                    enlargesRobot: enlargesRobot,
                    showsRoomSymbols: showsRoomSymbols,
                    showsRoomNames: !showsRoomSymbols,
                    mode: mode,
                    zone: zone,
                    target: target,
                    splitLine: splitLine,
                    objects: objects,
                    editedObjectTypes: editedObjectTypes,
                    selectedObjectID: selectedObjectID,
                    insertionRequest: insertionRequest,
                    onSegmentTapped: onSegmentTapped,
                    onObstacleTapped: onObstacleTapped,
                    showsActivity: showsActivity,
                    fitInsets: fitInsets,
                    iterations: iterations,
                    maxIterations: maxIterations
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: sceneKey) {
            scene = MapScene.build(from: map, segmentSymbols: segmentSymbols)
        }
        .task(id: imageKey) {
            guard let scene else { return }
            image = scene.makeImage(
                palette: MapPalette.palette(for: colorScheme),
                selectedSegmentIDs: selectedSegmentIDs,
                hiddenSegmentIDs: hiddenSegmentIDs
            )
        }
    }
}

/// Shows a prepared `MapScene` and handles camera gestures, selection and editing.
struct InteractiveMapView: View {
    let scene: MapScene
    let image: CGImage?
    let palette: MapPalette
    let selectedSegmentIDs: Set<String>
    let hiddenSegmentIDs: Set<String>
    let enlargesRobot: Bool
    let showsRoomSymbols: Bool
    let showsRoomNames: Bool
    let mode: MapSelectionMode
    @Binding var zone: CGRect?
    @Binding var target: CGPoint?
    @Binding var splitLine: MapLine?
    let objects: Binding<[MapEditableObject]>?
    let editedObjectTypes: Set<String>
    @Binding var selectedObjectID: UUID?
    let insertionRequest: MapInsertionRequest?
    let onSegmentTapped: (String) -> Void
    let onObstacleTapped: ((MapScene.Obstacle) -> Void)?
    let showsActivity: Bool
    let fitInsets: EdgeInsets
    var iterations: Binding<Int>? = nil
    var maxIterations = 1

    /// Clockwise map rotation in degrees; chosen under Options › Map Display.
    @RobotStoredInt(.mapRotation) private var rotationDegrees = 0
    @State private var camera = MapCamera()
    @State private var viewportSize: CGSize = .zero
    /// Safe area of the map frame; the map itself extends beyond it.
    @State private var safeAreaInsets = EdgeInsets()
    @State private var hasFitted = false
    /// Until then, panel and safe area measurements are still arriving; the map is refitted without
    /// animation so it does not slide into place when opened.
    @State private var isInitialLayoutDone = false
    /// Height of the controls at the bottom of the map, e.g. the pass selection.
    @State private var controlRowHeight: CGFloat = 0
    /// Set once the camera was moved by the user; the map then no longer refits automatically.
    @State private var isUserAdjusted = false
    @State private var gestureStart: MapCamera?
    @State private var gesture = GestureState()
    /// Reset by SwiftUI even for cancelled gestures that never call `onEnded`.
    @SwiftUI.GestureState private var isPanZoomActive = false
    /// Ongoing edit of a draft; while active, the drag gesture does not move the map.
    @State private var editDrag: EditDrag?
    @State private var isDragDecided = false
    /// Last handled insertion request, so none is inserted twice.
    @State private var handledInsertionID: UUID?

    /// What a drag is currently editing, with the state at its start.
    private enum EditDrag {
        case moveZone(start: CGRect)
        case resizeZone(start: CGRect, corner: Int)
        case moveTarget(start: CGPoint)
        case moveSplitLine(start: MapLine)
        case moveSplitHandle(start: MapLine, isEnd: Bool)
        case moveObject(id: UUID, start: MapEditableObject)
        case resizeObject(id: UUID, start: CGRect, corner: Int)
        case moveObjectHandle(id: UUID, start: MapLine, isEnd: Bool)
    }

    private var editableObjects: [MapEditableObject] { objects?.wrappedValue ?? [] }

    /// Minimum edge length of a zone in map pixels.
    private static let minimumZoneSide: CGFloat = 4
    /// Hit radius for handles and markers in screen points.
    private static let hitRadius: CGFloat = 24
    private static let maximumScale: CGFloat = 60
    /// Distance of the controls from the edge of the map.
    private static let controlPadding: CGFloat = 12
    /// Height over which the blur at the bars fades out beyond the safe area.
    private static let edgeFadeHeight: CGFloat = 24
    /// How much the map gives when dragged beyond its bounds, as in UIScrollView.
    private static let rubberBandCoefficient: CGFloat = 0.55
    /// Damping when zooming out below the fitted size; smaller means stiffer.
    private static let rubberBandScaleExponent: CGFloat = 0.3

    /// Accumulated values of the simultaneous drag and pinch gestures.
    private struct GestureState {
        enum Kind: Hashable { case drag, magnify }

        var active: Set<Kind> = []
        var anchor: CGPoint?
        var translation: CGSize = .zero
        var committedTranslation: CGSize = .zero
        var magnification: CGFloat = 1
        var committedMagnification: CGFloat = 1

        var totalTranslation: CGSize {
            CGSize(width: committedTranslation.width + translation.width, height: committedTranslation.height + translation.height)
        }
        /// Clamped so several pinches within one gesture cannot multiply without limit.
        var totalMagnification: CGFloat { min(max(committedMagnification * magnification, 0.05), 20) }
    }

    var body: some View {
        // The map continues beneath the navigation bar, tab bar and panels; it is only fitted
        // into the safe area. The controls stay within the safe area.
        Color.clear
            .onGeometryChange(for: EdgeInsets.self) { proxy in
                proxy.safeAreaInsets
            } action: { insets in
                safeAreaInsets = insets
            }
            .overlay {
                mapLayer
                    .ignoresSafeArea(.container)
            }
            // The controls sit at the bottom of the map, above the panel in portrait.
            // The zoom button is always on the left, also without pass selection and in the map editor.
            .overlay(alignment: .bottomLeading) {
                fitButton
                    .padding(Self.controlPadding)
                    .padding(.bottom, fitInsets.bottom)
            }
            .overlay(alignment: .bottomTrailing) {
                if let iterations {
                    Group {
                        if maxIterations >= 2 {
                            CleaningIterationsMenu(selection: iterations, maximum: maxIterations)
                        } else {
                            // Keeps the height even without a selection so the map does not jump when switching modes.
                            CleaningIterationsMenu(selection: .constant(1), maximum: 1)
                                .hidden()
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        controlRowHeight = height
                    }
                    .padding(Self.controlPadding)
                    .padding(.bottom, fitInsets.bottom)
                    // In landscape, a panel lies over the right side of the map.
                    .padding(.trailing, fitInsets.trailing)
                }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(400))
                isInitialLayoutDone = true
            }
    }

    private var mapLayer: some View {
        MapCanvas(
            scene: scene,
            image: image,
            camera: camera,
            palette: palette,
            selectedSegmentIDs: selectedSegmentIDs,
            hiddenSegmentIDs: hiddenSegmentIDs,
            enlargesRobot: enlargesRobot,
            showsRoomSymbols: showsRoomSymbols,
            showsRoomNames: showsRoomNames,
            showsActivity: showsActivity,
            zone: mode == .zone ? zone : nil,
            target: mode == .point ? target : nil,
            splitLine: splitLine,
            editableObjects: editableObjects,
            editedObjectTypes: objects == nil ? [] : editedObjectTypes,
            selectedObjectID: selectedObjectID
        )
        .overlay {
            edgeFades
        }
        .contentShape(Rectangle())
        .gesture(panZoomGesture)
        .gesture(tapGestures)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            viewportSize = size
            fitIfNeeded(animated: hasFitted && isInitialLayoutDone)
        }
        .onChange(of: scene.bounds) { _, _ in
            fitIfNeeded(animated: isInitialLayoutDone)
        }
        .onChange(of: effectiveFitInsets) { _, _ in
            fitIfNeeded(animated: hasFitted && isInitialLayoutDone)
        }
        .onChange(of: rotationDegrees) { _, _ in
            applyRotationSetting()
        }
        .onChange(of: isPanZoomActive) { _, isActive in
            if !isActive { finishInterruptedGesture() }
        }
        .sensoryFeedback(.selection, trigger: selectedObjectID) { _, newValue in
            newValue != nil
        }
        .onChange(of: insertionRequest) { _, request in
            guard let request, request.id != handledInsertionID else { return }
            handledInsertionID = request.id
            insertObject(of: request.kind)
        }
        .accessibilityChildren {
            if objects != nil {
                ForEach(editableObjects) { object in
                    Button(object.kind.title) {
                        selectedObjectID = object.id
                    }
                    .accessibilityAddTraits(selectedObjectID == object.id ? .isSelected : [])
                }
            } else {
                if let onObstacleTapped, showsActivity {
                    ForEach(scene.obstacles) { obstacle in
                        Button(obstacle.label ?? String(localized: "map.obstacle.title", defaultValue: "Obstacle")) {
                            onObstacleTapped(obstacle)
                        }
                    }
                }
                ForEach(scene.segments) { segment in
                    Button(segment.name ?? String(localized: "rooms.unnamed", defaultValue: "Room \(segment.id)")) {
                        onSegmentTapped(segment.id)
                    }
                    .accessibilityAddTraits(selectedSegmentIDs.contains(segment.id) ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Overlays

    /// Semi-transparent layers under the top and bottom bars: the map stays visible there but
    /// recedes behind titles and controls.
    private var edgeFades: some View {
        VStack(spacing: 0) {
            edgeBlur(covering: safeAreaInsets.top, fadesDownward: true)
            Spacer(minLength: 0)
            edgeBlur(covering: safeAreaInsets.bottom, fadesDownward: false)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Like the system edge effect: blur that is full under the bars and fades out toward the map.
    private func edgeBlur(covering height: CGFloat, fadesDownward: Bool) -> some View {
        Rectangle()
            .fill(.regularMaterial)
            .mask {
                VStack(spacing: 0) {
                    if !fadesDownward {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.edgeFadeHeight)
                    }
                    Color.black
                        .frame(height: height)
                    if fadesDownward {
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.edgeFadeHeight)
                    }
                }
            }
            .frame(height: height + Self.edgeFadeHeight)
    }

    private var fitButton: some View {
        // Only when zoomed in; otherwise the map springs back to the fitted position anyway.
        let showsFit = isUserAdjusted && camera.scale > fittedCamera.scale * 1.02

        return ZStack {
            if showsFit {
                Button {
                    fit()
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .accessibilityLabel(String(localized: "map.fit", defaultValue: "Show whole map"))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy, value: showsFit)
    }

    // MARK: - Gestures

    private var panZoomGesture: some Gesture {
        let drag = DragGesture(minimumDistance: 1, coordinateSpace: .local)
            .onChanged { value in
                guard value.translation.width.isFinite, value.translation.height.isFinite else { return }
                // On the first event, decide whether a draft was hit or the map is being moved.
                if !isDragDecided {
                    isDragDecided = true
                    editDrag = editDragTarget(at: value.startLocation)
                }
                if let editDrag {
                    applyEditDrag(editDrag, translation: value.translation)
                    return
                }
                beginGestureIfNeeded(kind: .drag)
                gesture.translation = value.translation
                applyGesture()
            }
            .onEnded { _ in
                isDragDecided = false
                if editDrag != nil {
                    editDrag = nil
                    return
                }
                gesture.committedTranslation = gesture.totalTranslation
                gesture.translation = .zero
                endGesture(kind: .drag)
            }

        let magnify = MagnifyGesture(minimumScaleDelta: 0.005)
            .onChanged { value in
                beginGestureIfNeeded(kind: .magnify, anchor: value.startAnchor)
                // With fingers very close together, the gesture occasionally yields NaN or extreme values.
                guard value.magnification.isFinite, value.magnification > 0 else { return }
                gesture.magnification = min(max(value.magnification, 0.05), 20)
                applyGesture()
            }
            .onEnded { _ in
                gesture.committedMagnification = gesture.totalMagnification
                gesture.magnification = 1
                endGesture(kind: .magnify)
            }

        return drag.simultaneously(with: magnify)
            .updating($isPanZoomActive) { _, isActive, _ in
                isActive = true
            }
    }

    private var tapGestures: some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                zoom(by: 2, at: value.location)
            }
            .exclusively(before: SpatialTapGesture()
                .onEnded { value in
                    handleTap(at: value.location)
                }
            )
    }

    /// Records the camera at gesture start and the anchor point the zoom pivots around.
    private func beginGestureIfNeeded(kind: GestureState.Kind, anchor: UnitPoint? = nil) {
        if gestureStart == nil {
            gestureStart = camera
            gesture = GestureState()
        }
        gesture.active.insert(kind)
        if gesture.anchor == nil, let anchor {
            gesture.anchor = CGPoint(x: anchor.x * viewportSize.width, y: anchor.y * viewportSize.height)
        }
    }

    /// Computes the camera from the state at gesture start and all current gesture values.
    /// The map point under the anchor stays fixed; the zoom pivots around it.
    private func applyGesture() {
        guard let start = gestureStart, viewportSize.width > 0, viewportSize.height > 0 else { return }
        let anchor = gesture.anchor ?? CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        let mapAnchor = start.mapPoint(anchor, in: viewportSize)

        let fitted = fittingCamera(rotation: start.rotation)
        var next = start
        next.scale = min(
            Self.rubberBandedScale(start.scale * gesture.totalMagnification, minimum: fitted.scale),
            Self.maximumScale
        )

        let translation = gesture.totalTranslation
        next.anchor(mapAnchor, to: CGPoint(x: anchor.x + translation.width, y: anchor.y + translation.height), in: viewportSize)
        // Beyond the bounds, the map follows the finger only damped and springs back on release.
        let overscroll = next.overscroll(of: scene.bounds, beyond: fittedFrame(of: fitted), in: viewportSize)
        next.translate(byScreenVector: CGSize(
            width: Self.rubberBanded(overscroll.width, dimension: viewportSize.width) - overscroll.width,
            height: Self.rubberBanded(overscroll.height, dimension: viewportSize.height) - overscroll.height
        ))
        guard next.isValid else { return }

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            camera = next
        }
        isUserAdjusted = true
    }

    private func endGesture(kind: GestureState.Kind) {
        gesture.active.remove(kind)
        guard gesture.active.isEmpty else { return }
        gestureStart = nil
        if camera.isValid {
            settle()
        } else {
            fit()
        }
    }

    /// Cancelled gestures do not deliver `onEnded`. Without cleanup the gesture would stay open: the map
    /// would not spring back, and every further pinch would multiply onto the old magnification, so the
    /// map could gradually be zoomed out without limit.
    private func finishInterruptedGesture() {
        isDragDecided = false
        editDrag = nil
        guard gestureStart != nil else { return }
        gesture.active.removeAll()
        gestureStart = nil
        if camera.isValid {
            settle()
        } else {
            fit()
        }
    }

    /// Damped overscroll: grows ever more slowly the further it is dragged beyond the bounds.
    private static func rubberBanded(_ offset: CGFloat, dimension: CGFloat) -> CGFloat {
        guard dimension > 0, offset != 0 else { return 0 }
        let damped = (1 - 1 / (abs(offset) * rubberBandCoefficient / dimension + 1)) * dimension
        return offset < 0 ? -damped : damped
    }

    /// Below the fitted size, zoom only gives way stiffly.
    private static func rubberBandedScale(_ scale: CGFloat, minimum: CGFloat) -> CGFloat {
        guard scale < minimum, minimum > 0 else { return scale }
        return minimum * pow(max(scale, 0) / minimum, rubberBandScaleExponent)
    }

    /// Single tap: selects objects, opens obstacles, toggles rooms, or places a zone or target.
    private func handleTap(at location: CGPoint) {
        let mapPoint = camera.mapPoint(location, in: viewportSize)
        guard mapPoint.x.isFinite, mapPoint.y.isFinite else { return }
        // While editing objects, a tap selects an object or clears the selection.
        if objects != nil {
            selectedObjectID = object(at: location)?.id
            return
        }
        // Obstacles lie above everything else and take precedence over room selection, zone and target.
        if let onObstacleTapped, showsActivity, let obstacle = obstacle(at: location) {
            onObstacleTapped(obstacle)
            return
        }
        switch mode {
        case .rooms:
            if let id = scene.segmentID(at: mapPoint) {
                onSegmentTapped(id)
            }
        case .zone:
            // An existing zone is changed via its handles; a tap only creates a new one.
            guard zone == nil else { return }
            let side = 100 / scene.pixelSize
            zone = CGRect(x: mapPoint.x - side / 2, y: mapPoint.y - side / 2, width: side, height: side)
        case .point:
            target = mapPoint
        }
    }

    /// The obstacle whose marker is closest to the screen point, within the hit area.
    private func obstacle(at screenPoint: CGPoint) -> MapScene.Obstacle? {
        scene.obstacles
            .map { obstacle -> (MapScene.Obstacle, CGFloat) in
                let onScreen = camera.screenPoint(obstacle.position, in: viewportSize)
                return (obstacle, hypot(onScreen.x - screenPoint.x, onScreen.y - screenPoint.y))
            }
            .filter { $0.1 <= max(Self.hitRadius, MapCanvas.obstacleRadius) }
            .min { $0.1 < $1.1 }?
            .0
    }

    // MARK: - Editing Drafts

    /// What a drag starting at the screen point edits: handles first, then the shape itself;
    /// `nil` means the drag moves the map.
    private func editDragTarget(at screenPoint: CGPoint) -> EditDrag? {
        func hits(_ mapPoint: CGPoint) -> Bool {
            let onScreen = camera.screenPoint(mapPoint, in: viewportSize)
            return hypot(onScreen.x - screenPoint.x, onScreen.y - screenPoint.y) <= Self.hitRadius
        }

        if objects != nil {
            return objectDragTarget(at: screenPoint, hits: hits)
        }

        if let splitLine {
            if hits(splitLine.end) { return .moveSplitHandle(start: splitLine, isEnd: true) }
            if hits(splitLine.start) { return .moveSplitHandle(start: splitLine, isEnd: false) }
            if distance(from: screenPoint, toLine: splitLine) <= Self.hitRadius {
                return .moveSplitLine(start: splitLine)
            }
        }

        switch mode {
        case .zone:
            guard let zone else { return nil }
            for (index, corner) in MapCanvas.corners(of: zone).enumerated() where hits(corner) {
                return .resizeZone(start: zone, corner: index)
            }
            if zone.contains(camera.mapPoint(screenPoint, in: viewportSize)) {
                return .moveZone(start: zone)
            }
            return nil
        case .point:
            guard let target, hits(target) else { return nil }
            return .moveTarget(start: target)
        case .rooms:
            return nil
        }
    }

    /// Distance of a screen point to the split line, measured in screen points.
    private func distance(from screenPoint: CGPoint, toLine line: MapLine) -> CGFloat {
        let a = camera.screenPoint(line.start, in: viewportSize)
        let b = camera.screenPoint(line.end, in: viewportSize)
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared > 0
            ? min(max(((screenPoint.x - a.x) * dx + (screenPoint.y - a.y) * dy) / lengthSquared, 0), 1)
            : 0
        return hypot(screenPoint.x - (a.x + t * dx), screenPoint.y - (a.y + t * dy))
    }

    /// Applies the drag translation to the draft relative to its state at drag start.
    private func applyEditDrag(_ drag: EditDrag, translation: CGSize) {
        let delta = camera.mapVector(fromScreenVector: translation)
        switch drag {
        case let .moveZone(start):
            zone = start.offsetBy(dx: delta.width, dy: delta.height)
        case let .resizeZone(start, corner):
            zone = Self.resized(start, corner: corner, by: delta)
        case let .moveTarget(start):
            target = CGPoint(x: start.x + delta.width, y: start.y + delta.height)
        case let .moveSplitLine(start):
            splitLine = MapLine(
                start: CGPoint(x: start.start.x + delta.width, y: start.start.y + delta.height),
                end: CGPoint(x: start.end.x + delta.width, y: start.end.y + delta.height)
            )
        case let .moveSplitHandle(start, isEnd):
            var line = start
            if isEnd {
                line.end = CGPoint(x: start.end.x + delta.width, y: start.end.y + delta.height)
            } else {
                line.start = CGPoint(x: start.start.x + delta.width, y: start.start.y + delta.height)
            }
            splitLine = line
        case let .moveObject(id, start):
            updateObject(id) { $0 = start.offsetBy(delta) }
        case let .resizeObject(id, start, corner):
            updateObject(id) { $0.shape = .rect(Self.resized(start, corner: corner, by: delta)) }
        case let .moveObjectHandle(id, start, isEnd):
            var line = start
            if isEnd {
                line.end = CGPoint(x: start.end.x + delta.width, y: start.end.y + delta.height)
            } else {
                line.start = CGPoint(x: start.start.x + delta.width, y: start.start.y + delta.height)
            }
            updateObject(id) { $0.shape = .line(line) }
        }
    }

    /// Moves one corner of a rectangle; the opposite corner stays fixed. The rectangle may not
    /// become smaller than the minimum size or flip over the fixed corner.
    private static func resized(_ rect: CGRect, corner: Int, by delta: CGSize) -> CGRect {
        let corners = MapCanvas.corners(of: rect)
        let fixed = corners[(corner + 2) % 4]
        var moved = CGPoint(x: corners[corner].x + delta.width, y: corners[corner].y + delta.height)
        if abs(moved.x - fixed.x) < minimumZoneSide {
            moved.x = fixed.x + (corners[corner].x >= fixed.x ? minimumZoneSide : -minimumZoneSide)
        }
        if abs(moved.y - fixed.y) < minimumZoneSide {
            moved.y = fixed.y + (corners[corner].y >= fixed.y ? minimumZoneSide : -minimumZoneSide)
        }
        return CGRect(
            x: min(fixed.x, moved.x), y: min(fixed.y, moved.y),
            width: abs(moved.x - fixed.x), height: abs(moved.y - fixed.y)
        )
    }

    // MARK: - Map Objects

    /// Topmost object under a screen point. The selected object takes precedence so overlapping
    /// objects do not take over the selection unintentionally.
    private func object(at screenPoint: CGPoint) -> MapEditableObject? {
        let mapPoint = camera.mapPoint(screenPoint, in: viewportSize)
        func contains(_ object: MapEditableObject) -> Bool {
            switch object.shape {
            case let .line(line):
                distance(from: screenPoint, toLine: line) <= Self.hitRadius
            case let .rect(rect):
                // Small areas stay tappable thanks to a minimum hit area.
                rect.insetBy(
                    dx: -max(0, Self.hitRadius / camera.scale - rect.width / 2),
                    dy: -max(0, Self.hitRadius / camera.scale - rect.height / 2)
                ).contains(mapPoint)
            }
        }
        if let selected = editableObjects.first(where: { $0.id == selectedObjectID }), contains(selected) {
            return selected
        }
        // Lines lie above areas and are checked first; within a kind, the last drawn one wins.
        let candidates = editableObjects.reversed()
        return candidates.first { $0.kind.isLine && contains($0) } ?? candidates.first { contains($0) }
    }

    /// Handles of the selected object first, otherwise the object under the point.
    private func objectDragTarget(at screenPoint: CGPoint, hits: (CGPoint) -> Bool) -> EditDrag? {
        if let selected = editableObjects.first(where: { $0.id == selectedObjectID }) {
            switch selected.shape {
            case let .line(line):
                if hits(line.end) { return .moveObjectHandle(id: selected.id, start: line, isEnd: true) }
                if hits(line.start) { return .moveObjectHandle(id: selected.id, start: line, isEnd: false) }
            case let .rect(rect):
                for (index, corner) in MapCanvas.corners(of: rect).enumerated() where hits(corner) {
                    return .resizeObject(id: selected.id, start: rect, corner: index)
                }
            }
        }
        // An object can be dragged directly; it becomes selected.
        guard let object = object(at: screenPoint) else { return nil }
        selectedObjectID = object.id
        return .moveObject(id: object.id, start: object)
    }

    private func updateObject(_ id: UUID, _ change: (inout MapEditableObject) -> Void) {
        guard let objects, let index = objects.wrappedValue.firstIndex(where: { $0.id == id }) else { return }
        change(&objects.wrappedValue[index])
    }

    /// Creates a new object in the center of the viewport, at a size that is easy to grab on screen.
    private func insertObject(of kind: MapObjectKind) {
        guard let objects, viewportSize.width > 0, viewportSize.height > 0 else { return }
        let center = camera.mapPoint(CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2), in: viewportSize)
        guard center.x.isFinite, center.y.isFinite else { return }
        let object: MapEditableObject
        if kind.isLine {
            // Horizontal on screen, regardless of the map rotation.
            let half = camera.mapVector(fromScreenVector: CGSize(width: 70, height: 0))
            object = MapEditableObject(kind: kind, shape: .line(MapLine(
                start: CGPoint(x: center.x - half.width, y: center.y - half.height),
                end: CGPoint(x: center.x + half.width, y: center.y + half.height)
            )))
        } else {
            let side = max(120 / max(camera.scale, 0.0001), Self.minimumZoneSide)
            object = MapEditableObject(kind: kind, shape: .rect(CGRect(
                x: center.x - side / 2, y: center.y - side / 2, width: side, height: side
            )))
        }
        objects.wrappedValue.append(object)
        selectedObjectID = object.id
    }

    /// Zooms around a screen point, e.g. on double tap.
    private func zoom(by factor: CGFloat, at location: CGPoint) {
        let mapPoint = camera.mapPoint(location, in: viewportSize)
        var next = camera
        next.scale = min(camera.scale * factor, Self.maximumScale)
        next.anchor(mapPoint, to: location, in: viewportSize)
        next = clamped(next)
        guard next.isValid else { return }
        isUserAdjusted = true
        withAnimation(.snappy) {
            camera = next
        }
    }

    // MARK: - Viewport

    private var fittedCamera: MapCamera {
        fittingCamera(rotation: camera.rotation)
    }

    /// The map also lies under the bars; it is fitted into the safe area minus `fitInsets`.
    private var effectiveFitInsets: EdgeInsets {
        // If the controls sit above a bottom panel (area view in portrait), the map is fitted
        // above them, i.e. between the top edge and the pass selection.
        let controlRow = iterations != nil && fitInsets.bottom > 0 && controlRowHeight > 0
            ? controlRowHeight + Self.controlPadding
            : 0
        return EdgeInsets(
            top: fitInsets.top + safeAreaInsets.top,
            leading: fitInsets.leading + safeAreaInsets.leading,
            bottom: fitInsets.bottom + controlRow + safeAreaInsets.bottom,
            trailing: fitInsets.trailing + safeAreaInsets.trailing
        )
    }

    /// Fits the map into the part of the viewport left free after subtracting `effectiveFitInsets`.
    private func fittingCamera(rotation: CGFloat) -> MapCamera {
        let fitInsets = effectiveFitInsets
        let area = CGSize(
            width: max(1, viewportSize.width - fitInsets.leading - fitInsets.trailing),
            height: max(1, viewportSize.height - fitInsets.top - fitInsets.bottom)
        )
        var fitted = MapCamera.fitting(scene.bounds, in: area, rotation: rotation)
        let areaCenter = CGPoint(x: fitInsets.leading + area.width / 2, y: fitInsets.top + area.height / 2)
        fitted.anchor(CGPoint(x: scene.bounds.midX, y: scene.bounds.midY), to: areaCenter, in: viewportSize)
        return fitted
    }

    /// Frame of the fitted map on screen. No outer edge of the map may move into it.
    private func fittedFrame(of fitted: MapCamera) -> CGRect {
        scene.bounds.applying(fitted.transform(in: viewportSize))
    }

    /// Moves a camera into the allowed position without springing: at least the fitted size and
    /// no outer edge of the map inside the fitted frame.
    private func clamped(_ camera: MapCamera) -> MapCamera {
        let fitted = fittingCamera(rotation: camera.rotation)
        guard camera.scale > fitted.scale else { return fitted }
        var next = camera
        let overscroll = next.overscroll(of: scene.bounds, beyond: fittedFrame(of: fitted), in: viewportSize)
        next.translate(byScreenVector: CGSize(width: -overscroll.width, height: -overscroll.height))
        return next
    }

    /// Springs back into the allowed position. If the map practically lands on the fitted view, it counts
    /// as fitted again and follows future viewport changes.
    private func settle() {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }
        let target = clamped(camera)
        guard target.isValid else { return }
        if target.isClose(to: fittedCamera) {
            fit()
        } else if target != camera {
            withAnimation(.snappy) { camera = target }
        }
    }

    /// Fits the map as long as the user has not moved it, i.e. on first appearance and when the
    /// viewport changes (e.g. because of the panel). Otherwise only the bounds for the new viewport
    /// or the new map are enforced again.
    private func fitIfNeeded(animated: Bool) {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }
        guard !hasFitted || !isUserAdjusted else {
            if gestureStart == nil { settle() }
            return
        }
        hasFitted = true
        let target = fittingCamera(rotation: settingRotation)
        if animated {
            withAnimation(.snappy) { camera = target }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { camera = target }
        }
    }

    /// Returns to the fitted view, e.g. via the fit button.
    private func fit() {
        isUserAdjusted = false
        let target = fittingCamera(rotation: camera.rotation)
        withAnimation(.snappy) { camera = target }
    }

    /// Chosen rotation in radians, restricted to multiples of 90°.
    private var settingRotation: CGFloat {
        let quarters = (Double(rotationDegrees) / 90).rounded()
        return MapCamera.normalizedRotation(CGFloat(quarters) * .pi / 2)
    }

    /// Applies a changed rotation: refits if the map is still fitted, otherwise rotates around the view center.
    private func applyRotationSetting() {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }
        var next = camera
        if isUserAdjusted {
            next.rotation = settingRotation
            next = clamped(next)
        } else {
            next = fittingCamera(rotation: settingRotation)
        }
        guard next.isValid else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { camera = next }
    }
}

// MARK: - Preview with Synthetic Map

/// Small, intentionally asymmetric map: kitchen top left, hallway at the bottom, bathroom top
/// right, robot in the hallway, charger in the kitchen. A mirrored rendering is noticed at once.
// periphery:ignore - only used in the #Preview blocks.
private func makePreviewMap() -> ValetudoMap? {
    var layers: [String] = []
    var kitchen: [Int] = []
    for y in 10..<30 { kitchen += [10, y, 25] }
    var hallway: [Int] = []
    for y in 30..<40 { hallway += [10, y, 60] }
    var bath: [Int] = []
    for y in 10..<30 { bath += [36, y, 34] }
    var wall: [Int] = [10, 9, 60]
    for y in 10..<40 { wall += [9, y, 1, 70, y, 1] }
    wall += [10, 40, 60]
    layers.append("""
    {"type": "segment", "compressedPixels": \(kitchen), "metaData": {"segmentId": "1", "name": "Küche"}}
    """)
    layers.append("""
    {"type": "segment", "compressedPixels": \(hallway), "metaData": {"segmentId": "2", "name": "Flur"}}
    """)
    layers.append("""
    {"type": "segment", "compressedPixels": \(bath), "metaData": {"segmentId": "3", "name": "Bad"}}
    """)
    layers.append("""
    {"type": "wall", "compressedPixels": \(wall), "metaData": {}}
    """)
    let json = """
    {
      "size": {"x": 5000, "y": 5000},
      "pixelSize": 5,
      "layers": [\(layers.joined(separator: ","))],
      "entities": [
        {"__class": "PointMapEntity", "type": "robot_position", "points": [250, 175], "metaData": {"angle": 45}},
        {"__class": "PointMapEntity", "type": "charger_location", "points": [70, 70], "metaData": {"angle": 0}},
        {"__class": "PathMapEntity", "type": "path", "points": [70, 70, 100, 120, 160, 160, 250, 175]},
        {"__class": "PathMapEntity", "type": "predicted_path", "points": [250, 175, 300, 180]},
        {"__class": "PolygonMapEntity", "type": "no_go_area", "points": [200, 60, 260, 60, 260, 100, 200, 100]},
        {"__class": "LineMapEntity", "type": "virtual_wall", "points": [180, 50, 180, 145]},
        {"__class": "PointMapEntity", "type": "obstacle", "points": [120, 90], "metaData": {"label": "Socke"}}
      ],
      "metaData": {"nonce": "preview"}
    }
    """
    return try? JSONDecoder().decode(ValetudoMap.self, from: Data(json.utf8))
}

#Preview("Zone") {
    if let map = makePreviewMap() {
        MapSceneView(
            map: map,
            mode: .zone,
            zone: .constant(CGRect(x: 44, y: 14, width: 18, height: 12))
        )
        .background(MapPalette.light.background.color)
    } else {
        Text("Preview map failed to decode")
    }
}

#Preview("Verwaltung") {
    if let map = makePreviewMap() {
        MapSceneView(
            map: map,
            selectedSegmentIDs: ["1"],
            hiddenSegmentIDs: ["3"],
            splitLine: .constant(MapLine(start: CGPoint(x: 14, y: 20), end: CGPoint(x: 32, y: 20)))
        )
        .background(MapPalette.light.background.color)
    } else {
        Text("Preview map failed to decode")
    }
}
