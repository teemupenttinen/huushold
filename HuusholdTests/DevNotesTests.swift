import UIKit
import XCTest

@testable import Huushold

@MainActor
final class DevNotesTests: XCTestCase {
    private func fresh() -> (DevNotes, URL, UserDefaults) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "devnotes-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "devnotes-\(UUID().uuidString)")!
        return (DevNotes(folder: folder, defaults: defaults, arguments: []), folder, defaults)
    }

    func testNotesAreKeptWithScreenshotsAndReadAsOneReport() throws {
        let (notes, folder, defaults) = fresh()
        XCTAssertFalse(notes.enabled)
        notes.enabled = true
        XCTAssertNil(notes.add(kind: .bug, text: "  \n ", screen: "Today", image: nil), "Empty notes are not saved")

        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 20)).image { _ in }
        let date = Date(timeIntervalSince1970: 1_766_000_000)
        notes.add(kind: .bug, text: "Undo overlaps the chevron\nOnly on small phones", screen: "Today › Ask Huushold", image: image, date: date)
        notes.add(kind: .idea, text: "Show due dates in the briefing", screen: "Today › What should we do?", image: nil, date: date)

        let reopened = DevNotes(folder: folder, defaults: defaults, arguments: [])
        XCTAssertTrue(reopened.enabled, "The switch is remembered")
        XCTAssertEqual(reopened.notes.count, 2)
        XCTAssertNotNil(reopened.image(reopened.notes[0]))
        XCTAssertNil(reopened.image(reopened.notes[1]))

        let report = reopened.report(environment: "App 0.1.0 (1)")
        XCTAssertTrue(report.hasPrefix("Huushold feedback notes: 2\nApp 0.1.0 (1)\n\n1. Bug · "), report)
        XCTAssertTrue(report.contains("· screenshot note-1.jpg\n   Where: Today › Ask Huushold\n   Undo overlaps the chevron\n   Only on small phones"), report)
        XCTAssertTrue(report.contains("2. Idea · "), report)
        XCTAssertFalse(report.contains("note-2.jpg"))
        XCTAssertEqual(reopened.shareFiles().map(\.lastPathComponent), ["note-1.jpg"])

        let first = reopened.notes[0]
        reopened.delete(first.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.imageURL(first).path))
        XCTAssertEqual(reopened.notes.map(\.kind), [.idea])
        reopened.clear()
        XCTAssertTrue(DevNotes(folder: folder, defaults: defaults, arguments: []).notes.isEmpty)
    }

    func testUITestsStartWithoutNotesUnlessAsked() {
        let defaults = UserDefaults(suiteName: "devnotes-\(UUID().uuidString)")!
        defaults.set(true, forKey: "dev.notes")
        XCTAssertFalse(DevNotes(defaults: defaults, arguments: ["-uitest"]).enabled)
        XCTAssertTrue(DevNotes(defaults: defaults, arguments: ["-uitest", "-devNotes"]).enabled)
    }

    func testWhereAmINamesTheScreenAndOpenSheets() throws {
        let store = NestStore(ephemeral: true)
        let task = try XCTUnwrap(store.board.tasks.first)
        store.tab = .lists
        store.path = [.task(task.id)]
        store.chat = ChatContext(task: task.id)
        XCTAssertEqual(store.whereAmI, "Notes › Task “\(task.title)” › Ask Huushold about task “\(task.title)”")
        store.chat = nil
        store.showAsk()
        XCTAssertEqual(store.whereAmI, "Ask", "the page in the tab bar, away from the task")
    }
}
