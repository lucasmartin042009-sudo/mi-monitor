// HDR de macOS (Réglages Système › Moniteurs › « Plage dynamique élevée ») piloté par l'app.
//
// API privées de SkyLight (pas d'API publique pour ce réglage), trouvées par dlsym :
//   SLSDisplaySupportsHDRMode(id) -> Bool, SLSDisplayIsHDRModeEnabled(id) -> Bool,
//   SLSDisplaySetHDRModeEnabled(id, Bool, Int32, Int32) -> Int32 (0 = succès).
// Essai réel du 7 déc. 2026 sur l'AOC U27G4XM en HDMI : HDR refusé à 160 Hz (bande passante en 10 bits),
// accepté à 144, 120 et 60 Hz ; activé, macOS annonce une marge EDR de ~12,6 (≈ 1 000 nits).
// D'où : pour activer le HDR, on descend si besoin à la plus haute fréquence qui l'accepte (même définition),
// et on remet la fréquence d'avant en le désactivant.

import CoreGraphics
import Foundation

nonisolated enum DisplayHDR {
    private typealias Query = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Setter = @convention(c) (CGDirectDisplayID, Bool, Int32, Int32) -> Int32

    nonisolated(unsafe) private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static let supportsFn = dlsym(skyLight, "SLSDisplaySupportsHDRMode").map { unsafeBitCast($0, to: Query.self) }
    private static let isEnabledFn = dlsym(skyLight, "SLSDisplayIsHDRModeEnabled").map { unsafeBitCast($0, to: Query.self) }
    private static let setFn = dlsym(skyLight, "SLSDisplaySetHDRModeEnabled").map { unsafeBitCast($0, to: Setter.self) }

    /// Vrai si les fonctions privées existent sur ce macOS.
    static var isAvailable: Bool { supportsFn != nil && isEnabledFn != nil && setFn != nil }

    /// HDR possible dans le mode d'affichage actuel.
    static func supports(_ id: CGDirectDisplayID) -> Bool { supportsFn?(id) ?? false }

    static func isEnabled(_ id: CGDirectDisplayID) -> Bool { isEnabledFn?(id) ?? false }

    /// Fréquence mémorisée avant d'avoir baissé la fréquence pour le HDR, par écran (protégée par `lock`).
    nonisolated(unsafe) private static var refreshBeforeHDR: [CGDirectDisplayID: Double] = [:]
    private static let lock = NSLock()

    /// Active ou désactive le HDR. En l'activant, baisse si nécessaire la fréquence jusqu'à une valeur
    /// qui l'accepte ; en le désactivant, remet la fréquence d'avant. Bloquant (quelques secondes) :
    /// à appeler hors du fil principal. Renvoie vrai si l'état demandé est atteint.
    static func set(_ id: CGDirectDisplayID, enabled: Bool) -> Bool {
        guard let setFn, let supportsFn, let isEnabledFn else { return false }
        if enabled {
            if isEnabledFn(id) { return true }
            if !supportsFn(id) {
                guard let original = CGDisplayCopyDisplayMode(id) else { return false }
                let candidates = sameSizeModes(id, as: original).filter { $0.refreshRate < original.refreshRate }
                    .sorted { $0.refreshRate > $1.refreshRate }
                var found = false
                for mode in candidates {
                    guard setModePermanently(id, mode) else { continue }
                    Thread.sleep(forTimeInterval: 2.0)
                    if supportsFn(id) { found = true; break }
                }
                guard found else {
                    _ = setModePermanently(id, original)   // aucune fréquence ne convient : on remet tout
                    return false
                }
                lock.withLock { refreshBeforeHDR[id] = original.refreshRate }
            }
            // Juste après un changement de fréquence, l'écran se resynchronise : l'activation peut échouer
            // (constaté dans l'app le 7 déc.). On réessaie quelques fois avant d'abandonner.
            for attempt in 0..<4 {
                if attempt > 0 { Thread.sleep(forTimeInterval: 1.5) }
                if setFn(id, true, 0, 0) == 0 {
                    Thread.sleep(forTimeInterval: 1.5)
                    if isEnabledFn(id) { return true }
                }
            }
            // Échec : on remet la fréquence d'origine plutôt que de laisser l'écran bridé sans HDR.
            restoreRefresh(id)
            return false
        } else {
            if isEnabledFn(id) {
                guard setFn(id, false, 0, 0) == 0 else { return false }
                Thread.sleep(forTimeInterval: 1.5)
            }
            // Retour à la fréquence d'avant le HDR (ex. 160 Hz sur l'AOC).
            restoreRefresh(id)
            return !isEnabledFn(id)
        }
    }

    /// Remet la fréquence mémorisée avant la baisse pour le HDR, s'il y en a une.
    /// Juste après la coupure du HDR, l'écran se resynchronise et le changement de mode peut être ignoré
    /// (constaté le 7 déc. : resté à 144 Hz) → plusieurs tentatives, jusqu'à lire la bonne fréquence.
    /// Sans fréquence mémorisée (app relancée entre-temps), on remet la plus haute fréquence disponible.
    private static func restoreRefresh(_ id: CGDirectDisplayID) {
        let stored = lock.withLock { refreshBeforeHDR.removeValue(forKey: id) }
        guard let start = CGDisplayCopyDisplayMode(id) else { return }
        let target = stored ?? sameSizeModes(id, as: start).map(\.refreshRate).max() ?? start.refreshRate
        for attempt in 0..<4 {
            guard let current = CGDisplayCopyDisplayMode(id) else { return }
            if abs(current.refreshRate - target) < 0.5 { return }
            if attempt > 0 { Thread.sleep(forTimeInterval: 1.5) }
            if let mode = sameSizeModes(id, as: current).first(where: { abs($0.refreshRate - target) < 0.5 }) {
                _ = setModePermanently(id, mode)
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
    }

    /// Change le mode de façon permanente : CGDisplaySetDisplayMode seul ne vaut que pour la vie du processus
    /// (macOS remet le mode mémorisé quand l'app se termine, constaté le 7 déc.).
    private static func setModePermanently(_ id: CGDirectDisplayID, _ mode: CGDisplayMode) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Modes de même définition (points et pixels) que `mode`, toutes fréquences confondues.
    private static func sameSizeModes(_ id: CGDirectDisplayID, as mode: CGDisplayMode) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let all = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        return all.filter { $0.width == mode.width && $0.height == mode.height
            && $0.pixelWidth == mode.pixelWidth && $0.pixelHeight == mode.pixelHeight }
    }
}
