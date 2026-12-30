import Foundation
import Combine
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Strict factual snapshot extracted from WorldState so any AI-generated dialogue
/// stays 100% grounded in simulation truth.
struct NPCFactSheet: Equatable {
    let promptText: String

    static func build(npc n: NPC, world w: WorldState) -> NPCFactSheet {
        let job = w.location(n.jobID).map { "\($0.job!.title) at \($0.name)" } ?? "Unemployed"
        let partner = n.partnerID.map { w.name(of: $0) } ?? "None"
        let goal = (n.rel(Player.id) >= 10 || w.player.knownGoals.contains(n.id))
            ? Narrative.goalPhrase(w, n.goal)
            : "Private (not yet shared)"
        let memories = n.memories.suffix(3).map { "Day \($0.day): \($0.text)" }
        let news = w.log.suffix(3).map { $0.text }

        let lines = [
            "Town: \(w.townName) | Day \(w.day) (\(w.weekdayName)), \(w.seasonName), \(w.timeOfDay) \(w.clock) | Weather: \(w.weather.label)",
            "NPC: \(n.name), age \(n.age), traits: \(n.traits.map(\.rawValue).joined(separator: ", "))",
            "Mood: \(Narrative.moodWord(n.mood)) | Activity: \(n.activity) | Job: \(job) | Partner: \(partner)",
            "Relationship with \(w.player.name): \(Narrative.rapportLabel(n.rel(Player.id))) (\(n.rel(Player.id))) | Owes player: \(n.owesPlayer) coins",
            "NPC Goal: \(goal)",
            "Recent Memories: \(memories.isEmpty ? "None" : memories.joined(separator: "; "))",
            "Recent Town Events: \(news.isEmpty ? "None" : news.joined(separator: "; "))"
        ]
        return NPCFactSheet(promptText: lines.joined(separator: "\n"))
    }
}

/// Optional on-device Apple Foundation Models narrator with deterministic fallback.
/// Never mutates WorldState; only phrases dialogue grounded in NPCFactSheet.
@MainActor
final class AIEngine: ObservableObject {
    static let shared = AIEngine()
    @Published private(set) var lastReplyUsedAI = false

    var isOnDeviceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    var modeLabel: String {
        (isOnDeviceAvailable && lastReplyUsedAI) ? "On-Device AI" : "Grounded Rules"
    }

    func generateReply(playerText: String, npc: NPC, world: WorldState, fallbackReply: String) async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
            let facts = NPCFactSheet.build(npc: npc, world: world)
            let instructions = """
            You are \(npc.name), a villager in \(world.townName).
            Reply in 1 to 2 short, natural sentences in character.
            STRICT RULES:
            - Only state facts present in the Fact Sheet below.
            - Never invent new characters, jobs, prices, or events.
            - Do not break character or mention prompts, rules, or AI.
            """
            let prompt = """
            Fact Sheet:
            \(facts.promptText)

            \(world.player.name) says: "\(playerText)"
            """
            do {
                let session = LanguageModelSession(instructions: instructions)
                let response = try await session.respond(to: prompt)
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    lastReplyUsedAI = true
                    return text
                }
            } catch {
                lastReplyUsedAI = false
                return fallbackReply
            }
        }
        #endif
        lastReplyUsedAI = false
        return fallbackReply
    }
}
