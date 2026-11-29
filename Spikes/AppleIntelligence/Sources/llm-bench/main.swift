import Foundation
import FoundationModels
import SpikeKit

// llm-bench: on-device Foundation Models tests angled at a Japanese learner.
//   llm-bench --in sentences.json --out result.json
// sentences.json: [{"id","text","word"}]  (word = a word inside the sentence to explain)
// Tasks per sentence: grammar (explain the grammar), simplify (rewrite in simpler Japanese),
// word (why is this word/form used here), breakdown (guided generation into a structure).

struct Sentence: Codable { var id: String; var text: String; var word: String? }

@Generable
struct Breakdown {
    @Guide(description: "Natural English translation of the sentence") var translation: String
    @Guide(description: "The words of the sentence in order, each in dictionary form with reading in hiragana and a short English meaning") var words: [WordInfo]
    @Guide(description: "Grammar points used in the sentence, each with a one-line English explanation") var grammar: [String]
    @Guide(description: "Politeness level", .anyOf(["casual", "polite", "rough", "formal"])) var register: String
}
@Generable
struct WordInfo {
    var surface: String
    var dictionaryForm: String
    var reading: String
    var meaning: String
}

struct TaskOut: Codable { var task: String; var prompt: String; var output: String?; var error: String?; var firstTokenMs: Double?; var totalMs: Double; var outChars: Int }
struct Out: Codable { var id: String; var text: String; var tasks: [TaskOut] }
struct Report: Codable {
    var availability: String; var contextSize: Int; var tokenCountSample: Int?
    var peakFootprintMB: Double; var items: [Out]; var contextTest: [String]
}

let args = Args()
let sentences = readJSON([Sentence].self, args["in"]!)
let outPath = args["out"]!
let instructions = "You are a careful Japanese teacher helping an English-speaking learner read manga. Answer in English, briefly. Quote Japanese exactly as given. If you are not sure, say so."

func stream(_ prompt: String, task: String) async -> TaskOut {
    let session = LanguageModelSession(instructions: instructions)
    let t0 = nowMs(); var first: Double? = nil; var text = ""
    do {
        for try await partial in session.streamResponse(to: prompt) {
            if first == nil { first = nowMs() - t0 }
            text = partial.content
        }
        return TaskOut(task: task, prompt: prompt, output: text, error: nil, firstTokenMs: first, totalMs: nowMs() - t0, outChars: text.count)
    } catch {
        return TaskOut(task: task, prompt: prompt, output: text.isEmpty ? nil : text, error: "\(error)", firstTokenMs: first, totalMs: nowMs() - t0, outChars: text.count)
    }
}

runMain {
    let model = SystemLanguageModel.default
    var report = Report(availability: "\(model.availability)", contextSize: model.contextSize, tokenCountSample: nil, peakFootprintMB: 0, items: [], contextTest: [])
    guard model.isAvailable else { writeJSON(report, to: outPath); print("model unavailable: \(model.availability)"); return }
    report.tokenCountSample = try? await model.tokenCount(for: "あなたは明日の魔法薬コンテストの材料を集めてる、そうでしょう？")
    for s in sentences {
        var tasks: [TaskOut] = []
        tasks.append(await stream("Explain the grammar of this Japanese sentence for a learner (verb forms, particles, contractions). Sentence: \(s.text)", task: "grammar"))
        tasks.append(await stream("Rewrite this Japanese sentence in simpler, standard Japanese that a beginner (JLPT N5-N4) can read, keeping the meaning. Give only the rewritten Japanese sentence and then its English translation. Sentence: \(s.text)", task: "simplify"))
        if let w = s.word {
            tasks.append(await stream("In the sentence 「\(s.text)」, explain the word or form 「\(w)」: its dictionary form, what it means here, and why it is used.", task: "word"))
        }
        // guided generation
        let t0 = nowMs()
        do {
            let session = LanguageModelSession(instructions: instructions)
            let r = try await session.respond(to: "Break down this Japanese sentence: \(s.text)", generating: Breakdown.self)
            let b = r.content
            let txt = "translation: \(b.translation)\nregister: \(b.register)\nwords: " + b.words.map { "\($0.surface)→\($0.dictionaryForm)[\($0.reading)]=\($0.meaning)" }.joined(separator: "; ") + "\ngrammar: " + b.grammar.joined(separator: " | ")
            tasks.append(TaskOut(task: "breakdown", prompt: "guided generation", output: txt, error: nil, firstTokenMs: nil, totalMs: nowMs() - t0, outChars: txt.count))
        } catch {
            tasks.append(TaskOut(task: "breakdown", prompt: "guided generation", output: nil, error: "\(error)", firstTokenMs: nil, totalMs: nowMs() - t0, outChars: 0))
        }
        report.items.append(Out(id: s.id, text: s.text, tasks: tasks))
        print(s.id, tasks.map { String(format: "%@ %.1fs%@", $0.task, $0.totalMs / 1000, $0.error == nil ? "" : " ERR") }.joined(separator: ", "))
    }
    // context window: feed growing amounts of Japanese text until the model refuses
    let base = sentences.map(\.text).joined(separator: "。")
    for reps in [1, 4, 8, 16, 32] {
        let text = String(repeating: base + "。", count: reps)
        let tokens = (try? await model.tokenCount(for: text)) ?? -1
        let t0 = nowMs()
        do {
            let r = try await LanguageModelSession(instructions: instructions).respond(to: "Summarise in one English sentence what this Japanese text is about: \(text)")
            report.contextTest.append("chars \(text.count) tokens \(tokens): ok in \(Int(nowMs() - t0)) ms -> \(r.content.prefix(120))")
        } catch { report.contextTest.append("chars \(text.count) tokens \(tokens): ERROR \(error)".prefix(400).description) }
    }
    report.peakFootprintMB = peakFootprintMB()
    writeJSON(report, to: outPath)
    for c in report.contextTest { print(c) }
}
