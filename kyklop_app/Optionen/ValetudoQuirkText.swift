// Localized titles, descriptions and option values for Valetudo quirks.

import Foundation

/// Translations of Valetudo quirk texts, keyed by the quirk's stable UUID. The English
/// default values are taken from Valetudo; unknown quirks fall back to the text Valetudo sends.
enum ValetudoQuirkText {
    static func title(id: String, fallback: String) -> String {
        switch id {
        case "977c5972-1f12-4ef1-9622-ce71fd085193":
            String(localized: "quirk.977c5972-1f12-4ef1-9622-ce71fd085193.title", defaultValue: "Button LEDs")
        case "061b826c-417c-46a0-b6ad-807260cd4f70":
            String(localized: "quirk.061b826c-417c-46a0-b6ad-807260cd4f70.title", defaultValue: "Vacuum only around the edges")
        case "f8cb91ab-a47a-445f-b300-0aac0d4937c0":
            String(localized: "quirk.f8cb91ab-a47a-445f-b300-0aac0d4937c0.title", defaultValue: "Carpet Mode Sensitivity")
        case "6afbb882-c4c4-4672-b008-887454e6e0d1":
            String(localized: "quirk.6afbb882-c4c4-4672-b008-887454e6e0d1.title", defaultValue: "Mop Only")
        case "a6709b18-57af-4e11-8b4c-8ae33147ab34":
            String(localized: "quirk.a6709b18-57af-4e11-8b4c-8ae33147ab34.title", defaultValue: "Mop Cleaning Frequency")
        case "7f97b603-967f-44f0-9dfb-35bcdc21f433":
            String(localized: "quirk.7f97b603-967f-44f0-9dfb-35bcdc21f433.title", defaultValue: "Wastewater UV Treatment")
        case "a2a03d42-c710-45e5-b53a-4bc62778589f":
            String(localized: "quirk.a2a03d42-c710-45e5-b53a-4bc62778589f.title", defaultValue: "Detergent")
        case "66adac0f-0a16-4049-b6ac-080ef702bb39":
            String(localized: "quirk.66adac0f-0a16-4049-b6ac-080ef702bb39.title", defaultValue: "Pre-Wet Mops")
        case "ae753798-aa4f-4b35-a60c-91e7e5ae76f3":
            String(localized: "quirk.ae753798-aa4f-4b35-a60c-91e7e5ae76f3.title", defaultValue: "Mop Dock Auto Repair")
        case "86094736-d66e-40c3-807c-3f5ef33cbf09":
            String(localized: "quirk.86094736-d66e-40c3-807c-3f5ef33cbf09.title", defaultValue: "Water Hookup Test")
        case "3e1b0851-3a5a-4943-bea6-dea3d7284bff":
            String(localized: "quirk.3e1b0851-3a5a-4943-bea6-dea3d7284bff.title", defaultValue: "Drain internal water tank")
        case "8f6a7013-794e-40d9-9bbe-8fdeed7c0b9d":
            String(localized: "quirk.8f6a7013-794e-40d9-9bbe-8fdeed7c0b9d.title", defaultValue: "Edge Extension: Frequency")
        case "9450a668-88d7-4ff3-9455-a78b485fb33b":
            String(localized: "quirk.9450a668-88d7-4ff3-9455-a78b485fb33b.title", defaultValue: "Deep carpet cleaning")
        case "2d4ce805-ebf7-4dcf-b919-c5fe4d4f2de3":
            String(localized: "quirk.2d4ce805-ebf7-4dcf-b919-c5fe4d4f2de3.title", defaultValue: "Mop Dock Mop Wash Intensity")
        case "e560d60c-76de-4ccc-8c01-8ccbcece850e":
            String(localized: "quirk.e560d60c-76de-4ccc-8c01-8ccbcece850e.title", defaultValue: "Edge Extension: Side Brush")
        case "4a52e16b-3c73-479d-b308-7f0bbdde0884":
            String(localized: "quirk.4a52e16b-3c73-479d-b308-7f0bbdde0884.title", defaultValue: "Detach Mops")
        case "42c7db4b-2cad-4801-a526-44de8944a41f":
            String(localized: "quirk.42c7db4b-2cad-4801-a526-44de8944a41f.title", defaultValue: "Mop Dock Cleaning Process")
        case "d23d7e7e-ef74-42a6-8a0a-4163742e437b":
            String(localized: "quirk.d23d7e7e-ef74-42a6-8a0a-4163742e437b.title", defaultValue: "Side Brush on Carpet")
        case "3d6cd658-c72a-48d9-ba54-38cf2d26e2f6":
            String(localized: "quirk.3d6cd658-c72a-48d9-ba54-38cf2d26e2f6.title", defaultValue: "Carpet First")
        case "a09a213f-703d-4b3e-aafe-af55356f2c45":
            String(localized: "quirk.a09a213f-703d-4b3e-aafe-af55356f2c45.title", defaultValue: "ErP Power Saving")
        case "afa79ff9-2078-4d39-b960-c61c2baa42b1":
            String(localized: "quirk.afa79ff9-2078-4d39-b960-c61c2baa42b1.title", defaultValue: "Charging Limit")
        case "78d15359-c431-4602-99ed-17fd74a6d91d":
            String(localized: "quirk.78d15359-c431-4602-99ed-17fd74a6d91d.title", defaultValue: "Dustbag Auto-Drying")
        case "9e194ec7-bc25-4187-8163-b796f213c3c3":
            String(localized: "quirk.9e194ec7-bc25-4187-8163-b796f213c3c3.title", defaultValue: "Dustbag Drying")
        case "15f0a896-c563-4560-b897-a586bd33a312":
            String(localized: "quirk.15f0a896-c563-4560-b897-a586bd33a312.title", defaultValue: "Obstacle Retry Clean Later")
        case "a8fcf6a3-80ed-4149-89ef-d81936b8e080":
            String(localized: "quirk.a8fcf6a3-80ed-4149-89ef-d81936b8e080.title", defaultValue: "Hurdle Crossing Mode")
        case "3cdbd667-0729-4b18-8aa0-74dfc613e1c3":
            String(localized: "quirk.3cdbd667-0729-4b18-8aa0-74dfc613e1c3.title", defaultValue: "Automatic Lidar Tower Retraction")
        case "be8d6b24-65e0-42ce-8ee4-3739c407c988":
            String(localized: "quirk.be8d6b24-65e0-42ce-8ee4-3739c407c988.title", defaultValue: "Status LED")
        case "017c40b7-dc24-48e8-a6e0-19d66528fa6d":
            String(localized: "quirk.017c40b7-dc24-48e8-a6e0-19d66528fa6d.title", defaultValue: "Fan Speed Turbo")
        case "b4ca6500-a461-49cb-966a-4726a33ad3df":
            String(localized: "quirk.b4ca6500-a461-49cb-966a-4726a33ad3df.title", defaultValue: "Mop Dock Mop Cleaning Mode")
        case "c50d98fb-7e29-4d09-a577-70c95ac33239":
            String(localized: "quirk.c50d98fb-7e29-4d09-a577-70c95ac33239.title", defaultValue: "Mop Dock Mop Cleaning Frequency")
        case "57ffd1d3-306e-4451-b89c-934ec917fe7e":
            String(localized: "quirk.57ffd1d3-306e-4451-b89c-934ec917fe7e.title", defaultValue: "Button LEDs")
        case "1daf5179-0689-48a5-8f1b-0a23e11836dc":
            String(localized: "quirk.1daf5179-0689-48a5-8f1b-0a23e11836dc.title", defaultValue: "Status LED")
        case "3e467ac1-7d14-4e66-b09b-8d0554a3194e":
            String(localized: "quirk.3e467ac1-7d14-4e66-b09b-8d0554a3194e.title", defaultValue: "Manual map segment trigger")
        case "afa83002-87db-43bb-b8ff-e4b38863a5d3":
            String(localized: "quirk.afa83002-87db-43bb-b8ff-e4b38863a5d3.title", defaultValue: "Hair Cutting")
        case "224b6a0a-1a51-48d7-9d4d-61645399d368":
            String(localized: "quirk.224b6a0a-1a51-48d7-9d4d-61645399d368.title", defaultValue: "Hair Cutting Turbo")
        case "75af01c4-5c24-4cb3-9619-41b46b6ce333":
            String(localized: "quirk.75af01c4-5c24-4cb3-9619-41b46b6ce333.title", defaultValue: "AI Obstacle Classification")
        case "96a98473-d60c-4ed9-8ef4-b71f023085a0":
            String(localized: "quirk.96a98473-d60c-4ed9-8ef4-b71f023085a0.title", defaultValue: "Quiet Auto-Empty")
        case "ef7a7a7f-370b-485d-80fb-704206a9b354":
            String(localized: "quirk.ef7a7a7f-370b-485d-80fb-704206a9b354.title", defaultValue: "Cliff Sensors")
        case "4b100fec-08d5-4227-9edf-eb0198d6ea20":
            String(localized: "quirk.4b100fec-08d5-4227-9edf-eb0198d6ea20.title", defaultValue: "Carpet First")
        case "d2ad3f99-c1b0-4195-9a98-4f13bdb0f1e8":
            String(localized: "quirk.d2ad3f99-c1b0-4195-9a98-4f13bdb0f1e8.title", defaultValue: "Deep Carpet Cleaning")
        case "f3ff1c65-9fe7-4312-b196-83ce91107fe8":
            String(localized: "quirk.f3ff1c65-9fe7-4312-b196-83ce91107fe8.title", defaultValue: "Increased Carpet Avoidance")
        case "d4688a29-a6e4-43c2-ab3a-08ddae40655c":
            String(localized: "quirk.d4688a29-a6e4-43c2-ab3a-08ddae40655c.title", defaultValue: "Stain Cleaning")
        case "12ec228f-6aae-4ba1-b85a-aa090ae4eb3e":
            String(localized: "quirk.12ec228f-6aae-4ba1-b85a-aa090ae4eb3e.title", defaultValue: "Mop Cleaning Frequency")
        case "c0ccbdfe-c942-41ac-a770-ad1efdc98f8b":
            String(localized: "quirk.c0ccbdfe-c942-41ac-a770-ad1efdc98f8b.title", defaultValue: "Mop Dock Mop Wash Intensity")
        case "8aa6f147-dbcc-44f6-a9f9-2a7f4fb59c7e":
            String(localized: "quirk.8aa6f147-dbcc-44f6-a9f9-2a7f4fb59c7e.title", defaultValue: "Mop Dock Self-cleaning Frequency")
        case "2fa33876-f5ad-444d-9084-d51eb7be4670":
            String(localized: "quirk.2fa33876-f5ad-444d-9084-d51eb7be4670.title", defaultValue: "Threshold Recognition")
        case "17d539ff-51d3-49be-8b9e-29aa1e9c8d39":
            String(localized: "quirk.17d539ff-51d3-49be-8b9e-29aa1e9c8d39.title", defaultValue: "Threshold Boost")
        default: fallback
        }
    }

    static func description(id: String, fallback: String) -> String {
        switch id {
        case "977c5972-1f12-4ef1-9622-ce71fd085193":
            String(localized: "quirk.977c5972-1f12-4ef1-9622-ce71fd085193.description", defaultValue: "Setting this to \"off\" will turn off the button LEDs.")
        case "061b826c-417c-46a0-b6ad-807260cd4f70":
            String(localized: "quirk.061b826c-417c-46a0-b6ad-807260cd4f70.description", defaultValue: "When enabled, vacuum only around the edges of the room. This only works in \"Vacuum\" mode. It will be disabled after the next cleaning operation.")
        case "f8cb91ab-a47a-445f-b300-0aac0d4937c0":
            String(localized: "quirk.f8cb91ab-a47a-445f-b300-0aac0d4937c0.description", defaultValue: "Depending on the type of carpet in your home, the carpet mode might not trigger as expected. This tunable can help in these situations.")
        case "6afbb882-c4c4-4672-b008-887454e6e0d1":
            String(localized: "quirk.6afbb882-c4c4-4672-b008-887454e6e0d1.description", defaultValue: "Disable the vacuum functionality when the mop pads are attached.")
        case "a6709b18-57af-4e11-8b4c-8ae33147ab34":
            String(localized: "quirk.a6709b18-57af-4e11-8b4c-8ae33147ab34.description", defaultValue: "Determine how often the robot should clean and re-wet its mopping pads during a cleanup.")
        case "7f97b603-967f-44f0-9dfb-35bcdc21f433":
            String(localized: "quirk.7f97b603-967f-44f0-9dfb-35bcdc21f433.description", defaultValue: "Disinfect the waste water tank after each successful cleanup using the in-built UV-C light.")
        case "a2a03d42-c710-45e5-b53a-4bc62778589f":
            String(localized: "quirk.a2a03d42-c710-45e5-b53a-4bc62778589f.description", defaultValue: "Select if the Dock should automatically add detergent to the water")
        case "66adac0f-0a16-4049-b6ac-080ef702bb39":
            String(localized: "quirk.66adac0f-0a16-4049-b6ac-080ef702bb39.description", defaultValue: "Select \"dry\" if you don't want the dock to wet the mops before cleaning. This can be useful if there's a spill that you want to mop up.")
        case "ae753798-aa4f-4b35-a60c-91e7e5ae76f3":
            String(localized: "quirk.ae753798-aa4f-4b35-a60c-91e7e5ae76f3.description", defaultValue: "If the mops don't stay wet during cleaning, there might be air in the system,preventing the water tank in the robot from being filled. In that case, try running this a few times.")
        case "86094736-d66e-40c3-807c-3f5ef33cbf09":
            String(localized: "quirk.86094736-d66e-40c3-807c-3f5ef33cbf09.description", defaultValue: "Test if the permanent water hookup has been installed correctly. Listen to the robots' voice prompts for status updates. If errors should occur, they will be raised as ValetudoEvents.")
        case "3e1b0851-3a5a-4943-bea6-dea3d7284bff":
            String(localized: "quirk.3e1b0851-3a5a-4943-bea6-dea3d7284bff.description", defaultValue: "Drain the internal water tank of the robot into the dock. This can be useful if the robot is to be transported or stored for a while. May take up to 3 minutes.")
        case "8f6a7013-794e-40d9-9bbe-8fdeed7c0b9d":
            String(localized: "quirk.8f6a7013-794e-40d9-9bbe-8fdeed7c0b9d.description", defaultValue: "Select when/how often mop and side brush (each when enabled) should be extended to increase coverage in corners and close to walls.")
        case "9450a668-88d7-4ff3-9455-a78b485fb33b":
            String(localized: "quirk.9450a668-88d7-4ff3-9455-a78b485fb33b.description", defaultValue: "When enabled, the robot will automatically slowly clean detected carpets with twice the cleanup passes in alternating directions.")
        case "2d4ce805-ebf7-4dcf-b919-c5fe4d4f2de3":
            String(localized: "quirk.2d4ce805-ebf7-4dcf-b919-c5fe4d4f2de3.description", defaultValue: "Higher settings mean more water and longer wash cycles.")
        case "e560d60c-76de-4ccc-8c01-8ccbcece850e":
            String(localized: "quirk.e560d60c-76de-4ccc-8c01-8ccbcece850e.description", defaultValue: "Automatically extend the side brush to further reach into corners or below furniture.")
        case "4a52e16b-3c73-479d-b308-7f0bbdde0884":
            String(localized: "quirk.4a52e16b-3c73-479d-b308-7f0bbdde0884.description", defaultValue: "When enabled, the robot will leave the mop pads in the dock when running a vacuum-only cleanup.")
        case "42c7db4b-2cad-4801-a526-44de8944a41f":
            String(localized: "quirk.42c7db4b-2cad-4801-a526-44de8944a41f.description", defaultValue: "Trigger a manual base cleaning. The robot needs to be docked. Keep a brush ready and follow the instructions the robot will give you.")
        case "d23d7e7e-ef74-42a6-8a0a-4163742e437b":
            String(localized: "quirk.d23d7e7e-ef74-42a6-8a0a-4163742e437b.description", defaultValue: "Select if the side brush should spin when cleaning carpets.")
        case "3d6cd658-c72a-48d9-ba54-38cf2d26e2f6":
            String(localized: "quirk.3d6cd658-c72a-48d9-ba54-38cf2d26e2f6.description", defaultValue: "When enabled, the robot will first clean all carpet areas before then continuing with the rest of the cleanup.")
        case "a09a213f-703d-4b3e-aafe-af55356f2c45":
            String(localized: "quirk.a09a213f-703d-4b3e-aafe-af55356f2c45.description", defaultValue: "When enabled, to comply with EU Regulation 2023/826, the robot will aggressively powersave. The way they've implemented it cut corners, leading to it being quite hard on the battery, constantly looping through letting it run down ~\(0.07, format: .percent), then recharging. From my understanding, this is worse than just idling with a fully charged battery. I thus highly recommend turning this off. The miniscule power savings are not worth the extra spending of having to buy a new battery.")
        case "afa79ff9-2078-4d39-b960-c61c2baa42b1":
            String(localized: "quirk.afa79ff9-2078-4d39-b960-c61c2baa42b1.description", defaultValue: "Only charge the battery to the specified SoC. May increase battery longevity.")
        case "78d15359-c431-4602-99ed-17fd74a6d91d":
            String(localized: "quirk.78d15359-c431-4602-99ed-17fd74a6d91d.description", defaultValue: "When enabled, the robot will dry the dustbag after every mopping cleanup. Unless you live in super humid climates, this doesn't make sense probably \(0.98, format: .percent) of the time, wasting almost an additional 200Wh after every single cleanup. I highly recommend turning this off and only using the dustbag drying as needed (if at all).")
        case "9e194ec7-bc25-4187-8163-b796f213c3c3":
            String(localized: "quirk.9e194ec7-bc25-4187-8163-b796f213c3c3.description", defaultValue: "Control the dustbag drying feature and observe its state.")
        case "15f0a896-c563-4560-b897-a586bd33a312":
            String(localized: "quirk.15f0a896-c563-4560-b897-a586bd33a312.description", defaultValue: "When enabled, the robot will skip cleaning around temporary obstacles such as humans or pets and come back to those areas later, assuming that the obstacle will then be gone.")
        case "a8fcf6a3-80ed-4149-89ef-d81936b8e080":
            String(localized: "quirk.a8fcf6a3-80ed-4149-89ef-d81936b8e080.description", defaultValue: "Select if the robot should cross hurdles, thresholds and similar either with both wheels at the same time, or one after the other.")
        case "3cdbd667-0729-4b18-8aa0-74dfc613e1c3":
            String(localized: "quirk.3cdbd667-0729-4b18-8aa0-74dfc613e1c3.description", defaultValue: "Decide if and how the robot should retract its Lidar tower to fit below low furniture. \"aggressive\" leaves little safety margin, which leads to better coverage but also occasional top scratches on the robot.")
        case "be8d6b24-65e0-42ce-8ee4-3739c407c988":
            String(localized: "quirk.be8d6b24-65e0-42ce-8ee4-3739c407c988.description", defaultValue: "Setting this to \"off\" will turn off the status indicator LED. Only applies during cleanups for some reason.")
        case "017c40b7-dc24-48e8-a6e0-19d66528fa6d":
            String(localized: "quirk.017c40b7-dc24-48e8-a6e0-19d66528fa6d.description", defaultValue: "When enabled, the next cleanup will be done with even higher suction power. Disables itself afterwards.")
        case "b4ca6500-a461-49cb-966a-4726a33ad3df":
            String(localized: "quirk.b4ca6500-a461-49cb-966a-4726a33ad3df.description", defaultValue: "Select how long the mop should be cleaned by the dock on each mop cleaning cycle.")
        case "c50d98fb-7e29-4d09-a577-70c95ac33239":
            String(localized: "quirk.c50d98fb-7e29-4d09-a577-70c95ac33239.description", defaultValue: "Determine how often the robot should clean and re-wet its mop during a cleanup.")
        case "57ffd1d3-306e-4451-b89c-934ec917fe7e":
            String(localized: "quirk.57ffd1d3-306e-4451-b89c-934ec917fe7e.description", defaultValue: "Setting this to \"off\" will turn off the button LEDs of the robot when it is docked and fully charged.")
        case "1daf5179-0689-48a5-8f1b-0a23e11836dc":
            String(localized: "quirk.1daf5179-0689-48a5-8f1b-0a23e11836dc.description", defaultValue: "Setting this to \"off\" will turn off the status indicator LED.")
        case "3e467ac1-7d14-4e66-b09b-8d0554a3194e":
            String(localized: "quirk.3e467ac1-7d14-4e66-b09b-8d0554a3194e.description", defaultValue: "If you only see a blue map without segments, you can try to manually trigger map segmentation using this quirk.")
        case "afa83002-87db-43bb-b8ff-e4b38863a5d3":
            String(localized: "quirk.afa83002-87db-43bb-b8ff-e4b38863a5d3.description", defaultValue: "Control the hair cutting cycle that runs once docked after a cleanup.")
        case "224b6a0a-1a51-48d7-9d4d-61645399d368":
            String(localized: "quirk.224b6a0a-1a51-48d7-9d4d-61645399d368.description", defaultValue: "Enabling this will run an even stronger hair cutting cycle on the next cleanup. Disables itself afterwards.")
        case "75af01c4-5c24-4cb3-9619-41b46b6ce333":
            String(localized: "quirk.75af01c4-5c24-4cb3-9619-41b46b6ce333.description", defaultValue: "Controls whether and how hard the robot should try to actually understand and work around the encountered obstacles.")
        case "96a98473-d60c-4ed9-8ef4-b71f023085a0":
            String(localized: "quirk.96a98473-d60c-4ed9-8ef4-b71f023085a0.description", defaultValue: "Reduces the noise level during the auto-empty process. Will also make it less effective.")
        case "ef7a7a7f-370b-485d-80fb-704206a9b354":
            String(localized: "quirk.ef7a7a7f-370b-485d-80fb-704206a9b354.description", defaultValue: "! DANGEROUS ! - This allows you to disable the cliff sensors. The robot WILL fall down stairs and possibly destroy itself if you do so.")
        case "4b100fec-08d5-4227-9edf-eb0198d6ea20":
            String(localized: "quirk.4b100fec-08d5-4227-9edf-eb0198d6ea20.description", defaultValue: "When enabled, the robot will first clean all carpet areas before then continuing with the rest of the cleanup.")
        case "d2ad3f99-c1b0-4195-9a98-4f13bdb0f1e8":
            String(localized: "quirk.d2ad3f99-c1b0-4195-9a98-4f13bdb0f1e8.description", defaultValue: "When enabled, the robot will automatically slowly clean detected carpets with twice the cleanup passes in alternating directions.")
        case "f3ff1c65-9fe7-4312-b196-83ce91107fe8":
            String(localized: "quirk.f3ff1c65-9fe7-4312-b196-83ce91107fe8.description", defaultValue: "When enabled, when avoiding carpets, the robot will stay further away from them.")
        case "d4688a29-a6e4-43c2-ab3a-08ddae40655c":
            String(localized: "quirk.d4688a29-a6e4-43c2-ab3a-08ddae40655c.description", defaultValue: "When enabled, during a clean the robot will detect stains and spills and will exert special care. Note that due to optical similarities, this feature is mutually exclusive to the PetObstacleAvoidance.")
        case "12ec228f-6aae-4ba1-b85a-aa090ae4eb3e":
            String(localized: "quirk.12ec228f-6aae-4ba1-b85a-aa090ae4eb3e.description", defaultValue: "Determine how often the robot should clean and re-wet its mopping pads during a cleanup.")
        case "c0ccbdfe-c942-41ac-a770-ad1efdc98f8b":
            String(localized: "quirk.c0ccbdfe-c942-41ac-a770-ad1efdc98f8b.description", defaultValue: "Higher settings mean more water and longer wash cycles.")
        case "8aa6f147-dbcc-44f6-a9f9-2a7f4fb59c7e":
            String(localized: "quirk.8aa6f147-dbcc-44f6-a9f9-2a7f4fb59c7e.description", defaultValue: "Whether and how often the dock should perform its self-cleaning cycle")
        case "2fa33876-f5ad-444d-9084-d51eb7be4670":
            String(localized: "quirk.2fa33876-f5ad-444d-9084-d51eb7be4670.description", defaultValue: "Detect thresholds using the AI camera and act accordingly.")
        case "17d539ff-51d3-49be-8b9e-29aa1e9c8d39":
            String(localized: "quirk.17d539ff-51d3-49be-8b9e-29aa1e9c8d39.description", defaultValue: "Automatically increase suction when over or near a threshold. Like carpet mode but for thresholds.")
        default: fallback
        }
    }

    /// Display text for a quirk option value; percentages are formatted for the current locale.
    static func option(_ rawValue: String) -> String {
        switch rawValue.lowercased() {
        case "100%":
            1.formatted(.percent.precision(.fractionLength(0)))
        case "80%":
            0.8.formatted(.percent.precision(.fractionLength(0)))
        case "85%":
            0.85.formatted(.percent.precision(.fractionLength(0)))
        case "90%":
            0.9.formatted(.percent.precision(.fractionLength(0)))
        case "95%":
            0.95.formatted(.percent.precision(.fractionLength(0)))
        case "aggressive":
            String(localized: "quirk.option.aggressive", defaultValue: "Aggressive")
        case "automatic":
            String(localized: "quirk.option.automatic", defaultValue: "Automatic")
        case "boiling":
            String(localized: "quirk.option.boiling", defaultValue: "Boiling")
        case "cold":
            String(localized: "quirk.option.cold", defaultValue: "Cold")
        case "conservative":
            String(localized: "quirk.option.conservative", defaultValue: "Conservative")
        case "deep":
            String(localized: "quirk.option.deep", defaultValue: "Deep")
        case "dry":
            String(localized: "quirk.option.dry", defaultValue: "no")
        case "drying":
            String(localized: "quirk.option.drying", defaultValue: "Drying")
        case "each_cleanup":
            String(localized: "quirk.option.each_cleanup", defaultValue: "Each Cleanup")
        case "every_10_m2":
            String(localized: "quirk.option.every_10_m2", defaultValue: "Every 10 m²")
        case "every_10_min":
            String(localized: "quirk.option.every_10_min", defaultValue: "Every 10 min")
        case "every_15_m2":
            String(localized: "quirk.option.every_15_m2", defaultValue: "Every 15 m²")
        case "every_15_min":
            String(localized: "quirk.option.every_15_min", defaultValue: "Every 15 min")
        case "every_20_m2":
            String(localized: "quirk.option.every_20_m2", defaultValue: "Every 20 m²")
        case "every_20_min":
            String(localized: "quirk.option.every_20_min", defaultValue: "Every 20 min")
        case "every_25_m2":
            String(localized: "quirk.option.every_25_m2", defaultValue: "Every 25 m²")
        case "every_30_min":
            String(localized: "quirk.option.every_30_min", defaultValue: "Every 30 min")
        case "every_3_cleanups":
            String(localized: "quirk.option.every_3_cleanups", defaultValue: "Every 3 Cleanups")
        case "every_45_min":
            String(localized: "quirk.option.every_45_min", defaultValue: "Every 45 min")
        case "every_5_cleanups":
            String(localized: "quirk.option.every_5_cleanups", defaultValue: "Every 5 Cleanups")
        case "every_5_m2":
            String(localized: "quirk.option.every_5_m2", defaultValue: "Every 5 m²")
        case "every_5_min":
            String(localized: "quirk.option.every_5_min", defaultValue: "Every 5 min")
        case "every_7_days":
            String(localized: "quirk.option.every_7_days", defaultValue: "Every 7 Days")
        case "every_cleanup":
            String(localized: "quirk.option.every_cleanup", defaultValue: "Every Cleanup")
        case "every_segment":
            String(localized: "quirk.option.every_segment", defaultValue: "Every Segment")
        case "frequent":
            String(localized: "quirk.option.frequent", defaultValue: "Frequent")
        case "idle":
            String(localized: "quirk.option.idle", defaultValue: "Idle")
        case "infrequent":
            String(localized: "quirk.option.infrequent", defaultValue: "Infrequent")
        case "intensive":
            String(localized: "quirk.option.intensive", defaultValue: "Intensive")
        case "high":
            String(localized: "valetudo.level.high", defaultValue: "High")
        case "hot":
            String(localized: "quirk.option.hot", defaultValue: "Hot")
        case "long":
            String(localized: "quirk.option.long", defaultValue: "Long")
        case "low":
            String(localized: "valetudo.level.low", defaultValue: "Low")
        case "medium":
            String(localized: "valetudo.level.medium", defaultValue: "Medium")
        case "missing detergent cartridge":
            String(localized: "quirk.option.missing detergent cartridge", defaultValue: "Missing Detergent Cartridge")
        case "normal":
            String(localized: "quirk.option.normal", defaultValue: "Normal")
        case "paused":
            String(localized: "quirk.option.paused", defaultValue: "Paused")
        case "quick":
            String(localized: "quirk.option.quick", defaultValue: "Quick")
        case "quiet":
            String(localized: "quirk.option.quiet", defaultValue: "Quiet")
        case "scalding":
            String(localized: "quirk.option.scalding", defaultValue: "Scalding")
        case "sequential":
            String(localized: "quirk.option.sequential", defaultValue: "Sequential")
        case "short":
            String(localized: "quirk.option.short", defaultValue: "Short")
        case "strong":
            String(localized: "quirk.option.strong", defaultValue: "Strong")
        case "synchronized":
            String(localized: "quirk.option.synchronized", defaultValue: "Synchronized")
        case "warm":
            String(localized: "quirk.option.warm", defaultValue: "Warm")
        case "wet":
            String(localized: "quirk.option.wet", defaultValue: "yes")
        default:
            ValetudoDisplayText.text(for: rawValue, category: .quirkOption)
        }
    }
}
