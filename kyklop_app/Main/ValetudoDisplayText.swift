// Localized display texts for raw values reported by the Valetudo API.

import Foundation

/// The kind of Valetudo value to translate; the same raw value can mean different things
/// depending on context.
enum ValetudoValueCategory {
    case robotStatus
    case batteryStatus
    case dockStatus
    case dockComponentType
    case dockComponentValue
    case operationMode
    case fanSpeed
    case waterGrade
    case consumableType
    case consumableSubtype
    case quirkOption
    case carpetSensorMode
    case mapEntityType
}

/// Maps Valetudo values to localized texts. Unknown values are turned into readable title
/// case, so new values from newer Valetudo versions still display sensibly.
enum ValetudoDisplayText {
    static func text(for rawValue: String, category: ValetudoValueCategory) -> String {
        let value = normalized(rawValue)

        switch category {
        case .robotStatus:
            return robotStatus(value)
        case .batteryStatus:
            return batteryStatus(value)
        case .dockStatus:
            return dockStatus(value)
        case .dockComponentType:
            return dockComponentType(value)
        case .dockComponentValue:
            return dockComponentValue(value)
        case .operationMode:
            return operationMode(value)
        case .fanSpeed:
            return level(value, prefix: "valetudo.fanSpeed")
        case .waterGrade:
            return level(value, prefix: "valetudo.waterGrade")
        case .consumableType:
            return consumableType(value)
        case .consumableSubtype:
            return consumableSubtype(value)
        case .quirkOption, .mapEntityType:
            return commonValue(value)
        case .carpetSensorMode:
            return carpetSensorMode(value)
        }
    }

    static func quirkTitle(id: String, fallbackTitle: String) -> String {
        ValetudoQuirkText.title(id: id, fallback: fallbackTitle)
    }

    /// Name of a consumable. Common type/subtype pairs have their own text; other pairs are
    /// combined from type and subtype, and the subtypes `none` and `all` are omitted.
    static func consumableTitle(type: String, subtype: String?) -> String {
        let normalizedType = normalized(type)
        let normalizedSubtype = subtype.map { normalized($0) }

        switch (normalizedType, normalizedSubtype) {
        case ("brush", "main"):
            return String(localized: "valetudo.consumable.mainBrush", defaultValue: "Main Brush")
        case ("brush", "side"):
            return String(localized: "valetudo.consumable.sideBrush", defaultValue: "Side Brush")
        case ("brush", "secondary"):
            return String(localized: "valetudo.consumable.secondaryBrush", defaultValue: "Secondary Brush")
        case ("brush", "side_left"), ("brush", "left"):
            return String(localized: "valetudo.consumable.leftBrush", defaultValue: "Left Brush")
        case ("brush", "side_right"), ("brush", "right"):
            return String(localized: "valetudo.consumable.rightBrush", defaultValue: "Right Brush")
        case ("filter", "main"):
            return String(localized: "valetudo.consumable.mainFilter", defaultValue: "Main Filter")
        case ("cleaning", "sensor"):
            return String(localized: "valetudo.consumable.sensorCleaning", defaultValue: "Sensor Cleaning")
        default:
            break
        }

        let typeText = text(for: normalizedType, category: .consumableType)
        guard let normalizedSubtype, !["none", "all"].contains(normalizedSubtype) else {
            return typeText
        }

        let subtypeText = text(for: normalizedSubtype, category: .consumableSubtype)
        return String(
            localized: "valetudo.consumable.typeAndSubtype",
            defaultValue: "\(typeText) – \(subtypeText)",
            comment: "A fallback consumable name composed of its type, an en dash, and its position or subtype."
        )
    }

    /// Note for parts that manufacturers schedule for replacement; `nil` for cleaning
    /// reminders and refills.
    static func consumableReplacementNote(type: String) -> String? {
        switch normalized(type) {
        case "brush", "filter", "mop":
            String(
                localized: "valetudo.consumable.replacementNote",
                defaultValue: "Manufacturers recommend replacing many parts at fixed intervals. Depending on its condition, cleaning the part thoroughly may be enough."
            )
        default:
            nil
        }
    }

    /// General explanation of a consumable and where it is typically found on the robot or
    /// dock; `nil` for types without a description.
    static func consumableDescription(type: String, subtype: String?) -> String? {
        let normalizedType = normalized(type)
        let normalizedSubtype = subtype.map { normalized($0) }

        switch (normalizedType, normalizedSubtype) {
        case ("brush", "main"):
            return String(
                localized: "valetudo.consumable.mainBrush.description",
                defaultValue: "Usually the large rotating roller brush on the underside of the robot, typically between the wheels. It loosens dirt and carries it into the dustbin. Hair wrapped around it should be removed regularly."
            )
        case ("brush", "secondary"):
            // Model-specific part (e.g. the roller mop fluffer of MOVA robots); no generic description fits.
            return nil
        case ("brush", _):
            return String(
                localized: "valetudo.consumable.sideBrush.description",
                defaultValue: "Usually a small rotating brush at the front edge of the robot's underside; some models have one on each side. It sweeps dirt out of corners and along walls toward the main brush."
            )
        case ("filter", _):
            return String(
                localized: "valetudo.consumable.filter.description",
                defaultValue: "Typically sits in the robot's dustbin, usually at its opening or under its lid. It keeps fine dust from being blown out with the exhaust air and should generally be tapped clean regularly and kept dry."
            )
        case ("mop", _):
            return String(
                localized: "valetudo.consumable.mop.description",
                defaultValue: "Depending on the model, mop pads or rotating mop discs, typically at the rear of the robot's underside. They wipe the floor while mopping and wear out over time."
            )
        case ("cleaning", "sensor"):
            return String(
                localized: "valetudo.consumable.sensorCleaning.description",
                defaultValue: "Usually not a part to replace, but a reminder to wipe the robot's sensors with a soft, dry cloth. These typically include the cliff sensors on the underside, the obstacle sensors at the front and the charging contacts."
            )
        case ("cleaning", "wheel"):
            return String(
                localized: "valetudo.consumable.wheelCleaning.description",
                defaultValue: "A reminder to clean the small caster wheel, usually at the front of the robot's underside, where hair and dirt tend to collect."
            )
        case ("detergent", _):
            return String(
                localized: "valetudo.consumable.detergent.description",
                defaultValue: "Cleaning solution that is typically added to the mopping water automatically. Depending on the model, its container is usually in the dock or in the robot's water tank."
            )
        default:
            return nil
        }
    }

    private static func robotStatus(_ value: String) -> String {
        switch value {
        case "error": String(localized: "valetudo.robotStatus.error", defaultValue: "Error")
        case "docked": String(localized: "valetudo.robotStatus.docked", defaultValue: "Docked")
        case "idle": String(localized: "valetudo.robotStatus.idle", defaultValue: "Idle")
        case "returning": String(localized: "valetudo.robotStatus.returning", defaultValue: "Returning to Dock")
        case "cleaning": String(localized: "valetudo.robotStatus.cleaning", defaultValue: "Cleaning")
        case "paused": String(localized: "valetudo.robotStatus.paused", defaultValue: "Paused")
        case "manual_control": String(localized: "valetudo.robotStatus.manualControl", defaultValue: "Manual Control")
        case "moving": String(localized: "valetudo.robotStatus.moving", defaultValue: "Moving")
        case "segment_cleaning": String(localized: "valetudo.robotStatus.segmentCleaning", defaultValue: "Cleaning Rooms")
        case "zone_cleaning": String(localized: "valetudo.robotStatus.zoneCleaning", defaultValue: "Cleaning Zone")
        case "spot_cleaning": String(localized: "valetudo.robotStatus.spotCleaning", defaultValue: "Spot Cleaning")
        case "unknown": String(localized: "valetudo.common.unknown", defaultValue: "Unknown")
        default: fallback(value)
        }
    }

    private static func batteryStatus(_ value: String) -> String {
        switch value {
        case "charging": String(localized: "valetudo.batteryStatus.charging", defaultValue: "Charging")
        case "discharging": String(localized: "valetudo.batteryStatus.discharging", defaultValue: "On Battery")
        case "charged": String(localized: "valetudo.batteryStatus.charged", defaultValue: "Charged")
        case "none": String(localized: "valetudo.common.none", defaultValue: "None")
        default: fallback(value)
        }
    }

    private static func dockStatus(_ value: String) -> String {
        switch value {
        case "error": String(localized: "valetudo.dockStatus.error", defaultValue: "Error")
        case "idle": String(localized: "valetudo.dockStatus.idle", defaultValue: "Idle")
        case "pause", "paused": String(localized: "valetudo.dockStatus.paused", defaultValue: "Paused")
        case "emptying": String(localized: "valetudo.dockStatus.emptying", defaultValue: "Emptying")
        case "cleaning": String(localized: "valetudo.dockStatus.cleaning", defaultValue: "Cleaning")
        case "drying": String(localized: "valetudo.dockStatus.drying", defaultValue: "Drying")
        default: fallback(value)
        }
    }

    private static func dockComponentType(_ value: String) -> String {
        switch value {
        case "dust_bag", "dustbag": String(localized: "valetudo.dockComponent.dustBag", defaultValue: "Dust Bag")
        case "detergent": String(localized: "valetudo.consumable.detergent", defaultValue: "Detergent")
        case "water_tank_clean": String(localized: "valetudo.dockComponent.cleanWaterTank", defaultValue: "Clean Water Tank")
        case "water_tank_dirty": String(localized: "valetudo.dockComponent.wastewaterTank", defaultValue: "Wastewater Tank")
        case "mop_cleaning": String(localized: "valetudo.dockComponent.mopCleaning", defaultValue: "Mop Cleaning")
        default: fallback(value)
        }
    }

    private static func dockComponentValue(_ value: String) -> String {
        switch value {
        case "ok": String(localized: "valetudo.componentState.ok", defaultValue: "OK")
        case "missing": String(localized: "valetudo.componentState.missing", defaultValue: "Missing")
        case "empty": String(localized: "valetudo.componentState.empty", defaultValue: "Empty")
        case "full": String(localized: "valetudo.componentState.full", defaultValue: "Full")
        case "unknown": String(localized: "valetudo.common.unknown", defaultValue: "Unknown")
        default: fallback(value)
        }
    }

    private static func operationMode(_ value: String) -> String {
        switch value {
        case "vacuum": String(localized: "valetudo.operationMode.vacuum", defaultValue: "Vacuum")
        case "mop": String(localized: "valetudo.operationMode.mop", defaultValue: "Mop")
        case "vacuum_and_mop": String(localized: "valetudo.operationMode.vacuumAndMop", defaultValue: "Vacuum & Mop")
        case "vacuum_then_mop": String(localized: "valetudo.operationMode.vacuumThenMop", defaultValue: "Vacuum, Then Mop")
        default: fallback(value)
        }
    }

    /// Shared level texts for fan speed and water grade.
    private static func level(_ value: String, prefix: String) -> String {
        _ = prefix
        return switch value {
        case "off": String(localized: "valetudo.level.off", defaultValue: "Off")
        case "min": String(localized: "valetudo.level.minimum", defaultValue: "Minimum")
        case "low": String(localized: "valetudo.level.low", defaultValue: "Low")
        case "medium": String(localized: "valetudo.level.medium", defaultValue: "Medium")
        case "high": String(localized: "valetudo.level.high", defaultValue: "High")
        case "turbo": String(localized: "valetudo.level.turbo", defaultValue: "Turbo")
        case "max": String(localized: "valetudo.level.maximum", defaultValue: "Maximum")
        default: fallback(value)
        }
    }

    private static func consumableType(_ value: String) -> String {
        switch value {
        case "brush": String(localized: "valetudo.consumable.brush", defaultValue: "Brush")
        case "filter": String(localized: "valetudo.consumable.filter", defaultValue: "Filter")
        case "mop": String(localized: "valetudo.consumable.mop", defaultValue: "Mop")
        case "cleaning": String(localized: "valetudo.consumable.cleaning", defaultValue: "Cleaning")
        case "sensor": String(localized: "valetudo.consumable.sensor", defaultValue: "Sensor")
        case "detergent": String(localized: "valetudo.consumable.detergent", defaultValue: "Detergent")
        default: fallback(value)
        }
    }

    private static func consumableSubtype(_ value: String) -> String {
        switch value {
        case "main": String(localized: "valetudo.consumableSubtype.main", defaultValue: "main")
        case "side": String(localized: "valetudo.consumableSubtype.side", defaultValue: "side")
        case "secondary": String(localized: "valetudo.consumableSubtype.secondary", defaultValue: "secondary")
        case "side_left": String(localized: "valetudo.consumableSubtype.left", defaultValue: "left")
        case "side_right": String(localized: "valetudo.consumableSubtype.right", defaultValue: "right")
        default: fallback(value)
        }
    }

    private static func commonValue(_ value: String) -> String {
        switch value {
        case "true", "enabled", "on": String(localized: "valetudo.common.enabled", defaultValue: "Enabled")
        case "false", "disabled", "off": String(localized: "valetudo.common.disabled", defaultValue: "Disabled")
        case "select_to_trigger": String(localized: "valetudo.common.run", defaultValue: "Run")
        case "none": String(localized: "valetudo.common.none", defaultValue: "None")
        default: fallback(value)
        }
    }

    private static func carpetSensorMode(_ value: String) -> String {
        switch value {
        case "lift": String(localized: "valetudo.carpetSensorMode.lift", defaultValue: "Lift Mops")
        case "avoid": String(localized: "valetudo.carpetSensorMode.avoid", defaultValue: "Avoid Carpets")
        case "detach": String(localized: "valetudo.carpetSensorMode.detach", defaultValue: "Detach Mops")
        case "off": String(localized: "valetudo.carpetSensorMode.off", defaultValue: "Ignore Carpets")
        default: fallback(value)
        }
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Turns an unknown raw value such as `vacuum_and_mop` into `Vacuum & Mop`.
    private static func fallback(_ value: String) -> String {
        value
            .replacingOccurrences(of: "_and_", with: " & ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { word in
                let lowercased = word.lowercased()
                return lowercased == "&" ? "&" : lowercased.prefix(1).uppercased() + lowercased.dropFirst()
            }
            .joined(separator: " ")
    }
}
