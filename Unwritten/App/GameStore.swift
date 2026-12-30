import SwiftUI
import SpriteKit

enum TimeSpeed: Int, CaseIterable {
    case normal, fast, paused
    var label: String {
        switch self {
        case .normal: return "1×"
        case .fast: return "6×"
        case .paused: return "Paused"
        }
    }
    var icon: String {
        switch self {
        case .normal: return "▶︎"
        case .fast: return "⏩"
        case .paused: return "⏸"
        }
    }
    var minutesPerTick: Int {
        switch self {
        case .normal: return 2
        case .fast: return 12
        case .paused: return 0
        }
    }
}

/// Bridges simulation and UI. All state changes go through Simulation / Actions.
@MainActor
final class GameStore: ObservableObject {
    @Published private(set) var world: WorldState?
    @Published var selection: ActionTarget?
    @Published var toast: String?
    @Published var showJournal = false
    @Published var showPeople = false
    @Published var showMenu = false
    @Published var showShop = false
    @Published var showMap = false
    @Published var activePOV: ActivePOV?
    @Published var designMode = false
    @Published var selectedFurniture: FurnitureKind?
    @Published var speed: TimeSpeed = .normal
    @Published var muted = false

    let scene = TownScene(size: CGSize(width: 390, height: 700))
    var saveStore = SaveStore.standard
    private var timer: Timer?
    private var toastTask: Task<Void, Never>?

    init() {
        scene.store = self
        if let s = UserDefaults.standard.string(forKey: "autostartSeed"), let seed = UInt64(s) {
            DispatchQueue.main.async { self.newGame(seed: seed) }
        }
    }

    var hasSave: Bool { saveStore.exists }
    var paused: Bool { selection != nil || showJournal || showPeople || showMenu || showShop || showMap || activePOV != nil || speed == .paused }

    func newGame(seed: UInt64? = nil,
                 setting: SettingPreset = .meadow,
                 playerName: String = "You",
                 playerLook: Appearance = PixelArt.playerLook()) {
        let s = seed ?? UInt64.random(in: 1...999_999)
        let w = WorldGen.make(seed: s, setting: setting, playerName: playerName, playerLook: playerLook)
        start(w)
        flash(setting.openingLine(town: w.townName, name: w.player.name))
    }

    func continueGame() {
        do { start(try saveStore.load()) } catch { flash("Couldn't load save: \(error.localizedDescription)") }
    }

    private func start(_ w: WorldState) {
        world = w
        scene.build(w)
        save()
        Task { await AccountService.shared.logTelemetry(event: "session_start", extra: ["day": w.day, "season": w.seasonName]) }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.realtimeTick() }
        }
    }

    func quitToTitle() {
        save()
        timer?.invalidate()
        world = nil
        showMenu = false
    }

    private func realtimeTick() {
        guard var w = world, !paused else { return }
        let step = speed.minutesPerTick
        guard step > 0 else { return }
        let lastHour = w.hour
        Simulation.advance(&w, minutes: step)
        commit(w)
        if w.hour != lastHour { save() }
    }

    func cycleSpeed() {
        let all = TimeSpeed.allCases
        speed = all[(speed.rawValue + 1) % all.count]
        SoundFX.shared.play(.tap)
    }

    func toggleMute() {
        muted.toggle()
        SoundFX.shared.muted = muted
    }

    private func commit(_ w: WorldState, route: [Tile] = []) {
        world = w
        scene.sync(w, route: route)
    }

    func save() {
        guard let w = world else { return }
        try? saveStore.save(w)
    }

    func flash(_ s: String) {
        toast = s
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if !Task.isCancelled { self.toast = nil }
        }
    }

    // MARK: Input

    func tap(npc id: Int) {
        guard var w = world, let n = w.npcs.first(where: { $0.id == id }) else { return }
        if let inID = w.player.insideID, let loc = w.location(inID), n.insideID == inID {
            let nPos = Interiors.npcPositions(in: loc, world: w)[id] ?? InteriorLayout.entryTile
            if nPos.dist(w.player.interiorPos) > Actions.reach {
                let layout = Interiors.layout(for: loc, world: w)
                let full = Interiors.path(layout, from: w.player.interiorPos, to: nPos)
                let cut = full.firstIndex { $0.dist(nPos) <= 1 } ?? (full.count - 1)
                let route = cut >= 0 ? Array(full.prefix(cut + 1)) : []
                if let dest = route.last { _ = Actions.walk(&w, to: dest) }
                commit(w, route: route)
            }
            selection = .npc(id)
            return
        }
        if n.pos.dist(w.player.pos) > Actions.reach {
            // Walk until within reach.
            let full = Simulation.path(w, from: w.player.pos, to: n.pos)
            let cut = full.firstIndex { $0.dist(n.pos) <= 1 } ?? (full.count - 1)
            let route = Array(full.prefix(cut + 1))
            if let dest = route.last { _ = Actions.walk(&w, to: dest) }
            commit(w, route: route)
        }
        selection = .npc(id)
    }

    func tap(tile: Tile) {
        guard var w = world else { return }
        if let loc = w.locationAt(tile) {
            if w.player.pos.dist(loc.approach) > 1 {
                let route = Actions.walk(&w, to: loc.approach)
                commit(w, route: route)
            }
            if tile == loc.door && loc.kind != .park && (loc.kind == .home || loc.isOpen(hour: w.hour)) {
                let out = Actions.perform(&w, .enter, .location(loc.id))
                commit(w)
                SoundFX.shared.play(.door)
                flash(out.message)
                return
            }
            selection = .location(loc.id)
            return
        }
        guard w.walkable(tile) else { flash("Can't walk there."); return }
        let route = Actions.walk(&w, to: tile)
        if route.isEmpty && tile != w.player.pos { flash("No path there.") }
        commit(w, route: route)
    }

    func tap(interiorTile tile: Tile) {
        guard var w = world, let inID = w.player.insideID, let loc = w.location(inID) else { return }
        let layout = Interiors.layout(for: loc, world: w)

        if designMode && inID == w.player.homeID {
            if let obj = layout.object(at: tile), let fid = obj.furnitureID {
                let storedKind = w.player.homeFurniture.first { $0.id == fid }?.kind
                let out = Actions.storeFurniture(&w, id: fid)
                commit(w)
                if let storedKind { selectedFurniture = storedKind }
                SoundFX.shared.play(.tap)
                flash("Picked up \(storedKind?.title ?? "item") — tap a tile to move it, or pick another.")
                if out.success { save() }
                return
            }
            if let kind = selectedFurniture {
                let out = Actions.placeFurniture(&w, kind, at: tile)
                commit(w)
                SoundFX.shared.play(out.success ? .success : .error)
                flash(out.message)
                if out.success {
                    if !w.player.ownedFurniture.contains(kind) {
                        selectedFurniture = w.player.ownedFurniture.first
                    }
                    save()
                }
                return
            }
            flash("Pick an item below to place, or tap furniture to move/store it.")
            return
        }

        if tile == InteriorLayout.exitTile {
            let route = Actions.walk(&w, to: InteriorLayout.entryTile)
            _ = Actions.perform(&w, .exit, .location(inID))
            designMode = false
            selectedFurniture = nil
            commit(w, route: route)
            SoundFX.shared.play(.door)
            save()
            flash("Stepped outside \(loc.name).")
            return
        }

        if let obj = layout.object(at: tile) {
            if obj.pos.dist(w.player.interiorPos) > Actions.reach {
                let route = Actions.walk(&w, to: obj.pos)
                commit(w, route: route)
            }
            if obj.kind == .shopCounter && (loc.kind == .market || loc.kind == .workshop) {
                showShop = true
            } else if obj.kind == .bookshelf {
                activePOV = .bookshelf(locID: inID, objID: obj.id)
            } else if obj.kind == .workStation && w.player.jobID == inID && Actions.validate(w, .workTask, .roomObject(locationID: inID, objectID: obj.id)) == nil {
                activePOV = .work(locID: inID, objID: obj.id)
            } else {
                selection = .roomObject(locationID: inID, objectID: obj.id)
            }
            return
        }

        guard layout.walkable(tile) else { flash("Can't walk there."); return }
        let route = Actions.walk(&w, to: tile)
        commit(w, route: route)
    }

    func perform(_ kind: ActionKind) {
        guard var w = world, let target = selection else { return }
        if kind == .talk, case .npc(let id) = target {
            selection = nil
            activePOV = .conversation(id)
            return
        }
        let out = Actions.perform(&w, kind, target)
        if kind == .enter || kind == .exit { selection = nil; designMode = false }
        commit(w)
        if out.success {
            switch kind {
            case .enter, .exit: SoundFX.shared.play(.door)
            case .work, .workTask, .payDebt: SoundFX.shared.play(.coin)
            default: SoundFX.shared.play(.success)
            }
            save()
        } else {
            SoundFX.shared.play(.error)
        }
        flash(out.message)
        logActionTelemetry(w, kind: kind, target: target, success: out.success)
        if case .npc(let id) = target, !(w.npcs.first { $0.id == id }?.present ?? false) { selection = nil }
    }

    func sendCustomChat(npcID: Int, text: String) -> String {
        guard var w = world else { return "" }
        let out = Actions.talkCustom(&w, npcID: npcID, text: text)
        commit(w)
        SoundFX.shared.play(out.success ? .tap : .error)
        if out.success { save() }
        return out.message
    }

    func sendCustomChatAI(npcID: Int, text: String) async -> String {
        let fallback = sendCustomChat(npcID: npcID, text: text)
        guard let w = world, let n = w.npcs.first(where: { $0.id == npcID }) else { return fallback }
        let reply = await AIEngine.shared.generateReply(playerText: text, npc: n, world: w, fallbackReply: fallback)
        await AccountService.shared.logTelemetry(event: "ai_dialogue", extra: [
            "npcName": n.name,
            "aiMode": AIEngine.shared.lastReplyUsedAI ? "on_device_ai" : "grounded_rules",
            "rapportAfter": n.rel(Player.id),
            "npcMoodAfter": n.mood,
            "day": w.day,
            "playerTextLength": text.count,
            "replyLength": reply.count
        ])
        return reply
    }

    func performDirect(_ kind: ActionKind, target: ActionTarget) -> ActionOutcome {
        guard var w = world else { return ActionOutcome(success: false, message: "No active world.") }
        let out = Actions.perform(&w, kind, target)
        commit(w)
        if out.success {
            SoundFX.shared.play(kind == .workTask || kind == .work ? .coin : .success)
            save()
        } else {
            SoundFX.shared.play(.error)
        }
        logActionTelemetry(w, kind: kind, target: target, success: out.success)
        return out
    }

    func buyFurniture(_ kind: FurnitureKind) {
        guard var w = world else { return }
        let out = Actions.buyFurniture(&w, kind)
        commit(w)
        SoundFX.shared.play(out.success ? .coin : .error)
        flash(out.message)
        if out.success { save() }
        Task {
            await AccountService.shared.logTelemetry(event: "buy_furniture", extra: [
                "item": kind.rawValue,
                "price": kind.price,
                "success": out.success,
                "day": w.day
            ])
        }
    }

    func cycleHomeFloor() {
        guard var w = world else { return }
        let out = Actions.cycleHomeFloor(&w)
        commit(w)
        SoundFX.shared.play(.tap)
        flash(out.message)
        if out.success { save() }
        Task {
            await AccountService.shared.logTelemetry(event: "design_home", extra: [
                "operation": "floor_style",
                "style": w.player.homeFloorStyle,
                "success": out.success,
                "day": w.day
            ])
        }
    }

    func buyMealFromShop() {
        guard var w = world, let inID = w.player.insideID else { return }
        let out = Actions.perform(&w, .buyMeal, .location(inID))
        commit(w)
        flash(out.message)
        if out.success { save() }
        logActionTelemetry(w, kind: .buyMeal, target: .location(inID), success: out.success)
    }

    private func logActionTelemetry(_ w: WorldState, kind: ActionKind, target: ActionTarget, success: Bool) {
        let targetType: String
        let targetName: String
        switch target {
        case .npc(let id):
            targetType = "npc"
            targetName = w.npcs.first { $0.id == id }?.name ?? "unknown"
        case .location(let id):
            targetType = "location"
            targetName = w.location(id)?.name ?? "unknown"
        case .roomObject(let locID, let objID):
            targetType = "roomObject"
            targetName = "\(w.location(locID)?.name ?? "room"):\(objID)"
        }
        Task {
            await AccountService.shared.logTelemetry(event: "player_action", extra: [
                "action": kind.rawValue,
                "success": success,
                "targetType": targetType,
                "targetName": targetName,
                "day": w.day,
                "hour": w.hour,
                "season": w.seasonName,
                "weather": w.weather.rawValue,
                "inside": w.player.insideID != nil
            ])
        }
    }

    func exitBuilding() {
        guard var w = world, let inID = w.player.insideID else { return }
        let out = Actions.perform(&w, .exit, .location(inID))
        designMode = false
        selectedFurniture = nil
        commit(w)
        flash(out.message)
        if out.success { save() }
    }

    func toggleDesignMode() {
        guard world?.player.insideID == world?.player.homeID else { return }
        designMode.toggle()
        if designMode {
            selectedFurniture = world?.player.ownedFurniture.first
            flash("Design Mode: tap a tile to place, or tap furniture to store.")
        } else {
            selectedFurniture = nil
        }
    }

    func wait(hours: Int) {
        guard var w = world else { return }
        Simulation.advance(&w, minutes: hours * 60)
        commit(w)
        save()
        flash("You let \(hours) hour\(hours == 1 ? "" : "s") pass. It's now \(w.clock).")
    }
}
