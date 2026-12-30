import SwiftUI

enum ActivePOV: Identifiable, Equatable {
    case conversation(Int)
    case bookshelf(locID: Int, objID: String)
    case work(locID: Int, objID: String)

    var id: String {
        switch self {
        case .conversation(let id): return "convo_\(id)"
        case .bookshelf(let l, let o): return "shelf_\(l)_\(o)"
        case .work(let l, let o): return "work_\(l)_\(o)"
        }
    }
}

// MARK: - 1. Close-Up NPC Conversation POV

struct ConversationPOVView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var ai = AIEngine.shared
    let npcID: Int

    @State private var messages: [(speaker: String, text: String, isPlayer: Bool)] = []
    @State private var inputText = ""
    @State private var thinking = false

    var body: some View {
        NavigationStack {
            if let w = store.world, let n = w.npcs.first(where: { $0.id == npcID }) {
                VStack(spacing: 0) {
                    // Close-up portrait stage
                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            colors: w.player.insideID != nil
                                ? [Color(red: 0.24, green: 0.18, blue: 0.15), Color(red: 0.14, green: 0.11, blue: 0.13)]
                                : [Color(red: 0.30, green: 0.52, blue: 0.72), Color(red: 0.25, green: 0.45, blue: 0.28)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 210)
                        VStack(spacing: 6) {
                            Image(decorative: PixelArt.characterImage(n.look, frame: 0), scale: 1)
                                .interpolation(.none).resizable()
                                .frame(width: 120, height: 120)
                                .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                            HStack(spacing: 8) {
                                Text(n.name).font(.pixel(18, .black)).foregroundStyle(.white)
                                Text(Narrative.rapportLabel(n.rel(Player.id)))
                                    .font(.pixel(10, .heavy)).foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Palette.gold, in: Capsule())
                                Text(Narrative.moodWord(n.mood).capitalized)
                                    .font(.pixel(10, .medium)).foregroundStyle(Palette.mint)
                                Text(ai.modeLabel)
                                    .font(.pixel(9, .medium)).foregroundStyle(.white.opacity(0.75))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.black.opacity(0.35), in: Capsule())
                            }
                            Text(Narrative.bio(w, n))
                                .font(.pixel(10, .medium)).foregroundStyle(.white.opacity(0.8))
                                .padding(.bottom, 10)
                        }
                    }

                    // Transcript
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(Array(messages.enumerated()), id: \.offset) { idx, m in
                                    HStack {
                                        if m.isPlayer { Spacer(minLength: 40) }
                                        VStack(alignment: m.isPlayer ? .trailing : .leading, spacing: 2) {
                                            Text(m.speaker).font(.pixel(9, .heavy))
                                                .foregroundStyle(m.isPlayer ? Palette.gold : Palette.mint)
                                            Text(m.text).font(.pixel(12, .medium))
                                                .foregroundStyle(.white)
                                                .padding(10)
                                                .background(
                                                    m.isPlayer ? Palette.sky.opacity(0.32) : Color.white.opacity(0.10),
                                                    in: RoundedRectangle(cornerRadius: 10)
                                                )
                                        }
                                        if !m.isPlayer { Spacer(minLength: 40) }
                                    }
                                    .id(idx)
                                }
                            }
                            .padding(14)
                        }
                        .onChange(of: messages.count) { _, _ in
                            if let last = messages.indices.last {
                                withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                            }
                        }
                    }
                    .background(Palette.ink)

                    // Quick replies + typed input
                    VStack(spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                quickChip("How's your day?") { sendTyped("How is your day going?") }
                                quickChip("Town news") { sendTyped("Any news or rumors around town?") }
                                quickChip("Advice") { sendTyped("Got any advice for me?") }
                                quickChip("Ask goal") { runAction(.gossip, label: "What are you hoping for lately?") }
                                quickChip("Gift −8🪙") { runAction(.gift, label: "I brought you a small gift.") }
                                quickChip("Help −20⚡︎") { runAction(.help, label: "Want a hand with anything?") }
                            }
                        }
                        HStack(spacing: 8) {
                            TextField("Say something to \(n.name)...", text: $inputText)
                                .font(.pixel(13))
                                .padding(10)
                                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(.white)
                                .submitLabel(.send)
                                .onSubmit { sendInput() }
                            Button(thinking ? "..." : "Send") { sendInput() }
                                .font(.pixel(13, .heavy))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Palette.gold, in: RoundedRectangle(cornerRadius: 8))
                                .disabled(thinking || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(12)
                    .background(Color(red: 0.08, green: 0.07, blue: 0.13))
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Leave") { store.activePOV = nil }.font(.pixel(13, .heavy))
                    }
                }
                .onAppear {
                    if messages.isEmpty {
                        var rng = w.rng
                        let opening = Narrative.chat(w, n, rng: &rng)
                        messages.append((n.name, opening, false))
                    }
                }
            }
        }
    }

    func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.pixel(10, .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.white.opacity(0.12), in: Capsule())
    }

    func sendInput() {
        let txt = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !txt.isEmpty else { return }
        inputText = ""
        sendTyped(txt)
    }

    func sendTyped(_ text: String) {
        let name = store.world?.npcs.first(where: { $0.id == npcID })?.name ?? "Them"
        messages.append(("You", text, true))
        thinking = true
        Task {
            let reply = await store.sendCustomChatAI(npcID: npcID, text: text)
            messages.append((name, reply, false))
            thinking = false
        }
    }

    func runAction(_ kind: ActionKind, label: String) {
        let name = store.world?.npcs.first(where: { $0.id == npcID })?.name ?? "Them"
        messages.append(("You", label, true))
        let out = store.performDirect(kind, target: .npc(npcID))
        messages.append((name, out.message, false))
    }
}

// MARK: - 2. Zoomed-In Bookshelf & Readable Book POV

struct BookshelfPOVView: View {
    @EnvironmentObject var store: GameStore
    let locID: Int
    let objID: String

    @State private var selectedBook: TownBook?
    @State private var pageIndex = 0
    @State private var studiedMessage: String?

    var body: some View {
        NavigationStack {
            if let w = store.world, let loc = w.location(locID) {
                let books = TownBook.shelfBooks(objectID: objID, world: w)
                VStack(spacing: 16) {
                    // Zoomed-in wooden shelf with clickable book spines
                    VStack(spacing: 6) {
                        Text("Pick a book to read").font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.75))
                        HStack(alignment: .bottom, spacing: 10) {
                            ForEach(books) { book in
                                let active = selectedBook?.id == book.id
                                Button {
                                    selectedBook = book
                                    pageIndex = 0
                                    SoundFX.shared.play(.tap)
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(book.title)
                                            .font(.pixel(9, .heavy))
                                            .foregroundStyle(.white)
                                            .multilineTextAlignment(.center)
                                            .lineLimit(3)
                                            .padding(.horizontal, 4)
                                    }
                                    .frame(width: 82, height: active ? 116 : 102)
                                    .background(Color(PixelArt.hex(book.colorHex)), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Palette.gold : Color.black.opacity(0.4), lineWidth: active ? 2.5 : 1.5))
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        Rectangle()
                            .fill(Color(red: 0.42, green: 0.26, blue: 0.15))
                            .frame(height: 12)
                            .cornerRadius(3)
                    }
                    .padding(14)
                    .background(Color(red: 0.22, green: 0.14, blue: 0.10), in: RoundedRectangle(cornerRadius: 12))

                    // Open book reader
                    if let book = selectedBook {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.title).font(.pixel(16, .black)).foregroundStyle(Palette.ink)
                                    Text("by \(book.author)").font(.pixel(10, .medium)).foregroundStyle(Color(red: 0.4, green: 0.3, blue: 0.25))
                                }
                                Spacer()
                                Text("Page \(pageIndex + 1)/\(book.pages.count)")
                                    .font(.pixel(10, .heavy)).foregroundStyle(Color(red: 0.4, green: 0.3, blue: 0.25))
                            }
                            Divider()
                            Text(book.pages[pageIndex])
                                .font(.pixel(13, .regular))
                                .foregroundStyle(Palette.ink)
                                .lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Spacer()
                            HStack {
                                Button("◀︎ Prev") { if pageIndex > 0 { pageIndex -= 1 } }
                                    .disabled(pageIndex == 0)
                                Spacer()
                                Button("Next ▶︎") { if pageIndex + 1 < book.pages.count { pageIndex += 1 } }
                                    .disabled(pageIndex + 1 >= book.pages.count)
                            }
                            .font(.pixel(11, .heavy)).foregroundStyle(Color(red: 0.25, green: 0.20, blue: 0.18))
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(red: 0.96, green: 0.93, blue: 0.85), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.42, green: 0.26, blue: 0.15), lineWidth: 3))

                        Button {
                            let out = store.performDirect(.study, target: .roomObject(locationID: locID, objectID: objID))
                            studiedMessage = out.message
                        } label: {
                            Text("Study this book (+1 Skill · −10⚡︎)")
                                .font(.pixel(14, .heavy)).foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(Palette.mint, in: RoundedRectangle(cornerRadius: 10))
                        }
                    } else {
                        Spacer()
                    }
                    if let msg = studiedMessage {
                        Text(msg).font(.pixel(11, .medium)).foregroundStyle(Palette.gold)
                    }
                }
                .padding(16)
                .background(Palette.ink)
                .navigationTitle(loc.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close") { store.activePOV = nil }.font(.pixel(13, .heavy))
                    }
                }
                .onAppear {
                    if selectedBook == nil { selectedBook = books.first }
                }
            }
        }
    }
}

// MARK: - 3. Character-POV Interactive Work Station

struct WorkPOVView: View {
    @EnvironmentObject var store: GameStore
    let locID: Int
    let objID: String

    @State private var stepIndex = 0
    @State private var ordersDone = 0
    @State private var statusText = "Ready for the first order."
    @State private var finishedMessage: String?

    private let totalOrders = 3

    var body: some View {
        NavigationStack {
            if let w = store.world, let loc = w.location(locID), let job = loc.job {
                let steps = workSteps(for: loc.kind)
                let orders = orderNames(for: loc.kind)
                let currentOrder = orders[ordersDone % orders.count]

                VStack(spacing: 18) {
                    // Counter / Workbench POV Header
                    VStack(spacing: 6) {
                        Text("\(job.title) Station · \(loc.name)")
                            .font(.pixel(12, .heavy)).foregroundStyle(Palette.gold)
                        Text("Order \(min(ordersDone + 1, totalOrders)) of \(totalOrders): \(currentOrder)")
                            .font(.pixel(17, .black)).foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        ProgressView(value: Double(ordersDone), total: Double(totalOrders))
                            .tint(Palette.mint)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                    // First-person task steps
                    VStack(spacing: 12) {
                        Text("Complete each step in order:")
                            .font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.7))
                        ForEach(Array(steps.enumerated()), id: \.offset) { idx, label in
                            let done = idx < stepIndex || ordersDone >= totalOrders
                            let active = idx == stepIndex && ordersDone < totalOrders
                            Button {
                                guard active else { return }
                                SoundFX.shared.play(.tap)
                                if stepIndex + 1 < steps.count {
                                    stepIndex += 1
                                    statusText = "\(label) done!"
                                } else {
                                    ordersDone += 1
                                    stepIndex = 0
                                    if ordersDone >= totalOrders {
                                        let out = store.performDirect(.workTask, target: .roomObject(locationID: locID, objectID: objID))
                                        finishedMessage = out.message
                                        statusText = out.message
                                    } else {
                                        SoundFX.shared.play(.success)
                                        statusText = "Completed \(currentOrder)! Next customer up."
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(done ? "✓" : active ? "▶︎" : "•")
                                    Text("\(idx + 1). \(label)")
                                    Spacer()
                                    if active { Text("TAP").font(.pixel(10, .heavy)).foregroundStyle(Palette.ink).padding(.horizontal, 8).padding(.vertical, 3).background(Palette.gold, in: Capsule()) }
                                }
                                .font(.pixel(14, .heavy))
                                .foregroundStyle(done ? Palette.mint : .white)
                                .padding(14)
                                .background(active ? Palette.sky.opacity(0.32) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? Palette.gold : .clear, lineWidth: 1.5))
                            }
                            .disabled(!active)
                        }
                    }

                    Text(statusText).font(.pixel(12, .medium)).foregroundStyle(Palette.mint)
                        .multilineTextAlignment(.center)

                    Spacer()

                    if let msg = finishedMessage {
                        Button {
                            store.activePOV = nil
                        } label: {
                            Text("Collect Pay & Finish (+\(Actions.shiftWage(w.player, job))🪙)")
                                .font(.pixel(14, .heavy)).foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(Palette.gold, in: RoundedRectangle(cornerRadius: 10))
                        }
                        Text(msg).font(.pixel(10)).foregroundStyle(.white.opacity(0.75))
                    }
                }
                .padding(18)
                .background(Palette.ink)
                .navigationTitle("On the Job")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Leave") { store.activePOV = nil }.font(.pixel(13, .heavy))
                    }
                }
            }
        }
    }

    func workSteps(for kind: LocationKind) -> [String] {
        switch kind {
        case .cafe: return ["Grind Espresso Beans", "Steam & Foam Milk", "Pour & Serve Cup"]
        case .market: return ["Scan Groceries", "Pack Canvas Bag", "Count & Give Change"]
        case .workshop: return ["Measure Timber", "Saw Along Mark", "Join & Sand Smooth"]
        case .library: return ["Check Call Number", "Stamp Return Slip", "Shelve by Subject"]
        case .tavern: return ["Ladle Hearth Stew", "Pour Spiced Cider", "Serve to Table"]
        default: return ["Prepare", "Complete", "Finish"]
        }
    }

    func orderNames(for kind: LocationKind) -> [String] {
        switch kind {
        case .cafe: return ["Oat Milk Latte", "Honey Cortado", "Cinnamon Espresso"]
        case .market: return ["Fresh Produce Basket", "Pantry Staples", "Home Goods Bundle"]
        case .workshop: return ["Oak Stool Frame", "Cedar Tool Crate", "Carved Shelf Bracket"]
        case .library: return ["Town Almanac Vol. II", "Joinery Field Guide", "Botany Sketchbook"]
        case .tavern: return ["Hearth Stew & Bread", "Warm Spiced Cider", "Roast Root Platter"]
        default: return ["Daily Task"]
        }
    }
}
