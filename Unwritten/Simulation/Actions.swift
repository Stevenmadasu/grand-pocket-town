import Foundation

enum ActionKind: String, Codable, CaseIterable {
    // People
    case talk, gift, help, lend, gossip, argue
    // Places & Interiors
    case enter, exit, work, workTask, apply, quit, buyMeal, sleep, rest, study, payDebt
    case brewCoffee, relaxChair, journalDesk, cookMeal
}

enum ActionTarget: Equatable {
    case npc(Int)
    case location(Int)
    case roomObject(locationID: Int, objectID: String)
}

struct ActionOption: Identifiable, Equatable {
    var kind: ActionKind
    var title: String
    var detail: String
    var blockedReason: String?
    var id: String { kind.rawValue }
    var enabled: Bool { blockedReason == nil }
}

struct ActionOutcome: Equatable {
    var success: Bool
    var message: String
}

/// Validates and applies player actions. Every action either fails with a reason
/// and leaves the world untouched, or mutates the world and writes history.
enum Actions {
    static let reach = 2

    static func options(_ w: WorldState, _ target: ActionTarget) -> [ActionOption] {
        let kinds: [ActionKind]
        switch target {
        case .npc: kinds = [.talk, .gift, .help, .lend, .gossip, .argue]
        case .location(let id):
            guard let loc = w.location(id) else { return [] }
            switch loc.kind {
            case .home: kinds = id == w.player.homeID ? [.enter, .sleep, .payDebt] : [.enter]
            case .park: kinds = [.rest]
            case .cafe, .market, .tavern: kinds = [.enter, .work, .apply, .quit, .buyMeal]
            case .workshop: kinds = [.enter, .work, .apply, .quit]
            case .library: kinds = [.enter, .study, .work, .apply, .quit]
            }
        case .roomObject(let locID, let objID):
            guard let loc = w.location(locID) else { return [] }
            let layout = Interiors.layout(for: loc, world: w)
            guard let obj = layout.objects.first(where: { $0.id == objID }) else { return [] }
            switch obj.kind {
            case .exitDoor: kinds = [.exit]
            case .workStation: kinds = [.workTask, .work, .apply, .quit]
            case .shopCounter: kinds = loc.kind == .workshop ? [.apply] : [.buyMeal]
            case .bookshelf: kinds = [.study]
            case .bed: kinds = loc.id == w.player.homeID ? [.sleep] : []
            case .coffeeMaker: kinds = [.brewCoffee]
            case .armchair: kinds = [.relaxChair]
            case .table: kinds = loc.kind == .cafe ? [.buyMeal, .relaxChair] : [.relaxChair]
            case .desk: kinds = [.journalDesk]
            case .stove: kinds = [.cookMeal]
            case .plant, .rug, .lamp: kinds = []
            }
        }
        return kinds.compactMap { k in
            let reason = validate(w, k, target)
            if (k == .quit || k == .work || k == .workTask) && w.player.jobID != targetLocationID(target) { return nil }
            if k == .apply && w.player.jobID == targetLocationID(target) { return nil }
            if k == .enter && w.player.insideID == targetLocationID(target) { return nil }
            return ActionOption(kind: k, title: title(k, w, target), detail: detail(k, w, target), blockedReason: reason)
        }
    }

    static func targetLocationID(_ t: ActionTarget) -> Int? {
        switch t {
        case .location(let id): return id
        case .roomObject(let locID, _): return locID
        case .npc: return nil
        }
    }

    static func title(_ k: ActionKind, _ w: WorldState, _ t: ActionTarget) -> String {
        switch k {
        case .talk: return "Chat"
        case .gift: return "Give a gift"
        case .help: return "Lend a hand"
        case .lend: return "Lend 20 coins"
        case .gossip: return "Ask about their life"
        case .argue: return "Pick an argument"
        case .enter: return "Go inside"
        case .exit: return "Step outside"
        case .work: return "Work a full shift (4 h)"
        case .workTask: return workTaskTitle(w, t)
        case .apply: return "Apply for a job"
        case .quit: return "Quit job"
        case .buyMeal: return "Buy food & drink"
        case .sleep: return "Sleep until morning"
        case .rest: return "Relax on a bench"
        case .study: return "Study"
        case .payDebt: return "Pay the landlord"
        case .brewCoffee: return "Brew fresh coffee"
        case .relaxChair: return "Sit & relax"
        case .journalDesk: return "Write & practice"
        case .cookMeal: return "Cook a warm meal"
        }
    }

    static func workTaskTitle(_ w: WorldState, _ t: ActionTarget) -> String {
        guard let loc = targetLocationID(t).flatMap({ w.location($0) }) else { return "Do work task" }
        switch loc.kind {
        case .cafe: return "Brew espresso orders"
        case .market: return "Ring up customers"
        case .workshop: return "Craft & repair timber"
        case .library: return "Catalog manuscripts"
        case .tavern: return "Serve stew & ale"
        default: return "Do work task"
        }
    }

    static func detail(_ k: ActionKind, _ w: WorldState, _ t: ActionTarget) -> String {
        let job = targetLocationID(t).flatMap { w.location($0)?.job }
        switch k {
        case .talk: return "20 min · builds rapport once a day"
        case .gift: return "−8 coins · 15 min · they'll remember"
        case .help: return "1 h · −20 energy · strong rapport"
        case .lend: return "−20 coins · repaid when they can"
        case .gossip: return "15 min · learn their goal & ties"
        case .argue: return "Hurts rapport — friends hear of it"
        case .enter: return "Step inside and explore"
        case .exit: return "Return to \(w.townName)"
        case .work: return "4 h · −30 energy · +\(4 * shiftWage(w.player, job)) coins"
        case .workTask: return "1 h · −8 energy · +\(shiftWage(w.player, job)) coins"
        case .apply:
            guard let job else { return "" }
            return "\(job.title) · \(job.wage)/h · needs skill \(job.requiredSkill)"
        case .quit: return "Leave your position"
        case .buyMeal: return "−6 coins · +25 energy · 30 min"
        case .sleep: return "Restore energy · time passes for everyone"
        case .rest: return "1 h · +10 energy · +8 mood · free"
        case .study: return "2 h · −10 energy · +1 skill"
        case .payDebt: return "Debt: \(w.player.debt) coins"
        case .brewCoffee: return "15 min · +20 energy · +4 mood · free"
        case .relaxChair: return "45 min · +12 energy · +8 mood"
        case .journalDesk: return "45 min · −8 energy · +1 skill & +4 mood"
        case .cookMeal: return "30 min · +35 energy · +6 mood · free"
        }
    }

    static func shiftWage(_ p: Player, _ job: Job?) -> Int { (job?.wage ?? 0) + p.jobLevel * 2 }

    /// Returns nil if the action is allowed, otherwise a human-readable reason.
    static func validate(_ w: WorldState, _ k: ActionKind, _ t: ActionTarget) -> String? {
        let p = w.player
        switch t {
        case .npc(let id):
            guard let n = w.npcs.first(where: { $0.id == id }), n.present else { return "They are no longer in town." }
            if n.insideID != p.insideID {
                if let inID = n.insideID { return "\(n.name) is inside \(w.location(inID)?.name ?? "a building")." }
                return "\(n.name) is outside in town."
            }
            if let inID = p.insideID, let loc = w.location(inID) {
                let nPos = Interiors.npcPositions(in: loc, world: w)[n.id] ?? InteriorLayout.entryTile
                if nPos.dist(p.interiorPos) > reach { return "Walk closer to \(n.name)." }
            } else if n.pos.dist(p.pos) > reach {
                return "Walk closer to \(n.name)."
            }
            switch k {
            case .talk: return nil
            case .gift: return p.money < 8 ? "Not enough coins (need 8)." : nil
            case .help: return p.energy < 20 ? "Too tired (need 20 energy)." : nil
            case .lend: return p.money < 20 ? "Not enough coins (need 20)." : (n.owesPlayer >= 40 ? "\(n.name) already owes you \(n.owesPlayer)." : nil)
            case .gossip: return n.rel(Player.id) < 10 ? "\(n.name) doesn't trust you enough yet (rapport 10+)." : nil
            case .argue: return nil
            default: return "Not a person action."
            }
        case .location(let id), .roomObject(let id, _):
            guard let loc = w.location(id) else { return "Unknown place." }
            if p.insideID != id {
                if p.insideID != nil { return "Step outside first." }
                if p.pos.dist(loc.approach) > 1 && !loc.contains(p.pos) { return "Walk to the entrance of \(loc.name)." }
            } else if case .roomObject(_, let objID) = t {
                let layout = Interiors.layout(for: loc, world: w)
                if let obj = layout.objects.first(where: { $0.id == objID }), obj.pos.dist(p.interiorPos) > reach {
                    return "Walk closer to \(obj.title)."
                }
            }
            let open = loc.isOpen(hour: w.hour)
            switch k {
            case .enter:
                if loc.kind == .park { return "Parks are open outdoors." }
                if loc.kind != .home && !open { return "Closed. Open \(loc.openHour):00–\(loc.closeHour):00." }
                return nil
            case .exit:
                return p.insideID == id ? nil : "You are already outside."
            case .work:
                guard p.jobID == id, let job = loc.job else { return "You don't work here." }
                _ = job
                if !open || w.hour + 4 > loc.closeHour { return "No shift available now (hours \(loc.openHour):00–\(loc.closeHour):00, shifts are 4 h)." }
                return p.energy < 30 ? "Too tired to work (need 30 energy)." : nil
            case .workTask:
                guard p.jobID == id, loc.job != nil else { return "You don't work here." }
                if !open { return "Closed. Open \(loc.openHour):00–\(loc.closeHour):00." }
                return p.energy < 8 ? "Too tired for a task (need 8 energy)." : nil
            case .apply:
                guard let job = loc.job else { return "Nobody is hiring here." }
                if !open { return "Closed. Come back \(loc.openHour):00–\(loc.closeHour):00." }
                if p.jobID != nil { return "Quit your current job first." }
                if p.skill < job.requiredSkill { return "Needs skill \(job.requiredSkill) (you have \(p.skill)). Study at the library." }
                if Simulation.staffCount(w, id) >= job.maxStaff { return "No vacancies right now." }
                return nil
            case .quit: return p.jobID == id ? nil : "You don't work here."
            case .buyMeal:
                if !open { return "Closed. Opens at \(loc.openHour):00." }
                return p.money < 6 ? "Not enough coins (need 6)." : nil
            case .sleep:
                guard id == p.homeID else { return "This isn't your home." }
                return (w.hour >= 20 || w.hour < 6 || p.energy < 35) ? nil : "Not tired yet (sleep after 20:00 or below 35 energy)."
            case .rest: return loc.kind == .park ? nil : "Nowhere to rest."
            case .study:
                if loc.id != p.homeID && !open { return "Closed. Opens at \(loc.openHour):00." }
                return p.energy < 10 ? "Too tired to focus." : nil
            case .payDebt:
                if p.debt == 0 { return "You owe nothing." }
                return p.money == 0 ? "You have no coins." : nil
            case .brewCoffee: return nil
            case .relaxChair: return nil
            case .journalDesk: return p.energy < 8 ? "Too tired to focus (need 8 energy)." : nil
            case .cookMeal: return nil
            default: return "Not a place action."
            }
        }
    }

    @discardableResult
    static func perform(_ w: inout WorldState, _ k: ActionKind, _ t: ActionTarget) -> ActionOutcome {
        if let reason = validate(w, k, t) { return ActionOutcome(success: false, message: reason) }
        switch t {
        case .npc(let id): return performNPC(&w, k, w.npcIndex(id)!)
        case .location(let id): return performPlace(&w, k, w.location(id)!, objectTitle: nil)
        case .roomObject(let locID, let objID):
            let loc = w.location(locID)!
            let title = Interiors.layout(for: loc, world: w).objects.first { $0.id == objID }?.title
            return performPlace(&w, k, loc, objectTitle: title)
        }
    }

    private static func changeRel(_ w: inout WorldState, _ i: Int, _ d: Int) {
        w.npcs[i].relations[Player.id] = clamp(w.npcs[i].rel(Player.id) + d, -100, 100)
    }

    private static func remember(_ w: inout WorldState, _ i: Int, _ text: String, _ weight: Int) {
        w.npcs[i].memories.appendCapped(Memory(day: w.day, minute: w.minute, text: text, aboutID: Player.id, weight: weight))
    }

    static func talkCustom(_ w: inout WorldState, npcID: Int, text: String) -> ActionOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ActionOutcome(success: false, message: "Say something first.") }
        if let reason = validate(w, .talk, .npc(npcID)) { return ActionOutcome(success: false, message: reason) }
        guard let i = w.npcIndex(npcID) else { return ActionOutcome(success: false, message: "NPC not found.") }
        let res = Narrative.reply(to: trimmed, npc: w.npcs[i], world: w)
        let first = w.npcs[i].lastTalkDay != w.day
        let appliedRapport = res.rapportDelta > 0 ? (first ? res.rapportDelta : 0) : res.rapportDelta
        changeRel(&w, i, appliedRapport)
        w.npcs[i].lastTalkDay = w.day
        w.npcs[i].mood = clamp(w.npcs[i].mood + res.moodDelta)
        w.player.mood = clamp(w.player.mood + (res.moodDelta > 0 ? 1 : 0))
        if abs(appliedRapport) >= 2 {
            remember(&w, i, appliedRapport > 0 ? "Had a warm conversation with you" : "Had a tense exchange with you", appliedRapport)
        }
        Simulation.advance(&w, minutes: 10)
        w.addLog(.player, "You spoke with \(w.npcs[i].name): \"\(trimmed)\"", [Player.id, npcID])
        return ActionOutcome(success: true, message: res.reply)
    }

    private static func performNPC(_ w: inout WorldState, _ k: ActionKind, _ i: Int) -> ActionOutcome {
        let n = w.npcs[i]
        var msg: String
        switch k {
        case .talk:
            let first = n.lastTalkDay != w.day
            let gain = first ? (n.has(.shy) ? 2 : n.has(.grumpy) ? 1 : 4) : 0
            changeRel(&w, i, gain)
            w.npcs[i].lastTalkDay = w.day
            w.player.mood = clamp(w.player.mood + (first ? 2 : 0))
            if first { remember(&w, i, "Chatted with you", gain) }
            msg = Narrative.chat(w, w.npcs[i], rng: &w.rng) + (first ? "" : " (You've already chatted today — no new rapport.)")
            Simulation.advance(&w, minutes: 20)
        case .gift:
            w.player.money -= 8
            let gain = n.has(.generous) || n.has(.kind) ? 10 : n.has(.grumpy) ? 4 : 7
            changeRel(&w, i, gain)
            w.npcs[i].mood = clamp(n.mood + 5)
            remember(&w, i, "Received a gift from you", gain)
            msg = "You hand \(n.name) a small gift. " + (gain >= 10 ? "Their face lights up." : gain <= 4 ? "They grunt, but pocket it." : "They smile, touched.")
            Simulation.advance(&w, minutes: 15)
        case .help:
            w.player.energy -= 20
            changeRel(&w, i, 10)
            w.npcs[i].mood = clamp(n.mood + 10)
            w.npcs[i].energy = clamp(n.energy + 10)
            if n.goal.kind == .getPromoted { w.npcs[i].shifts += 1 }
            remember(&w, i, "You helped with \(Narrative.goalPhrase(w, n.goal))", 10)
            msg = "You spend an hour helping \(n.name) with \(Narrative.goalPhrase(w, n.goal)). They won't forget it."
            Simulation.advance(&w, minutes: 60)
        case .lend:
            w.player.money -= 20
            w.npcs[i].money += 20
            w.npcs[i].owesPlayer += 20
            changeRel(&w, i, n.money < 30 ? 14 : 8)
            remember(&w, i, "Borrowed 20 coins from you", 12)
            msg = "You lend \(n.name) 20 coins. " + (n.money < 30 ? "They were close to broke — this matters." : "They promise to pay you back.")
            Simulation.advance(&w, minutes: 10)
        case .gossip:
            if !w.player.knownGoals.contains(n.id) { w.player.knownGoals.append(n.id) }
            msg = Narrative.gossip(w, n)
            Simulation.advance(&w, minutes: 15)
        case .argue:
            changeRel(&w, i, -15)
            w.npcs[i].mood = clamp(n.mood - 10)
            w.player.mood = clamp(w.player.mood - 5)
            remember(&w, i, "Argued with you", -15)
            var spread: [String] = []
            for j in w.npcs.indices where w.npcs[j].present && w.npcs[j].id != n.id && w.npcs[j].rel(n.id) >= 50 {
                changeRel(&w, j, -5)
                spread.append(w.npcs[j].name)
            }
            msg = "You and \(n.name) trade sharp words. They storm off, hurt."
            if !spread.isEmpty { msg += " Word reaches \(spread.joined(separator: ", ")), who think less of you." }
            Simulation.advance(&w, minutes: 10)
        default:
            return ActionOutcome(success: false, message: "Invalid action.")
        }
        w.addLog(.player, msg, [Player.id, n.id])
        return ActionOutcome(success: true, message: msg)
    }

    private static func performPlace(_ w: inout WorldState, _ k: ActionKind, _ loc: Location, objectTitle: String?) -> ActionOutcome {
        var msg: String
        switch k {
        case .enter:
            w.player.insideID = loc.id
            w.player.interiorPos = InteriorLayout.entryTile
            msg = "You step inside \(loc.name)."
            return ActionOutcome(success: true, message: msg)
        case .exit:
            w.player.insideID = nil
            w.player.pos = loc.approach
            msg = "You step back outside \(loc.name)."
            return ActionOutcome(success: true, message: msg)
        case .work:
            let pay = 4 * shiftWage(w.player, loc.job)
            w.player.energy -= 30
            Simulation.advance(&w, minutes: 240)
            w.player.money += pay
            w.player.shifts += 1
            w.player.skill += w.player.shifts % 2 == 0 ? 1 : 0
            w.player.lastShiftDay = w.day
            msg = "You work four hours as \(loc.job!.title.lowercased()) at \(loc.name) and earn \(pay) coins."
            if w.player.shifts % 5 == 0 {
                w.player.jobLevel += 1
                msg += " Your boss promotes you — wage +2/h."
            }
        case .workTask:
            let pay = shiftWage(w.player, loc.job)
            w.player.energy -= 8
            Simulation.advance(&w, minutes: 60)
            w.player.money += pay
            w.player.shifts += 1
            w.player.skill += w.player.shifts % 3 == 0 ? 1 : 0
            w.player.lastShiftDay = w.day
            msg = "You complete an hour of \(loc.job!.title.lowercased()) work at \(loc.name) and earn \(pay) coins."
            if w.player.shifts % 5 == 0 {
                w.player.jobLevel += 1
                msg += " Your boss promotes you — wage +2/h."
            }
        case .apply:
            w.player.jobID = loc.id
            w.player.jobLevel = 0
            w.player.lastShiftDay = w.day
            msg = "\(loc.name) hires you as \(loc.job!.title.lowercased()). Work a shift at least every 3 days."
            Simulation.advance(&w, minutes: 20)
        case .quit:
            w.player.jobID = nil
            w.player.jobLevel = 0
            msg = "You quit your job at \(loc.name)."
        case .buyMeal:
            w.player.money -= 6
            w.player.energy = clamp(w.player.energy + 25)
            w.player.mood = clamp(w.player.mood + 3)
            msg = "You eat a warm meal at \(loc.name)."
            Simulation.advance(&w, minutes: 30)
        case .sleep:
            let startDay = w.day
            var minutes = (7 * 60 - w.minute + 1440) % 1440
            if minutes == 0 { minutes = 1440 }
            Simulation.advance(&w, minutes: minutes)
            w.player.energy = 100
            let cozyCount = w.player.homeFurniture.filter { [.plant, .rug, .lamp].contains($0.kind) }.count
            let bedBonus = w.player.homeFurniture.contains { $0.kind == .bed } ? 2 : 0
            w.player.mood = clamp(w.player.mood + (w.player.debt > 0 ? -2 : 4) + min(6, cozyCount * 2) + bedBonus)
            msg = "You sleep" + (w.day > startDay ? " and wake on day \(w.day)." : ".")
        case .rest:
            w.player.energy = clamp(w.player.energy + 10)
            w.player.mood = clamp(w.player.mood + 8)
            Simulation.advance(&w, minutes: 60)
            msg = "You sit in \(loc.name) and watch the town go by."
        case .study:
            w.player.energy -= 10
            w.player.skill += 1
            Simulation.advance(&w, minutes: loc.id == w.player.homeID ? 90 : 120)
            let subject = objectTitle.map { " (\($0))" } ?? ""
            msg = "You study\(subject) at \(loc.name). Skill is now \(w.player.skill)."
        case .payDebt:
            let amt = min(w.player.money, w.player.debt)
            w.player.money -= amt
            w.player.debt -= amt
            w.player.mood = clamp(w.player.mood + 5)
            msg = "You pay the landlord \(amt) coins. Remaining debt: \(w.player.debt)."
        case .brewCoffee:
            w.player.energy = clamp(w.player.energy + 20)
            w.player.mood = clamp(w.player.mood + 4)
            Simulation.advance(&w, minutes: 15)
            msg = "You brew a fresh cup of coffee at home."
        case .relaxChair:
            w.player.energy = clamp(w.player.energy + 12)
            w.player.mood = clamp(w.player.mood + 8)
            Simulation.advance(&w, minutes: 45)
            msg = "You sink into a chair and unwind."
        case .journalDesk:
            w.player.energy -= 8
            w.player.skill += 1
            w.player.mood = clamp(w.player.mood + 4)
            Simulation.advance(&w, minutes: 45)
            msg = "You write and practice at the desk. Skill is now \(w.player.skill)."
        case .cookMeal:
            w.player.energy = clamp(w.player.energy + 35)
            w.player.mood = clamp(w.player.mood + 6)
            Simulation.advance(&w, minutes: 30)
            msg = "You cook a hearty meal on your stove."
        default:
            return ActionOutcome(success: false, message: "Invalid action.")
        }
        w.addLog(.player, msg, [Player.id])
        return ActionOutcome(success: true, message: msg)
    }

    // MARK: - Shopping & Home Design

    static func buyFurniture(_ w: inout WorldState, _ kind: FurnitureKind) -> ActionOutcome {
        guard let inID = w.player.insideID, let loc = w.location(inID),
              loc.kind == .market || loc.kind == .workshop else {
            return ActionOutcome(success: false, message: "Visit the Market or Workshop to buy furniture.")
        }
        guard loc.isOpen(hour: w.hour) else {
            return ActionOutcome(success: false, message: "\(loc.name) is closed right now.")
        }
        guard w.player.money >= kind.price else {
            return ActionOutcome(success: false, message: "Not enough coins (need \(kind.price)).")
        }
        w.player.money -= kind.price
        w.player.ownedFurniture.append(kind)
        let msg = "You buy a \(kind.title) for \(kind.price) coins."
        w.addLog(.player, msg, [Player.id])
        return ActionOutcome(success: true, message: msg)
    }

    static func placeFurniture(_ w: inout WorldState, _ kind: FurnitureKind, at pos: Tile) -> ActionOutcome {
        guard w.player.insideID == w.player.homeID, let home = w.location(w.player.homeID) else {
            return ActionOutcome(success: false, message: "You must be inside Your Home to design it.")
        }
        guard let idx = w.player.ownedFurniture.firstIndex(of: kind) else {
            return ActionOutcome(success: false, message: "You don't have a \(kind.title) in storage.")
        }
        guard pos != InteriorLayout.entryTile, pos != InteriorLayout.exitTile, pos != w.player.interiorPos else {
            return ActionOutcome(success: false, message: "Keep the doorway and your spot clear.")
        }
        let layout = Interiors.layout(for: home, world: w)
        guard pos.x >= 1, pos.x < InteriorLayout.width - 1, pos.y >= 1, pos.y < InteriorLayout.height - 1,
              !layout.objects.contains(where: { $0.pos == pos }) else {
            return ActionOutcome(success: false, message: "That tile is occupied.")
        }
        w.player.ownedFurniture.remove(at: idx)
        let id = w.player.nextFurnitureID
        w.player.nextFurnitureID += 1
        w.player.homeFurniture.append(PlacedFurniture(id: id, kind: kind, pos: pos))
        return ActionOutcome(success: true, message: "Placed \(kind.title) in your home.")
    }

    static func storeFurniture(_ w: inout WorldState, id: Int) -> ActionOutcome {
        guard w.player.insideID == w.player.homeID else {
            return ActionOutcome(success: false, message: "You must be inside Your Home.")
        }
        guard let idx = w.player.homeFurniture.firstIndex(where: { $0.id == id }) else {
            return ActionOutcome(success: false, message: "Furniture not found.")
        }
        let item = w.player.homeFurniture.remove(at: idx)
        w.player.ownedFurniture.append(item.kind)
        return ActionOutcome(success: true, message: "Stored \(item.kind.title) in your bag.")
    }

    static func cycleHomeFloor(_ w: inout WorldState) -> ActionOutcome {
        guard w.player.insideID == w.player.homeID else {
            return ActionOutcome(success: false, message: "You must be inside Your Home.")
        }
        w.player.homeFloorStyle = (w.player.homeFloorStyle + 1) % 3
        let names = ["Warm Oak", "Checker Tile", "Slate Stone"]
        return ActionOutcome(success: true, message: "Floor changed to \(names[w.player.homeFloorStyle]).")
    }

    /// Moves the player along a path; each step costs 2 minutes of world time (or 1 min indoors).
    @discardableResult
    static func walk(_ w: inout WorldState, to: Tile) -> [Tile] {
        if let inID = w.player.insideID, let loc = w.location(inID) {
            let layout = Interiors.layout(for: loc, world: w)
            let route = Interiors.path(layout, from: w.player.interiorPos, to: to)
            guard !route.isEmpty else { return [] }
            w.player.interiorPos = route.last!
            Simulation.advance(&w, minutes: max(1, route.count))
            return route
        }
        let route = Simulation.path(w, from: w.player.pos, to: to)
        guard !route.isEmpty else { return [] }
        w.player.pos = route.last!
        Simulation.advance(&w, minutes: route.count * 2)
        return route
    }
}
