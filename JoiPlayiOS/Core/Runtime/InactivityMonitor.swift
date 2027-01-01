import QuartzCore

/// Ajuste «Cerrar por inactividad» (`screenTimeout` en Android): dice cuándo lleva un juego
/// demasiado tiempo sin usarse.
@MainActor
final class InactivityMonitor {
    private let limit: TimeInterval
    private var lastUse: TimeInterval
    private var lastCheck: TimeInterval
    private var hasExpired = false

    init(minutes: Int, now: TimeInterval = CACurrentMediaTime()) {
        limit = TimeInterval(minutes * 60)
        lastUse = now
        lastCheck = now
    }

    func touch(now: TimeInterval = CACurrentMediaTime()) { lastUse = now }

    /// Hay que llamarlo a menudo con el juego abierto. Devuelve `true` una sola vez.
    func expires(now: TimeInterval = CACurrentMediaTime()) -> Bool {
        // Con la app en segundo plano nadie llama: ese tiempo no cuenta.
        if now - lastCheck > 10 { lastUse = now }
        lastCheck = now
        guard limit > 0, !hasExpired, now - lastUse >= limit else { return false }
        hasExpired = true
        return true
    }
}
