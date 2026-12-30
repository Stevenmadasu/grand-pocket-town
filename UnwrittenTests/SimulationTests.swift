import XCTest
@testable import Unwritten

final class SimulationTests: XCTestCase {

    // MARK: Determinism

    func testSameSeedProducesIdenticalWorldAndHistory() {
        var a = WorldGen.make(seed: 4242)
        var b = WorldGen.make(seed: 4242)
        XCTAssertEqual(a, b)
        Simulation.advance(&a, minutes: 3 * 1440)
        Simulation.advance(&b, minutes: 3 * 1440)
        XCTAssertEqual(a, b, "Simulation must be deterministic for a given seed")
    }

    func testDifferentSeedsDiffer() {
        let a = WorldGen.make(seed: 1), b = WorldGen.make(seed: 2)
        XCTAssertTrue(a.terrain != b.terrain || a.npcs.map(\.name) != b.npcs.map(\.name))
    }

    func testGeneratedTownIsValid() {
        for seed in [1, 7, 99, 12345] as [UInt64] {
            let w = WorldGen.make(seed: seed)
            XCTAssertEqual(w.npcs.count, 18)
            XCTAssertEqual(w.locations.count, 20)
            XCTAssertEqual(w.locations.filter { $0.job != nil }.count, 5, "five careers")
            XCTAssertTrue(w.walkable(w.player.pos))
            // Every entrance reachable from the player's start.
            for loc in w.locations where loc.approach != w.player.pos {
                XCTAssertFalse(Simulation.path(w, from: w.player.pos, to: loc.approach).isEmpty, "seed \(seed): \(loc.name) unreachable")
            }
            for n in w.npcs { XCTAssertEqual(n.traits.count, 2); XCTAssertFalse(n.relations.isEmpty) }
        }
    }

    // MARK: Autonomy

    func testNPCsActWithoutThePlayer() {
        var w = WorldGen.make(seed: 77)
        let before = w
        Simulation.advance(&w, minutes: 6 * 60) // 07:00 -> 13:00, player idle
        XCTAssertEqual(w.player.pos, before.player.pos)
        let moved = zip(before.npcs, w.npcs).filter { $0.pos != $1.pos }.count
        XCTAssertGreaterThan(moved, 0, "NPCs should move on their own")
        let workers = w.npcs.filter { $0.activity.hasPrefix("Working") }
        XCTAssertFalse(workers.isEmpty, "Someone should be at work at 13:00")
        XCTAssertNotEqual(before.npcs.map(\.relations), w.npcs.map(\.relations), "relationships evolve autonomously")
    }

    func testMultiDayRunKeepsInvariantsAndProducesHistory() {
        var w = WorldGen.make(seed: 2024)
        Simulation.advance(&w, minutes: 14 * 1440)
        XCTAssertEqual(w.day, 15)
        XCTAssertGreaterThan(w.log.count, 3)
        for n in w.npcs {
            XCTAssertTrue((0...100).contains(n.mood)); XCTAssertTrue((0...100).contains(n.energy))
            XCTAssertTrue(n.relations.values.allSatisfy { (-100...100).contains($0) })
            if n.present { XCTAssertTrue(w.walkable(n.pos)) }
            if let p = n.partnerID { XCTAssertEqual(w.npcs.first { $0.id == p }?.partnerID, n.id, "partners are mutual") }
        }
        // Log is chronological.
        let stamps = w.log.map { $0.day * 1440 + $0.minute }
        XCTAssertEqual(stamps, stamps.sorted())
        // Rent was charged twice.
        XCTAssertTrue(w.log.contains { $0.text.contains("Rent day") })
        XCTAssertEqual(w.rentDueDay, 21)
    }

    func testArrivalsOrDeparturesHappenOverTime() {
        var changed = false
        for seed in [3, 5, 8, 13, 21] as [UInt64] {
            var w = WorldGen.make(seed: seed)
            Simulation.advance(&w, minutes: 20 * 1440)
            if w.npcs.count > 18 || w.npcs.contains(where: { !$0.present }) { changed = true }
        }
        XCTAssertTrue(changed, "population should change over time")
    }

    // MARK: Consequences

    private func placePlayer(_ w: inout WorldState, near n: NPC) {
        let spot = Simulation.neighbours(n.pos).first { w.walkable($0) } ?? n.pos
        w.player.pos = spot
    }

    private func outdoorNPC(_ w: inout WorldState) -> NPC {
        if let n = w.npcs.first(where: { $0.present && $0.insideID == nil }) { return n }
        let i = 0
        w.npcs[i].insideID = nil
        w.npcs[i].pos = w.location(w.npcs[i].homeID)!.approach
        return w.npcs[i]
    }

    func testGiftCostsMoneyAndRaisesRapport() {
        var w = WorldGen.make(seed: 11)
        let n = outdoorNPC(&w)
        placePlayer(&w, near: n)
        let money = w.player.money, rel = n.rel(Player.id)
        let out = Actions.perform(&w, .gift, .npc(n.id))
        XCTAssertTrue(out.success, out.message)
        XCTAssertEqual(w.player.money, money - 8)
        XCTAssertGreaterThan(w.npcs.first { $0.id == n.id }!.rel(Player.id), rel)
        XCTAssertTrue(w.npcs.first { $0.id == n.id }!.memories.contains { $0.aboutID == Player.id })
        XCTAssertEqual(w.log.last?.kind, .player)
    }

    func testArgumentSpreadsToFriends() {
        var w = WorldGen.make(seed: 19)
        let n = outdoorNPC(&w)
        let friend = w.npcs.first { $0.id != n.id }!
        let fi = w.npcIndex(friend.id)!, ni = w.npcIndex(n.id)!
        w.npcs[fi].relations[n.id] = 80; w.npcs[ni].relations[friend.id] = 80
        placePlayer(&w, near: n)
        let friendBefore = w.npcs[fi].rel(Player.id)
        XCTAssertTrue(Actions.perform(&w, .argue, .npc(n.id)).success)
        XCTAssertLessThan(w.npcs[ni].rel(Player.id), 0)
        XCTAssertLessThan(w.npcs[fi].rel(Player.id), friendBefore)
    }

    func testJobLoopPaysAndAdvancesTime() {
        var w = WorldGen.make(seed: 5)
        let cafe = w.locations.first { $0.kind == .cafe }!
        // Make room in case the cafe is full.
        for i in w.npcs.indices where w.npcs[i].jobID == cafe.id { w.npcs[i].jobID = nil }
        w.minute = 9 * 60
        w.player.pos = cafe.approach
        XCTAssertTrue(Actions.perform(&w, .apply, .location(cafe.id)).success)
        XCTAssertEqual(w.player.jobID, cafe.id)
        let money = w.player.money, t = w.minute
        let out = Actions.perform(&w, .work, .location(cafe.id))
        XCTAssertTrue(out.success, out.message)
        XCTAssertEqual(w.player.money, money + 4 * cafe.job!.wage)
        XCTAssertEqual(w.minute, t + 240)
        XCTAssertEqual(w.player.energy < 100, true)
    }

    func testMissingShiftsGetsYouFiredAndRentCreatesDebt() {
        var w = WorldGen.make(seed: 6)
        let market = w.locations.first { $0.kind == .market }!
        w.player.jobID = market.id
        w.player.lastShiftDay = 1
        w.player.money = 0
        Simulation.advance(&w, minutes: 7 * 1440)
        XCTAssertNil(w.player.jobID)
        XCTAssertEqual(w.player.debt, w.rent)
    }

    func testLoanIsRepaidLater() {
        var w = WorldGen.make(seed: 31)
        let n = outdoorNPC(&w)
        placePlayer(&w, near: n)
        XCTAssertTrue(Actions.perform(&w, .lend, .npc(n.id)).success)
        let i = w.npcIndex(n.id)!
        XCTAssertEqual(w.npcs[i].owesPlayer, 20)
        w.npcs[i].money = 200
        let money = w.player.money
        Simulation.advance(&w, minutes: 1440)
        if w.npcs[i].present { XCTAssertEqual(w.npcs[i].owesPlayer, 0); XCTAssertEqual(w.player.money, money + 20) }
    }

    // MARK: Invalid actions

    func testInvalidActionsAreRejectedWithoutSideEffects() {
        var w = WorldGen.make(seed: 8)
        var n = outdoorNPC(&w)
        // Too far away
        w.player.pos = w.location(w.player.homeID)!.approach
        if n.pos.dist(w.player.pos) <= Actions.reach {
            let i = w.npcIndex(n.id)!; w.npcs[i].pos = Tile(x: 9, y: 1); n = w.npcs[i]
        }
        let snapshot = w
        XCTAssertFalse(Actions.perform(&w, .talk, .npc(n.id)).success)
        XCTAssertEqual(w, snapshot)
        // Gift without money
        placePlayer(&w, near: n); w.player.money = 3
        let s2 = w
        let out = Actions.perform(&w, .gift, .npc(n.id))
        XCTAssertFalse(out.success); XCTAssertTrue(out.message.contains("coins"))
        XCTAssertEqual(w, s2)
        // Working where not employed, sleeping at noon, applying at closed library
        let lib = w.locations.first { $0.kind == .library }!
        w.player.pos = lib.approach; w.minute = 12 * 60
        XCTAssertFalse(Actions.perform(&w, .work, .location(lib.id)).success)
        XCTAssertFalse(Actions.perform(&w, .apply, .location(lib.id)).success, "library needs skill 4")
        w.minute = 23 * 60
        XCTAssertFalse(Actions.perform(&w, .study, .location(lib.id)).success, "closed")
        let home = w.location(w.player.homeID)!
        w.player.pos = home.approach; w.minute = 12 * 60; w.player.energy = 90
        XCTAssertFalse(Actions.perform(&w, .sleep, .location(home.id)).success)
        // Departed NPC
        let i = w.npcIndex(n.id)!; w.npcs[i].present = false
        XCTAssertFalse(Actions.perform(&w, .talk, .npc(n.id)).success)
    }

    func testRepeatedChatDoesNotFarmRapport() {
        var w = WorldGen.make(seed: 12)
        let n = outdoorNPC(&w)
        placePlayer(&w, near: n)
        XCTAssertTrue(Actions.perform(&w, .talk, .npc(n.id)).success)
        let i = w.npcIndex(n.id)!
        let r1 = w.npcs[i].rel(Player.id)
        w.npcs[i].insideID = nil; placePlayer(&w, near: w.npcs[i])
        XCTAssertTrue(Actions.perform(&w, .talk, .npc(n.id)).success)
        XCTAssertEqual(w.npcs[i].rel(Player.id), r1)
    }

    // MARK: Persistence

    func testSaveLoadContinuesIdentically() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("unwritten_test_\(UUID().uuidString).json")
        let store = SaveStore(url: url)
        defer { store.delete() }
        var w = WorldGen.make(seed: 900)
        Simulation.advance(&w, minutes: 2 * 1440 + 130)
        try store.save(w)
        var loaded = try store.load()
        XCTAssertEqual(loaded, w)
        Simulation.advance(&w, minutes: 3 * 1440)
        Simulation.advance(&loaded, minutes: 3 * 1440)
        XCTAssertEqual(loaded, w, "a loaded game must continue exactly as the original")
    }

    // MARK: Interiors, Tasks & Home Design

    func testEnterExitAndInteriorWorkTaskAndStudy() {
        var w = WorldGen.make(seed: 42)
        let lib = w.locations.first { $0.kind == .library }!
        w.minute = 10 * 60
        w.player.pos = lib.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(lib.id)).success)
        XCTAssertEqual(w.player.insideID, lib.id)

        // Walk to a bookshelf inside the library and study
        let shelf = Interiors.layout(for: lib, world: w).objects.first { $0.kind == .bookshelf }!
        _ = Actions.walk(&w, to: shelf.pos)
        let skillBefore = w.player.skill
        XCTAssertTrue(Actions.perform(&w, .study, .roomObject(locationID: lib.id, objectID: shelf.id)).success)
        XCTAssertEqual(w.player.skill, skillBefore + 1)
        XCTAssertTrue(Actions.perform(&w, .exit, .location(lib.id)).success)
        XCTAssertNil(w.player.insideID)

        // Enter cafe, apply, and complete an interactive 1h work task at the espresso machine
        let cafe = w.locations.first { $0.kind == .cafe }!
        for i in w.npcs.indices where w.npcs[i].jobID == cafe.id { w.npcs[i].jobID = nil }
        w.player.pos = cafe.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(cafe.id)).success)
        XCTAssertTrue(Actions.perform(&w, .apply, .location(cafe.id)).success)
        let machine = Interiors.layout(for: cafe, world: w).objects.first { $0.kind == .workStation }!
        _ = Actions.walk(&w, to: machine.pos)
        let moneyBefore = w.player.money
        XCTAssertTrue(Actions.perform(&w, .workTask, .roomObject(locationID: cafe.id, objectID: machine.id)).success)
        XCTAssertEqual(w.player.money, moneyBefore + cafe.job!.wage)
    }

    func testShopFurnitureAndDesignHome() {
        var w = WorldGen.make(seed: 42)
        let market = w.locations.first { $0.kind == .market }!
        w.minute = 10 * 60
        w.player.pos = market.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(market.id)).success)
        let moneyBefore = w.player.money
        XCTAssertTrue(Actions.buyFurniture(&w, .bookshelf).success)
        XCTAssertEqual(w.player.money, moneyBefore - FurnitureKind.bookshelf.price)
        XCTAssertTrue(w.player.ownedFurniture.contains(.bookshelf))
        XCTAssertTrue(Actions.perform(&w, .exit, .location(market.id)).success)

        // Go home and place the bookshelf, study on it, then store it
        let home = w.location(w.player.homeID)!
        w.player.pos = home.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(home.id)).success)
        XCTAssertTrue(Actions.placeFurniture(&w, .bookshelf, at: Tile(x: 7, y: 2)).success)
        XCTAssertFalse(w.player.ownedFurniture.contains(.bookshelf))
        let placed = w.player.homeFurniture.first { $0.kind == .bookshelf }!
        _ = Actions.walk(&w, to: placed.pos)
        let obj = Interiors.layout(for: home, world: w).object(at: placed.pos)!
        let skillBefore = w.player.skill
        XCTAssertTrue(Actions.perform(&w, .study, .roomObject(locationID: home.id, objectID: obj.id)).success)
        XCTAssertEqual(w.player.skill, skillBefore + 1)
        XCTAssertTrue(Actions.storeFurniture(&w, id: placed.id).success)
        XCTAssertTrue(w.player.ownedFurniture.contains(.bookshelf))
    }

    func testTownSceneExteriorInteriorTransitionsDoNotCrash() {
        var w = WorldGen.make(seed: 42)
        let scene = TownScene(size: CGSize(width: 390, height: 700))
        scene.build(w)
        scene.sync(w, route: [])

        // Enter Your Home, place furniture, then exit back outside
        let home = w.location(w.player.homeID)!
        w.player.pos = home.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(home.id)).success)
        scene.sync(w, route: [])

        XCTAssertTrue(Actions.placeFurniture(&w, .plant, at: Tile(x: 7, y: 3)).success)
        scene.sync(w, route: [])

        XCTAssertTrue(Actions.perform(&w, .exit, .location(home.id)).success)
        scene.sync(w, route: [])
    }

    func testTavernCareerAndHomeStoveCooking() {
        var w = WorldGen.make(seed: 42)
        let tavern = w.locations.first { $0.kind == .tavern }!
        for i in w.npcs.indices where w.npcs[i].jobID == tavern.id { w.npcs[i].jobID = nil }
        w.minute = 12 * 60
        w.player.skill = 2
        w.player.pos = tavern.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(tavern.id)).success)
        XCTAssertTrue(Actions.perform(&w, .apply, .location(tavern.id)).success)
        let kitchen = Interiors.layout(for: tavern, world: w).objects.first { $0.kind == .workStation }!
        _ = Actions.walk(&w, to: kitchen.pos)
        let moneyBefore = w.player.money
        XCTAssertTrue(Actions.perform(&w, .workTask, .roomObject(locationID: tavern.id, objectID: kitchen.id)).success)
        XCTAssertEqual(w.player.money, moneyBefore + tavern.job!.wage)
        XCTAssertTrue(Actions.perform(&w, .exit, .location(tavern.id)).success)

        // Buy stove at market, place at home, and cook
        let market = w.locations.first { $0.kind == .market }!
        w.player.pos = market.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(market.id)).success)
        XCTAssertTrue(Actions.buyFurniture(&w, .stove).success)
        XCTAssertTrue(Actions.perform(&w, .exit, .location(market.id)).success)

        let home = w.location(w.player.homeID)!
        w.player.pos = home.approach
        XCTAssertTrue(Actions.perform(&w, .enter, .location(home.id)).success)
        XCTAssertTrue(Actions.placeFurniture(&w, .stove, at: Tile(x: 7, y: 2)).success)
        let stoveObj = Interiors.layout(for: home, world: w).object(at: Tile(x: 7, y: 2))!
        _ = Actions.walk(&w, to: stoveObj.pos)
        w.player.energy = 40
        XCTAssertTrue(Actions.perform(&w, .cookMeal, .roomObject(locationID: home.id, objectID: stoveObj.id)).success)
        XCTAssertEqual(w.player.energy, 74)
    }

    func testSeasonsAndWeekdaysAdvance() {
        var w = WorldGen.make(seed: 10)
        XCTAssertEqual(w.weekdayName, "Mon")
        XCTAssertEqual(w.seasonName, "Spring")
        Simulation.advance(&w, minutes: 14 * 1440)
        XCTAssertEqual(w.day, 15)
        XCTAssertEqual(w.seasonName, "Summer")
        XCTAssertEqual(w.weekdayName, "Mon")
    }

    func testCustomDialogueAndShelfBooks() {
        var w = WorldGen.make(seed: 42)
        let n = outdoorNPC(&w)
        placePlayer(&w, near: n)
        let relBefore = n.rel(Player.id)

        let warmOut = Actions.talkCustom(&w, npcID: n.id, text: "Thanks, you are a great friend!")
        XCTAssertTrue(warmOut.success)
        XCTAssertGreaterThan(w.npcs.first { $0.id == n.id }!.rel(Player.id), relBefore)

        w.npcs[w.npcIndex(n.id)!].insideID = nil
        placePlayer(&w, near: w.npcs[w.npcIndex(n.id)!])
        let relMid = w.npcs.first { $0.id == n.id }!.rel(Player.id)
        let rudeOut = Actions.talkCustom(&w, npcID: n.id, text: "You are annoying")
        XCTAssertTrue(rudeOut.success)
        XCTAssertLessThan(w.npcs.first { $0.id == n.id }!.rel(Player.id), relMid)

        let books = TownBook.shelfBooks(objectID: "lib_s1", world: w)
        XCTAssertEqual(books.count, 3)
        XCTAssertTrue(books[0].pages.joined().contains(w.townName))
    }

    func testOnboardingSettingAndCustomCharacter() {
        let look = Appearance(skin: 3, hair: 4, shirt: 5, hairStyle: 2)
        let w = WorldGen.make(seed: 777, setting: .harbor, playerName: "Rowan", playerLook: look)
        XCTAssertEqual(w.player.name, "Rowan")
        XCTAssertEqual(w.player.look, look)
        XCTAssertEqual(w.player.money, 80)
        XCTAssertEqual(w.rent, 55)
        XCTAssertTrue(w.log.first?.text.contains("Rowan") == true)

        let h = WorldGen.make(seed: 777, setting: .highlands, playerName: "Sora", playerLook: look)
        XCTAssertEqual(h.player.skill, 1)
        XCTAssertEqual(h.player.money, 50)
        XCTAssertEqual(h.rent, 40)
    }

    func testNPCFactSheetAndGroundedIntents() {
        let w = WorldGen.make(seed: 42)
        let a = w.npcs[0], b = w.npcs[1]
        let facts = NPCFactSheet.build(npc: a, world: w)
        XCTAssertTrue(facts.promptText.contains(w.townName))
        XCTAssertTrue(facts.promptText.contains(a.name))

        let aboutB = Narrative.reply(to: "Have you seen \(b.name) today?", npc: a, world: w)
        XCTAssertTrue(aboutB.reply.contains(b.name))

        let advice = Narrative.reply(to: "Got any advice for rent?", npc: a, world: w)
        XCTAssertTrue(advice.reply.lowercased().contains("café") || advice.reply.lowercased().contains("rent"))

        let lib = Narrative.reply(to: "When is the library open?", npc: a, world: w)
        XCTAssertTrue(lib.reply.contains("9:00"))

        let hey = Narrative.reply(to: "Hey", npc: a, world: w)
        XCTAssertFalse(hey.reply.contains("kind of you to say"))

        let gib = Narrative.reply(to: "I aIS HI", npc: a, world: w)
        XCTAssertFalse(gib.reply.contains("kind of you to say"))
    }
}
