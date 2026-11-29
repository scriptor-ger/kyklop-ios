// Privacy policy, legal notice and licenses of the app.

import SwiftUI

/// Provider details for the legal notice and privacy policy. The values come from
/// `Config/Local.xcconfig` (ignored by Git) via the Info.plist so they do not end up in
/// the public repository; without custom values, placeholders appear.
private enum LegalInfo {
    static let name = value(for: "KyklopLegalName", placeholder: "[Vor- und Nachname]")
    static let addressLines = [
        value(for: "KyklopLegalAddressLine1", placeholder: "[Straße Hausnummer]"),
        value(for: "KyklopLegalAddressLine2", placeholder: "[PLZ Ort]"),
        value(for: "KyklopLegalAddressLine3", placeholder: "[Land]"),
        value(for: "KyklopLegalAddressLine4", placeholder: "")
    ].filter { !$0.isEmpty }
    static let email = value(for: "KyklopLegalEmail", placeholder: "[E-Mail-Adresse]")
    /// Optional; the row is omitted when empty.
    static let phone = value(for: "KyklopLegalPhone", placeholder: "")

    private static func value(for key: String, placeholder: String) -> String {
        let value = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespaces)
        // An empty value is allowed (e.g. without a country); if the key is missing
        // entirely, the placeholder stays visible.
        return value ?? placeholder
    }
    static let gitHubPrivacyURL = URL(string: "https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement")
    /// Apple's privacy policy in the language the app is currently running in.
    static var applePrivacyURL: URL? {
        let isGerman = Bundle.main.preferredLocalizations.first == "de"
        return URL(string: "https://www.apple.com/legal/privacy/\(isGerman ? "de-ww" : "en-ww")/")
    }
}

/// The app's privacy policy.
struct PrivacyPolicyView: View {
    var body: some View {
        List {
            Section(String(localized: "legal.privacy.overview.title", defaultValue: "Overview")) {
                Text(String(
                    localized: "legal.privacy.overview.text",
                    defaultValue: "Kyklop has no servers of its own and doesn't require an account. The app contains no tracking, no analytics and no advertising."
                ))
            }

            Section(String(localized: "legal.privacy.robot.title", defaultValue: "Connection to Your Robot")) {
                Text(String(
                    localized: "legal.privacy.robot.text",
                    defaultValue: "The app communicates directly with Valetudo on your robot in your local network and searches for robots there via Bonjour. The address and user name are stored in the app, the password in the keychain of your device. This data is only used to sign in to your robot."
                ))
            }

            Section(String(localized: "legal.privacy.backup.title", defaultValue: "Backup via iCloud")) {
                Text(String(
                    localized: "legal.privacy.backup.text",
                    defaultValue: "You can back up this app via iCloud. The backup then contains the address, user name and your settings; whether the app is included is up to you in your device's iCloud settings. The password is part of the backup too, but can only be restored to the same device; on a new device you enter it again. Backups on your computer contain the same data. Apple's privacy policy applies to iCloud."
                ))
                if let url = LegalInfo.applePrivacyURL {
                    Link(destination: url) {
                        Label(
                            String(localized: "legal.privacy.backup.link", defaultValue: "Apple Privacy Policy"),
                            systemImage: "arrow.up.right.square"
                        )
                    }
                }
            }

            Section(String(localized: "legal.privacy.http.title", defaultValue: "Unencrypted Connection")) {
                Text(String(
                    localized: "legal.privacy.http.text",
                    defaultValue: "By default, Valetudo uses unencrypted HTTP. User name and password as well as map and status data are therefore transmitted unencrypted within your local network, and other devices on the same network could read them. Only use the app on networks you trust, such as your Wi-Fi at home. If your robot is reachable via HTTPS with a valid certificate, for example through a reverse proxy, enter an address starting with https:// during setup."
                ))
            }

            Section(String(localized: "legal.privacy.github.title", defaultValue: "Updates via GitHub")) {
                Text(String(
                    localized: "legal.privacy.github.text",
                    defaultValue: "The app itself doesn't contact any server. When you check for updates, Valetudo on your robot asks GitHub, a service of GitHub, Inc., whether a new version is available, and downloads it from there when you install an update. GitHub receives the IP address of your network and the time of the request. The automatic update check is off by default and can be turned on for each robot in Robot Info."
                ))
                if let url = LegalInfo.gitHubPrivacyURL {
                    Link(destination: url) {
                        Label(
                            String(localized: "legal.privacy.github.link", defaultValue: "GitHub Privacy Statement"),
                            systemImage: "arrow.up.right.square"
                        )
                    }
                }
            }

            Section(String(localized: "legal.privacy.links.title", defaultValue: "Links")) {
                Text(String(
                    localized: "legal.privacy.links.text",
                    defaultValue: "Links such as the changelog open in your browser; the privacy policy of the respective provider applies there."
                ))
            }

            Section(String(localized: "legal.privacy.contact.title", defaultValue: "Responsible Party and Contact")) {
                Text(String(
                    localized: "legal.privacy.contact.text",
                    defaultValue: "The provider named in the legal notice is responsible for this app. Since Kyklop doesn't collect any personal data itself, the provider holds no data about you. If you have questions, please use the contact details in the legal notice."
                ))
            }
        }
        .navigationTitle(String(localized: "legal.privacy.title", defaultValue: "Privacy"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Legal notice (Impressum) required by German law.
struct LegalNoticeView: View {
    var body: some View {
        List {
            Section(String(localized: "legal.notice.provider.section", defaultValue: "Information pursuant to § 5 DDG")) {
                VStack(alignment: .leading) {
                    Text(LegalInfo.name)
                    ForEach(LegalInfo.addressLines, id: \.self) { line in
                        Text(line)
                    }
                }
                .textSelection(.enabled)
            }

            Section(String(localized: "legal.notice.contact.section", defaultValue: "Contact")) {
                LabeledContent(String(localized: "legal.notice.email", defaultValue: "Email"), value: LegalInfo.email)
                    .textSelection(.enabled)
                if !LegalInfo.phone.isEmpty {
                    LabeledContent(String(localized: "legal.notice.phone", defaultValue: "Phone"), value: LegalInfo.phone)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(String(localized: "legal.notice.title", defaultValue: "Legal Notice"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The app's license and the license notices of included third-party components.
struct LicensesView: View {
    private static let apacheLicenseURL = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")

    var body: some View {
        List {
            Section(String(localized: "robot.kyklop.section", defaultValue: "Kyklop")) {
                Text(String(
                    localized: "legal.licenses.app.text",
                    defaultValue: "Kyklop is open source and licensed under the Apache License 2.0."
                ))
                if let url = Self.apacheLicenseURL {
                    Link(destination: url) {
                        Label(
                            String(localized: "legal.licenses.app.link", defaultValue: "Apache License 2.0"),
                            systemImage: "arrow.up.right.square"
                        )
                    }
                }
            }

            Section(String(localized: "legal.licenses.thirdParty.section", defaultValue: "Third-Party Software")) {
                NavigationLink {
                    LicenseTextView(title: ThirdPartyLicense.energyIcons.name, text: ThirdPartyLicense.energyIcons.text)
                } label: {
                    VStack(alignment: .leading) {
                        Text(ThirdPartyLicense.energyIcons.name)
                        Text(String(localized: "legal.licenses.energyIcons.usage", defaultValue: "App icon and robot symbol"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                NavigationLink {
                    LicenseTextView(title: ThirdPartyLicense.valetudo.name, text: ThirdPartyLicense.valetudo.text)
                } label: {
                    VStack(alignment: .leading) {
                        Text(ThirdPartyLicense.valetudo.name)
                        Text(String(localized: "legal.licenses.valetudo.usage", defaultValue: "Texts of the special features"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(String(localized: "legal.licenses.title", defaultValue: "Licenses"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shows a license text unchanged and untranslated.
private struct LicenseTextView: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            Text(verbatim: text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Third-party license texts. The wording must match THIRD_PARTY_NOTICES.md; line breaks
/// within paragraphs are removed so the text flows on the iPhone.
private enum ThirdPartyLicense {
    case energyIcons
    case valetudo

    var name: String {
        switch self {
        case .energyIcons: "Energy Icons"
        case .valetudo: "Valetudo"
        }
    }

    var text: String {
        switch self {
        case .energyIcons:
            """
            MIT License

            Copyright (c) 2026 Sam Passmore (ItsSam)

            Permission is hereby granted, free of charge, to any person obtaining a copy \
            of this software and associated documentation files (the "Software"), to deal \
            in the Software without restriction, including without limitation the rights \
            to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
            copies of the Software, and to permit persons to whom the Software is \
            furnished to do so, subject to the following conditions:

            The above copyright notice and this permission notice shall be included in all \
            copies or substantial portions of the Software.

            THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
            IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
            FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
            AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
            LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
            OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
            SOFTWARE.
            """
        case .valetudo:
            """
            Copyright 2018 Sören Beye

            Source: https://github.com/Hypfer/Valetudo

            Titles and descriptions of the robot quirks are taken from Valetudo and were \
            translated into German. The drawing order of the map follows the Valetudo renderer.

            Licensed under the Apache License, Version 2.0 (the "License"); you may not use \
            this file except in compliance with the License. You may obtain a copy of the \
            License at

            http://www.apache.org/licenses/LICENSE-2.0

            Unless required by applicable law or agreed to in writing, software distributed \
            under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR \
            CONDITIONS OF ANY KIND, either express or implied. See the License for the \
            specific language governing permissions and limitations under the License.
            """
        }
    }
}
