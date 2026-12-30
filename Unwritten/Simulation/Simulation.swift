import Foundation

/// Pure rules that advance the world. All randomness comes from `world.rng`.
enum Simulation {
    static let tickMinutes = 10

    /// Advances world time; NPCs act on every 10-minute tick whether or not the player watches.
    static func advance(_ w: inout WorldState, minutes: Int) {
        w.carry += max(0, minutes)
        while w.carry >= tickMinutes {
            w.carry -= tickMinutes
            tick(&w)
        }
    }

    static func tick(_ w: inout WorldState) {
        w.minute += tickMinutes
        if w.minute >= 1440 {
            w.minute -= 1440
            w.day += 1
            dailyUpdate(&w)
        }
        if w.minute % 30 == 0 { playerUpkeep(&w) }
        for i in w.npcs.indices where w.npcs[i].present { npcStep(&w, i) }
        socialize(&w)
    }

    // MARK: - Pathfinding

    static func neighbours(_ t: Tile) -> [Tile] { [t.offset(1, 0), t.offset(-1, 0), t.offset(0, 1), t.offset(0, -1)] }

    /// Breadth-first path (excluding start). Empty if unreachable or already there.
    static func path(_ w: WorldState, from: Tile, to: Tile) -> [Tile] {
        guard from != to, w.walkable(to) else { return [] }
        var prev: [Tile: Tile] = [from: from]
        var queue = [from]
        var head = 0
        while head < queue.count {
            let cur = queue[head]; head += 1
            if cur == to { break }
            for n in neighbours(cur) where w.walkable(n) && prev[n] == nil {
                prev[n] = cur
                queue.append(n)
            }
        }
        guard prev[to] != nil else { return [] }
        var out: [Tile] = []
        var c = to
        while c != from { out.append(c); c = prev[c]! }
        return out.reversed()
    }

    // MARK: - NPC behaviour

    static func npcStep(_ w: inout WorldState, _ i: Int) {
        let h = w.hour
        var n = w.npcs[i]
        let job = w.location(n.jobID)
        let home = w.location(n.homeID)!
        var destination: Tile
        var enterID: Int?
        var doing: String

        if h < 7 || h >= 22 || n.energy < 12 {
            destination = home.door; enterID = home.id; doing = "Sleeping"
        } else if let job, let j = job.job, job.isOpen(hour: h), h < job.closeHour - 1, !(n.has(.lazy) && n.energy < 30) {
            destination = job.door; enterID = job.id; doing = "Working as \(j.title.lowercased()) at \(job.name)"
        } else {
            if n.leisureTarget == nil || w.minute % 120 == 0 { n.leisureTarget = pickLeisure(&w, n) }
            destination = n.leisureTarget ?? home.approach
            let place = w.locationAt(destination) ?? w.locations.min { $0.approach.dist(destination) < $1.approach.dist(destination) }
            doing = "Spending time near \(place?.name ?? "town")"
        }

        if n.pos == destination {
            n.insideID = enterID
        } else {
            n.insideID = nil
            if let step = path(w, from: n.pos, to: destination).first { n.pos = step }
            doing = "Walking"
        }
        if n.pos == destination { n.insideID = enterID }

        // Energy and income.
        switch doing {
        case "Sleeping" where n.insideID != nil: n.energy = min(100, n.energy + 3)
        case _ where doing.hasPrefix("Working") && n.insideID != nil:
            n.energy = max(0, n.energy - 1)
            if w.minute % 60 == 0, let j = job?.job {
                n.money += j.wage + n.jobLevel * 2
                n.shifts += (h == (job!.closeHour - 2)) ? 1 : 0
            }
        default: if w.minute % 20 == 0 { n.energy = max(0, n.energy - 1) }
        }
        n.activity = doing
        w.npcs[i] = n
    }

    static func pickLeisure(_ w: inout WorldState, _ n: NPC) -> Tile {
        var candidates: [Location] = []
        let h = w.hour
        let open = w.locations.filter {
            $0.kind != .home && $0.isOpen(hour: h) && (w.weather != .rainy || $0.kind != .park)
        }
        if let t = n.goal.targetID, let target = w.npcs.first(where: { $0.id == t && $0.present }), n.goal.kind == .findLove || n.goal.kind == .mendFeud {
            return target.insideID == nil ? target.pos : (w.location(target.insideID)?.approach ?? target.pos)
        }
        for loc in open {
            var weight = 1
            if loc.kind == .park && (n.has(.outgoing) || n.goal.kind == .makeFriend) { weight += 3 }
            if loc.kind == .cafe && !n.has(.frugal) { weight += 2 }
            if loc.kind == .library && (n.has(.curious) || n.has(.shy)) { weight += 3 }
            if loc.kind == .market { weight += 1 }
            candidates += Array(repeating: loc, count: weight)
        }
        guard !candidates.isEmpty else { return w.location(n.homeID)!.approach }
        let loc = w.rng.pick(candidates)
        if loc.kind == .park {
            let tiles = (0..<loc.w).flatMap { dx in (0..<loc.h).map { dy in loc.origin.offset(dx, dy) } }.filter { w.walkable($0) }
            return w.rng.pick(tiles)
        }
        let spots = [loc.approach, loc.approach.offset(-1, 0), loc.approach.offset(1, 0)].filter { w.walkable($0) }
        return w.rng.pick(spots)
    }

    static func compatibility(_ a: NPC, _ b: NPC) -> Int {
        var s = 0
        for t in a.traits { for u in b.traits {
            if t == u { s += 2 }
            if (t == .grumpy) != (u == .grumpy) && (t == .kind || u == .kind) { s += 1 }
            if t == .grumpy || u == .grumpy { s -= 2 }
            if t == .generous || u == .generous { s += 1 }
        }}
        return s
    }

    /// NPCs that are outdoors and close to each other may interact; results change relationships and memories.
    static func socialize(_ w: inout WorldState) {
        let outdoors = w.npcs.indices.filter { w.npcs[$0].present && w.npcs[$0].activity != "Sleeping" }
        for (k, ai) in outdoors.enumerated() { for bi in outdoors[(k + 1)...] {
            let a = w.npcs[ai], b = w.npcs[bi]
            let together = a.insideID == nil && b.insideID == nil ? a.pos.dist(b.pos) <= 2 : (a.insideID != nil && a.insideID == b.insideID)
            let p = a.insideID == nil ? (a.activity == "Walking" ? 0.04 : 0.12) : 0.05
            guard together, w.rng.chance(p) else { continue }
            let before = a.rel(b.id)
            let roll = compatibility(a, b) + before / 25 + w.rng.int(-4...4)
            let delta = roll >= 0 ? w.rng.int(2...6) : -w.rng.int(2...6)
            let after = max(-100, min(100, before + delta))
            w.npcs[ai].relations[b.id] = after
            w.npcs[bi].relations[a.id] = after
            w.npcs[ai].mood = clamp(a.mood + delta / 2)
            w.npcs[bi].mood = clamp(b.mood + delta / 2)
            let verb = delta > 0 ? "had a good conversation with" : "bickered with"
            if abs(delta) >= 5 {
                w.npcs[ai].memories.appendCapped(Memory(day: w.day, minute: w.minute, text: "\(verb.capitalizedFirst) \(b.name)", aboutID: b.id, weight: delta))
                w.npcs[bi].memories.appendCapped(Memory(day: w.day, minute: w.minute, text: "\(verb.capitalizedFirst) \(a.name)", aboutID: a.id, weight: delta))
            }
            if before < 50 && after >= 50 {
                w.addLog(.social, "\(a.name) and \(b.name) have become good friends.", [a.id, b.id])
            } else if before > -40 && after <= -40 {
                w.addLog(.social, "\(a.name) and \(b.name) are now openly feuding.", [a.id, b.id])
            } else if before < 75, after >= 75, a.partnerID == nil, b.partnerID == nil,
                      (a.goal.kind == .findLove && a.goal.targetID == b.id) || (b.goal.kind == .findLove && b.goal.targetID == a.id) {
                w.npcs[ai].partnerID = b.id
                w.npcs[bi].partnerID = a.id
                let occA = w.presentNPCs.filter { $0.homeID == a.homeID }.count
                if occA < 2 && a.homeID != b.homeID { w.npcs[bi].homeID = a.homeID }
                w.addLog(.milestone, "\(a.name) and \(b.name) are now a couple.", [a.id, b.id])
            }
        }}
    }

    // MARK: - Daily rules

    static func dailyUpdate(_ w: inout WorldState) {
        let roll = w.rng.double()
        w.weather = roll < 0.60 ? .clear : (roll < 0.85 ? .breezy : .rainy)
        if w.weekdayIndex == 5 {
            w.addLog(.milestone, "Weekend Market Day in \(w.townName) — the town is lively.", [])
        }
        for i in w.npcs.indices where w.npcs[i].present {
            var n = w.npcs[i]
            n.money -= n.has(.frugal) ? 4 : 7
            if n.money < 0 { n.mood = clamp(n.mood - 8) }
            let friends = n.relations.filter { id, v in v >= 50 && w.npcs.contains { $0.id == id && $0.present } }.count
            n.mood = clamp(n.mood + (friends > 0 ? 3 : -3) + (n.jobID == nil ? -2 : 1) + (n.partnerID != nil ? 3 : 0))
            n.lowMoodDays = n.mood < 22 ? n.lowMoodDays + 1 : 0
            // Repay player loans when comfortable.
            if n.owesPlayer > 0 && n.money > 70 {
                let amt = min(n.owesPlayer, n.money - 50)
                n.money -= amt; n.owesPlayer -= amt; w.player.money += amt
                n.relations[Player.id] = min(100, n.rel(Player.id) + 3)
                w.addLog(.economy, "\(n.name) repaid you \(amt) coins.", [n.id, Player.id])
            }
            // Unemployed NPCs look for work.
            if n.jobID == nil, n.has(.ambitious) || n.money < 30 || n.goal.kind == .saveMoney {
                if let loc = w.locations.first(where: { l in
                    guard let j = l.job else { return false }
                    return staffCount(w, l.id) < j.maxStaff && j.requiredSkill <= 2
                }) {
                    n.jobID = loc.id
                    w.addLog(.economy, "\(n.name) was hired as \(loc.job!.title.lowercased()) at \(loc.name).", [n.id])
                }
            }
            w.npcs[i] = n
            evaluateGoal(&w, i)
        }
        // Departures.
        for i in w.npcs.indices where w.npcs[i].present {
            let n = w.npcs[i]
            let wantsOut = n.goal.kind == .leaveTown && n.money >= n.goal.amount
            if n.lowMoodDays >= 3 || wantsOut {
                w.npcs[i].present = false
                w.npcs[i].departedDay = w.day
                w.npcs[i].insideID = nil
                if let p = n.partnerID, let pi = w.npcIndex(p) { w.npcs[pi].partnerID = nil; w.npcs[pi].mood = clamp(w.npcs[pi].mood - 20) }
                let why = wantsOut ? "having saved enough to start over elsewhere" : "after days of unhappiness"
                w.addLog(.departure, "\(n.name) left \(w.townName) \(why).", [n.id])
            }
        }
        // Arrivals keep the town changing.
        if w.presentNPCs.count < 22 && w.rng.chance(w.presentNPCs.count < 16 ? 0.6 : 0.25) {
            WorldGen.spawnNPC(&w, arriving: true)
        }
        // Player economy: rent and job attendance.
        if w.day >= w.rentDueDay {
            let paid = min(w.player.money, w.rent)
            w.player.money -= paid
            if paid < w.rent {
                w.player.debt += w.rent - paid
                w.player.mood = clamp(w.player.mood - 15)
                w.addLog(.economy, "Rent day: you could only pay \(paid) of \(w.rent) coins. Debt is now \(w.player.debt).", [Player.id])
            } else {
                w.addLog(.economy, "Rent day: you paid \(w.rent) coins.", [Player.id])
            }
            w.rentDueDay += 7
            if w.player.debt > 3 * w.rent {
                w.player.mood = clamp(w.player.mood - 10)
                w.addLog(.economy, "Your landlord warns that your debt (\(w.player.debt)) cannot keep growing.", [Player.id])
            }
        }
        if let jid = w.player.jobID, w.day - w.player.lastShiftDay > 3 {
            w.addLog(.economy, "You were let go from \(w.location(jid)!.name) for missing shifts.", [Player.id])
            w.player.jobID = nil
            w.player.jobLevel = 0
        }
    }

    static func evaluateGoal(_ w: inout WorldState, _ i: Int) {
        var n = w.npcs[i]
        var done = false
        var text = ""
        switch n.goal.kind {
        case .saveMoney:
            done = n.money >= n.goal.amount; text = "\(n.name) reached a savings goal of \(n.goal.amount) coins."
        case .makeFriend:
            if let f = n.relations.sorted(by: { $0.key < $1.key }).first(where: { $0.value >= n.goal.amount }) {
                done = true; text = "\(n.name) found a real friend in \(w.name(of: f.key).capitalizedFirst)."
            }
        case .getPromoted:
            if n.jobID != nil && n.shifts >= n.goal.amount {
                done = true; n.jobLevel += 1
                text = "\(n.name) was promoted at \(w.location(n.jobID)!.name)."
            }
        case .findLove:
            done = n.partnerID != nil
            if done { text = "\(n.name) found love with \(w.name(of: n.partnerID!))." }
            if let t = n.goal.targetID, !(w.npcs.first { $0.id == t }?.present ?? false) { n.goal = WorldGen.makeGoal(&w, for: n) }
        case .mendFeud:
            if let t = n.goal.targetID, n.rel(t) >= 0 { done = true; text = "\(n.name) made peace with \(w.name(of: t))." }
        case .leaveTown:
            break // handled as a departure
        }
        if done {
            n.mood = clamp(n.mood + 20)
            n.goalsCompleted += 1
            n.memories.appendCapped(Memory(day: w.day, minute: w.minute, text: "Achieved: \(n.goal.kind.rawValue)", aboutID: nil, weight: 20))
            w.addLog(.milestone, text, [n.id])
            n.goal = WorldGen.makeGoal(&w, for: n)
        }
        w.npcs[i] = n
    }

    static func staffCount(_ w: WorldState, _ locID: Int) -> Int {
        w.presentNPCs.filter { $0.jobID == locID }.count + (w.player.jobID == locID ? 1 : 0)
    }

    static func playerUpkeep(_ w: inout WorldState) {
        w.player.energy = max(0, w.player.energy - 1)
        if w.player.energy == 0 {
            let fee = min(10, w.player.money)
            w.player.money -= fee
            w.player.energy = 40
            w.player.mood = clamp(w.player.mood - 10)
            w.player.pos = w.location(w.player.homeID)!.approach
            w.addLog(.player, "You collapsed from exhaustion. A neighbour helped you home (\(fee) coins for the doctor).", [Player.id])
        }
    }
}

func clamp(_ v: Int, _ lo: Int = 0, _ hi: Int = 100) -> Int { max(lo, min(hi, v)) }

extension Array where Element == Memory {
    mutating func appendCapped(_ m: Memory) {
        append(m)
        if count > 12 { removeFirst(count - 12) }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
