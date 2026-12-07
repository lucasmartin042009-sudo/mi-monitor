// Fréquence de rafraîchissement d'un écran (modes d'affichage de macOS).
//
// Les changements sont faits en configuration « permanente » : CGDisplaySetDisplayMode seul ne vaut que
// pour la vie du processus (macOS remet le mode mémorisé quand l'app se termine, constaté le 7 déc.).
// Le 1080p 320 Hz de l'AOC U27G4XM n'apparaît qu'en « Dual Mode », réglage du menu de l'écran sans code DDC :
// la liste des fréquences proposées suit donc le mode en cours de l'écran.

import CoreGraphics
import Foundation

nonisolated enum DisplayModes {
    /// Fréquence actuelle (Hz), nil si l'écran n'est pas en ligne.
    static func currentRefresh(_ id: CGDirectDisplayID) -> Double? {
        CGDisplayCopyDisplayMode(id)?.refreshRate
    }

    /// Fréquences proposées pour la définition actuelle (≥ 60 Hz, sans doublons), croissantes.
    static func refreshRates(_ id: CGDirectDisplayID) -> [Int] {
        guard let current = CGDisplayCopyDisplayMode(id) else { return [] }
        return Array(Set(sameSizeModes(id, as: current).map { Int($0.refreshRate.rounded()) }.filter { $0 >= 60 })).sorted()
    }

    /// Règle la fréquence (même définition), de façon permanente. Bloquant ~1 s : hors du fil principal.
    @discardableResult
    static func setRefresh(_ id: CGDirectDisplayID, hz: Double) -> Bool {
        guard let current = CGDisplayCopyDisplayMode(id) else { return false }
        if abs(current.refreshRate - hz) < 0.5 { return true }
        guard let mode = sameSizeModes(id, as: current).first(where: { abs($0.refreshRate - hz) < 0.5 }) else { return false }
        return setModePermanently(id, mode)
    }

    /// Change de mode de façon permanente.
    static func setModePermanently(_ id: CGDirectDisplayID, _ mode: CGDisplayMode) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Modes de même définition (points et pixels) que `mode`, toutes fréquences confondues.
    static func sameSizeModes(_ id: CGDirectDisplayID, as mode: CGDisplayMode) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let all = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        return all.filter { $0.width == mode.width && $0.height == mode.height
            && $0.pixelWidth == mode.pixelWidth && $0.pixelHeight == mode.pixelHeight }
    }
}
