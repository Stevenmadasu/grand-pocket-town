import Foundation

/// Local JSON persistence of the full WorldState (including RNG state).
struct SaveStore {
    var url: URL

    static var standard: SaveStore {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return SaveStore(url: dir.appendingPathComponent("unwritten_save.json"))
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    func save(_ w: WorldState) throws {
        let data = try JSONEncoder().encode(w)
        try data.write(to: url, options: .atomic)
    }

    func load() throws -> WorldState {
        let w = try JSONDecoder().decode(WorldState.self, from: Data(contentsOf: url))
        guard w.saveVersion == WorldState.version else {
            throw NSError(domain: "Unwritten", code: 1, userInfo: [NSLocalizedDescriptionKey: "Incompatible save version"])
        }
        return w
    }

    func delete() { try? FileManager.default.removeItem(at: url) }
}
