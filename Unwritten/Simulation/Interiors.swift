import Foundation

/// Deterministic interior room layouts, interior pathfinding, and indoor NPC placement.
enum Interiors {
    static func layout(for loc: Location, world w: WorldState) -> InteriorLayout {
        var objects: [RoomObject] = [
            RoomObject(id: "exit", kind: .exitDoor, title: "Exit to \(w.townName)", pos: InteriorLayout.exitTile, furnitureID: nil)
        ]
        switch loc.kind {
        case .home:
            if loc.id == w.player.homeID {
                for f in w.player.homeFurniture {
                    objects.append(RoomObject(id: "f_\(f.id)", kind: roomKind(for: f.kind), title: f.kind.title, pos: f.pos, furnitureID: f.id))
                }
            } else {
                objects.append(contentsOf: [
                    RoomObject(id: "npc_bed", kind: .bed, title: "Bed", pos: Tile(x: 2, y: 2), furnitureID: nil),
                    RoomObject(id: "npc_shelf", kind: .bookshelf, title: "Bookshelf", pos: Tile(x: 8, y: 1), furnitureID: nil),
                    RoomObject(id: "npc_table", kind: .table, title: "Dining Table", pos: Tile(x: 5, y: 4), furnitureID: nil),
                    RoomObject(id: "npc_plant", kind: .plant, title: "Potted Fern", pos: Tile(x: 1, y: 6), furnitureID: nil),
                ])
            }
        case .cafe:
            objects.append(contentsOf: [
                RoomObject(id: "cafe_counter", kind: .shopCounter, title: "Pastry & Coffee Counter", pos: Tile(x: 3, y: 2), furnitureID: nil),
                RoomObject(id: "cafe_work", kind: .workStation, title: "Espresso Machine", pos: Tile(x: 7, y: 2), furnitureID: nil),
                RoomObject(id: "cafe_t1", kind: .table, title: "Café Table", pos: Tile(x: 3, y: 5), furnitureID: nil),
                RoomObject(id: "cafe_t2", kind: .table, title: "Window Table", pos: Tile(x: 7, y: 5), furnitureID: nil),
                RoomObject(id: "cafe_plant", kind: .plant, title: "Potted Fern", pos: Tile(x: 1, y: 2), furnitureID: nil),
            ])
        case .market:
            objects.append(contentsOf: [
                RoomObject(id: "mkt_counter", kind: .shopCounter, title: "Groceries & Home Goods", pos: Tile(x: 3, y: 2), furnitureID: nil),
                RoomObject(id: "mkt_work", kind: .workStation, title: "Checkout Register", pos: Tile(x: 7, y: 2), furnitureID: nil),
                RoomObject(id: "mkt_shelf1", kind: .shopCounter, title: "Furniture Display", pos: Tile(x: 2, y: 5), furnitureID: nil),
                RoomObject(id: "mkt_shelf2", kind: .table, title: "Produce Crates", pos: Tile(x: 8, y: 5), furnitureID: nil),
            ])
        case .workshop:
            objects.append(contentsOf: [
                RoomObject(id: "ws_work", kind: .workStation, title: "Carpenter's Workbench", pos: Tile(x: 3, y: 2), furnitureID: nil),
                RoomObject(id: "ws_shop", kind: .shopCounter, title: "Handcrafted Furniture", pos: Tile(x: 7, y: 2), furnitureID: nil),
                RoomObject(id: "ws_desk", kind: .desk, title: "Drafting Table", pos: Tile(x: 8, y: 5), furnitureID: nil),
                RoomObject(id: "ws_lamp", kind: .lamp, title: "Workshop Lamp", pos: Tile(x: 2, y: 5), furnitureID: nil),
            ])
        case .library:
            objects.append(contentsOf: [
                RoomObject(id: "lib_s1", kind: .bookshelf, title: "Craft & Trade Manuals", pos: Tile(x: 2, y: 2), furnitureID: nil),
                RoomObject(id: "lib_s2", kind: .bookshelf, title: "Town Almanac & Lore", pos: Tile(x: 5, y: 2), furnitureID: nil),
                RoomObject(id: "lib_s3", kind: .bookshelf, title: "Botany & Architecture", pos: Tile(x: 8, y: 2), furnitureID: nil),
                RoomObject(id: "lib_work", kind: .workStation, title: "Archivist Desk", pos: Tile(x: 7, y: 5), furnitureID: nil),
                RoomObject(id: "lib_table", kind: .table, title: "Reading Table", pos: Tile(x: 3, y: 5), furnitureID: nil),
            ])
        case .tavern:
            objects.append(contentsOf: [
                RoomObject(id: "tav_counter", kind: .shopCounter, title: "Hearth & Stew Counter", pos: Tile(x: 3, y: 2), furnitureID: nil),
                RoomObject(id: "tav_work", kind: .workStation, title: "Tavern Kitchen", pos: Tile(x: 7, y: 2), furnitureID: nil),
                RoomObject(id: "tav_t1", kind: .table, title: "Fireside Table", pos: Tile(x: 3, y: 5), furnitureID: nil),
                RoomObject(id: "tav_t2", kind: .table, title: "Corner Booth", pos: Tile(x: 7, y: 5), furnitureID: nil),
                RoomObject(id: "tav_lamp", kind: .lamp, title: "Lantern Sconce", pos: Tile(x: 1, y: 2), furnitureID: nil),
            ])
        case .park:
            break
        }
        return InteriorLayout(locationID: loc.id, kind: loc.kind, objects: objects)
    }

    static func roomKind(for f: FurnitureKind) -> RoomObjectKind {
        switch f {
        case .bed: return .bed
        case .bookshelf: return .bookshelf
        case .desk: return .desk
        case .plant: return .plant
        case .rug: return .rug
        case .coffeeMaker: return .coffeeMaker
        case .armchair: return .armchair
        case .lamp: return .lamp
        case .stove: return .stove
        }
    }

    /// Deterministic indoor positions for NPCs currently inside `loc`.
    static func npcPositions(in loc: Location, world w: WorldState) -> [Int: Tile] {
        let layout = self.layout(for: loc, world: w)
        let candidates: [Tile] = [
            Tile(x: 7, y: 3), Tile(x: 3, y: 3), Tile(x: 4, y: 5),
            Tile(x: 6, y: 5), Tile(x: 2, y: 4), Tile(x: 8, y: 4),
            Tile(x: 5, y: 3), Tile(x: 6, y: 6)
        ].filter { layout.walkable($0) }
        var result: [Int: Tile] = [:]
        let inside = w.npcs.filter { $0.present && $0.insideID == loc.id }.sorted { $0.id < $1.id }
        for (idx, npc) in inside.enumerated() {
            if !candidates.isEmpty {
                result[npc.id] = candidates[idx % candidates.count]
            } else {
                result[npc.id] = InteriorLayout.entryTile
            }
        }
        return result
    }

    /// Shortest walkable path inside a room, stopping adjacent if destination is a solid object.
    static func path(_ layout: InteriorLayout, from start: Tile, to goal: Tile) -> [Tile] {
        if start == goal { return [] }
        let target: Tile
        if layout.walkable(goal) {
            target = goal
        } else {
            let adj = [Tile(x: goal.x, y: goal.y + 1), Tile(x: goal.x - 1, y: goal.y),
                       Tile(x: goal.x + 1, y: goal.y), Tile(x: goal.x, y: goal.y - 1)]
                .filter { layout.walkable($0) }
                .sorted { $0.dist(start) < $1.dist(start) }
            guard let best = adj.first else { return [] }
            target = best
        }
        if start == target { return [] }
        var queue = [start]
        var cameFrom: [Tile: Tile] = [start: start]
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            if cur == target { break }
            for n in [Tile(x: cur.x + 1, y: cur.y), Tile(x: cur.x - 1, y: cur.y),
                      Tile(x: cur.x, y: cur.y + 1), Tile(x: cur.x, y: cur.y - 1)] {
                guard layout.walkable(n), cameFrom[n] == nil else { continue }
                cameFrom[n] = cur
                queue.append(n)
            }
        }
        guard cameFrom[target] != nil else { return [] }
        var out: [Tile] = []
        var c = target
        while c != start { out.append(c); c = cameFrom[c]! }
        return out.reversed()
    }
}
