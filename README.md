# Kyklop

Kyklop is a native iOS app with a clean, modern interface for controlling robot vacuums running [Valetudo](https://valetudo.cloud). The app works exclusively on your local home network – no account, no cloud, no tracking.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/1-light-dark-dark.png">
    <img src="docs/screenshots/1-light-dark-light.png" alt="Cleaning tab in light and dark mode" width="400">
  </picture>
</p>

- **Cleaning:** status, cleaning options, room, zone, and target selection on the map
- **Routines:** Valetudo timers, startable immediately or on a schedule
- **Options:** robot options, quirks, map editor, consumables, and updates
- **Design:** clean, modern interface following Apple's Human Interface Guidelines

## Try the Beta

[![Join the beta on TestFlight](https://img.shields.io/badge/TestFlight-Join_the_beta-0D96F6?style=for-the-badge&logo=apple&logoColor=white)](https://testflight.apple.com/join/jxUxyaeY)

Kyklop for iPhone is available as a public beta. Install Apple's [TestFlight](https://apps.apple.com/app/testflight/id899247664) app, then open the [invitation link](https://testflight.apple.com/join/jxUxyaeY) on your iPhone.

## Screenshots

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/2-map-dark.png">
    <img src="docs/screenshots/2-map-light.png" alt="Modern map with rooms, zones and targets" width="200">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/3-routines-dark.png">
    <img src="docs/screenshots/3-routines-light.png" alt="Routines with schedules" width="200">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/4-options-dark.png">
    <img src="docs/screenshots/4-options-light.png" alt="Robot options and favorites" width="200">
  </picture>
</p>

Kyklop is also available for Android: [kyklop-android](https://github.com/scriptor-ger/kyklop-android).

More details are in [`PRODUCT_CONCEPT.md`](PRODUCT_CONCEPT.md) and [`PRODUCT_ARCHITECTURE.md`](PRODUCT_ARCHITECTURE.md).

## Requirements

- iPhone with a current version of iOS
- Robot vacuum running Valetudo on the same network

## Building

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`.
2. Enter your own team ID (`DEVELOPMENT_TEAM`) and your own bundle ID (`PRODUCT_BUNDLE_IDENTIFIER`) there. The file is ignored by Git.
3. Open `kyklop.xcodeproj` in Xcode and build.

Please change the team and bundle ID only in `Local.xcconfig`, not under "Signing & Capabilities" – otherwise Xcode would write them back into the project file. Without `Local.xcconfig` the app builds for the simulator; a real device requires a team.

## Security

Please do not report security vulnerabilities in public issues. Use GitHub's
[private vulnerability reporting](https://github.com/scriptor-ger/kyklop-ios/security/advisories/new)
instead; details are in [`SECURITY.md`](SECURITY.md).

## AI Disclosure

This app was developed with [Claude](https://claude.ai) (Anthropic), an AI coding assistant that wrote most of the code. Commits created with it carry a `Co-Authored-By: Claude` trailer.

## License

Copyright 2026 Moritz Clauß

The source code is licensed under the [Apache License 2.0](LICENSE).

The name "Kyklop" is not covered by this license (see section 6 of the license). The symbol in the app icon comes from [Energy Icons](https://github.com/Sam-r-passmore/energy-icons) and is licensed under the MIT License. The texts of the quirks come from [Valetudo](https://github.com/Hypfer/Valetudo) (Apache License 2.0). Details in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

Kyklop is an independent project and is not affiliated with the Valetudo project.
