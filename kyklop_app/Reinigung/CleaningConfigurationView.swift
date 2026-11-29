// Views and selection components for configuring a cleaning.

import SwiftUI

/// Area screen: full-screen map in selection mode. Rooms, zone or target are chosen directly
/// on the map; the selection lives in the connection state, applies immediately and is started
/// from the Cleaning tab. Edit switches the same map into editing mode (`MapEditorView`);
/// the cleaning selection is kept.
struct HomeRoomSelectionView: View {
    @Bindable var connection: RobotConnection
    @State private var store: ValetudoMapStore
    @State private var isEditing = false
    @State private var selectedObstacle: MapScene.Obstacle?
    /// Height of the rooms panel; defines the area the map is fitted into.
    @State private var roomsPanelHeight: CGFloat = 0
    /// Size of the map area; decides between portrait and landscape layout.
    @State private var containerSize: CGSize = .zero
    @Environment(\.colorScheme) private var colorScheme

    private var isLandscape: Bool { containerSize.width > containerSize.height }
    private var panelMaxHeight: CGFloat {
        containerSize.height > 0 ? containerSize.height * mapPanelMaxHeightFraction : .infinity
    }

    init(connection: RobotConnection) {
        self.connection = connection
        _store = State(initialValue: ValetudoMapStore(configuration: connection.configuration) { [weak connection] map in
            connection?.updateSegments(from: map)
        })
    }

    private var mode: MapSelectionMode { connection.cleaningSelectionMode }

    /// Individual rooms can only be cleaned with room segmentation.
    private var supportsRoomSelection: Bool {
        connection.controls.capabilities.contains("MapSegmentationCapability")
    }

    /// Rooms is always available: without a selection, the mode means "All Rooms" and starts
    /// a full cleaning, which also works without room segmentation.
    private var availableModes: [MapSelectionMode] {
        var result: [MapSelectionMode] = [.rooms]
        let capabilities = connection.controls.capabilities
        if capabilities.contains("ZoneCleaningCapability") { result.append(.zone) }
        if capabilities.contains("GoToLocationCapability") { result.append(.point) }
        return result
    }

    var body: some View {
        Group {
            if isEditing, store.map != nil {
                MapEditorView(connection: connection, store: store) {
                    isEditing = false
                }
            } else {
                selectionContent
            }
        }
        .animation(.snappy, value: isEditing)
        .task { await store.start() }
    }

    private var selectionContent: some View {
        Group {
            if let map = store.map {
                let visibleMap = map.hidingSegments(connection.hiddenSegmentIDs)
                let visibleRooms = rooms(in: visibleMap)
                MapSceneView(
                    map: visibleMap,
                    // An empty selection means "All Rooms"; all visible rooms then appear selected.
                    selectedSegmentIDs: mode != .rooms ? []
                        : connection.selectedSegmentIDs.isEmpty ? Set(visibleRooms.map(\.id))
                        : connection.selectedSegmentIDs,
                    segmentSymbols: connection.segmentSymbols,
                    mode: mode,
                    zone: zoneBinding(pixelSize: map.pixelSize),
                    target: targetBinding(pixelSize: map.pixelSize),
                    onSegmentTapped: toggleRoom,
                    onObstacleTapped: { selectedObstacle = $0 },
                    // In landscape, the right half belongs to the panel and the map is fitted on the left.
                    fitInsets: isLandscape
                        ? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: containerSize.width / 2)
                        : EdgeInsets(top: 0, leading: 0, bottom: roomsPanelHeight, trailing: 0),
                    iterations: Binding {
                        connection.cleaningIterations(for: mode)
                    } set: {
                        connection.cleaningIterations = $0
                    },
                    maxIterations: connection.maxCleaningIterations(for: mode)
                )
                .safeAreaInset(edge: .top) {
                    if !isLandscape, availableModes.count > 1 {
                        modePicker
                    }
                }
                .overlay(alignment: isLandscape ? .topTrailing : .bottom) {
                    if isLandscape {
                        VStack(spacing: 0) {
                            if availableModes.count > 1 {
                                modePicker
                            }
                            selectionPanel(for: mode, rooms: visibleRooms)
                        }
                        .frame(width: containerSize.width / 2)
                    } else {
                        selectionPanel(for: mode, rooms: visibleRooms)
                            .frame(maxHeight: panelMaxHeight, alignment: .bottom)
                    }
                }
                // The map continues beneath the panel. It is always fitted above the rooms panel
                // so it does not jump when switching between rooms, zone and target.
                .background(alignment: .bottom) {
                    if !isLandscape {
                        // The panel itself is measured, not its frame: the frame expands up to
                        // `panelMaxHeight` (initially infinite) and would make the map slide in from the top.
                        selectionPanel(for: .rooms, rooms: visibleRooms)
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.size.height
                            } action: { height in
                                roomsPanelHeight = height
                            }
                            .frame(maxHeight: panelMaxHeight, alignment: .bottom)
                            .hidden()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    containerSize = size
                }
            } else if store.isLoading {
                ProgressView(String(localized: "map.loading", defaultValue: "Loading Map…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage = store.errorMessage {
                ConnectionUnavailableView(message: errorMessage)
            } else {
                ContentUnavailableView(String(localized: "map.unavailable.title", defaultValue: "No Map"), systemImage: "map")
            }
        }
        .background(MapPalette.palette(for: colorScheme).background.color.ignoresSafeArea())
        .navigationTitle(String(localized: "cleaning.area.title", defaultValue: "Area"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Edit sits where Done appears in editing mode. The button is always present (only
            // disabled while no map is loaded) so it does not pop into the toolbar with a delay.
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isEditing = true
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel(String(localized: "common.edit", defaultValue: "Edit"))
                .disabled(store.map == nil)
            }
        }
        .sensoryFeedback(.selection, trigger: connection.selectedSegmentIDs)
        .sheet(item: $selectedObstacle) { obstacle in
            ObstacleDetailView(
                obstacle: obstacle,
                configuration: connection.configuration,
                supportsImages: store.capabilities.contains("ObstacleImagesCapability")
            )
        }
    }

    // MARK: - Overlays

    private var modePicker: some View {
        Picker(String(localized: "cleaning.selection", defaultValue: "Selection"), selection: $connection.cleaningSelectionMode) {
            ForEach(availableModes) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// Panel below the map: room chips, or the zone/target status with a delete button.
    private func selectionPanel(for mode: MapSelectionMode, rooms: [AccessibleRoom]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            switch mode {
            case .rooms:
                roomChips(rooms: rooms)
            case .zone:
                statusRow(
                    text: zoneDescription,
                    isHint: connection.selectedZoneStart == nil,
                    clear: connection.selectedZoneStart == nil ? nil : {
                        connection.selectedZoneStart = nil
                        connection.selectedZoneEnd = nil
                    }
                )
            case .point:
                statusRow(
                    text: connection.selectedTarget == nil
                        ? String(localized: "map.target.hint", defaultValue: "Tap the map to set a target.")
                        : String(localized: "map.target.set", defaultValue: "Target"),
                    isHint: connection.selectedTarget == nil,
                    clear: connection.selectedTarget == nil ? nil : { connection.selectedTarget = nil }
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(in: .rect(cornerRadius: 20))
        .padding(.horizontal)
        .padding(.bottom, 8)
        .animation(.snappy, value: mode)
    }

    private func roomChips(rooms: [AccessibleRoom]) -> some View {
        ScrollableIfNeeded {
            RoomFlowLayout(spacing: 8) {
                roomChip(
                    title: String(localized: "rooms.all", defaultValue: "All Rooms"),
                    systemImage: "house.fill",
                    isSelected: connection.selectedSegmentIDs.isEmpty
                ) {
                    connection.selectedSegmentIDs.removeAll()
                }
                ForEach(supportsRoomSelection ? rooms.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : []) { room in
                    roomChip(title: room.name, isSelected: connection.selectedSegmentIDs.contains(room.id)) {
                        toggleRoom(room.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func roomChip(title: String, systemImage: String? = nil, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .selectionAccessibility(isSelected: isSelected)

        if isSelected {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func statusRow(text: String, isHint: Bool, clear: (() -> Void)?) -> some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isHint ? .secondary : .primary)
                // Always show explanatory texts in full, even with large text sizes.
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let clear {
                CircleIconButton(
                    title: String(localized: "common.delete", defaultValue: "Delete"),
                    systemImage: "trash",
                    role: .destructive,
                    action: clear
                )
            }
        }
    }

    private var zoneDescription: String {
        guard let start = connection.selectedZoneStart, let end = connection.selectedZoneEnd else {
            return String(localized: "map.zone.hint", defaultValue: "Tap the map to place a zone. Drag its corners to resize it.")
        }
        let width = meters(abs(end.x - start.x)), height = meters(abs(end.y - start.y))
        return String(localized: "map.zone.size", defaultValue: "Zone – \(width) × \(height)")
    }

    private func meters(_ centimeters: Double) -> String {
        Measurement(value: centimeters / 100, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    private func rooms(in map: ValetudoMap) -> [AccessibleRoom] {
        map.layers.compactMap { layer in
            guard layer.type == "segment", let id = layer.metaData.segmentId else { return nil }
            return AccessibleRoom(
                id: id,
                name: layer.metaData.name ?? String(localized: "rooms.unnamed", defaultValue: "Room \(id)")
            )
        }
    }

    // MARK: - Actions

    private func toggleRoom(_ id: String) {
        guard mode == .rooms, supportsRoomSelection else { return }
        if connection.selectedSegmentIDs.contains(id) {
            connection.selectedSegmentIDs.remove(id)
        } else {
            connection.selectedSegmentIDs.insert(id)
        }
    }

    /// The map works in map pixels, Valetudo in centimeters.
    private func zoneBinding(pixelSize: Double) -> Binding<CGRect?> {
        let scale = pixelSize > 0 ? pixelSize : 5
        return Binding(
            get: {
                guard let start = connection.selectedZoneStart, let end = connection.selectedZoneEnd else { return nil }
                return CGRect(
                    x: min(start.x, end.x) / scale, y: min(start.y, end.y) / scale,
                    width: abs(end.x - start.x) / scale, height: abs(end.y - start.y) / scale
                )
            },
            set: { rect in
                guard let rect else {
                    connection.selectedZoneStart = nil
                    connection.selectedZoneEnd = nil
                    return
                }
                connection.selectedZoneStart = MapCoordinate(x: (rect.minX * scale).rounded(), y: (rect.minY * scale).rounded())
                connection.selectedZoneEnd = MapCoordinate(x: (rect.maxX * scale).rounded(), y: (rect.maxY * scale).rounded())
            }
        )
    }

    /// Converts the target between map pixels and centimeters.
    private func targetBinding(pixelSize: Double) -> Binding<CGPoint?> {
        let scale = pixelSize > 0 ? pixelSize : 5
        return Binding(
            get: {
                connection.selectedTarget.map { CGPoint(x: $0.x / scale, y: $0.y / scale) }
            },
            set: { point in
                connection.selectedTarget = point.map {
                    MapCoordinate(x: ($0.x * scale).rounded(), y: ($0.y * scale).rounded())
                }
            }
        )
    }
}

/// Pass selection as a glass button on the map, showing the selected number of passes.
struct CleaningIterationsMenu: View {
    @Binding var selection: Int
    let maximum: Int

    var body: some View {
        Menu {
            // A Picker forms its own menu section and displaces the header; individual
            // toggles show the same checkmarks and keep the section title.
            Section(String(localized: "cleaning.iterations", defaultValue: "Passes")) {
                ForEach(1...max(maximum, 1), id: \.self) { count in
                    Toggle(Self.title(for: count), isOn: Binding {
                        selection == count
                    } set: { isOn in
                        if isOn { selection = count }
                    })
                }
            }
        } label: {
            // SF Symbols provide "n.circle" for 0 to 50.
            Image(systemName: "\(selection).circle")
                .frame(height: 22)
        }
        .buttonStyle(.glass)
        .accessibilityLabel(String(localized: "cleaning.iterations", defaultValue: "Passes"))
        .accessibilityValue(Self.title(for: selection))
    }

    /// Localized pass count, e.g. "2×".
    static func title(for count: Int) -> String {
        String(localized: "cleaning.iterations.count", defaultValue: "\(count)×")
    }
}

/// Shows the content at full height and only scrolls if the offered space is not enough.
struct ScrollableIfNeeded<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content()
            ScrollView {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// Maximum fraction of the height given to the panel below the map in portrait.
let mapPanelMaxHeightFraction: CGFloat = 0.5

/// A room as offered for selection, with a fallback name for unnamed segments.
struct AccessibleRoom: Identifiable {
    let id: String
    let name: String
}

/// Wrapping layout for room chips.
struct RoomFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let nextX = x == 0 ? size.width : x + spacing + size.width
            if x > 0, nextX > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x = x == 0 ? size.width : x + spacing + size.width
            rowHeight = max(rowHeight, size.height)
        }

        return CGSize(width: proposal.width ?? x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// List row with a trailing checkmark when selected.
struct SelectionRow: View {
    let title: String
    let isSelected: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .selectionAccessibility(isSelected: isSelected)
    }
}

/// Menu for a cleaning preset that sends the chosen value immediately; hidden if the robot
/// offers no values.
struct PresetPicker: View {
    let title: String
    let systemImage: String
    let options: [String]
    let selection: String?
    let select: (String) async -> Void

    var body: some View {
        if !options.isEmpty {
            OptionRow(title: title, systemImage: systemImage) {
                presetPicker
            }
        }
    }

    private var presetPicker: some View {
        Picker(
            title,
            selection: Binding(
                get: { selection ?? "" },
                set: { value in
                    guard !value.isEmpty, value != selection else { return }
                    Task { await select(value) }
                }
            )
        ) {
            ForEach(options, id: \.self) { option in
                Text(presetDisplayText(option, systemImage: systemImage)).tag(option)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityLabel(title)
        .accessibilityValue(
            selection.map { presetDisplayText($0, systemImage: systemImage) }
                ?? String(localized: "common.select", defaultValue: "Select")
        )
    }
}
