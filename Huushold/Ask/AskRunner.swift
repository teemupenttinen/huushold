import Foundation
import UIKit

/// Runs one request through OpenAI, or Claude at home, with tools and records it in the chat:
/// the question, then the reply with the list of changes and Undo. Used by
/// Ask Huushold, by Quick capture and for what is said while holding the middle button.
@MainActor
enum AskRunner {
    enum Outcome {
        /// The reply line in the chat.
        case answered(UUID)
        /// Nothing changed and there was no reply. The question was taken back out of the chat.
        case failed(String?)
    }

    static func run(
        _ text: String, images: [Data] = [], intake: ChatGPTClient.Intake = .chat, list: UUID? = nil,
        task: UUID? = nil, topic: UUID? = nil, store: NestStore, route: OpenAIRoute, progress: @escaping ([String]) -> Void
    ) async -> Outcome {
        let thread = ChatThread(list: list, task: task, topic: topic)
        guard thread.isAvailable(in: store.board) else { return .failed(nil) }
        let session = store.chatDrafts
        let run = AgentRun(store: store)
        let notes = run.context(question: text, attachedList: list, attachedTask: task, topic: topic)
        var shown = text.trimmed
        if intake == .capture { shown = String(localized: "Quick capture: ") + shown }
        if !images.isEmpty {
            shown += (shown.isEmpty ? "" : "\n") + (images.count == 1 ? String(localized: "📷 1 photo") : String(localized: "📷 \(images.count) photos"))
        }
        let question = ChatLine(author: store.me, text: shown, listID: list, taskID: task, topic: topic)
        store.board.messages.append(question)
        var reply: String?
        var suggestion: Suggestion?
        var failure: Error?
        var route = route
        do {
            route = try await route.settled()
        } catch let unreachable as HomeFailure {
            // The computer at home doesn't answer and nobody stands in: this iPhone does what it can.
            guard intake == .chat, images.isEmpty else {
                store.board.messages[id: question.id] = nil
                return .failed(unreachable.localizedDescription)
            }
            return await answerHere(question, session: session, store: store)
        } catch {
            store.board.messages[id: question.id] = nil
            return .failed(nil)
        }
        do {
            let request = text.trimmed.isEmpty ? "Handle what the photos ask for." : text.trimmed
            let result = try await ChatGPTClient.act(
                request, images: images, intake: intake, run: run, context: notes, route: route
            ) { _ in progress(run.lines + (run.searching.map { [String(localized: "Searching the web: \($0)")] } ?? [])) }
            reply = run.linked(result.text)
            suggestion = result.suggestion
            if reply?.isEmpty == true { reply = String(localized: "Done.") }
        } catch {
            failure = error
        }
        guard session === store.chatDrafts else { return .failed(nil) }
        let log = run.log()
        if log == nil && reply == nil {
            store.board.messages[id: question.id] = nil
            return .failed(Task.isCancelled ? nil : failure?.localizedDescription)
        }
        var answer = reply ?? (Task.isCancelled ? String(localized: "Stopped.") : String(localized: "I couldn’t finish."))
        if reply == nil, !Task.isCancelled, let failure { answer += " " + failure.localizedDescription }
        let line = ChatLine(
            author: "Huushold", text: answer, assistant: true, via: route.via, suggestion: suggestion, actions: log,
            listID: list, taskID: task, topic: topic, replyTo: question.id)
        store.board.messages.append(line)
        return .answered(line.id)
    }

    private static func answerHere(_ question: ChatLine, session: ChatDrafts, store: NestStore) async -> Outcome {
        var board = store.board
        board.messages[id: question.id] = nil
        let scope = AskScope(board: board, context: ChatContext(list: question.listID, task: question.taskID, topic: question.topic))
        let answer = await LocalAssistant.respond(question.text, scope: scope)
        guard session === store.chatDrafts, store.board.messages[id: question.id] != nil else { return .failed(nil) }
        if Task.isCancelled {
            store.board.messages[id: question.id] = nil
            return .failed(nil)
        }
        let line = ChatLine(
            author: "Huushold", text: answer.text, assistant: true, via: answer.via, suggestion: answer.suggestion,
            listID: question.listID, taskID: question.taskID, topic: question.topic, replyTo: question.id)
        store.board.messages.append(line)
        return .answered(line.id)
    }

    /// Photos go to OpenAI as JPEG at most 1600 points on the long side: sharp
    /// enough to read a letter, small enough to send quickly.
    nonisolated static func prepare(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1600 / max(longest, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.7)
    }
}
