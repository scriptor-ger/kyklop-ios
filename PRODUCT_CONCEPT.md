# Product Concept: Kyklop for iOS

As of: November 18, 2026

This document describes **what** the app is and **how it feels**. The API contract, endpoints, and code structure are in [`PRODUCT_ARCHITECTURE.md`](PRODUCT_ARCHITECTURE.md); the design follows Apple's Human Interface Guidelines.

UI labels are quoted in their English form; the app is also available in German.

## Product Decision

Kyklop is a calm, native remote control for robot vacuums running Valetudo – not a second Valetudo. The app is optimized around three questions:

1. What is the robot doing right now?
2. What should it clean now?
3. Do I need to do anything?

The app works exclusively on the local home network, without an account and without a cloud. It shows only what the connected robot can actually do.

Three tabs form the permanent navigation: **Cleaning**, **Routines**, **Options**. The map is not a tab of its own but the **Area** screen, where the cleaning target is selected and the map is edited.

## 1. Information Architecture

### Level 1: Tabs

- **Cleaning:** status card, cleaning options (mode, suction level, water level), area, Start/Pause/Stop/Dock, and contextual dock state.
- **Routines:** Valetudo timers as routines – startable immediately, optionally with a schedule.
- **Options:** favorites, robot options by category, quirks, map, and robot info.

### Level 2: Contextual Details

- **Area** (from Cleaning): full-screen map for selecting rooms, a zone, or a target; via "Edit" the same map becomes the map editor.
- **Robot overview** (tap on the status card): dock with manual actions, maintenance with consumables and station components.
- **Notifications** (bell in the Cleaning toolbar): robot events as a sheet.
- **Valetudo Update** (Options toolbar): sheet with version status, changelog, and installation.
- **Robot switcher** (menu at the top left of every tab's root screen): choose the active robot or set up another one.

### Deliberately Out of Scope

Wi-Fi, MQTT, integrations, REST/Swagger, logs, debugging, voice packs, and map snapshots stay in the Valetudo web interface. For options the app does not implement itself (e.g. Do Not Disturb, voice pack), it links to Valetudo with an explanation card instead of rebuilding them.

## 2. Key User Workflows

### First-Time Setup

Onboarding (only on the very first launch): welcome screen with the three promises "Simple and Free", "Local and Private", "Favorites and More" → explanation of and request for local network access → add a robot. If access is denied, setup continues without search; the Settings app is directly reachable.

Adding a robot: the Bonjour search lists discovered Valetudo robots; alternatively, the address is entered manually, optionally with username and password. The connection is verified before saving; a custom name is optional.

### Clean the Entire Home

Cleaning → "Start". If nothing is selected in the area, "All Rooms" applies. Mode, suction level, and water level are available as pickers directly above and take effect immediately. No additional confirmation step.

### Clean Rooms, a Zone, or a Target

Cleaning → Area → segment "Rooms | Zones | Target" (supported modes only) → select on the map or via the room chips → back → "Start".

- **Rooms:** tapping a room or chip toggles it; "All Rooms" clears the selection. Room chips are sorted alphabetically.
- **Zone:** a tap places a zone, corners resize it, dragging moves it. The size is shown in meters.
- **Target:** a tap places a marker that can be moved before starting.

The selection persists until the user changes it; "Area" summarizes it on Cleaning ("3 rooms", "Zone", "Target").

### Pause, Resume, Stop

While cleaning, Cleaning shows Pause and Stop. When paused, Start resumes cleaning ("Resume"); Dock sends the robot back. When the dock itself is working (washing/drying the mop, emptying), a "Dock" section appears with a matching stop action.

### Edit the Map

Area → "Edit" → choose a layer in the title menu:

- **Rooms:** tapping a room opens rename, symbol, material, split, and hide; a second room enables joining (with confirmation).
- **Restrictions:** add, move, resize, and delete virtual walls, no-go areas, and no-mop areas.
- **Map Annotations:** threshold, curtain, ramp.

Changes to restrictions and annotations are saved together. Structural changes require the robot to be docked; the app points this out. Hidden rooms and room symbols are per-robot app settings and change nothing in Valetudo.

### Start and Manage Routines

Routines → the play button starts immediately (`execute_now`). Tapping the row or context menu → Edit (name, timer active, start time, repeat, rooms, mode, suction level, water level, passes). `+` creates a new routine. Swipe left or context menu → Delete with confirmation. The context menu also offers activating/deactivating the timer. A routine without weekdays is a purely manual routine ("No Timer").

### Options and Favorites

Options → category (General, Vacuum Behavior, Perception & Obstacles, Dock, Misc) → toggle, selection, or action directly in the row. A long press favorites an option or quirk; favorites appear at the top of the Options tab and can be operated there directly.

### Multiple Robots

Robot switcher menu → choose another robot; the interface is rebuilt for it, and the selected tab stays. If a robot's IP address changes, the search recognizes it by its Valetudo identifier and shows "New address found" with an action to apply it. Robot Info allows renaming, changing the address, and removing the robot.

### Update Valetudo

Options → update icon → available version with changelog → Check, Download, Install. The progress remains visible during the restart.

### Troubleshooting

Without a connection, a uniform "Not Connected" view replaces the content of every tab, with "Try Again". In the Options tab, Robot Info remains reachable so the address can be changed or the robot removed. Failed commands appear as an alert; the selection is kept. Consumables or station components that need attention are flagged on the status card with "Attention Required".

## 3. Screen Hierarchy

```text
App
├── Onboarding (first launch only)
│   ├── Welcome
│   ├── Local Network
│   └── Add Robot
├── Setup (without a robot, or as a sheet for additional robots)
│   ├── Discovered robots
│   └── Enter Address Manually
└── Main area (active robot)
    ├── Cleaning
    │   ├── Robot overview → Consumables → Detail · Station Components
    │   ├── Area (map: Rooms | Zones | Target)
    │   │   ├── Obstacle (sheet with photo, if supported)
    │   │   └── Edit (Rooms | Restrictions | Map Annotations)
    │   └── Notifications (sheet)
    ├── Routines
    │   └── Add/edit routine (sheet) → Repeat · Rooms
    └── Options
        ├── Favorites
        ├── Category → option detail (volume, explanation card)
        ├── Quirks
        ├── Map (display, mapping pass, reset map)
        ├── Robot Info (name, device, statistics, address, remove)
        └── Valetudo Update (sheet)
```

## 4. Navigation and State Transitions

- Native `TabView` with three stable tabs; each tab has its own `NavigationStack`.
- The active robot applies app-wide. Switching recreates the main interface; all tabs return to their root screen.
- The robot switcher menu is always at the top left, even with only one robot, because it also contains "Add Robot".
- Cleaning is state-driven: Start/Resume only when Ready, Docked, Paused, or Error; Pause during active work; Stop whenever something can be cancelled; Dock only when Ready, Paused, or Error.
- During active cleaning, the app polls the status every five seconds; otherwise when the app becomes active and via pull-to-refresh. The map in Area updates live via the event stream while it is visible.
- Exactly one selection mode is always active. Switching between Rooms, Zones, and Target keeps each selection.
- The server state remains the source of truth; after commands, the relevant data is reloaded.
- Destructive actions (delete routine, join rooms, reset map, reset consumable, remove robot, delete notification) require confirmation. Start, Pause, Stop, and Dock do not.

## 5. Main Screens

### Cleaning

```text
┌─────────────────────────────────────┐
│ ⌄ Ground Floor                   🔔 │  Robot switcher · Notifications
│ Cleaning                            │
│ ┌─────────────────────────────────┐ │
│ │ Roborock S8         Connected › │ │  → Robot overview
│ │ 🔋 87 %   Docked                │ │
│ └─────────────────────────────────┘ │
│ OPTIONS                             │
│ Mode                    Vacuum & M. │
│ Suction Level              Maximum  │
│ Water Level                 Medium  │
│                                     │
│ Area                      3 rooms › │  → Map
│                                     │
│ [ ▶ Start ]   [ ⏹ ]   [ ⌂ ]         │
│                                     │
│ DOCK (only when active)             │
│ Drying Mop                     [⏹]  │
└─────────────────────────────────────┘
  Cleaning     Routines     Options
```

The status card shows name, connection, battery, and an understandable state. Unsupported preset pickers and actions are omitted entirely.

### Area

The map fills the screen. At the top is the segment for the selection mode, at the bottom a glass panel with room chips or a hint and a clear action. In landscape, the panel sits to the right of the map. The map supports dragging, pinch zoom, double-tap zoom, and two-finger rotation with magnetic snapping. Rooms appear with a symbol or name; obstacles are tappable. "Edit" sits at the top right in the same place as "Done" in the editor.

### Routines

A list with name, weekdays, and time (local time; Valetudo stores UTC) and a play button. Active timers are marked green and sorted by next weekday and time; routines without an active timer are at the end. Empty state: "No Routines".

### Options

Native `List`: favorites (if any) → robot options (categories, quirks, map, robot info). Technical IDs, raw values, and capability names never appear; quirks get curated titles and values, unknown ones get a readable fallback.

### Robot Overview

A **Dock** section with "Empty", "Wash Mop", "Dry Mop" (depending on capability, with Stop while running) and **Maintenance** with consumables and station components. Consumables show remaining life as progress; resetting is in the detail view and requires confirmation.

## 6. Empty, Loading, Offline, and Error States

| Context | State | Presentation | Action |
|---|---|---|---|
| First launch | No robot | Onboarding | Network access, add robot |
| Later | No robot | Setup | Search or enter address |
| Setup | Network access denied | Notice | Open Settings, enter manually |
| All tabs | Unreachable | "Not Connected" with cause | Try Again |
| Options | Unreachable | as above, Robot Info remains reachable | Change address, remove robot |
| Area | Map loading | "Loading Map…" | none |
| Area | No map | "No Map" | Mapping pass under Options → Map |
| Routines | Empty | "No Routines" | `+` |
| Options | Category without content | Category is omitted | none |
| Command | Failed | Alert, selection is kept | Run again |
| Maintenance | Part depleted | Warning on status card | Robot overview |

Network errors are translated into user terms (e.g. "Sign-in required"). Technical details are never the main message.

## 7. Capability-Based Behavior

On connecting, the app reads the capabilities and shows only supported features. Capability names stay in the data/network layer and the features' capability checks.

| Capability | Product feature |
|---|---|
| `BasicControlCapability` | Start, Pause, Stop, Dock; Locate Robot |
| `MapSegmentationCapability` | Rooms mode |
| `ZoneCleaningCapability` | Zones mode |
| `GoToLocationCapability` | Target mode |
| `OperationModeControlCapability`, `FanSpeedControlCapability`, `WaterUsageControlCapability` | Mode, suction level, water level (Cleaning and Routines) |
| `ConsumableMonitoringCapability` | Maintenance, consumables |
| `AutoEmptyDockManualTriggerCapability`, `MopDockCleanManualTriggerCapability`, `MopDockDryManualTriggerCapability` | Dock actions |
| `MapSegmentRenameCapability`, `MapSegmentEditCapability`, `MapSegmentMaterialControlCapability` | Rename rooms, split/join, material |
| `CombinedVirtualRestrictionsCapability`, `MapAnnotationsCapability` | Restrictions, annotations |
| `ObstacleImagesCapability` | Obstacle photos |
| `MappingPassCapability`, `MapResetCapability` | Mapping pass, reset map |
| Control capabilities (carpet, route, obstacles, dock, speaker …) | Robot options by category |
| `QuirksCapability` | Quirks |
| `TotalStatisticsCapability` | Statistics in Robot Info |

Rules:

- Missing features are removed, not disabled.
- Server values and preset IDs are displayed through a central translation layer; unknown values get a readable fallback.
- Favorites, hidden rooms, room symbols, map rotation, and read notifications apply per robot.

## 8. Local Data

- Robot profiles (stable UUID, address, username, Valetudo identifier) in UserDefaults; passwords in the keychain, per robot.
- Per-robot settings under `RobotDefaultsKey.<name>.<UUID>`; app-wide map display settings (robot symbol, names/symbols) via `@AppStorage`.
- Routines, rooms, map, and state live exclusively in Valetudo; the app keeps no copy of its own.

## 9. Prioritization

### Implemented

- Onboarding, Bonjour search, manual setup, Basic Auth with keychain
- Multiple robots with switcher menu, recognition after an IP address change
- Cleaning with state-dependent actions, presets, and dock state
- Native map with rooms, zones, target, live updates, rotation, and obstacles
- Map editor: rename/split/join/hide rooms, material, custom room symbols, restrictions, annotations
- Routines based on Valetudo timers including manual start
- Robot options by category, quirks, favorites
- Robot overview with dock, consumables, and components
- Notifications, Robot Info with statistics, Valetudo update
- Dark Mode, Dynamic Type, VoiceOver, portrait and landscape

### Next

- App Intents for Start, Pause, Stop, Dock, and routines – built on the same semantic actions as the UI
- Small widget with status and a configurable action
- Android app based on this repo

### Later

- Actionable notifications, as far as they can be delivered reliably on the local network
- Live Activity during cleaning, provided it shows real everyday value
- Passes and order for ad-hoc room cleaning
- Remote control

## 10. Complexity Review

### Deliberately Not in the App

- No dedicated map tab; the map is a detail of the cleaning selection.
- No separate management of "saved cleanings" alongside timers; a routine without a schedule serves the same purpose.
- No network, MQTT, log, or debug settings.
- No technical capability names, raw status values, or IDs.
- No manual refresh button; pull-to-refresh and automatic updates are sufficient.

### Acceptance Rule per Element

An element stays at its current level only if it meets at least one condition: it explains the current state, starts a frequent task, helps with an acute problem, or has been explicitly favorited by the user. Everything else moves one level deeper or stays in Valetudo.

## Sources

- [Valetudo repository](https://github.com/Hypfer/Valetudo)
- Robot-specific OpenAPI documentation of each instance at `/swagger/`
