// Réglages propres au modèle (AOC U27G4XM, mesures du 7 déc.) : espace couleur et overdrive en codes
// étendus sur 3 octets, mode jeu en 0xDC ; appliqués par les profils avant le reste.
import DDCKit
import Foundation
import Testing
@testable import XiaomiDisplay

/// Faux écran qui comprend les codes étendus et garde la trace de l'ordre des écritures.
actor VendorDDC: DDCAccess {
    var values: [UInt8: UInt16] = [0x10: 70, 0x12: 50, 0x14: 6, 0x16: 45, 0x18: 45, 0x1A: 45, 0x60: 0x11, 0x62: 50, 0xDC: 0]
    var extended: [String: UInt16] = ["E2A020": 0, "F8E151": 2]
    /// Max annoncé par code étendu (4 par défaut ; F8E152 : 3 en SDR, 4 en HDR).
    var extendedMax: [String: UInt16] = [:]
    var log: [String] = []
    func setExtended(_ key: String, _ value: UInt16, max: UInt16) { extended[key] = value; extendedMax[key] = max }
    static func key(_ code: [UInt8]) -> String { code.map { String(format: "%02X", $0) }.joined() }

    func read(_ code: UInt8) throws -> VCPValue {
        guard let v = values[code] else { throw DDCError.decode(.unsupportedCode(code)) }
        return VCPValue(current: v, maximum: 100)
    }
    func write(_ code: UInt8, value: UInt16) throws { values[code] = value; log.append(String(format: "%02X=%d", code, value)) }
    func capabilities() throws -> Capabilities { Capabilities(parsing: ExtendedCodesFixture.aoc) }
    func readExtended(_ code: [UInt8]) throws -> VCPValue {
        guard let v = extended[Self.key(code)] else { throw DDCError.noResponse(lastError: "inconnu") }
        return VCPValue(current: v, maximum: extendedMax[Self.key(code)] ?? 4)
    }
    func writeExtended(_ code: [UInt8], value: UInt16, quiet: TimeInterval?) throws {
        extended[Self.key(code)] = value
        log.append("\(Self.key(code))=\(value)")
    }
    func entries() -> [String] { log }
}

nonisolated enum ExtendedCodesFixture {
    static let aoc = "(prot(monitor)type(lcd)model(U27G4XM)vcp(02 04 05 08 10 12 14(05 06 08 0B) 16 18 1A 52 60( 11 12 0F) 62 8D(01 02) D6(01 05) DC(00 0B 0C 0D 0E 0F 10) DF E2A006(00 01 02 03 ) E2A020(00 02 04) F8E112(00 01 02 03 04 ) F8E151(00 01 02 03 04 ) FF)mccs_ver(2.2))"
}

@MainActor
@Suite struct VendorSettingsTests {
    func makeAOC() async -> (DisplayController, VendorDDC) {
        let fake = VendorDDC()
        let c = DisplayController(id: "aoc", name: "U27G4XM",
                                  identity: DisplayIdentity(productName: "U27G4XM", manufacturer: "AOC"),
                                  displayID: nil, access: fake,
                                  defaults: UserDefaults(suiteName: "tests.vendor.\(UUID())")!)
        await c.refresh()
        return (c, fake)
    }

    @Test func aocQuirksAndVendorValuesAreRead() async {
        let (aoc, _) = await makeAOC()
        #expect(aoc.quirks.name == "AOC U27G4XM")
        #expect(aoc.quirks.timing.writeCycles == 1)
        #expect(!aoc.supportedControls.contains(.power))
        #expect(aoc.vendorValues == ["gamut": 0, "overdrive": 2, "gameMode": 0])
    }

    @Test func profileAppliesVendorSettingsFirst() async throws {
        let (aoc, fake) = await makeAOC()
        let retouche = ProfileSettings(brightness: 34, vendor: ["gamut": 2, "overdrive": 0, "gameMode": 0])
        aoc.apply(retouche)
        #expect(aoc.vendorValues["gamut"] == 2 && aoc.brightness == 34)
        try await Task.sleep(for: .milliseconds(300))
        let log = await fake.entries()
        #expect(log.contains("E2A020=2") && log.contains("F8E151=0") && log.contains("10=34"))
        // Une seule écriture par réglage (pas de double écriture sur l'AOC, c'est DDCDevice qui la ferait).
        #expect(log.filter { $0 == "10=34" }.count == 1)
    }

    @Test func activeProfileComparesVendorValues() async throws {
        let (aoc, _) = await makeAOC()
        let store = ProfileStore(url: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("p-\(UUID()).json"))
        let jeu = Profile(name: "Jeu", symbol: "gamecontroller.fill",
                          settings: ProfileSettings(brightness: 70, vendor: ["gamut": 0, "overdrive": 2]), displayID: "aoc")
        let retouche = Profile(name: "Retouche", symbol: "camera.aperture",
                               settings: ProfileSettings(brightness: 70, vendor: ["gamut": 2]), displayID: "aoc")
        store.add(jeu); store.add(retouche)
        // Même luminosité : seul l'espace couleur distingue les deux profils.
        #expect(store.activeProfile(for: aoc)?.name == "Jeu")
        aoc.setVendor(aoc.quirks.vendorSettings.first { $0.id == "gamut" }!, value: 2)
        #expect(store.activeProfile(for: aoc)?.name == "Retouche")
    }

    @Test func oldProfilesDecodeWithoutVendor() throws {
        let json = #"[{"id":"6F0D2C7E-1A1B-4C1D-9E1F-000000000001","name":"Nuit","symbol":"moon.fill","settings":{"colorPreset":4,"brightness":15}}]"#
        let list = try JSONDecoder().decode([Profile].self, from: Data(json.utf8))
        #expect(list.first?.settings.vendor == nil)
        #expect(ProfileSettings(brightness: 34, vendor: ["gamut": 2, "overdrive": 0]).summary == "sRGB · OD Normal · lum. 34 %")
    }

    @Test func hdrFieldInProfiles() async throws {
        // Résumé, décodage des anciens profils, et profil HDR sur un écran où le HDR n'a pas de sens.
        #expect(ProfileSettings(brightness: 70, vendor: ["gamut": 0, "overdrive": 2], hdr: true).summary
                == "HDR · gamut natif · OD Faster · lum. 70 %")
        let json = #"{"brightness":34,"vendor":{"gamut":2}}"#
        #expect(try JSONDecoder().decode(ProfileSettings.self, from: Data(json.utf8)).hdr == nil)
        let (aoc, fake) = await makeAOC()           // écran de test sans identifiant CoreGraphics : pas de HDR
        #expect(!aoc.canUseHDR)
        aoc.apply(ProfileSettings(brightness: 55, hdr: true))
        try await Task.sleep(for: .milliseconds(200))
        #expect(await fake.entries().contains("10=55"))   // le reste du profil s'applique quand même
    }
    // MARK: Mode HDR (F8 E1 52)

    @Test func hdrModeLabelsSDRvsHDR() {
        let setting = DisplayQuirks.aocU27G4XM.vendorSettings.first { $0.id == "hdrMode" }!
        #expect(setting.title == "Mode HDR" && setting.code == .extended([0xF8, 0xE1, 0x52]))
        #expect(setting.options(hdr: false).map(\.title) == ["Désactivé", "HDR Image", "HDR Film", "HDR Jeu"])
        #expect(setting.options(hdr: true).map(\.title) == ["Désactivé", "DisplayHDR", "HDR Image", "HDR Film", "HDR Jeu"])
        #expect(setting.options(hdr: true).map(\.value) == [0, 1, 2, 3, 4])
        #expect(setting.title(for: 1) == "HDR Image" && setting.title(for: 1, hdr: true) == "DisplayHDR")
        // Les autres réglages n'ont qu'un jeu de valeurs.
        let overdrive = DisplayQuirks.aocU27G4XM.vendorSettings.first { $0.id == "overdrive" }!
        #expect(overdrive.options(hdr: true) == overdrive.options)
    }

    @Test func hdrModeShortLabels() {
        #expect(DisplayQuirks.shortLabel(settingID: "hdrMode", value: 0) == "Mode HDR désactivé")
        #expect(DisplayQuirks.shortLabel(settingID: "hdrMode", value: 0, hdr: true) == "Mode HDR désactivé")
        #expect(DisplayQuirks.shortLabel(settingID: "hdrMode", value: 3) == "HDR Jeu")
        #expect(DisplayQuirks.shortLabel(settingID: "hdrMode", value: 1, hdr: true) == "DisplayHDR")
        #expect(DisplayQuirks.shortLabel(settingID: "hdrMode", value: 4, hdr: true) == "HDR Jeu")
        #expect(ProfileSettings(vendor: ["hdrMode": 1], hdr: true).summary == "HDR · DisplayHDR")
        #expect(ProfileSettings(vendor: ["hdrMode": 1], hdr: false).summary == "SDR · HDR Image")
        #expect(ProfileSettings(vendor: ["hdrMode": 0]).summary == "Mode HDR désactivé")
    }

    @Test func bankComesFromMacOSHDRStateNotFromReadMax() async throws {
        let (aoc, fake) = await makeAOC()
        let setting = aoc.quirks.vendorSettings.first { $0.id == "hdrMode" }!
        // Constaté le 7 déc. : en SDR l'écran a relu max 7 (puis 3) : le max ne dit rien de la banque.
        await fake.setExtended("F8E152", 1, max: 7)
        await aoc.rereadHDRDependentVendor(after: .milliseconds(1))
        #expect(aoc.vendorValues["hdrMode"] == 1 && aoc.options(for: setting).count == 4)
        aoc.updateHDRFlag(true)                       // macOS passe en HDR
        #expect(aoc.options(for: setting).map(\.title).contains("DisplayHDR") && aoc.options(for: setting).count == 5)
        aoc.updateHDRFlag(false)
        #expect(aoc.options(for: setting).count == 4)
    }

    @Test func valueOutsideLabelSetIsStillDisplayed() async throws {
        let (aoc, fake) = await makeAOC()
        let setting = aoc.quirks.vendorSettings.first { $0.id == "hdrMode" }!
        await fake.setExtended("F8E152", 6, max: 7)
        await aoc.refresh()
        #expect(aoc.options(for: setting).count == 4)
        #expect(aoc.displayOptions(for: setting).last?.title == "Valeur 6")
    }

    @Test func writesNeverExceedReadMaxAndLockedSettingsAreRefused() async throws {
        let fake = VendorDDC()
        await fake.setExtended("F8E157", 10, max: 20)
        let c = DisplayController(id: "aoc", name: "U27G4XM",
                                  identity: DisplayIdentity(productName: "U27G4XM", manufacturer: "AOC"),
                                  displayID: nil, access: fake,
                                  defaults: UserDefaults(suiteName: "tests.vendor.\(UUID())")!)
        await c.refresh()
        let g = c.quirks.vendorSettings.first { $0.id == "gameColor" }!
        c.setVendor(g, value: 25)                      // au-dessus du max 20 : jamais écrit
        try await Task.sleep(for: .milliseconds(200))
        #expect(!(await fake.entries().contains("F8E157=25")))
        c.setVendor(c.quirks.vendorSettings.first { $0.id == "gamut" }!, value: 2)
        c.setVendor(g, value: 12)                      // verrouillé en sRGB : refusé
        try await Task.sleep(for: .milliseconds(200))
        #expect(!(await fake.entries().contains("F8E157=12")))
        #expect(c.vendorValues["gameColor"] == 10)
    }

    @Test func activeProfileSkipsLockedGameColor() async throws {
        let fake = VendorDDC()
        await fake.setExtended("F8E157", 10, max: 20)
        let c = DisplayController(id: "aoc", name: "U27G4XM",
                                  identity: DisplayIdentity(productName: "U27G4XM", manufacturer: "AOC"),
                                  displayID: nil, access: fake,
                                  defaults: UserDefaults(suiteName: "tests.vendor.\(UUID())")!)
        await c.refresh()
        let store = ProfileStore(url: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("p-\(UUID()).json"))
        // Profil sRGB + Game Color 15 : l'écran ne peut pas porter 15 (verrouillé) ; le profil reste reconnu
        // quand l'espace couleur est sRGB et que le reste correspond.
        store.add(Profile(name: "sRGB", symbol: "camera.aperture",
                          settings: ProfileSettings(brightness: 70, vendor: ["gamut": 2, "gameColor": 15]), displayID: "aoc"))
        c.setVendor(c.quirks.vendorSettings.first { $0.id == "gamut" }!, value: 2)
        #expect(store.activeProfile(for: c)?.name == "sRGB")
    }

    @Test func profileSettingsClearHDRDependentVendorWhenHDRChanges() {
        var s = ProfileSettings(vendor: ["hdrMode": 3, "gamut": 2], hdr: true)
        s.setHDR(false)
        #expect(s.hdr == false && s.vendor == ["gamut": 2])
        s.vendor?["hdrMode"] = 2
        s.setHDR(false)                                // inchangé : rien n'est retiré
        #expect(s.vendor?["hdrMode"] == 2)
        s.setHDR(nil)
        #expect(s.hdr == nil && s.vendor == ["gamut": 2])
    }

    @Test func profileAppliesHDRModeOnlyInMatchingBank() async throws {
        let (aoc, fake) = await makeAOC()
        await fake.setExtended("F8E152", 0, max: 3)     // banque SDR
        await aoc.refresh()
        // Profil sans hdr : Mode HDR ignoré.
        aoc.apply(ProfileSettings(vendor: ["hdrMode": 3]))
        try await Task.sleep(for: .milliseconds(600))
        #expect(!(await fake.entries().contains("F8E152=3")))
        // Profil hdr = true alors que macOS est en SDR : ignoré aussi.
        aoc.apply(ProfileSettings(vendor: ["hdrMode": 4], hdr: true))
        try await Task.sleep(for: .milliseconds(600))
        #expect(!(await fake.entries().contains("F8E152=4")))
        // Profil hdr = false, banque SDR : appliqué.
        aoc.apply(ProfileSettings(vendor: ["hdrMode": 3], hdr: false))
        try await Task.sleep(for: .milliseconds(600))
        #expect(await fake.entries().contains("F8E152=3") && aoc.vendorValues["hdrMode"] == 3)
    }

    @Test func activeProfileIgnoresHDRModeWithoutMatchingBank() async throws {
        let (aoc, fake) = await makeAOC()
        await fake.setExtended("F8E152", 1, max: 3)
        await aoc.refresh()
        let store = ProfileStore(url: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("p-\(UUID()).json"))
        store.add(Profile(name: "A", symbol: "sun.max", settings: ProfileSettings(brightness: 70, vendor: ["hdrMode": 3], hdr: nil), displayID: "aoc"))
        #expect(store.activeProfile(for: aoc)?.name == "A")     // hdr nil : Mode HDR non comparé
        store.add(Profile(name: "B", symbol: "sun.max", settings: ProfileSettings(brightness: 70, vendor: ["hdrMode": 3], hdr: false), displayID: "aoc"))
        #expect(store.activeProfile(for: aoc)?.name == "A")     // banque SDR, valeur 1 ≠ 3 : B écarté
    }

    @Test func rereadDoesNotOverwriteValueBeingWritten() async throws {
        let (aoc, fake) = await makeAOC()
        await fake.setExtended("F8E152", 0, max: 3)
        await aoc.refresh()
        let setting = aoc.quirks.vendorSettings.first { $0.id == "hdrMode" }!
        aoc.setVendor(setting, value: 2)                  // écriture en cours : valeur affichée 2
        await fake.setExtended("F8E152", 0, max: 3)       // l'écran relirait encore 0
        await aoc.rereadHDRDependentVendor(after: .milliseconds(0))
        #expect(aoc.vendorValues["hdrMode"] == 2)
    }

    @Test func rereadIsCancelledAndSkippedWhenDisconnected() async throws {
        let (aoc, fake) = await makeAOC()
        await fake.setExtended("F8E152", 2, max: 4)
        aoc.markDisconnected()
        await aoc.rereadHDRDependentVendor(after: .milliseconds(1))
        #expect(aoc.vendorValues["hdrMode"] == nil || aoc.vendorValues["hdrMode"] != 2)
    }

    // MARK: Game Color (F8 E1 57)

    @Test func gameColorRangeAndLabels() {
        let g = DisplayQuirks.aocU27G4XM.vendorSettings.first { $0.id == "gameColor" }!
        #expect(g.title == "Couleur jeu" && g.code == .extended([0xF8, 0xE1, 0x57]) && g.range == 0...20)
        #expect(g.options(hdr: false).count == 21 && g.options(hdr: true).map(\.value) == Array(0...20))
        #expect(g.title(for: 12) == "12")
        #expect(DisplayQuirks.shortLabel(settingID: "gameColor", value: 12) == "Couleur jeu 12")
        #expect(ProfileSettings(vendor: ["gameColor": 12]).summary == "Couleur jeu 12")
    }

    @Test func gameColorLockLogic() {
        func note(_ v: [String: UInt16]) -> String? { DisplayQuirks.lockNote(settingID: "gameColor", values: v) }
        #expect(note(["gamut": 0, "hdrMode": 0]) == nil)
        #expect(note([:]) == nil)
        #expect(note(["gamut": 2]) != nil && note(["gamut": 4]) != nil)
        #expect(note(["gamut": 0, "hdrMode": 3]) != nil)
        #expect(DisplayQuirks.lockNote(settingID: "overdrive", values: ["gamut": 2]) == nil)
    }

    @Test func gameColorIsReadAndLockedInController() async throws {
        let fake = VendorDDC()
        await fake.setExtended("F8E157", 10, max: 20)
        let c = DisplayController(id: "aoc", name: "U27G4XM",
                                  identity: DisplayIdentity(productName: "U27G4XM", manufacturer: "AOC"),
                                  displayID: nil, access: fake,
                                  defaults: UserDefaults(suiteName: "tests.vendor.\(UUID())")!)
        await c.refresh()
        let g = c.quirks.vendorSettings.first { $0.id == "gameColor" }!
        #expect(c.vendorValues["gameColor"] == 10 && c.lockNote(for: g) == nil)
        c.setVendor(c.quirks.vendorSettings.first { $0.id == "gamut" }!, value: 2)
        #expect(c.lockNote(for: g) != nil)
        // Profil sRGB + Game Color : Game Color verrouillé dans l'état final, donc non envoyé.
        c.apply(ProfileSettings(vendor: ["gamut": 2, "gameColor": 15]))
        try await Task.sleep(for: .milliseconds(600))
        #expect(!(await fake.entries().contains("F8E157=15")))
        // Profil Natif + Game Color : envoyé.
        c.apply(ProfileSettings(vendor: ["gamut": 0, "gameColor": 15]))
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await fake.entries().contains("F8E157=15"))
    }
}
