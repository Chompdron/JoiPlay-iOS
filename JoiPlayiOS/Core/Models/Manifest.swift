import Foundation

/// `manifest.json` de un paquete `.jgp` (todos los campos son obligatorios en Android).
struct JGPManifest: Codable {
    var id: String
    var name: String
    var version: String
    var description: String
    var icon: String
    var executable: String
    var type: String
}
