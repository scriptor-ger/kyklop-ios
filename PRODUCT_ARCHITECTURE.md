# Kyklop – Product and App Architecture

## Product Boundary

The app is a calm remote control for recurring tasks. Valetudo remains the tool for setup, diagnostics, and infrequent changes. A feature belongs in the app only if it is needed regularly, on the go or in everyday use.

In the app: start, pause, stop, dock, status, battery, live map, rooms, zones, target point, cleaning parameters, routines, consumables, relevant dock actions, and actionable errors.

In Valetudo: Wi-Fi, MQTT, logs, debugging, voice packs, map snapshots, and special mapping functions.

## Information Architecture

### Home

- Status and battery as a calm header
- one dominant, state-dependent primary action
- when idle: "Clean entire home"
- while cleaning: Pause, Stop, and "Open map"
- pinned routines and favorites
- quick actions for rooms, zones, and dock
- cleaning parameters in a bottom sheet

### Map

- The map takes up the available space
- the bottom control area contains only the modes "Rooms", "Zone", and "Target" supported by the robot
- rooms are selected directly and then started together
- a zone is modeled as a movable and resizable overlay
- target sets a destination and asks for a clear confirmation before sending
- "Edit" switches the same map into edit mode: rename, split, and join rooms, floor material, restrictions, and annotations
- Reset map and mapping pass are located under Options → Map

### Routines

- Valetudo timers are called routines
- a routine bundles target, suction level, water, passes, and an optional schedule
- disabled timers remain manually startable routines
- context menu: Start, Pin to Home, Edit, Delete

### Robot

- Status, battery, and dock
- cleaning parameters
- consumables with remaining time and reset only after confirmation
- relevant dock actions and favorited quirks
- link to the Valetudo web interface for advanced settings

## Core User Flows

1. Full cleaning: Home → primary action → cleaning runs → Home reduces to Pause, Stop, and Map.
2. Room cleaning: Map → tap rooms → optionally open settings → "Clean selected rooms".
3. Zone cleaning: Map → Zone → draw a rectangle → move/resize → start.
4. Target point: Map → Target → tap destination → confirm → robot drives off.
5. Routine: Routines → choose routine → start immediately; the schedule is an optional property of the same routine.
6. Error: understandable cause → concrete next action → technical details only via the Valetudo link.

## API Contract

Valetudo provides the authoritative, robot-specific OpenAPI documentation at `/swagger/`. The app first reads `GET /api/v2/robot/capabilities` and then shows only supported features. Capability names stay exclusively in the data/network layer and in the features' capability checks.

All requests go through `ValetudoHTTP` (`Main/ValetudoHTTP.swift`):

- An address without a scheme becomes `http://…`; only `http`/`https` with a host are valid.
- Basic Auth as soon as a username or password is set; the password is stored in the keychain.
- Timeout 15 s, 60 s for the map and obstacle photos, 300 s for the map stream.
- A GET is retried once after `networkConnectionLost`/`cannotConnectToHost`.
- 401/403 → "Sign-in required", other non-2xx codes → server error with status code.

Endpoints used (all under `/api/v2`):

| Area | Method and path |
| --- | --- |
| Status | `GET robot/state/attributes` |
| Robot | `GET robot`, `GET valetudo/version`, `GET robot/capabilities` |
| Map | `GET robot/state/map`, `GET robot/state/map/sse` (event `MapUpdated`) |
| Rooms | `GET robot/capabilities/MapSegmentationCapability` (room list without map), `PUT …` with `start_segment_action` |
| Zone, target | `PUT robot/capabilities/ZoneCleaningCapability` (`start_zones_action`), `PUT robot/capabilities/GoToLocationCapability` (`goto`) |
| Control | `PUT robot/capabilities/{Capability}` with `{"action": …}`, e.g. `BasicControlCapability`, dock triggers, `MapResetCapability`, `MappingPassCapability` |
| Presets | `GET …/{Capability}/presets`, `PUT …/{Capability}/preset` for suction level, water, mode |
| Options | `GET`/`PUT robot/capabilities/{Capability}` for toggle and selection options, `SpeakerVolumeControlCapability`, `CarpetSensorModeControlCapability/properties` |
| Map editing | `MapSegmentRenameCapability`, `MapSegmentEditCapability` (`join_segments`, `split_segment`), `MapSegmentMaterialControlCapability` (+ `/properties`), `CombinedVirtualRestrictionsCapability` (+ `/properties`), `MapAnnotationsCapability` (+ `/properties`) |
| Obstacles | `GET robot/capabilities/ObstacleImagesCapability/img/{id}` |
| Routines | `GET`/`POST timers`, `PUT`/`DELETE timers/{id}`, `PUT timers/{id}/action` (`execute_now`), `GET timers/properties` |
| Consumables | `GET robot/capabilities/ConsumableMonitoringCapability` (+ `/properties`), `PUT …/{type}[/{subType}]` (`reset`) |
| Events | `GET events` |
| Statistics | `GET robot/capabilities/TotalStatisticsCapability` |
| Quirks | `GET`/`PUT robot/capabilities/QuirksCapability` |
| Update | `GET updater/state`, `PUT updater` (`check`, `download`, `apply`); new versions via Valetudo's GitHub releases |

## App Structure

```text
MyApp
└── ContentView (Onboarding / Setup / MainTabView)
    └── MainTabView
        ├── Cleaning    (Reinigung/: HomeView, CleaningConfigurationView, consumables, events)
        ├── Routines    (Routinen/: TimerListView, TimerDetailView)
        └── Options     (Optionen/: RobotView, robot, map, and quirk options, update)

RobotStore (@Observable)         configured robots, active robot, onboarding
RobotDiscovery                    Bonjour search for `_valetudo._tcp`
RobotConnection (@Observable)    status, capabilities, rooms, routines, consumables, commands
ValetudoMapStore (@Observable)   full map including live updates, only while it is displayed
ValetudoClient (Sendable)        typed endpoints (Main/ValetudoClient.swift, Karte/ValetudoMapStore.swift)
ValetudoHTTP                      the only transport layer
CredentialStore                   passwords in the keychain, per robot
```

`RobotConnection` deliberately does not load the full map, only the room list. The map is loaded and held exclusively by `ValetudoMapStore`.

Per-robot settings are stored in UserDefaults under `RobotDefaultsKey.<name>.<robot UUID>` (see `Main/RobotStore.swift`). A port should use the same names.

Views receive small, semantic values and actions. REST paths, raw status values, and capability names are not passed into reusable UI components.

## Implementation Steps

1. ✅ Navigation and basic map screen, room cleaning, and state-dependent home action.
2. ✅ Exact zone/go-to commands and interactive map coordinates.
3. ✅ Abstract timers into routines, manual start, and home favorites.
4. ✅ Consumables and error events.
5. Build widgets and App Intents only on top of stable semantic actions.
6. Android app based on this repo.
