import Foundation

/// Builds a fresh, fully deterministic world from a seed.
enum WorldGen {
    static let width = 23
    static let height = 40
    static let roadRows = [7, 15, 23, 31, 38]
    static let roadCol = 11
    static let lotRows = [4, 12, 20, 28, 35]
    static let lotCols = [1, 5, 14, 18]

    static let firstNames = ["Mara", "Jonah", "Iris", "Theo", "Nell", "Otto", "Priya", "Silas", "Wren", "Bea",
                             "Caspian", "Dora", "Emil", "Fern", "Gus", "Hana", "Ivo", "June", "Kit", "Lou",
                             "Milo", "Nadia", "Odile", "Pip", "Rosa", "Sol", "Tamsin", "Uma", "Vic", "Yara",
                             "Bram", "Cleo", "Felix", "Greta", "Hugo", "Lina"]
    static let townPrefixes = ["Hollow", "Bramble", "Lantern", "Willow", "Copper", "Thistle", "Marrow", "Fennel"]
    static let townSuffixes = ["brook", "ford", "vale", "end", "moor", "wick"]
    static let placeNames: [LocationKind: [String]] = [
        .cafe: ["The Kettle", "Dawn Café", "Crumb & Cup", "The Copper Pot"],
        .workshop: ["Oak & Iron", "Tinker's Yard", "The Lathe", "Gearwright's"],
        .market: ["Corner Market", "Harvest Stall", "The Pantry", "Daily Goods"],
        .library: ["Quiet Pages", "The Archive", "Inkwell Library", "Lamp Library"],
        .tavern: ["The Lantern Inn", "Hearth & Ale", "The Foxglove", "Bramble Tavern"],
        .park: ["Green Commons", "Fountain Park", "Clover Green", "Old Oak Park"],
    ]

    static func make(seed: UInt64,
                     setting: SettingPreset = .meadow,
                     playerName: String = "You",
                     playerLook: Appearance = Appearance(skin: 1, hair: 1, shirt: 1, hairStyle: 0)) -> WorldState {
        var rng = SeededRNG(seed: seed)
        var terrain = [Terrain](repeating: .grass, count: width * height)
        func set(_ x: Int, _ y: Int, _ t: Terrain) {
            guard x >= 0, y >= 0, x < width, y < height else { return }
            terrain[y * width + x] = t
        }
        func get(_ x: Int, _ y: Int) -> Terrain { terrain[y * width + x] }

        // Border woods and roads.
        for x in 0..<width { set(x, 0, .tree); set(x, height - 1, .tree) }
        for y in 0..<height { set(0, y, .tree); set(width - 1, y, .tree) }
        for r in roadRows { for x in 1..<(width - 1) { set(x, r, .road) } }
        for y in 1..<(height - 1) { set(roadCol, y, .road) }

        // Lots.
        var lots: [Tile] = []
        for r in lotRows { for c in lotCols { lots.append(Tile(x: c, y: r)) } }
        rng.shuffle(&lots)
        let kinds: [LocationKind] = [.home, .cafe, .workshop, .market, .library, .tavern, .park, .park] + Array(repeating: .home, count: 12)
        var locations: [Location] = []
        var used = Set<String>()
        for (i, lot) in lots.enumerated() {
            let kind = kinds[i]
            let door = Tile(x: lot.x + 1, y: lot.y + 2)
            var name: String
            var job: Job?
            var open = 0, close = 24
            switch kind {
            case .home:
                name = i == 0 ? "Your Home" : "Home"
            case .cafe:
                name = rng.pick(placeNames[.cafe]!); open = 7; close = 20
                job = Job(title: "Barista", wage: 7, maxStaff: 3, requiredSkill: 0)
            case .workshop:
                name = rng.pick(placeNames[.workshop]!); open = 8; close = 18
                job = Job(title: "Carpenter", wage: 10, maxStaff: 3, requiredSkill: 2)
            case .market:
                name = rng.pick(placeNames[.market]!); open = 8; close = 21
                job = Job(title: "Clerk", wage: 8, maxStaff: 3, requiredSkill: 0)
            case .library:
                name = rng.pick(placeNames[.library]!); open = 9; close = 19
                job = Job(title: "Archivist", wage: 12, maxStaff: 2, requiredSkill: 4)
            case .tavern:
                name = rng.pick(placeNames[.tavern]!); open = 11; close = 23
                job = Job(title: "Innkeeper", wage: 9, maxStaff: 3, requiredSkill: 1)
            case .park:
                let choices = placeNames[.park]!.filter { !used.contains($0) }
                name = rng.pick(choices.isEmpty ? placeNames[.park]! : choices)
            }
            used.insert(name)
            locations.append(Location(id: i, name: name, kind: kind, origin: lot, w: 3, h: 3, door: door,
                                      openHour: open, closeHour: close, job: job, styleSeed: rng.int(0...999)))
            for dy in 0..<3 { for dx in 0..<3 {
                let x = lot.x + dx, y = lot.y + dy
                if kind == .park {
                    set(x, y, (dx == 1 || dy == 2) ? .path : (rng.chance(0.3) ? .tree : .flower))
                } else {
                    set(x, y, .wall)
                }
            }}
            set(door.x, door.y, kind == .park ? .path : .door)
        }

        // Decoration on free grass: pond, trees, flowers (never on roads or approach tiles).
        let approaches = Set(locations.map { $0.approach })
        let pondX = rng.chance(0.5) ? 9 : 12, pondY = rng.chance(0.5) ? 9 : 25
        for y in pondY...(pondY + 1) { for x in pondX...(pondX + 1) where get(x, y) == .grass && !approaches.contains(Tile(x: x, y: y)) { set(x, y, .water) } }
        for y in 1..<(height - 1) { for x in 1..<(width - 1) where get(x, y) == .grass {
            let t = Tile(x: x, y: y)
            if approaches.contains(t) { continue }
            let roll = rng.double()
            if roll < 0.10 { set(x, y, .tree) } else if roll < 0.22 { set(x, y, .flower) }
        }}

        let starterHome: [PlacedFurniture] = [
            PlacedFurniture(id: 1, kind: .bed, pos: Tile(x: 2, y: 2)),
            PlacedFurniture(id: 2, kind: .lamp, pos: Tile(x: 3, y: 2)),
            PlacedFurniture(id: 3, kind: .rug, pos: Tile(x: 5, y: 4)),
        ]
        let cleanName = playerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? "You" : cleanName
        var world = WorldState(seed: seed, rng: rng, townName: "", day: 1, minute: 7 * 60, carry: 0, weather: .clear,
                               width: width, height: height, terrain: terrain, locations: locations, npcs: [],
                               player: Player(name: finalName, pos: locations[0].approach, money: setting.startMoney, energy: 100, mood: 60,
                                              homeID: 0, jobID: nil, jobLevel: 0, shifts: 0, skill: setting.startSkill, debt: 0,
                                              lastShiftDay: 0, knownGoals: [], insideID: nil,
                                              interiorPos: InteriorLayout.entryTile,
                                              ownedFurniture: [.plant], homeFurniture: starterHome, nextFurnitureID: 4,
                                              homeFloorStyle: 0, look: playerLook),
                               log: [], nextLogID: 0, nextNPCID: 0, rentDueDay: 7, rent: setting.rent, usedNames: [])
        world.townName = world.rng.pick(townPrefixes) + world.rng.pick(townSuffixes)

        for _ in 0..<18 { _ = spawnNPC(&world, arriving: false) }
        seedRelationships(&world)
        for i in world.npcs.indices { world.npcs[i].goal = makeGoal(&world, for: world.npcs[i]) }
        world.addLog(.milestone, setting.openingLine(town: world.townName, name: finalName), [])
        return world
    }

    /// Creates an NPC in a home with free space. Returns nil if the town is full.
    @discardableResult
    static func spawnNPC(_ w: inout WorldState, arriving: Bool) -> Int? {
        let homes = w.locations.filter { $0.kind == .home && $0.id != w.player.homeID }
        let occupancy = Dictionary(grouping: w.presentNPCs, by: { $0.homeID }).mapValues { $0.count }
        guard let home = homes.filter({ (occupancy[$0.id] ?? 0) < 2 }).sorted(by: { (occupancy[$0.id] ?? 0) < (occupancy[$1.id] ?? 0) }).first else { return nil }
        let free = firstNames.filter { !w.usedNames.contains($0) }
        guard !free.isEmpty else { return nil }
        let name = w.rng.pick(free)
        w.usedNames.append(name)
        var traits = Trait.allCases
        w.rng.shuffle(&traits)
        var chosen = [traits[0]]
        let clashes: Set<Set<Trait>> = [[.kind, .grumpy], [.shy, .outgoing], [.frugal, .generous], [.ambitious, .lazy]]
        if let second = traits.dropFirst().first(where: { !clashes.contains([traits[0], $0]) }) { chosen.append(second) }

        // Find a job with a vacancy (about 70% of townsfolk work).
        var jobID: Int?
        if w.rng.chance(0.7) {
            let workplaces = w.locations.filter { loc in
                guard let job = loc.job else { return false }
                return w.presentNPCs.filter { $0.jobID == loc.id }.count < job.maxStaff - 1
            }
            if !workplaces.isEmpty { jobID = w.rng.pick(workplaces).id }
        }
        let id = w.nextNPCID
        w.nextNPCID += 1
        let npc = NPC(id: id, name: name, age: w.rng.int(18...70), traits: chosen,
                      goal: Goal(kind: .saveMoney, targetID: nil, amount: 150),
                      money: w.rng.int(20...120), energy: w.rng.int(60...100), mood: w.rng.int(45...80),
                      homeID: home.id, jobID: jobID, jobLevel: 0, shifts: 0,
                      pos: arriving ? Tile(x: roadCol, y: height - 2) : home.door, insideID: arriving ? nil : home.id,
                      leisureTarget: nil, activity: arriving ? "Just arrived" : "At home",
                      memories: [], relations: [:], partnerID: nil, present: true, lowMoodDays: 0, owesPlayer: 0,
                      lastTalkDay: 0, arrivedDay: w.day, departedDay: nil, goalsCompleted: 0,
                      look: Appearance(skin: w.rng.int(0...4), hair: w.rng.int(0...6), shirt: w.rng.int(0...7), hairStyle: w.rng.int(0...2)))
        w.npcs.append(npc)
        if arriving {
            let idx = w.npcs.count - 1
            for other in w.presentNPCs where other.id != id {
                let a = w.rng.int(-10...20)
                w.npcs[idx].relations[other.id] = a
                if let o = w.npcIndex(other.id) { w.npcs[o].relations[id] = a }
            }
            w.npcs[idx].goal = makeGoal(&w, for: w.npcs[idx])
            let job = w.location(jobID).map { " and has found work at \($0.name)" } ?? ""
            w.addLog(.arrival, "\(name), a \(chosen.map(\.rawValue).joined(separator: ", ")) newcomer, moved into town\(job).", [id])
        }
        return id
    }

    static func seedRelationships(_ w: inout WorldState) {
        let ids = w.npcs.map(\.id)
        for (i, a) in ids.enumerated() { for b in ids[(i + 1)...] {
            var v = w.rng.int(-20...40)
            if w.rng.chance(0.12) { v = w.rng.int(-60 ... -40) }
            if w.rng.chance(0.12) { v = w.rng.int(50...70) }
            w.npcs[i].relations[b] = v
            w.npcs[w.npcIndex(b)!].relations[a] = v
        }}
    }

    static func makeGoal(_ w: inout WorldState, for npc: NPC) -> Goal {
        let others = w.presentNPCs.filter { $0.id != npc.id }
        var options: [GoalKind] = [.saveMoney, .makeFriend]
        if npc.jobID != nil { options.append(.getPromoted) }
        if npc.partnerID == nil, others.contains(where: { npc.rel($0.id) > 20 }) { options.append(.findLove) }
        if others.contains(where: { npc.rel($0.id) < -30 }) { options.append(.mendFeud) }
        if npc.mood < 40 || npc.has(.curious) { options.append(.leaveTown) }
        switch w.rng.pick(options) {
        case .saveMoney: return Goal(kind: .saveMoney, targetID: nil, amount: npc.money + w.rng.int(60...140))
        case .makeFriend: return Goal(kind: .makeFriend, targetID: nil, amount: 60)
        case .getPromoted: return Goal(kind: .getPromoted, targetID: nil, amount: npc.shifts + w.rng.int(4...7))
        case .findLove:
            let t = others.filter { npc.rel($0.id) > 20 }.max { npc.rel($0.id) < npc.rel($1.id) }!
            return Goal(kind: .findLove, targetID: t.id, amount: 75)
        case .mendFeud:
            let t = others.min { npc.rel($0.id) < npc.rel($1.id) }!
            return Goal(kind: .mendFeud, targetID: t.id, amount: 0)
        case .leaveTown: return Goal(kind: .leaveTown, targetID: nil, amount: npc.money + w.rng.int(80...160))
        }
    }
}

extension WorldState {
    mutating func addLog(_ kind: LogKind, _ text: String, _ actors: [Int]) {
        log.append(LogEntry(id: nextLogID, day: day, minute: minute, kind: kind, text: text, actors: actors))
        nextLogID += 1
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }
}
