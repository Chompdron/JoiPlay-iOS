import Foundation

/// Cabecera del paquete con todo el contenido de un juego de Godot: un `.pck`, que también puede ir
/// pegado al final del ejecutable.
struct GodotPack: Equatable {
    let url: URL
    let major: Int
    let minor: Int
    let patch: Int
    let isEncrypted: Bool

    var version: String { "\(major).\(minor)" + (patch > 0 ? ".\(patch)" : "") }

    private static let magic = Data("GDPC".utf8)

    init?(url: URL) {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }

        func read(_ count: Int, at offset: UInt64) -> Data? {
            guard (try? file.seek(toOffset: offset)) != nil,
                  let data = try? file.read(upToCount: count), data.count == count else { return nil }
            return data
        }
        /// Los enteros van con el byte de menos peso delante.
        func number(_ data: Data) -> UInt64 { data.reversed().reduce(0) { $0 << 8 | UInt64($1) } }

        // Magia, formato, versión del motor en tres números y, desde Godot 4, indicadores.
        guard let end = try? file.seekToEnd() else { return nil }
        var start: UInt64 = 0
        if read(4, at: 0) != Self.magic {
            guard end > 36, let footer = read(12, at: end - 12), footer.suffix(4) == Self.magic else { return nil }
            let size = number(footer.prefix(8))
            guard size <= end - 12 else { return nil }
            start = end - 12 - size
        }
        guard let header = read(24, at: start), header.prefix(4) == Self.magic else { return nil }
        func field(_ index: Int) -> Int { Int(number(header.subdata(in: index * 4..<index * 4 + 4))) }

        self.url = url
        major = field(2)
        minor = field(3)
        patch = field(4)
        isEncrypted = field(1) >= 2 && field(5) & 1 != 0
    }

    /// El paquete que abriría el juego en el ordenador: el elegido, el que se llama como el ejecutable,
    /// el más grande o el que va dentro del ejecutable.
    static func find(in folder: URL, execFile: String? = nil) -> GodotPack? {
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)) ?? [])
            .map { (url: $0, size: (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            .sorted { $0.size > $1.size }
            .map { $0.url }
        func name(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent.lowercased() }

        let programs = files.filter { ["exe", "x86_64"].contains($0.pathExtension.lowercased()) }
        let packs = files.filter { $0.pathExtension.lowercased() == "pck" }
        let named = packs.filter { programs.map(name).contains(name($0)) }
        let chosen = execFile.map { [folder.appendingPathComponent($0)] } ?? []
        return (chosen + named + packs + programs).lazy.compactMap { GodotPack(url: $0) }.first
    }
}
