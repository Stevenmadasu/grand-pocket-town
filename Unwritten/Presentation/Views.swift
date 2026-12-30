import SwiftUI
import SpriteKit

enum Palette {
    static let ink = Color(red: 0.10, green: 0.09, blue: 0.16)
    static let panel = Color(red: 0.14, green: 0.12, blue: 0.22).opacity(0.92)
    static let gold = Color(red: 1.0, green: 0.82, blue: 0.35)
    static let mint = Color(red: 0.45, green: 0.88, blue: 0.62)
    static let rose = Color(red: 0.98, green: 0.45, blue: 0.52)
    static let sky = Color(red: 0.45, green: 0.72, blue: 1.0)
}

extension Font {
    static func pixel(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

struct PixelPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.15), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
    }
}
extension View { func pixelPanel() -> some View { modifier(PixelPanel()) } }

struct RootView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    @Environment(\.scenePhase) private var phase
    var body: some View {
        Group {
            if store.world == nil { TitleView() } else { GameView() }
        }
        .preferredColorScheme(.dark)
        .onChange(of: phase) { _, p in if p != .active { store.save() } }
    }
}

// MARK: - Title

struct TitleView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    @State private var seedText = ""
    @State private var bob = false
    @State private var showOnboarding = false
    private let villagers: [Appearance] = (0..<5).map { Appearance(skin: $0, hair: ($0 * 3) % 7, shirt: ($0 * 2 + 1) % 8, hairStyle: $0 % 3) }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.35), Color(red: 0.95, green: 0.55, blue: 0.45), Color(red: 0.35, green: 0.62, blue: 0.35)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                Text("GRAND POCKET TOWN").font(.pixel(27, .black)).foregroundStyle(.white)
                    .shadow(color: Palette.ink, radius: 0, x: 3, y: 3)
                Text("A life that writes itself as you live it.").font(.pixel(13, .medium)).foregroundStyle(.white.opacity(0.9))
                HStack(spacing: 10) {
                    ForEach(villagers.indices, id: \.self) { i in
                        Image(decorative: PixelArt.characterImage(villagers[i], frame: bob ? i % 2 : (i + 1) % 2), scale: 1)
                            .interpolation(.none).resizable().frame(width: 48, height: 48)
                    }
                }
                .onAppear { withAnimation(.easeInOut(duration: 0.5).repeatForever()) { bob.toggle() } }
                Spacer()
                VStack(spacing: 12) {
                    if store.hasSave {
                        Button { store.continueGame() } label: { bigLabel("Continue", Palette.mint) }.accessibilityIdentifier("continueButton")
                    }
                    Button { showOnboarding = true } label: { bigLabel("New Life", Palette.gold) }.accessibilityIdentifier("newLifeButton")
                    HStack {
                        TextField("Seed (optional)", text: $seedText).keyboardType(.numberPad)
                            .font(.pixel(15)).padding(10).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityIdentifier("seedField")
                        Button("Play seed") { showOnboarding = true }
                            .font(.pixel(14)).disabled(UInt64(seedText) == nil).accessibilityIdentifier("seedButton")
                    }
                }
                .padding(18).pixelPanel().padding(.horizontal, 24)
                Text("Offline · rules-based simulation · no AI model").font(.pixel(10, .regular)).foregroundStyle(.white.opacity(0.7))
                    .padding(.bottom, 12)
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView(initialSeed: seedText)
        }
    }

    func bigLabel(_ s: String, _ c: Color) -> some View {
        Text(s).font(.pixel(20, .heavy)).foregroundStyle(Palette.ink).frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(c, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.ink, lineWidth: 2))
    }
}

// MARK: - Game

struct GameView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?

    var body: some View {
        ZStack {
            SpriteView(scene: store.scene, preferredFramesPerSecond: 60).ignoresSafeArea()
            VStack(spacing: 8) {
                if let w = store.world { HUD(w: w) }
                Spacer()
                if let t = store.toast {
                    Text(t).font(.pixel(13, .medium)).foregroundStyle(.white).padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading).pixelPanel()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onTapGesture { store.toast = nil }
                }
                if store.designMode, let w = store.world { DesignTray(w: w) }
                BottomBar()
            }
            .padding(.horizontal, 10)
            .animation(.spring(duration: 0.35), value: store.toast)
        }
        .sheet(isPresented: Binding(get: { store.selection != nil }, set: { if !$0 { store.selection = nil } })) {
            ActionSheet().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $store.showShop) {
            ShopSheet().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $store.showJournal) { JournalView() }
        .sheet(isPresented: $store.showPeople) { PeopleView() }
        .sheet(isPresented: $store.showMap) { TownMapView() }
        .sheet(item: $store.activePOV) { pov in
            switch pov {
            case .conversation(let id): ConversationPOVView(npcID: id)
            case .bookshelf(let l, let o): BookshelfPOVView(locID: l, objID: o)
            case .work(let l, let o): WorkPOVView(locID: l, objID: o)
            }
        }
        .confirmationDialog("Menu", isPresented: $store.showMenu) {
            Button(store.muted ? "Unmute sound" : "Mute sound") { store.toggleMute() }
            Button("Save now") { store.save(); store.flash("Saved.") }
            Button("Save & quit to title") { store.quitToTitle() }
            if account.currentUser != nil {
                Button("Sign out", role: .destructive) { account.signOut(); store.flash("Signed out.") }
                Button("Delete account", role: .destructive) { showDeleteConfirm = true }
            }
        } message: { Text("Seed \(store.world?.seed ?? 0) · \(store.world?.seasonName ?? "") · Day \(store.world?.day ?? 0)") }
        .alert("Delete Account?", isPresented: $showDeleteConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Permanently", role: .destructive) {
                Task {
                    if let err = await account.deleteAccount() {
                        deleteError = err
                    } else {
                        store.flash("Account deleted.")
                    }
                }
            }
        } message: {
            Text("This permanently deletes your login, reserved username, and cloud profile.")
        }
        .alert("Could Not Delete Account", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }
}

struct HUD: View {
    let w: WorldState
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("\(w.weather.icon) \(w.weekdayName) · Day \(w.day)").font(.pixel(14, .heavy))
                Text(w.clock).font(.pixel(14, .heavy)).foregroundStyle(Palette.gold)
                Text(w.timeOfDay).font(.pixel(10, .medium)).foregroundStyle(.white.opacity(0.65))
                Spacer()
                if let inLoc = w.location(w.player.insideID) {
                    Text("Inside \(inLoc.name)").font(.pixel(11, .medium)).foregroundStyle(Palette.mint)
                } else {
                    Text("\(w.townName) · \(w.seasonName)").font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.75))
                }
            }
            HStack(spacing: 10) {
                stat("🪙", "\(w.player.money)", Palette.gold)
                bar("⚡︎", w.player.energy, Palette.mint)
                bar("♥︎", w.player.mood, Palette.rose)
            }
            HStack {
                Text(w.location(w.player.jobID).map { "\($0.job!.title) L\(w.player.jobLevel) @ \($0.name)" } ?? "Unemployed")
                Spacer()
                Text("Skill \(w.player.skill)")
                Text("Rent \(w.rent) in \(w.rentDueDay - w.day)d").foregroundStyle(w.rentDueDay - w.day <= 1 ? Palette.rose : .white)
                if w.player.debt > 0 { Text("Debt \(w.player.debt)").foregroundStyle(Palette.rose) }
            }
            .font(.pixel(10, .medium)).foregroundStyle(.white.opacity(0.85))
        }
        .foregroundStyle(.white).padding(10).pixelPanel()
    }
    func stat(_ icon: String, _ v: String, _ c: Color) -> some View {
        HStack(spacing: 3) { Text(icon); Text(v).font(.pixel(15, .heavy)).foregroundStyle(c) }
    }
    func bar(_ icon: String, _ v: Int, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Text(icon).foregroundStyle(c)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.4))
                    RoundedRectangle(cornerRadius: 3).fill(c).frame(width: g.size.width * CGFloat(v) / 100)
                }
            }.frame(height: 9)
            Text("\(v)").font(.pixel(10)).frame(width: 24, alignment: .trailing)
        }
    }
}

struct BottomBar: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    var body: some View {
        VStack(spacing: 8) {
            if let last = store.world?.log.last(where: { $0.kind != .player }) {
                HStack(spacing: 6) {
                    Text(icon(last.kind))
                    Text(last.text).lineLimit(2).font(.pixel(11, .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white.opacity(0.9))
            }
            HStack(spacing: 8) {
                if let w = store.world, w.player.insideID != nil {
                    button("🚪", "Exit", "exitButton") { store.exitBuilding() }
                    if w.player.insideID == w.player.homeID {
                        button("🪑", store.designMode ? "Done" : "Design", "designButton") { store.toggleDesignMode() }
                    }
                    if let inLoc = w.location(w.player.insideID), inLoc.kind == .market || inLoc.kind == .workshop {
                        button("🛒", "Shop", "shopButton") { store.showShop = true }
                    }
                } else {
                    button("⏳", "Wait 1h", "waitButton") { store.wait(hours: 1) }
                    button(store.speed.icon, store.speed.label, "speedButton") { store.cycleSpeed() }
                }
                button("🗺️", "Map", "mapButton") { store.showMap = true }
                button("📜", "Journal", "journalButton") { store.showJournal = true }
                button("👥", "People", "peopleButton") { store.showPeople = true }
                button("☰", "Menu", "menuButton") { store.showMenu = true }
            }
        }
        .padding(10).pixelPanel()
    }
    func button(_ icon: String, _ label: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) { Text(icon).font(.system(size: 18)); Text(label).font(.pixel(9)) }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
        .foregroundStyle(.white).accessibilityIdentifier(id)
    }
}

func icon(_ k: LogKind) -> String {
    switch k {
    case .player: return "🙂"
    case .social: return "💬"
    case .economy: return "🪙"
    case .arrival: return "🧳"
    case .departure: return "🚪"
    case .milestone: return "⭐️"
    }
}

// MARK: - Contextual actions

struct ActionSheet: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    var body: some View {
        if let w = store.world, let target = store.selection {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(w, target)
                    let opts = Actions.options(w, target)
                    if opts.isEmpty { Text("Nothing to do here.").font(.pixel(13)).foregroundStyle(.secondary) }
                    ForEach(opts) { o in
                        Button { store.perform(o.kind) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(o.title).font(.pixel(15, .heavy))
                                Text(o.blockedReason ?? o.detail).font(.pixel(11, .medium))
                                    .foregroundStyle(o.enabled ? .white.opacity(0.75) : Palette.rose)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            .background(o.enabled ? Palette.sky.opacity(0.22) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(o.enabled ? Palette.sky.opacity(0.7) : .clear))
                        }
                        .disabled(!o.enabled).foregroundStyle(.white)
                        .accessibilityIdentifier("action_\(o.kind.rawValue)")
                    }
                    if let t = store.toast { Text(t).font(.pixel(12, .medium)).foregroundStyle(Palette.gold) }
                }
                .padding(20)
            }
            .background(Palette.ink)
        }
    }

    @ViewBuilder func header(_ w: WorldState, _ t: ActionTarget) -> some View {
        switch t {
        case .npc(let id):
            if let n = w.npcs.first(where: { $0.id == id }) {
                HStack(spacing: 14) {
                    Image(decorative: PixelArt.characterImage(n.look, frame: 0), scale: 1).interpolation(.none).resizable()
                        .frame(width: 64, height: 64).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.name).font(.pixel(22, .black))
                        Text(Narrative.bio(w, n)).font(.pixel(11, .medium)).foregroundStyle(.secondary)
                        Text("\(n.activity) · feels \(Narrative.moodWord(n.mood))").font(.pixel(11, .medium)).foregroundStyle(Palette.mint)
                    }
                }
                HStack {
                    Text("Rapport: \(Narrative.rapportLabel(n.rel(Player.id))) (\(n.rel(Player.id)))")
                    Spacer()
                    if n.owesPlayer > 0 { Text("Owes you \(n.owesPlayer)") }
                }.font(.pixel(12)).foregroundStyle(Palette.gold)
                Text(w.player.knownGoals.contains(n.id) ? "Goal: \(Narrative.goalPhrase(w, n.goal))" : "Goal: unknown — ask about their life")
                    .font(.pixel(12, .medium)).foregroundStyle(.white.opacity(0.8))
                if let m = n.memories.last(where: { $0.aboutID == Player.id }) {
                    Text("Remembers: \(m.text) (day \(m.day))").font(.pixel(11, .regular)).foregroundStyle(.white.opacity(0.65))
                }
            }
        case .location(let id):
            if let loc = w.location(id) {
                Text(loc.name).font(.pixel(22, .black))
                let hours = loc.kind == .home || loc.kind == .park ? "Always open" : "Open \(loc.openHour):00–\(loc.closeHour):00 · \(loc.isOpen(hour: w.hour) ? "open now" : "closed")"
                Text("\(loc.kind.rawValue.capitalized) · \(hours)").font(.pixel(11, .medium)).foregroundStyle(.secondary)
                let staff = w.presentNPCs.filter { $0.jobID == id }.map(\.name)
                if let job = loc.job {
                    Text("\(job.title) · \(job.wage)/h · staff: \(staff.isEmpty ? "none" : staff.joined(separator: ", "))")
                        .font(.pixel(11, .medium)).foregroundStyle(Palette.mint)
                }
                let inside = w.presentNPCs.filter { $0.insideID == id }.map(\.name)
                if !inside.isEmpty { Text("Inside: \(inside.joined(separator: ", "))").font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.7)) }
            }
        case .roomObject(let locID, let objID):
            if let loc = w.location(locID) {
                let obj = Interiors.layout(for: loc, world: w).objects.first { $0.id == objID }
                Text(obj?.title ?? loc.name).font(.pixel(22, .black))
                Text("Inside \(loc.name)").font(.pixel(11, .medium)).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Journal & People

struct JournalView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    @State private var mineOnly = false
    var body: some View {
        NavigationStack {
            List {
                Picker("Filter", selection: $mineOnly) { Text("Whole town").tag(false); Text("My story").tag(true) }.pickerStyle(.segmented)
                let entries = (store.world?.log ?? []).filter { !mineOnly || $0.actors.contains(Player.id) }.reversed()
                ForEach(Array(entries)) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Text(icon(e.kind))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Day \(e.day) · \(String(format: "%02d:%02d", e.minute / 60, e.minute % 60))").font(.pixel(10)).foregroundStyle(.secondary)
                            Text(e.text).font(.pixel(12, .medium))
                        }
                    }
                }
            }
            .navigationTitle("Journal")
        }
    }
}

struct PeopleView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    var body: some View {
        NavigationStack {
            List {
                if let w = store.world {
                    Section("In town") { ForEach(w.npcs.filter(\.present)) { row(w, $0) } }
                    let gone = w.npcs.filter { !$0.present }
                    if !gone.isEmpty { Section("Moved away") { ForEach(gone) { row(w, $0) } } }
                }
            }
            .navigationTitle("People")
        }
    }
    func row(_ w: WorldState, _ n: NPC) -> some View {
        HStack(spacing: 12) {
            Image(decorative: PixelArt.characterImage(n.look, frame: 0), scale: 1).interpolation(.none).resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(n.name).font(.pixel(14, .heavy)); if let p = n.partnerID { Text("♥︎ \(w.name(of: p))").font(.pixel(10)).foregroundStyle(Palette.rose) } }
                Text(Narrative.bio(w, n)).font(.pixel(10, .medium)).foregroundStyle(.secondary)
                Text(n.present ? n.activity : "Left on day \(n.departedDay ?? 0)").font(.pixel(10, .medium)).foregroundStyle(Palette.mint)
                if w.player.knownGoals.contains(n.id) { Text("Wants: \(Narrative.goalPhrase(w, n.goal))").font(.pixel(10)).foregroundStyle(Palette.gold) }
            }
            Spacer()
            Text(Narrative.rapportLabel(n.rel(Player.id))).font(.pixel(10)).foregroundStyle(Palette.sky)
        }
    }
}

// MARK: - Home Design & Shop

struct DesignTray: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    let w: WorldState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Design Home").font(.pixel(12, .heavy)).foregroundStyle(Palette.gold)
                Spacer()
                Button("Floor") { store.cycleHomeFloor() }
                    .font(.pixel(10, .heavy)).foregroundStyle(Palette.ink)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Palette.mint, in: RoundedRectangle(cornerRadius: 6))
                Text("Tap tile to place · tap item to move").font(.pixel(9, .medium)).foregroundStyle(.white.opacity(0.7))
            }
            if w.player.ownedFurniture.isEmpty {
                Text("No items in bag — buy furniture at the Market or Workshop.").font(.pixel(10)).foregroundStyle(.white.opacity(0.7))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        let counts = Dictionary(grouping: w.player.ownedFurniture, by: { $0 }).mapValues(\.count)
                        ForEach(FurnitureKind.allCases.filter { (counts[$0] ?? 0) > 0 }) { kind in
                            let selected = store.selectedFurniture == kind
                            Button { store.selectedFurniture = kind } label: {
                                VStack(spacing: 2) {
                                    Text(kind.title).font(.pixel(10, .heavy))
                                    Text("×\(counts[kind] ?? 0)").font(.pixel(9)).foregroundStyle(Palette.mint)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(selected ? Palette.gold.opacity(0.3) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Palette.gold : .clear, lineWidth: 1.5))
                            }
                            .foregroundStyle(.white)
                        }
                    }
                }
            }
        }
        .padding(10).pixelPanel()
    }
}

struct ShopSheet: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?

    var body: some View {
        NavigationStack {
            if let w = store.world, let inID = w.player.insideID, let loc = w.location(inID) {
                List {
                    if loc.kind == .market {
                        Section("Food & Provisions") {
                            Button { store.buyMealFromShop() } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text("Warm Meal & Groceries").font(.pixel(14, .heavy))
                                        Text("+25 energy · +3 mood · 30 min").font(.pixel(10)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("6🪙").font(.pixel(13, .heavy)).foregroundStyle(Palette.gold)
                                }
                            }
                            .disabled(w.player.money < 6)
                        }
                    }
                    Section("Home Furniture & Decor") {
                        let counts = Dictionary(grouping: w.player.ownedFurniture, by: { $0 }).mapValues(\.count)
                        ForEach(FurnitureKind.allCases) { kind in
                            Button { store.buyFurniture(kind) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(kind.title).font(.pixel(14, .heavy))
                                            if let c = counts[kind], c > 0 {
                                                Text("(\(c) in bag)").font(.pixel(10)).foregroundStyle(Palette.mint)
                                            }
                                        }
                                        Text(kind.summary).font(.pixel(10)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(kind.price)🪙").font(.pixel(13, .heavy))
                                        .foregroundStyle(w.player.money >= kind.price ? Palette.gold : Palette.rose)
                                }
                            }
                            .disabled(w.player.money < kind.price)
                        }
                    }
                }
                .navigationTitle(loc.name)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(w.player.money)🪙").font(.pixel(14, .heavy)).foregroundStyle(Palette.gold)
                    }
                }
            }
        }
    }
}

struct TownMapView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?

    var body: some View {
        NavigationStack {
            if let w = store.world {
                VStack(spacing: 12) {
                    GeometryReader { geo in
                        let scale = min(geo.size.width / CGFloat(w.width), geo.size.height / CGFloat(w.height))
                        ZStack(alignment: .topLeading) {
                            Rectangle().fill(Color(red: 0.25, green: 0.45, blue: 0.28))
                            // Roads
                            ForEach(0..<w.height, id: \.self) { y in
                                ForEach(0..<w.width, id: \.self) { x in
                                    let t = w.terrainAt(Tile(x: x, y: y))
                                    if t == .road || t == .water {
                                        Rectangle()
                                            .fill(t == .road ? Color(red: 0.72, green: 0.65, blue: 0.55) : Color.blue.opacity(0.7))
                                            .frame(width: scale, height: scale)
                                            .offset(x: CGFloat(x) * scale, y: CGFloat(y) * scale)
                                    }
                                }
                            }
                            // Locations
                            ForEach(w.locations) { loc in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(locColor(loc, homeID: w.player.homeID))
                                    .frame(width: CGFloat(loc.w) * scale, height: CGFloat(loc.h) * scale)
                                    .overlay(
                                        Text(shortLabel(loc, world: w))
                                            .font(.pixel(7, .heavy)).foregroundStyle(.white)
                                            .lineLimit(1)
                                    )
                                    .offset(x: CGFloat(loc.origin.x) * scale, y: CGFloat(loc.origin.y) * scale)
                            }
                            // NPCs
                            ForEach(w.presentNPCs) { n in
                                Circle()
                                    .fill(n.insideID != nil ? Palette.sky : Color.white)
                                    .frame(width: max(5, scale * 0.45), height: max(5, scale * 0.45))
                                    .offset(x: CGFloat(n.pos.x) * scale + scale * 0.25, y: CGFloat(n.pos.y) * scale + scale * 0.25)
                            }
                            // Player
                            Circle()
                                .fill(Palette.gold)
                                .frame(width: max(7, scale * 0.65), height: max(7, scale * 0.65))
                                .overlay(Circle().stroke(Color.black, lineWidth: 1))
                                .offset(x: CGFloat(w.player.pos.x) * scale + scale * 0.15, y: CGFloat(w.player.pos.y) * scale + scale * 0.15)
                        }
                        .frame(width: CGFloat(w.width) * scale, height: CGFloat(w.height) * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    HStack(spacing: 14) {
                        legendDot(Palette.gold, "You")
                        legendDot(.white, "Townsfolk (\(w.presentNPCs.count))")
                        legendDot(Palette.mint, "Workplaces")
                        legendDot(Palette.rose, "Your Home")
                    }
                    .font(.pixel(10, .medium)).foregroundStyle(.secondary)
                }
                .padding(16)
                .navigationTitle("\(w.townName) Map")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(w.weather.icon) \(w.weather.label)").font(.pixel(11, .medium))
                    }
                }
            }
        }
    }

    func locColor(_ loc: Location, homeID: Int) -> Color {
        if loc.id == homeID { return Palette.rose }
        switch loc.kind {
        case .home: return Color(red: 0.55, green: 0.38, blue: 0.32)
        case .park: return Color(red: 0.22, green: 0.58, blue: 0.32)
        default: return Palette.sky.opacity(0.85)
        }
    }

    func shortLabel(_ loc: Location, world w: WorldState) -> String {
        if loc.id == w.player.homeID { return "YOU" }
        switch loc.kind {
        case .cafe: return "CAFÉ"
        case .market: return "MKT"
        case .workshop: return "WORK"
        case .library: return "LIB"
        case .tavern: return "INN"
        case .park: return "PARK"
        case .home: return w.presentNPCs.first { $0.homeID == loc.id }?.name.prefix(4).uppercased() ?? "HOME"
        }
    }

    func legendDot(_ c: Color, _ label: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 8, height: 8); Text(label) }
    }
}
