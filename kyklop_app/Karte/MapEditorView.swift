// Editing mode of the area map, organized in layers. Under Rooms, tapping a room opens its
// actions (rename, symbol, material, split, hide); two rooms can be joined. Under Restrictions
// and Map Annotations, objects are created, moved and resized directly on the map and then
// saved together. The layer is chosen from the title menu so it is clearly distinct from the
// cleaning selection (rooms, zone, target) in selection mode.

import SwiftUI

/// Map editor for rooms, restrictions and annotations.
struct MapEditorView: View {
    @Bindable var connection: RobotConnection
    /// Shared with the area view so the map does not need to be reloaded.
    let store: ValetudoMapStore
    /// Ends editing mode.
    let onFinish: () -> Void
    /// Rooms selected for editing in tap order, at most two.
    @State private var selection: [String] = []
    @State private var splitLine: MapLine?
    @State private var supportedMaterials: [String] = []
    @State private var showsRenamePrompt = false
    @State private var proposedName = ""
    @State private var showsSymbolPicker = false
    @State private var showsJoinConfirmation = false
    @State private var layer: MapEditingLayer = .rooms
    /// Unsaved state of restrictions or annotations; `nil` under Rooms.
    @State private var draft: MapObjectDraft?
    @State private var selectedObjectID: UUID?
    @State private var insertionRequest: MapInsertionRequest?
    @State private var supportedZoneTypes: [String] = []
    @State private var supportedAnnotationTypes: [String] = []
    /// Size of the map area; decides between portrait and landscape layout.
    @State private var containerSize: CGSize = .zero
    /// Panel height in portrait; the map is fitted to leave this space free.
    @State private var panelHeight: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme

    private var isLandscape: Bool { containerSize.width > containerSize.height }
    private var panelMaxHeight: CGFloat {
        containerSize.height > 0 ? containerSize.height * mapPanelMaxHeightFraction : .infinity
    }

    private var canRename: Bool { store.capabilities.contains("MapSegmentRenameCapability") }
    private var canEditStructure: Bool { store.capabilities.contains("MapSegmentEditCapability") }
    private var canSetMaterial: Bool {
        store.capabilities.contains("MapSegmentMaterialControlCapability") && !supportedMaterials.isEmpty
    }
    private var isBusy: Bool { connection.isSendingCommand }
    private var hasUnsavedChanges: Bool { draft?.hasChanges == true }

    private var availableLayers: [MapEditingLayer] {
        MapEditingLayer.allCases.filter { layer in
            switch layer {
            case .rooms: true
            case .restrictions: store.capabilities.contains("CombinedVirtualRestrictionsCapability")
            case .annotations: store.capabilities.contains("MapAnnotationsCapability")
            }
        }
    }

    /// Object kinds the robot supports in the current layer.
    private var addableKinds: [MapObjectKind] {
        layer.objectKinds.filter { kind in
            if kind == .virtualWall { return true }
            if let zoneType = kind.restrictedZoneType { return supportedZoneTypes.contains(zoneType) }
            return supportedAnnotationTypes.contains(kind.rawValue)
        }
    }

    private var objectsBinding: Binding<[MapEditableObject]>? {
        guard layer != .rooms else { return nil }
        return Binding(
            get: { draft?.objects ?? [] },
            set: { draft?.objects = $0 }
        )
    }

    var body: some View {
        Group {
            if let map = store.map {
                MapSceneView(
                    map: map,
                    selectedSegmentIDs: Set(selection),
                    hiddenSegmentIDs: connection.hiddenSegmentIDs,
                    segmentSymbols: connection.segmentSymbols,
                    splitLine: $splitLine,
                    objects: objectsBinding,
                    editedObjectTypes: Set(layer.objectKinds.map(\.rawValue)),
                    selectedObjectID: $selectedObjectID,
                    insertionRequest: insertionRequest,
                    onSegmentTapped: handleSegmentTap,
                    showsActivity: false,
                    fitInsets: EdgeInsets(top: 0, leading: 0, bottom: isLandscape ? 0 : panelHeight, trailing: 0)
                )
                // Portrait: panel above the bottom edge of the map. As in the area view, the map
                // continues beneath it so the edge blur does not cover the whole panel.
                // Landscape: panel in the right half.
                .overlay(alignment: .bottom) {
                    if !isLandscape {
                        // The panel itself is measured, not its frame, which expands up to `panelMaxHeight`.
                        editorPanel(map: map)
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                proxy.size.height
                            } action: { height in
                                panelHeight = height
                            }
                            .frame(maxHeight: panelMaxHeight, alignment: .bottom)
                    }
                }
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    if isLandscape {
                        editorPanel(map: map)
                            .frame(width: containerSize.width / 2)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .onChange(of: segmentIDs(in: map)) { _, ids in
                    // After splitting or joining, old segment IDs no longer exist.
                    selection.removeAll { !ids.contains($0) }
                }
                .onChange(of: MapScene.renderKey(for: map)) {
                    syncDraft()
                }
            } else {
                ContentUnavailableView(String(localized: "map.unavailable.title", defaultValue: "No Map"), systemImage: "map")
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            containerSize = size
        }
        .background(MapPalette.palette(for: colorScheme).background.color.ignoresSafeArea())
        .navigationTitle(layer.title)
        .navigationBarTitleDisplayMode(.inline)
        // Leaving is only possible via Cancel or Done; this also blocks swipe-back.
        .navigationBarBackButtonHidden()
        .toolbar {
            if availableLayers.count > 1 {
                ToolbarTitleMenu {
                    layerPicker
                }
            }
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    discardDraft()
                    onFinish()
                }
                .disabled(isBusy)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    Task { await finish() }
                }
                .disabled(isBusy)
            }
        }
        .alert(String(localized: "map.editor.rename.title", defaultValue: "Rename Segment"), isPresented: $showsRenamePrompt) {
            TextField(String(localized: "common.name", defaultValue: "Name"), text: $proposedName)
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
            Button(String(localized: "common.rename", defaultValue: "Rename")) { Task { await rename() } }
        }
        .confirmationDialog(
            String(localized: "map.join.title", defaultValue: "Join Rooms?"),
            isPresented: $showsJoinConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "common.join", defaultValue: "Join")) { Task { await join() } }
            Button(String(localized: "common.cancel", defaultValue: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "map.join.message", defaultValue: "The two rooms become one. This cannot be undone except by splitting again."))
        }
        .sensoryFeedback(.selection, trigger: selection)
        .task(id: store.capabilities) {
            await loadProperties()
        }
        .onAppear {
            syncDraft()
        }
        .onChange(of: layer) {
            selection.removeAll()
            splitLine = nil
            draft = nil
            syncDraft()
        }
        .onChange(of: supportedAnnotationTypes) {
            syncDraft()
        }
        .onChange(of: availableLayers) { _, layers in
            if !layers.contains(layer) { layer = .rooms }
        }
    }

    // MARK: - Layers

    /// Layer selection in the title menu. Unsaved changes must be saved or discarded first.
    private var layerPicker: some View {
        Picker(String(localized: "map.layer", defaultValue: "Layer"), selection: $layer) {
            ForEach(availableLayers) { layer in
                Text(layer.title).tag(layer)
            }
        }
        .disabled(hasUnsavedChanges)
    }

    @ViewBuilder private func editorPanel(map: ValetudoMap) -> some View {
        if layer == .rooms {
            managementPanel(map: map)
        } else {
            objectPanel
        }
    }

    // MARK: - Restrictions and Annotations Panel

    /// Without `ScrollableIfNeeded`: the glass-style menu inside sends `ViewThatFits` into an
    /// endless layout loop that hangs the app when switching to this layer. The content is only
    /// one or two lines high anyway.
    private var objectPanel: some View {
        objectPanelContent
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(in: .rect(cornerRadius: 20))
            .padding(.horizontal)
            .padding(.bottom, 8)
            .animation(.snappy, value: selectedObjectID)
    }

    private var objectPanelContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let object = draft?.objects.first(where: { $0.id == selectedObjectID }) {
                HStack(spacing: 8) {
                    Label(object.kind.title, systemImage: object.kind.systemImage)
                        .font(.headline)
                    Spacer()
                    CircleIconButton(
                        title: String(localized: "common.delete", defaultValue: "Delete"),
                        systemImage: "trash",
                        role: .destructive
                    ) {
                        deleteObject(object.id)
                    }
                    doneButton {
                        selectedObjectID = nil
                    }
                }
                Text(String(localized: "map.object.edit.hint", defaultValue: "Drag the object to move it, or drag its handles to change its size."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Text(layer == .restrictions
                         ? String(localized: "map.editor.restrictions.help", defaultValue: "Add a restriction, then drag it or its handles directly on the map.")
                         : String(localized: "map.editor.annotations.help", defaultValue: "Add an annotation, then position and resize it directly on the map."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Menu {
                        ForEach(addableKinds) { kind in
                            Button {
                                insertionRequest = MapInsertionRequest(kind: kind)
                            } label: {
                                Label(kind.title, systemImage: kind.systemImage)
                            }
                        }
                    } label: {
                        Label(String(localized: "common.add", defaultValue: "Add"), systemImage: "plus")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(addableKinds.isEmpty || isBusy)
                }
            }
        }
    }

    // MARK: - Rooms Panel

    private func managementPanel(map: ValetudoMap) -> some View {
        ScrollableIfNeeded { managementPanelContent(map: map) }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(in: .rect(cornerRadius: 20))
            .padding(.horizontal)
            .padding(.bottom, 8)
            .animation(.snappy, value: selection)
            .animation(.snappy, value: splitLine == nil)
    }

    /// Shows the split line hint, the join action for two rooms, the actions for one room,
    /// or a hint when nothing is selected.
    private func managementPanelContent(map: ValetudoMap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if splitLine != nil, let id = selection.first {
                splitContent(roomName: roomName(id, in: map))
            } else if selection.count == 2 {
                joinContent(names: selection.map { roomName($0, in: map) })
            } else if let id = selection.first {
                roomContent(id: id, map: map)
            } else {
                Text(managementHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !selection.isEmpty, !connection.isDocked {
                Label(String(localized: "map.editor.docked", defaultValue: "Map editing requires the robot to be docked."), systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Only names the actions the robot supports; hiding is always possible.
    private var managementHint: String {
        var actions: [String] = []
        if canRename { actions.append(String(localized: "map.manage.hint.rename", defaultValue: "rename it")) }
        if canSetMaterial { actions.append(String(localized: "map.manage.hint.material", defaultValue: "change its floor")) }
        if canEditStructure { actions.append(String(localized: "map.manage.hint.split", defaultValue: "split it")) }
        actions.append(String(localized: "map.manage.hint.hide", defaultValue: "hide it"))
        let hint = String(localized: "map.manage.hint.actions", defaultValue: "Tap a room to \(actions.formatted(.list(type: .or))).")
        guard canEditStructure else { return hint }
        return hint + " " + String(localized: "map.manage.hint.join", defaultValue: "Tap a second room to join both.")
    }

    private func roomContent(id: String, map: ValetudoMap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(roomName(id, in: map), systemImage: roomSymbol(id, in: map))
                    .font(.headline)
                Spacer()
                closeButton
            }

            RoomFlowLayout(spacing: 8) {
                if canRename {
                    Button {
                        proposedName = roomName(id, in: map)
                        showsRenamePrompt = true
                    } label: {
                        Label(String(localized: "common.rename", defaultValue: "Rename"), systemImage: "pencil")
                    }
                    .disabled(!connection.isDocked || isBusy)
                }

                // The symbol is only stored in the app and therefore does not require the robot to be docked.
                Button {
                    showsSymbolPicker = true
                } label: {
                    Label(String(localized: "map.segment.symbol", defaultValue: "Change Symbol"), systemImage: "square.grid.2x2")
                }
                .popover(isPresented: $showsSymbolPicker) {
                    symbolPicker(for: id, in: map)
                        .presentationCompactAdaptation(.popover)
                }

                if canSetMaterial {
                    Menu {
                        let current = segmentMaterial(id, in: map)
                        ForEach(supportedMaterials, id: \.self) { material in
                            Button {
                                Task { await setMaterial(material, for: id) }
                            } label: {
                                if material == current {
                                    Label(materialLabel(material), systemImage: "checkmark")
                                } else {
                                    Text(materialLabel(material))
                                }
                            }
                        }
                    } label: {
                        Label(String(localized: "map.segment.material", defaultValue: "Material"), systemImage: "square.3.layers.3d")
                    }
                    .disabled(!connection.isDocked || isBusy)
                }

                if canEditStructure {
                    Button {
                        beginSplit(of: id, in: map)
                    } label: {
                        Label(String(localized: "common.split", defaultValue: "Split"), systemImage: "square.split.2x1")
                    }
                    .disabled(!connection.isDocked || isBusy)
                }

                let isHidden = connection.hiddenSegmentIDs.contains(id)
                Button {
                    toggleHidden(id, in: map)
                } label: {
                    Label(
                        isHidden
                            ? String(localized: "map.segment.show", defaultValue: "Show")
                            : String(localized: "map.segment.hide", defaultValue: "Hide"),
                        systemImage: isHidden ? "eye" : "eye.slash"
                    )
                }
                .disabled(!isHidden && visibleRoomCount(in: map) <= 1)
            }
            .buttonStyle(.bordered)
        }
    }

    /// Symbol picker for a room. "Automatic" returns to the name-based rules.
    private func symbolPicker(for id: String, in map: ValetudoMap) -> some View {
        let custom = connection.segmentSymbols[id]
        let current = roomSymbol(id, in: map)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                connection.setSegment(id, symbol: nil)
                showsSymbolPicker = false
            } label: {
                Label(
                    String(localized: "map.segment.symbol.automatic", defaultValue: "Automatic"),
                    systemImage: custom == nil ? "checkmark" : "wand.and.sparkles"
                )
            }
            .buttonStyle(.bordered)
            // Like the symbol tiles: colored when active, otherwise gray but still tappable.
            .tint(custom == nil ? nil : .gray)
            .accessibilityAddTraits(custom == nil ? .isSelected : [])

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 5), spacing: 8) {
                ForEach(SegmentSymbol.choices, id: \.self) { symbol in
                    let isSelected = symbol == current
                    Button {
                        connection.setSegment(id, symbol: symbol)
                        showsSymbolPicker = false
                    } label: {
                        Image(systemName: symbol)
                            .font(.title3)
                            .frame(width: 44, height: 44)
                            .background(
                                isSelected ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.fill.tertiary),
                                in: .rect(cornerRadius: 10)
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .padding()
    }

    private func joinContent(names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(names.formatted(.list(type: .and)))
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                closeButton
            }

            Button {
                showsJoinConfirmation = true
            } label: {
                Label(String(localized: "common.join", defaultValue: "Join"), systemImage: "rectangle.2.swap")
            }
            .buttonStyle(.bordered)
            .disabled(!connection.isDocked || isBusy)
        }
    }

    private func splitContent(roomName: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "map.split.hint", defaultValue: "Position the line across \(roomName). Drag its ends to adjust it."))
                .font(.subheadline)
            HStack(spacing: 8) {
                Button(String(localized: "common.cancel", defaultValue: "Cancel")) {
                    splitLine = nil
                }
                .buttonStyle(.bordered)
                Spacer()
                Button {
                    Task { await split() }
                } label: {
                    Label(String(localized: "common.split", defaultValue: "Split"), systemImage: "square.split.2x1")
                }
                .buttonStyle(.bordered)
                .disabled(!connection.isDocked || isBusy)
            }
        }
    }

    private var closeButton: some View {
        doneButton {
            selection.removeAll()
            splitLine = nil
        }
    }

    /// Closes the editing area. Uses text instead of a symbol so there is no second checkmark
    /// next to the save checkmark in the bar, while the function stays clear.
    private func doneButton(action: @escaping () -> Void) -> some View {
        Button(String(localized: "common.done", defaultValue: "Done"), action: action)
            .buttonStyle(.glassProminent)
    }

    // MARK: - Selection

    private func handleSegmentTap(_ id: String) {
        // While a split line is being placed, the selection stays fixed.
        guard splitLine == nil else { return }
        if let index = selection.firstIndex(of: id) {
            selection.remove(at: index)
        } else if !canEditStructure {
            // Without joining there is no double selection; the new room replaces the old one.
            selection = [id]
        } else if selection.count < 2 {
            selection.append(id)
        } else {
            selection = [id]
        }
    }

    private func segmentIDs(in map: ValetudoMap) -> Set<String> {
        Set(map.layers.compactMap { $0.type == "segment" ? $0.metaData.segmentId : nil })
    }

    private func roomName(_ id: String, in map: ValetudoMap) -> String {
        map.layers.first { $0.type == "segment" && $0.metaData.segmentId == id }?.metaData.name
            ?? String(localized: "rooms.unnamed", defaultValue: "Room \(id)")
    }

    private func roomSymbol(_ id: String, in map: ValetudoMap) -> String {
        SegmentSymbol.systemName(for: roomName(id, in: map), custom: connection.segmentSymbols[id])
    }

    private func segmentMaterial(_ id: String, in map: ValetudoMap) -> String? {
        map.layers.first { $0.type == "segment" && $0.metaData.segmentId == id }?.metaData.material
    }

    private func visibleRoomCount(in map: ValetudoMap) -> Int {
        segmentIDs(in: map).subtracting(connection.hiddenSegmentIDs).count
    }

    // MARK: - Actions

    private func rename() async {
        guard let id = selection.first else { return }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        await connection.renameSegment(id, name: name)
        await store.refresh()
    }

    private func setMaterial(_ material: String, for id: String) async {
        await connection.setSegmentMaterial(id, material: material)
        await store.refresh()
    }

    private func join() async {
        guard selection.count == 2 else { return }
        await connection.joinSegments(selection[0], selection[1])
        selection.removeAll()
        await store.refresh()
    }

    /// Places an initial horizontal split line through the room's center.
    private func beginSplit(of id: String, in map: ValetudoMap) {
        guard let centroid = MapScene.segmentCentroid(id, in: map) else { return }
        // 75 cm to each side, in map pixels.
        let half = 75 / (map.pixelSize > 0 ? map.pixelSize : 5)
        splitLine = MapLine(
            start: CGPoint(x: centroid.x - half, y: centroid.y),
            end: CGPoint(x: centroid.x + half, y: centroid.y)
        )
    }

    private func split() async {
        guard let id = selection.first, let line = splitLine, let map = store.map else { return }
        let scale = map.pixelSize > 0 ? map.pixelSize : 5
        let start = MapCoordinate(x: (line.start.x * scale).rounded(), y: (line.start.y * scale).rounded())
        let end = MapCoordinate(x: (line.end.x * scale).rounded(), y: (line.end.y * scale).rounded())
        await connection.splitSegment(id, from: start, to: end)
        splitLine = nil
        selection.removeAll()
        await store.refresh()
    }

    // MARK: - Restrictions and Annotations

    /// Rebuilds the draft from the current map as long as it has no unsaved changes, so the
    /// view picks up changes made elsewhere.
    private func syncDraft() {
        guard layer != .rooms, let map = store.map else {
            draft = nil
            return
        }
        let fresh = MapObjectDraft(layer: layer, map: map, supportedAnnotationTypes: supportedAnnotationTypes)
        if let draft, draft.layer == layer, draft.hasChanges || draft.matchesContent(of: fresh) { return }
        draft = fresh
        if !fresh.objects.contains(where: { $0.id == selectedObjectID }) {
            selectedObjectID = nil
        }
    }

    private func deleteObject(_ id: UUID) {
        draft?.objects.removeAll { $0.id == id }
        selectedObjectID = nil
    }

    private func discardDraft() {
        selectedObjectID = nil
        draft = nil
        syncDraft()
    }

    private func saveDraft() async {
        guard let draft, let map = store.map else { return }
        let pixelSize = map.pixelSize > 0 ? map.pixelSize : 5
        switch draft.layer {
        case .restrictions:
            await connection.setVirtualRestrictions(draft.virtualRestrictions(pixelSize: pixelSize))
        case .annotations:
            await connection.setMapAnnotations(draft.annotations(pixelSize: pixelSize))
        case .rooms:
            return
        }
        guard connection.commandErrorMessage == nil else { return }
        // The saved state becomes the new baseline until the map confirms it.
        self.draft?.commit(pixelSize: pixelSize)
        selectedObjectID = nil
    }

    /// Saves pending changes and leaves editing mode; stays if saving fails.
    private func finish() async {
        if hasUnsavedChanges {
            await saveDraft()
            guard connection.commandErrorMessage == nil else { return }
        }
        onFinish()
    }

    /// Loads the materials, zone types and annotation types the robot supports.
    private func loadProperties() async {
        let api = ValetudoClient()
        let configuration = connection.configuration
        if store.capabilities.contains("MapSegmentMaterialControlCapability") {
            supportedMaterials = (try? await api.segmentMaterialProperties(configuration: configuration).supportedMaterials) ?? []
        }
        if store.capabilities.contains("CombinedVirtualRestrictionsCapability") {
            supportedZoneTypes = (try? await api.virtualRestrictionProperties(configuration: configuration).supportedRestrictedZoneTypes) ?? []
        }
        if store.capabilities.contains("MapAnnotationsCapability") {
            supportedAnnotationTypes = (try? await api.mapAnnotationProperties(configuration: configuration).supportedAnnotationTypes) ?? []
        }
    }

    // MARK: - Hiding Rooms

    /// Hiding is local to the app; at least one room always stays visible.
    private func toggleHidden(_ id: String, in map: ValetudoMap) {
        if connection.hiddenSegmentIDs.contains(id) {
            connection.setSegment(id, hidden: false)
        } else {
            guard visibleRoomCount(in: map) > 1 else { return }
            connection.setSegment(id, hidden: true)
        }
    }

    private func materialLabel(_ material: String) -> String {
        switch material {
        case "generic": String(localized: "map.material.generic", defaultValue: "Generic")
        case "tile": String(localized: "map.material.tile", defaultValue: "Tile")
        case "wood": String(localized: "map.material.wood", defaultValue: "Wood")
        case "wood_horizontal": String(localized: "map.material.woodHorizontal", defaultValue: "Wood (Horizontal)")
        case "wood_vertical": String(localized: "map.material.woodVertical", defaultValue: "Wood (Vertical)")
        case "carpet": String(localized: "map.material.carpet", defaultValue: "Carpet")
        case "carpet_low": String(localized: "map.material.carpetLow", defaultValue: "Carpet (Low)")
        case "carpet_high": String(localized: "map.material.carpetHigh", defaultValue: "Carpet (High)")
        default: material
        }
    }
}
