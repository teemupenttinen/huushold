import XCTest

@testable import Huushold

final class APIKeyTests: XCTestCase {
    func testOnlyTextModelsAreOffered() {
        let listed = [
            "gpt-5.4-mini", "gpt-5.4-mini-2026-03-17", "gpt-5.4-nano", "gpt-5.4", "o4-mini", "gpt-4o-audio-preview",
            "gpt-4o-realtime-preview", "gpt-4o-mini-tts", "gpt-4o-transcribe", "whisper-1", "dall-e-3", "gpt-image-1",
            "text-embedding-3-small", "omni-moderation-latest", "gpt-3.5-turbo", "gpt-4o-search-preview", "sora-2",
            "babbage-002", "gpt-5.4-mini",
        ]
        let models = OpenAIKey.chatModels(listed)
        XCTAssertEqual(Set(models), ["gpt-5.4-mini", "gpt-5.4-mini-2026-03-17", "gpt-5.4-nano", "gpt-5.4", "o4-mini"])
        XCTAssertEqual(models.count, 5, "duplicates are listed once")
        XCTAssertEqual(models.last, "gpt-5.4-mini-2026-03-17", "dated snapshots come after the aliases")
    }

    @MainActor func testOnlyTheSuggestedModelIsAskedForLowEffort() throws {
        func effort(_ model: String) throws -> String? {
            let data = try ChatGPTClient.requestBody(question: "Hi", context: "", model: model)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return (body["reasoning"] as? [String: String])?["effort"]
        }
        XCTAssertEqual(OpenAIKey.suggestedModel, "gpt-6.1-terra")
        XCTAssertEqual(try effort("gpt-6.1-terra"), "low")
        XCTAssertNil(try effort("gpt-5.4-mini"), "its own default is no reasoning")
        XCTAssertNil(try effort("gpt-4o"), "models without reasoning refuse the option")
    }

    func testKeyFailuresPointToTheKey() {
        XCTAssertTrue(KeyFailure(.unauthorised).localizedDescription.contains("API key"))
        XCTAssertTrue(KeyFailure(.noModel).localizedDescription.contains("model"))
        XCTAssertTrue(KeyFailure(.limit).localizedDescription.contains("OpenAI credit"))
        XCTAssertFalse(KeyFailure(.offline).localizedDescription.contains("ChatGPT"))
    }

    @MainActor func testRepliesNameTheModelTheyUsed() {
        let reply = ChatGPTClient.parse("Hi", via: ChatGPTClient.keyVia("gpt-5.4-mini"))
        XCTAssertEqual(reply.via, "Via your OpenAI key · gpt-5.4-mini")
        XCTAssertEqual(ChatGPTClient.parse("Hi").via, "Via your ChatGPT plan")
    }
}
