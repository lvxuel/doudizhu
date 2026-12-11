import XCTest
import DoudizhuCore
@testable import DoudizhuApp

final class SettingsAndSessionTests: XCTestCase {
    @MainActor
    func testComputerLevelPersistsAndAppliesImmediatelyMidGame() {
        let name = "DoudizhuSettingsTests.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        let session = TableSession(defaults: defaults)
        XCTAssertEqual(session.computerLevel, .expert)
        XCTAssertEqual(session.game.activeComputerLevel, .expert)

        session.computerLevel = .relaxed
        XCTAssertEqual(session.game.computerLevel, .relaxed)
        XCTAssertEqual(defaults.string(forKey: "computerLevel"), "relaxed")

        let reloaded = TableSession(defaults: defaults)
        XCTAssertEqual(reloaded.computerLevel, .relaxed)
        XCTAssertEqual(reloaded.game.computerLevel, .relaxed)
    }

    @MainActor
    func testCorruptedPrimarySaveRecoversBackupAndRejectsInvalidSave() {
        let name = "DoudizhuRecoveryTests.\(UUID())", key = "doudizhu.game.v1"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        let session = TableSession(defaults: defaults)
        session.game = Game(seed: 42)
        session.save()
        let firstSave = session.game

        session.game = Game(seed: 43)
        session.save()
        let secondData = defaults.data(forKey: key)

        // Corrupt in-memory state must not overwrite valid saved data.
        session.game.hands[0] = []
        session.save()
        XCTAssertEqual(defaults.data(forKey: key), secondData)

        defaults.set(Data("corrupt".utf8), forKey: key)
        let recovered = TableSession(defaults: defaults)
        XCTAssertEqual(recovered.game.hands, firstSave.hands)
        XCTAssertTrue(recovered.game.isRestorable)
        XCTAssertFalse(recovered.error.isEmpty)

        defaults.set(Data("corrupt".utf8), forKey: key)
        defaults.set(Data("also-corrupt".utf8), forKey: "doudizhu.game.v1.backup")
        let fallback = TableSession(defaults: defaults)
        XCTAssertTrue(fallback.game.isRestorable)
        XCTAssertFalse(fallback.error.isEmpty)
    }

    @MainActor
    func testSavedComputerLevelIsPreservedWhenDefaultsHasNoOverride() {
        let name = "DoudizhuSavedLevelTests.\(UUID())", key = "doudizhu.game.v1"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        var game = Game(seed: 51)
        game.computerLevel = .standard
        defaults.set(try! JSONEncoder().encode(game), forKey: key)

        let session = TableSession(defaults: defaults)
        XCTAssertEqual(session.computerLevel, .standard)
        XCTAssertEqual(session.game.computerLevel, .standard)
    }

    @MainActor
    func testHintAdvisesPassFirstWhenExpertRecommendsPassThenCyclesLegalMoves() {
        let name = "DoudizhuHintTests.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        func cards(_ ranks: [Int]) -> [Card] {
            var used: [Int: Int] = [:]
            return ranks.map { rank in
                let suit = used[rank, default: 0]
                used[rank] = suit + 1
                return Card.deck.first { $0.rank == rank && ($0.rank >= 16 || $0.suit == suit) }!
            }
        }

        let session = TableSession(defaults: defaults)
        session.dealing = false
        session.game = Game(seed: 10)
        session.game.phase = .playing
        session.game.landlord = 2
        session.game.turn = 0
        session.game.lastPlayer = 2
        session.game.hands = [
            cards([4, 4, 4, 4, 3, 6, 8, 10, 12, 13]),
            cards([4, 5, 6, 7, 8, 10, 11, 12, 14, 15]),
            cards([3, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15, 16])
        ]
        session.game.lastMove = Rules.classify(cards([14]))

        session.hint()
        XCTAssertTrue(session.selected.isEmpty)
        XCTAssertTrue(session.tip.contains("不出"))

        session.hint()
        XCTAssertFalse(session.selected.isEmpty)
        XCTAssertTrue(session.tip.isEmpty)
    }

    @MainActor
    func testUndoRestoresHumanPlayAndClearsOnRestart() throws {
        let name = "DoudizhuUndoTests.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        func cards(_ ranks: [Int]) -> [Card] {
            var used: [Int: Int] = [:]
            return ranks.map { rank in
                let suit = used[rank, default: 0]
                used[rank] = suit + 1
                return Card.deck.first { $0.rank == rank && ($0.rank >= 16 || $0.suit == suit) }!
            }
        }

        let session = TableSession(defaults: defaults)
        session.dealing = false
        session.game = Game(seed: 60)
        session.game.phase = .playing
        session.game.landlord = 0
        session.game.turn = 0
        session.game.hands = [
            cards([15, 4, 3]),
            cards([5, 6, 7]),
            cards([8, 9, 10])
        ]
        let originalHands = session.game.hands
        let originalCounts = session.game.remainingCardCounts(for: 0)
        XCTAssertFalse(session.canUndo)

        // Human leads 3.
        session.toggle(session.game.hands[0][2])
        session.play()
        XCTAssertTrue(session.canUndo)
        XCTAssertEqual(session.game.turn, 1)
        XCTAssertEqual(session.game.hands[0].count, 2)
        XCTAssertEqual(session.game.playedCards?.count, 1)

        // AI plays a card and another passes, changing playedCards, roundActions, and lastMove.
        try session.game.play([session.game.hands[1][0]])
        try session.game.pass()
        XCTAssertEqual(session.game.playedCards?.count, 2)
        XCTAssertEqual(session.game.roundActions?[2], "不出")

        session.undo()
        XCTAssertFalse(session.canUndo)
        XCTAssertEqual(session.game.turn, 0)
        XCTAssertEqual(session.game.hands, originalHands)
        XCTAssertEqual(session.game.playedCards?.count, 0)
        XCTAssertEqual(session.game.roundActions, ["", "", ""])
        XCTAssertNil(session.game.lastMove)
        XCTAssertEqual(session.game.remainingCardCounts(for: 0), originalCounts)
        XCTAssertTrue(session.tip.contains("出牌前"))

        // Pass + undo yields pass-specific tip.
        session.game.lastMove = Rules.classify(cards([3]))
        session.game.lastPlayer = 2
        session.pass()
        XCTAssertTrue(session.canUndo)
        session.undo()
        XCTAssertTrue(session.tip.contains("不出"))

        // Restart clears undo history.
        session.game.lastMove = nil
        session.game.lastPlayer = nil
        session.toggle(session.game.hands[0][2])
        session.play()
        XCTAssertTrue(session.canUndo)
        session.restart()
        XCTAssertFalse(session.canUndo)
    }

    @MainActor
    func testShowTrackerModalAndUndoCapAtTwenty() {
        let name = "DoudizhuUndoCapTests.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        let session = TableSession(defaults: defaults)
        session.dealing = false
        session.showTracker = true
        session.modalChanged()

        var g = Game(seed: 61)
        g.turn = 0
        g.bid(true)
        while g.phase == .robbing { g.rob(false) }
        while g.phase == .doubling { g.double(false) }
        session.game = g

        for _ in 0..<22 {
            session.game.turn = 0
            session.game.lastMove = nil
            session.game.lastPlayer = nil
            let card = session.game.hands[0].last!
            session.toggle(card)
            session.play()
            if session.game.phase == .finished { break }
        }
        XCTAssertLessThanOrEqual(session.undoStack.count, 20)
    }
}
