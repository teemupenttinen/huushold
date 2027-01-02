import Foundation

/// Something said on the watch. The iPhone knows it by its ID, so one that arrives twice is done once.
struct WatchSaid: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var text: String
    var at = Date()
    /// Asked again after it failed.
    var again = false
}

/// What came of it on the iPhone.
struct WatchReply: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        /// The AI is still on it. Another reply follows.
        case working
        /// Changes were made, listed in `lines`, or they were undone.
        case done, undone
        /// Nothing changed: an answer, or a question back.
        case answer
        /// It waits on the iPhone's Home: no AI is connected, or it isn't allowed yet, or can't be used while the iPhone is locked.
        case review, consent, locked
        case failed
        /// There's no household on the iPhone.
        case setup
    }
    var id: UUID
    var state: State
    var lines: [String] = []
    var text = ""
}

/// The messages between the watch and the iPhone.
enum WatchTalk: Codable, Equatable, Sendable {
    case said(WatchSaid)
    case undo(UUID)
    case reply(WatchReply)

    private static let key = "talk"

    var message: [String: Any] { (try? JSONEncoder().encode(self)).map { [Self.key: $0] } ?? [:] }

    init?(_ message: [String: Any]) {
        guard let data = message[Self.key] as? Data, let talk = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = talk
    }
}
