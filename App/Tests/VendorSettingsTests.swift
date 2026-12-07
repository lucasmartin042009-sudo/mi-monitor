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
    var log: [String] = []
    static func key(_ code: [UInt8]) -> String { code.map { String(format: "%02X", $0) }.joined() }

    func read(_ code: UInt8) throws -> VCPValue {
        guard let v = values[code] else { throw DDCError.decode(.unsupportedCode(code)) }
        return VCPValue(current: v, maximum: 100)
    }
    func write(_ code: UInt8, value: UInt16) throws { values[code] = value; log.append(String(format: "%02X=%d", code, value)) }
    func capabilities() throws -> Capabilities { Capabilities(parsing: ExtendedCodesFixture.aoc) }
    func readExtended(_ code: [UInt8]) throws -> VCPValue {
        guard let v = extended[Self.key(code)] else { throw DDCError.noResponse(lastError: "inconnu") }
        return VCPValue(current: v, maximum: 4)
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
}
