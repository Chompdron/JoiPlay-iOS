import UIKit

/// Apunta en disco qué juego está abierto. Si la app se cierra de golpe (por ejemplo, porque el
/// juego ha agotado la memoria), el siguiente arranque puede decirlo en vez de no explicar nada.
@MainActor
enum RunningGame {
    private static var fileURL: URL { Paths.configuration.appendingPathComponent("running-game.txt") }
    private static var observers: [NSObjectProtocol] = []

    static func begin(_ title: String) {
        mark(title)
        // En segundo plano la pueden cerrar tanto iOS como el usuario: eso no es un fallo.
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { clear() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { mark(title) }
            },
        ]
    }

    static func end() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        clear()
    }

    /// Título del juego que se cerró de golpe la última vez.
    static func takeCrashed() -> String? {
        defer { clear() }
        return try? String(contentsOf: fileURL, encoding: .utf8)
    }

    private static func mark(_ title: String) {
        try? title.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
