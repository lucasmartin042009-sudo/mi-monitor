// Particularités DDC propres à chaque modèle d'écran, mesurées avec ddctool.
// Pour un nouvel écran (ex. AOC) : mesurer avec `ddctool caps / probe / sweep / seq`, puis ajouter
// un profil ici (double écriture ? silences ? nom de l'entrée du Mac ?).
// Un écran inconnu reçoit le profil « prudent » : mêmes silences que le Mi Monitor, rien de supposé
// sur ses entrées ni ses préréglages (ils sont lus dans ses capacités).

import DDCKit
import Foundation

nonisolated enum DisplayQuirks {
    /// Réglage propre à un modèle, piloté par un code VCP standard (ex. 0xDC « mode jeu ») ou par un code
    /// étendu fabricant sur 3 octets (ex. AOC E2 A0 20 « espace couleur »), identifié par mesure.
    struct VendorSetting: Sendable, Hashable, Identifiable {
        struct Option: Sendable, Hashable {
            var value: UInt16
            var title: String
        }
        enum Code: Sendable, Hashable {
            case standard(UInt8)
            case extended([UInt8])
        }
        /// Clé stable (enregistrée dans les profils) : « gamut », « overdrive », « gameMode ».
        var id: String
        var title: String
        /// SF Symbol.
        var symbol: String
        var code: Code
        /// Valeurs proposées (seules celles identifiées avec certitude).
        var options: [Option]
        /// Silence de l'écran après l'écriture (s).
        var quiet: TimeInterval?

        func title(for value: UInt16) -> String {
            options.first { $0.value == value }?.title ?? "Valeur \(value)"
        }
    }

    /// Titre (et sous-titre éventuel) d'une entrée, propre à un modèle.
    struct InputTitle: Sendable, Equatable {
        var title: String
        var subtitle: String?
    }

    /// Ce que l'on sait d'un modèle d'écran.
    struct Profile: Sendable {
        /// Nom du profil (diagnostic), ex. « Mi Monitor » ou « Écran inconnu ».
        var name: String
        /// Vrai si le modèle a été mesuré (faux : réglages prudents par défaut).
        var isKnown: Bool
        /// Temporisation DDC (double écriture, silences après écriture).
        var timing: DDCTiming
        /// Réglages « lents » : l'écran est muet après leur écriture et ignore ce qu'il reçoit pendant ce temps.
        /// L'app espace alors leurs écritures (900 ms au lieu de 60 ms).
        var slowControls: Set<Control>
        /// Noms d'entrées propres au modèle (ex. Mi Monitor : 0x10 → « USB-C », sous-titre « DisplayPort 2 »).
        var inputTitles: [InputSource: InputTitle]
        /// Noms de préréglages propres au modèle (ex. Mi Monitor : 0x0B → « Utilisateur », il n'en a qu'un).
        var presetTitles: [ColorPreset: String]
        /// Préréglages proposés si la chaîne de capacités est illisible.
        var defaultPresets: [ColorPreset]
        /// Entrées proposées si la chaîne de capacités est illisible.
        var defaultInputs: [InputSource]
        /// Entrée du Mac connue d'avance (sinon apprise à la première connexion).
        var macInput: InputSource?
        /// Réglages jamais relus mais connus du modèle (alimentation 0xD6) : comptés dans
        /// supportedControls même si la chaîne de capacités n'a pas pu être lue.
        var unreadControls: Set<Control> = []
        /// Réglages annoncés par l'écran mais dangereux à utiliser : jamais proposés dans l'interface.
        var blockedControls: Set<Control> = []
        /// Réglages propres au modèle (espace couleur, overdrive, mode jeu…), dans l'ordre d'affichage.
        var vendorSettings: [VendorSetting] = []
        /// Réglages utiles du modèle qui restent dans le menu de l'écran (affiché sous les réglages propres).
        var menuOnlyNote: String? = nil
        /// L'écran accepte le HDR de macOS (éventuellement à une fréquence plus basse, cf. DisplayHDR).
        var supportsHDR = false
        /// Précision affichée sous l'interrupteur HDR (ex. « 144 Hz max en HDR »).
        var hdrNote: String? = nil
    }

    /// Réglages lents d'un écran inconnu : son et gains, par prudence (comme le Mi Monitor).
    static let prudentSlowControls: Set<Control> = [.volume, .redGain, .greenGain, .blueGain]

    /// Silences prudents : ceux mesurés sur le Mi Monitor (cf. miMonitor).
    private static let prudentQuiet: [UInt8: TimeInterval] = [
        VCPCode.volume: 0.9, VCPCode.redGain: 0.9, VCPCode.greenGain: 0.9, VCPCode.blueGain: 0.9,
        VCPCode.colorPreset: 0.6, VCPCode.inputSource: 2.0,
    ]

    /// Mi Monitor (firmware V1.0.10), mesures du 16 nov. 2026 :
    ///  • requête ignorée si envoyée une seule fois → double écriture (défaut de DDCTiming) ;
    ///  • après son / gains R V B : ~820 ms de silence ;
    ///  • après un changement de préréglage couleur : 200–500 ms de silence
    ///    (une luminosité envoyée 200 ms après est perdue, à 500 ms elle passe) ;
    ///  • changement de source : l'écran resynchronise l'image, on lui laisse 2 s.
    ///  • veille 0xD6 = 05 (essai du 17 nov.) : l'écran coupe l'image, la CHARGE USB-C du Mac (65 W → batterie
    ///    en 2 s) et le DDC ; il disparaît de macOS et ne se réveille qu'avec son bouton → 0xD6 bloqué.
    static let miMonitor: Profile = {
        var t = DDCTiming()
        t.quietAfterWrite = prudentQuiet
        return Profile(
            name: "Mi Monitor", isKnown: true, timing: t,
            slowControls: prudentSlowControls,
            inputTitles: [.displayPort2: InputTitle(title: "USB-C", subtitle: "DisplayPort 2")],
            presetTitles: [.user: "Utilisateur"],
            defaultPresets: [.warm5000K, .neutral6500K, .cool9300K, .user],
            defaultInputs: [.hdmi1, .hdmi2, .displayPort1, .displayPort2],
            macInput: .displayPort2, unreadControls: [], blockedControls: [.power])
    }()

    /// Écran jamais mesuré : silences et réglages lents prudents, rien d'autre de supposé.
    static let unknown: Profile = {
        var t = DDCTiming()
        t.quietAfterWrite = prudentQuiet
        return Profile(name: "Écran inconnu", isKnown: false, timing: t, slowControls: prudentSlowControls,
                       inputTitles: [:], presetTitles: [:], defaultPresets: [], defaultInputs: [], macInput: nil)
    }()

    /// AOC U27G4XM (Mini LED 4K 160 Hz, en HDMI), mesures du 7 déc. 2026 :
    ///  • une seule écriture suffit ; pas de silence après luminosité / son ;
    ///  • après un préréglage couleur ou un mode jeu : luminosité perdue à 60 ms, reçue à 200 ms → 0,25 s ;
    ///  • après un changement d'espace couleur : lectures incohérentes ~300 ms → 1 s ;
    ///  • contraste et gains R V B : écritures ignorées dans les modes testés (verrouillés par l'écran) ;
    ///  • codes étendus identifiés en changeant le réglage dans le menu de l'écran puis en relisant :
    ///      E2 A0 20 = espace couleur (0 natif, 2 sRGB, 4 DCI-P3 — 4 identifié dans le manuel AOC),
    ///      F8 E1 51 = overdrive (0 Normal, 1 Fast, 2 Faster, 3 Fastest ; 4 Extreme grisé) ;
    ///    la gradation locale et le mode HDR n'ont aucun code (menu de l'écran uniquement) ;
    ///  • veille 0xD6 bloquée par prudence (non testée ; le Mi Monitor s'y perdait, cf. miMonitor).
    static let aocU27G4XM: Profile = {
        var t = DDCTiming()
        t.writeCycles = 1
        t.quietAfterWrite = [VCPCode.colorPreset: 0.25, 0xDC: 0.25, VCPCode.inputSource: 2.0]
        return Profile(
            name: "AOC U27G4XM", isKnown: true, timing: t, slowControls: [],
            inputTitles: [:], presetTitles: [.user: "Utilisateur"],
            defaultPresets: [.neutral6500K, .cool7500K, .cool9300K, .user],
            defaultInputs: [.hdmi1, .hdmi2, .displayPort1],
            macInput: nil, blockedControls: [.power],
            vendorSettings: [
                VendorSetting(id: "gamut", title: "Espace couleur", symbol: "paintpalette",
                              code: .extended([0xE2, 0xA0, 0x20]),
                              options: [.init(value: 0, title: "Natif"), .init(value: 2, title: "sRGB"),
                                        .init(value: 4, title: "DCI-P3")], quiet: 1.0),
                VendorSetting(id: "overdrive", title: "Overdrive", symbol: "hare",
                              code: .extended([0xF8, 0xE1, 0x51]),
                              options: [.init(value: 0, title: "Normal"), .init(value: 1, title: "Fast"),
                                        .init(value: 2, title: "Faster"), .init(value: 3, title: "Fastest")], quiet: nil),
                VendorSetting(id: "gameMode", title: "Mode jeu", symbol: "gamecontroller",
                              code: .standard(0xDC),
                              options: [.init(value: 0, title: "Standard")]
                                + (0x0B...0x10).map { .init(value: UInt16($0), title: "Mode \($0 - 0x0A)") },
                              quiet: 0.25),
            ],
            menuOnlyNote: "1080p 320 Hz : activer « Dual Mode » dans le menu de l'écran. Gradation locale et Adaptive-Sync : menu de l'écran aussi (non pilotables en DDC).",
            supportsHDR: true,
            hdrNote: "En HDMI, HDR jusqu'à 144 Hz en 4K (au-delà, la fréquence est abaissée le temps du HDR).")
    }()

    /// Profil du modèle identifié par son EDID.
    static func profile(for identity: DisplayIdentity) -> Profile {
        if identity.manufacturer == "XMI" && identity.productName == "Mi Monitor" { return miMonitor }
        if identity.manufacturer == "AOC" && identity.productName == "U27G4XM" { return aocU27G4XM }
        return unknown
    }

    /// Libellé court d'une valeur de réglage propre à un modèle, pour les résumés de profils
    /// (« sRGB », « OD Faster »…). nil : rien à afficher (valeur neutre ou inconnue).
    static func shortLabel(settingID id: String, value: UInt16) -> String? {
        let known = [miMonitor, aocU27G4XM].flatMap(\.vendorSettings)
        guard let setting = known.first(where: { $0.id == id }) else { return nil }
        let title = setting.title(for: value)
        switch id {
        case "gamut": return value == 0 ? "gamut natif" : title
        case "overdrive": return "OD \(title)"
        case "gameMode": return value == 0 ? nil : title
        default: return "\(setting.title) \(title)"
        }
    }

    /// Réglages de temporisation DDC adaptés à l'écran identifié.
    static func timing(for identity: DisplayIdentity) -> DDCTiming {
        profile(for: identity).timing
    }
}
