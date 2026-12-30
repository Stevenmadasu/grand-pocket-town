import Foundation

/// Template-based narration. Every sentence is built from facts in WorldState;
/// nothing here invents state. (No language model is used in this slice.)
enum Narrative {
    static func goalPhrase(_ w: WorldState, _ g: Goal) -> String {
        switch g.kind {
        case .saveMoney: return "saving up \(g.amount) coins"
        case .makeFriend: return "finding a close friend"
        case .getPromoted: return "earning a promotion"
        case .findLove: return "winning over \(w.name(of: g.targetID ?? -2))"
        case .mendFeud: return "making peace with \(w.name(of: g.targetID ?? -2))"
        case .leaveTown: return "saving \(g.amount) coins to leave town"
        }
    }

    static func rapportLabel(_ v: Int) -> String {
        switch v {
        case 75...: return "Devoted"
        case 50..<75: return "Friend"
        case 20..<50: return "Friendly"
        case -19..<20: return "Acquaintance"
        case -49 ... -20: return "Cold"
        default: return "Hostile"
        }
    }

    static func moodWord(_ m: Int) -> String {
        m >= 75 ? "cheerful" : m >= 50 ? "content" : m >= 30 ? "weary" : "miserable"
    }

    static func chat(_ w: WorldState, _ n: NPC, rng: inout SeededRNG) -> String {
        var lines: [String] = []
        let r = n.rel(Player.id)
        let greet: String
        if r < -20 { greet = "\(n.name) eyes you coldly." }
        else if n.has(.shy) { greet = "\(n.name) gives a small, shy wave." }
        else if n.has(.outgoing) { greet = "\(n.name) beams at you." }
        else if n.has(.grumpy) { greet = "\(n.name) sighs as you approach." }
        else { greet = "\(n.name) nods hello." }
        lines.append(greet)
        lines.append("They seem \(moodWord(n.mood)).")
        if let job = w.location(n.jobID), let j = job.job {
            lines.append(rng.pick(["\"Work at \(job.name) keeps me busy.\"", "\"Being a \(j.title.lowercased()) pays the bills, mostly.\""]))
        } else {
            lines.append("\"Still looking for steady work.\"")
        }
        if let m = n.memories.last(where: { $0.aboutID != Player.id && $0.aboutID != nil }) {
            let who = w.name(of: m.aboutID!)
            lines.append(m.weight > 0 ? "\"I had a lovely chat with \(who) on day \(m.day).\"" : "\"Don't get me started on \(who).\"")
        }
        if let p = n.partnerID { lines.append("They mention \(w.name(of: p)) fondly.") }
        if n.owesPlayer > 0 { lines.append("\"I haven't forgotten the \(n.owesPlayer) coins I owe you.\"") }
        return lines.joined(separator: " ")
    }

    static func gossip(_ w: WorldState, _ n: NPC) -> String {
        var s = "\(n.name) confides that they're \(goalPhrase(w, n.goal))."
        let others = n.relations.filter { id, _ in id != Player.id && (w.npcs.first { $0.id == id }?.present ?? false) }
        if let best = others.max(by: { $0.value < $1.value }), best.value >= 30 {
            s += " They're close with \(w.name(of: best.key))."
        }
        if let worst = others.min(by: { $0.value < $1.value }), worst.value <= -30 {
            s += " They can't stand \(w.name(of: worst.key))."
        }
        if let left = w.npcs.first(where: { !$0.present && n.rel($0.id) >= 40 }) {
            s += " They still miss \(left.name), who left town."
        }
        return s
    }

    static func bio(_ w: WorldState, _ n: NPC) -> String {
        let job = w.location(n.jobID).map { "\($0.job!.title) at \($0.name)" } ?? "Unemployed"
        return "\(n.age) · \(n.traits.map { $0.rawValue.capitalized }.joined(separator: ", ")) · \(job)"
    }

    /// Grounded deterministic response to a player's typed message (no LLM).
    static func reply(to text: String, npc n: NPC, world w: WorldState) -> (reply: String, rapportDelta: Int, moodDelta: Int) {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let words = Set(lower.split(whereSeparator: { !$0.isLetter }).map(String.init))
        let seedIdx = abs(w.minute + n.memories.count + lower.count)

        let hostile = ["hate", "stupid", "ugly", "annoying", "worst", "idiot"].contains { words.contains($0) }
            || lower.contains("shut up") || lower.contains("leave me")
        if hostile {
            let line = n.has(.grumpy) ? "\"Watch your tongue. I don't have time for this.\"" : "\"That was uncalled for. Please leave me be.\""
            return (line, -6, -5)
        }
        let isGreeting = ["hey", "hi", "hello", "hiya", "sup", "morning", "evening"].contains { words.contains($0) } && words.count <= 4
        let warm = ["thank", "thanks", "nice", "great", "kind", "friend", "love", "happy", "awesome", "cool", "appreciate"].contains { words.contains($0) }

        if isGreeting {
            let greetings: [String]
            if n.rel(Player.id) < -20 {
                greetings = ["\"What do you want?\"", "\"Make it quick.\""]
            } else if n.has(.shy) {
                greetings = [
                    "\"Oh, hi \(w.player.name)! Nice \(w.timeOfDay.lowercased()) in \(w.townName).\"",
                    "\"Hey there. Just \(n.activity.lowercased()) for a bit.\""
                ]
            } else {
                greetings = [
                    "\"Hey \(w.player.name)! How's your \(w.weekdayName) going?\"",
                    "\"Good to see you! I was just \(n.activity.lowercased()).\""
                ]
            }
            return (greetings[seedIdx % greetings.count], 1, 1)
        }
        if words.contains("news") || words.contains("rumor") || words.contains("rumors") || words.contains("happening") || words.contains("gossip") {
            if let recent = w.log.last(where: { $0.kind != .player }) {
                return ("\"Did you hear? \(recent.text)\"", 1, 0)
            }
            return ("\"Pretty quiet around \(w.townName) today.\"", 1, 0)
        }
        if words.contains("advice") || lower.contains("should i") || words.contains("tip") || words.contains("rent") {
            if w.player.debt > 0 {
                return ("\"I'd pay down that \(w.player.debt)-coin debt soon — the landlord keeps track.\"", 1, 0)
            }
            if w.player.jobID == nil {
                return ("\"Check the Café or Market if you need coins — neither requires prior skill. Or read at the Library first.\"", 1, 0)
            }
            return ("\"Rent of \(w.rent) is due in \(w.rentDueDay - w.day) days. Keep some coins aside and pick up extra tasks at work.\"", 1, 0)
        }
        if let other = w.presentNPCs.first(where: { $0.id != n.id && words.contains($0.name.lowercased()) }) {
            let rel = n.rel(other.id)
            let tie = rel >= 50 ? "a close friend of mine" : rel <= -30 ? "someone I'd rather avoid" : "a neighbour around town"
            return ("\"\(other.name) is \(tie). Last I saw, they were \(other.activity.lowercased()).\"", 1, 0)
        }
        let placeKeywords: [(String, LocationKind)] = [
            ("cafe", .cafe), ("café", .cafe), ("coffee", .cafe),
            ("market", .market), ("shop", .market), ("furniture", .market),
            ("workshop", .workshop), ("carpenter", .workshop),
            ("library", .library), ("book", .library), ("study", .library),
            ("tavern", .tavern), ("inn", .tavern)
        ]
        if let match = placeKeywords.first(where: { words.contains($0.0) }),
           let loc = w.locations.first(where: { $0.kind == match.1 }) {
            let staff = w.presentNPCs.filter { $0.jobID == loc.id }.map(\.name)
            let who = staff.isEmpty ? "nobody's on staff yet" : "\(staff.joined(separator: " and ")) work there"
            return ("\"\(loc.name) is open \(loc.openHour):00–\(loc.closeHour):00 — \(who).\"", 1, 0)
        }
        if words.contains("work") || words.contains("job") || words.contains("career") {
            if let loc = w.location(n.jobID), let job = loc.job {
                return ("\"I'm a \(job.title.lowercased()) over at \(loc.name). Shifts pay \(job.wage) coins an hour, and it keeps the town running.\"", warm ? 2 : 1, 1)
            }
            return ("\"I'm between jobs right now. Trying to save up and figure out my next step.\"", 1, 0)
        }
        if words.contains("weather") || words.contains("rain") || words.contains("sun") || words.contains("season") || words.contains("cold") {
            switch w.weather {
            case .rainy: return ("\"This \(w.seasonName.lowercased()) rain has everyone ducking indoors. Cozy, though, if you have a warm roof.\"", 1, 0)
            case .breezy: return ("\"Nice \(w.seasonName.lowercased()) breeze today. Good day to walk around \(w.townName).\"", 1, 1)
            case .clear: return ("\"Clear \(w.seasonName.lowercased()) skies in \(w.townName) — can't ask for much better.\"", 1, 1)
            }
        }
        if words.contains("goal") || words.contains("dream") || words.contains("want") || words.contains("plan") {
            if n.rel(Player.id) >= 10 || w.player.knownGoals.contains(n.id) {
                return ("\"Honestly? Right now I'm focused on \(goalPhrase(w, n.goal)).\"", 2, 1)
            }
            return ("\"I keep my plans close to my chest until I know someone a bit better.\"", 0, 0)
        }
        if words.contains("town") || words.contains("people") || words.contains("friend") || words.contains("partner") {
            if let p = n.partnerID {
                return ("\"\(w.townName) feels like home lately, especially with \(w.name(of: p)) around.\"", 1, 2)
            }
            let friends = n.relations.sorted(by: { $0.key < $1.key }).filter { $0.key != Player.id && $0.value >= 50 }
            if let best = friends.first {
                return ("\"\(w.townName) is small, but folks like \(w.name(of: best.key)) make it worth staying.\"", 1, 1)
            }
            return ("\"\(w.townName) is quiet, but everybody's got their own story going on.\"", 1, 0)
        }
        if warm {
            let line = n.has(.shy) ? "\"Oh — thank you. That's really kind of you to say.\"" : "\"Appreciate that! Always good running into you.\""
            return (line, 2, 2)
        }
        if n.rel(Player.id) < -20 {
            return ("\"I'm not really in the mood to chat.\"", 0, 0)
        }
        let fallbacks = [
            "\"Interesting thought. I'll have to mull that over while I'm \(n.activity.lowercased()).\"",
            "\"I hear you. Been a \(moodWord(n.mood)) \(w.timeOfDay.lowercased()) in \(w.townName) so far.\"",
            "\"Not sure I follow everything, \(w.player.name), but I appreciate you stopping by.\""
        ]
        return (fallbacks[seedIdx % fallbacks.count], 1, 0)
    }
}

struct TownBook: Identifiable, Equatable {
    var id: String
    var title: String
    var author: String
    var colorHex: UInt32
    var pages: [String]

    static func shelfBooks(objectID: String, world w: WorldState) -> [TownBook] {
        let town = w.townName
        switch objectID {
        case "lib_s1":
            return [
                TownBook(id: "b_craft1", title: "Joinery & Timber", author: "M. Gearwright", colorHex: 0xB85446, pages: [
                    "Good carpentry starts with patience. Measure twice along the grain, and never force a dry joint.",
                    "In \(town), workshop apprentices earn 10 coins an hour once they reach Skill 2. Practice at a desk or study here to sharpen your hands."
                ]),
                TownBook(id: "b_craft2", title: "The Barista's Almanac", author: "D. Kettle", colorHex: 0xD9824A, pages: [
                    "Steam milk just until it sings — never scorch the crema. Morning rushes in \(town) begin right at 07:00.",
                    "Regulars remember a warm cup on rainy days. Every five shifts worked earns a +2/h raise."
                ]),
                TownBook(id: "b_craft3", title: "Hearth & Ladle", author: "T. Foxglove", colorHex: 0x5EA36B, pages: [
                    "A tavern stew only needs three honest things: root vegetables from the market, salt, and a slow fire.",
                    "The inn opens at 11:00 and stays lit until 23:00, when most of \(town) is already asleep."
                ]),
            ]
        case "lib_s2":
            return [
                TownBook(id: "b_lore1", title: "Founding of \(town)", author: "Archivist O.", colorHex: 0x4A5FA8, pages: [
                    "\(town) grew around a single crossroads and a freshwater pond. Cottages were built in twos so newcomers could always find a roof.",
                    "Rent is collected every seventh day. Keep 45 coins aside, or debt will weigh on your mood."
                ]),
                TownBook(id: "b_lore2", title: "Neighbourly Ties", author: "C. Willow", colorHex: 0x9A5FD0, pages: [
                    "No one in \(town) waits around for you. Folks take jobs, form friendships, fall in love, and sometimes pack up for a new town.",
                    "Lending a hand or remembering someone's goals builds trust faster than small talk alone."
                ]),
                TownBook(id: "b_lore3", title: "Market Ledger", author: "H. Pantry", colorHex: 0xE8B33A, pages: [
                    "Saturday is Market Day across \(town). Shopkeepers stock home goods from Oak Bookshelves to Cast-Iron Stoves.",
                    "A well-furnished home lifts your spirits every morning when you wake."
                ]),
            ]
        default:
            return [
                TownBook(id: "b_bot1", title: "Seasons of the Vale", author: "F. Bramble", colorHex: 0x3E9A62, pages: [
                    "Every fourteen days the season turns — from Spring blossoms to Summer warmth, Autumn amber, and Winter frost.",
                    "When rain settles over \(town), townsfolk gather indoors at the café, library, or tavern."
                ]),
                TownBook(id: "b_bot2", title: "Houseplants & Light", author: "I. Moss", colorHex: 0x58B368, pages: [
                    "A potted fern and a brass lamp turn four bare walls into a room you want to wake up in.",
                    "Keep a bookshelf at home to study on your own schedule, even late at night."
                ]),
                TownBook(id: "b_bot3", title: "Field Sketchbook", author: "Unknown", colorHex: 0x6B6F7A, pages: [
                    "Notes scribbled in pencil: 'Saw two neighbours sharing coffee by the pond today. Funny how a town writes its own story when nobody's directing it.'"
                ]),
            ]
        }
    }
}
