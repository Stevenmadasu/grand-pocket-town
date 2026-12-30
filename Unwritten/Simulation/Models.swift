import Foundation

/// Deterministic SplitMix64 generator. Its state is part of the saved world, so
/// a loaded game continues the exact same random sequence.
struct SeededRNG: RandomNumberGenerator, Codable, Equatable {
    var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func int(_ r: ClosedRange<Int>) -> Int {
        r.lowerBound + Int(next() % UInt64(r.count))
    }
    mutating func double() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func chance(_ p: Double) -> Bool { double() < p }
    mutating func pick<T>(_ a: [T]) -> T { a[int(0...(a.count - 1))] }
    mutating func shuffle<T>(_ a: inout [T]) {
        guard a.count > 1 else { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, int(0...i)) }
    }
}

struct Tile: Codable, Hashable {
    var x: Int
    var y: Int
    func dist(_ o: Tile) -> Int { abs(x - o.x) + abs(y - o.y) }
    func offset(_ dx: Int, _ dy: Int) -> Tile { Tile(x: x + dx, y: y + dy) }
}

enum Terrain: Int, Codable { case grass, road, water, tree, wall, door, flower, path }

extension Terrain {
    var walkable: Bool { self == .grass || self == .road || self == .door || self == .flower || self == .path }
}

enum LocationKind: String, Codable, CaseIterable {
    case home, cafe, workshop, market, library, tavern, park
}

enum Weather: String, Codable, CaseIterable {
    case clear, breezy, rainy
    var label: String {
        switch self {
        case .clear: return "Clear"
        case .breezy: return "Breezy"
        case .rainy: return "Rainy"
        }
    }
    var icon: String {
        switch self {
        case .clear: return "☀︎"
        case .breezy: return "🍃"
        case .rainy: return "🌧"
        }
    }
}

struct Job: Codable, Equatable {
    var title: String
    var wage: Int          // coins per hour at level 0
    var maxStaff: Int
    var requiredSkill: Int
}

struct Location: Codable, Equatable, Identifiable {
    var id: Int
    var name: String
    var kind: LocationKind
    var origin: Tile       // top-left
    var w: Int
    var h: Int
    var door: Tile         // walkable tile inside the footprint (bottom centre)
    var openHour: Int
    var closeHour: Int
    var job: Job?
    var styleSeed: Int

    var approach: Tile { door.offset(0, 1) }
    func contains(_ t: Tile) -> Bool {
        t.x >= origin.x && t.x < origin.x + w && t.y >= origin.y && t.y < origin.y + h
    }
    func isOpen(hour: Int) -> Bool { hour >= openHour && hour < closeHour }
}

enum Trait: String, Codable, CaseIterable {
    case kind, grumpy, ambitious, lazy, curious, shy, outgoing, frugal, generous
}

enum GoalKind: String, Codable, CaseIterable {
    case saveMoney, makeFriend, findLove, getPromoted, mendFeud, leaveTown
}

struct Goal: Codable, Equatable {
    var kind: GoalKind
    var targetID: Int?
    var amount: Int
}

struct Memory: Codable, Equatable {
    var day: Int
    var minute: Int
    var text: String
    var aboutID: Int?
    var weight: Int
}

struct Appearance: Codable, Equatable {
    var skin: Int
    var hair: Int
    var shirt: Int
    var hairStyle: Int
}

struct NPC: Codable, Equatable, Identifiable {
    var id: Int
    var name: String
    var age: Int
    var traits: [Trait]
    var goal: Goal
    var money: Int
    var energy: Int
    var mood: Int
    var homeID: Int
    var jobID: Int?
    var jobLevel: Int
    var shifts: Int
    var pos: Tile
    var insideID: Int?        // location the NPC is currently inside (hidden on map)
    var leisureTarget: Tile?
    var activity: String
    var memories: [Memory]
    var relations: [Int: Int]   // other NPC id (or Player.id) -> affinity -100...100
    var partnerID: Int?
    var present: Bool
    var lowMoodDays: Int
    var owesPlayer: Int
    var lastTalkDay: Int
    var arrivedDay: Int
    var departedDay: Int?
    var goalsCompleted: Int
    var look: Appearance

    func has(_ t: Trait) -> Bool { traits.contains(t) }
    func rel(_ id: Int) -> Int { relations[id] ?? 0 }
}

struct Player: Codable, Equatable {
    static let id = -1
    var name: String
    var pos: Tile
    var money: Int
    var energy: Int
    var mood: Int
    var homeID: Int
    var jobID: Int?
    var jobLevel: Int
    var shifts: Int
    var skill: Int
    var debt: Int
    var lastShiftDay: Int
    var knownGoals: [Int]
    var insideID: Int?
    var interiorPos: Tile
    var ownedFurniture: [FurnitureKind]
    var homeFurniture: [PlacedFurniture]
    var nextFurnitureID: Int
    var homeFloorStyle: Int
    var look: Appearance
}

enum SettingPreset: String, Codable, CaseIterable, Identifiable {
    case meadow, harbor, highlands

    var id: String { rawValue }

    var title: String {
        switch self {
        case .meadow: return "Meadow Vale"
        case .harbor: return "Market Harbor"
        case .highlands: return "Highland Village"
        }
    }

    var subtitle: String {
        switch self {
        case .meadow: return "Balanced valley town · 60🪙 · Rent 45"
        case .harbor: return "Bustling trade town · 80🪙 · Rent 55"
        case .highlands: return "Quiet hill folk · 50🪙 · +1 Skill · Rent 40"
        }
    }

    var startMoney: Int {
        switch self {
        case .meadow: return 60
        case .harbor: return 80
        case .highlands: return 50
        }
    }

    var startSkill: Int {
        switch self {
        case .highlands: return 1
        default: return 0
        }
    }

    var rent: Int {
        switch self {
        case .meadow: return 45
        case .harbor: return 55
        case .highlands: return 40
        }
    }

    func openingLine(town: String, name: String) -> String {
        let who = name == "You" ? "You" : name
        switch self {
        case .meadow:
            return "\(who) step off the morning coach into \(town) with \(startMoney) coins and a key to a rented cottage. No one here knows your story yet."
        case .harbor:
            return "\(who) arrive at the busy crossroads of \(town) with \(startMoney) coins in hand. Trade is brisk, rent is \(rent), and opportunity favors the bold."
        case .highlands:
            return "\(who) hike up into the misty ridges of \(town) with \(startMoney) coins and a head start on practical craft. Life moves at its own steady rhythm here."
        }
    }
}

enum FurnitureKind: String, Codable, CaseIterable, Identifiable {
    case bed, bookshelf, desk, plant, rug, coffeeMaker, armchair, lamp, stove

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bed: return "Plush Bed"
        case .bookshelf: return "Oak Bookshelf"
        case .desk: return "Writing Desk"
        case .plant: return "Potted Fern"
        case .rug: return "Woven Rug"
        case .coffeeMaker: return "Coffee Maker"
        case .armchair: return "Reading Chair"
        case .lamp: return "Brass Lamp"
        case .stove: return "Cast-Iron Stove"
        }
    }

    var price: Int {
        switch self {
        case .bed: return 30
        case .bookshelf: return 25
        case .desk: return 22
        case .plant: return 10
        case .rug: return 14
        case .coffeeMaker: return 24
        case .armchair: return 18
        case .lamp: return 12
        case .stove: return 26
        }
    }

    var summary: String {
        switch self {
        case .bed: return "Sleep or nap (+5 mood)"
        case .bookshelf: return "Study at home (+1 skill, 90m)"
        case .desk: return "Journal & practice (+1 skill or +6 mood)"
        case .plant: return "Cozy decor (+2 mood on waking)"
        case .rug: return "Walk-over rug (+2 mood on waking)"
        case .coffeeMaker: return "Brew free coffee (+20 energy)"
        case .armchair: return "Relax (+15 energy, +8 mood)"
        case .lamp: return "Warm light (+2 mood on waking)"
        case .stove: return "Cook a meal at home (+35 energy)"
        }
    }

    /// Rugs can be walked over; other furniture occupies its tile.
    var blocksWalk: Bool { self != .rug }
}

struct PlacedFurniture: Codable, Equatable, Identifiable {
    var id: Int
    var kind: FurnitureKind
    var pos: Tile
}

enum RoomObjectKind: String, Equatable {
    case exitDoor, shopCounter, workStation, bookshelf, bed, table, coffeeMaker, armchair, desk, plant, rug, lamp, stove
}

struct RoomObject: Identifiable, Equatable {
    var id: String
    var kind: RoomObjectKind
    var title: String
    var pos: Tile
    var furnitureID: Int?
    var blocksWalk: Bool {
        kind != .exitDoor && kind != .rug
    }
}

struct InteriorLayout: Equatable {
    static let width = 11
    static let height = 9
    static let entryTile = Tile(x: 5, y: 7)
    static let exitTile = Tile(x: 5, y: 8)

    var locationID: Int
    var kind: LocationKind
    var objects: [RoomObject]

    func walkable(_ t: Tile) -> Bool {
        if t == Self.exitTile { return true }
        guard t.x >= 1, t.x < Self.width - 1, t.y >= 1, t.y < Self.height - 1 else { return false }
        return !objects.contains { $0.blocksWalk && $0.pos == t }
    }

    func object(at t: Tile) -> RoomObject? {
        objects.first { $0.pos == t }
    }
}

enum LogKind: String, Codable { case player, social, economy, arrival, departure, milestone }

struct LogEntry: Codable, Equatable, Identifiable {
    var id: Int
    var day: Int
    var minute: Int
    var kind: LogKind
    var text: String
    var actors: [Int]
}

struct WorldState: Codable, Equatable {
    static let version = 3
    var saveVersion = WorldState.version
    var seed: UInt64
    var rng: SeededRNG
    var townName: String
    var day: Int
    var minute: Int
    var carry: Int
    var weather: Weather
    var width: Int
    var height: Int
    var terrain: [Terrain]
    var locations: [Location]
    var npcs: [NPC]
    var player: Player
    var log: [LogEntry]
    var nextLogID: Int
    var nextNPCID: Int
    var rentDueDay: Int
    var rent: Int
    var usedNames: [String]

    var hour: Int { minute / 60 }
    var clock: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    var weekdayIndex: Int { (day - 1) % 7 }
    var weekdayName: String { ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][weekdayIndex] }
    var isWeekend: Bool { weekdayIndex >= 5 }
    var seasonName: String { ["Spring", "Summer", "Autumn", "Winter"][((day - 1) / 14) % 4] }
    var timeOfDay: String {
        switch hour {
        case 5..<8: return "Dawn"
        case 8..<12: return "Morning"
        case 12..<17: return "Afternoon"
        case 17..<21: return "Evening"
        default: return "Night"
        }
    }

    func terrainAt(_ t: Tile) -> Terrain {
        guard t.x >= 0, t.y >= 0, t.x < width, t.y < height else { return .tree }
        return terrain[t.y * width + t.x]
    }
    func walkable(_ t: Tile) -> Bool { terrainAt(t).walkable }
    func location(_ id: Int?) -> Location? { guard let id else { return nil }; return locations.first { $0.id == id } }
    func npcIndex(_ id: Int) -> Int? { npcs.firstIndex { $0.id == id } }
    func locationAt(_ t: Tile) -> Location? { locations.first { $0.contains(t) } }
    var presentNPCs: [NPC] { npcs.filter { $0.present } }
    func name(of id: Int) -> String {
        id == Player.id ? "you" : (npcs.first { $0.id == id }?.name ?? "someone")
    }
}
