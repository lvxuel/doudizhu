import XCTest
@testable import DoudizhuCore

final class ComputerStrategyTests: XCTestCase {
    private func cards(_ ranks: [Int]) -> [Card] {
        var used: [Int: Int] = [:]
        return ranks.map { rank in
            let suit = used[rank, default: 0]
            used[rank] = suit + 1
            return Card.deck.first { $0.rank == rank && ($0.rank >= 16 || $0.suit == suit) }!
        }
    }

    private func allCards(of ranks: [Int]) -> [Card] {
        var used: [Int: Int] = [:]
        return ranks.map { rank in
            let suit = used[rank, default: 0]
            used[rank] = suit + 1
            return Card.deck.first { $0.rank == rank && ($0.rank >= 16 || $0.suit == suit) }!
        }
    }

    func testExpertDoesNotBreakStraightToFollowSingleEarly() {
        var game = Game(seed: 1)
        game.phase = .playing
        game.landlord = 2
        game.turn = 0
        game.lastPlayer = 2
        game.hands = [
            cards([3, 4, 5, 6, 7, 9, 10, 11, 12, 13]),
            cards([4, 5, 6, 7, 8, 10, 11, 12, 14, 15]),
            cards([3, 8, 9, 10, 11, 12, 13, 14, 14, 15, 15, 16])
        ]
        game.lastMove = Rules.classify(cards([3]))
        XCTAssertNotNil(game.suggestedMove(level: .standard))
        XCTAssertNil(game.suggestedMove(level: .expert))
    }

    func testExpertVoluntarilyPassesInsteadOfWastingBombEarly() {
        var game = Game(seed: 2)
        game.phase = .playing
        game.landlord = 1
        game.turn = 0
        game.lastPlayer = 1
        game.hands = [
            cards([4, 4, 4, 4, 3, 6, 8, 10, 12, 13]),
            cards([3, 5, 5, 6, 6, 7, 8, 9, 10, 12, 13, 15]),
            cards([3, 6, 7, 8, 9, 10, 12, 13, 14, 15])
        ]
        game.lastMove = Rules.classify(cards([14]))
        XCTAssertNotNil(game.suggestedMove(level: .standard))
        XCTAssertNil(game.suggestedMove(level: .expert))
    }

    func testExpertPlaysTwoTurnGuaranteedWinBossFirst() {
        var game = Game(seed: 3)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([3, 16, 17]),
            cards([4, 5, 6, 7]),
            cards([8, 9, 10])
        ]
        let move = game.suggestedMove(level: .expert)
        XCTAssertEqual(move?.kind, "rocket")
    }

    func testExpertUsesCardCountingForBossDetection() {
        var game = Game(seed: 4)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([4, 14]),
            cards([5, 6, 7]),
            cards([8, 9, 10])
        ]
        // With 2s and jokers still unseen, lead the low single and keep the Ace.
        game.playedCards = []
        XCTAssertEqual(game.suggestedMove(level: .expert)?.strength, 4)

        // Once all 2s and both jokers have been played (and opponents hold <=3 cards), Ace is guaranteed boss.
        game.playedCards = allCards(of: [15, 15, 15, 15, 16, 17])
        XCTAssertEqual(game.suggestedMove(level: .expert)?.strength, 14)
    }

    func testExpertAttachesTrashSingleInsteadOfBreakingPair() {
        var game = Game(seed: 5)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([3, 5, 5, 5, 8, 8, 14]),
            cards([4, 6, 7, 9, 10, 11]),
            cards([4, 6, 7, 9, 10, 12])
        ]
        let move = game.suggestedMove(level: .expert)
        XCTAssertEqual(move?.kind, "tripleSingle")
        XCTAssertTrue(move?.cards.contains(where: { $0.rank == 3 }) ?? false)
    }

    func testExpertBiddingRecognizesSmoothLowTurnHand() {
        var game = Game(seed: 6)
        game.turn = 0
        // 34567 + 8910JQ + KKK + AA + 22: 5 turns, very strong landlord hand.
        game.hands[0] = cards([3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 13, 13, 14, 14, 15, 15])
        XCTAssertTrue(game.wantsBid(level: .expert))
    }

    func testLevelSurvivesSaveAndRestartAndDefaultsForLegacySaves() throws {
        var g = Game(seed: 7)
        XCTAssertNil(g.computerLevel)
        XCTAssertEqual(g.activeComputerLevel, .expert)
        g.computerLevel = .relaxed
        let decoded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(g))
        XCTAssertEqual(decoded.computerLevel, .relaxed)
        g.deal(seed: 8)
        XCTAssertEqual(g.computerLevel, .relaxed)

        var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(g)) as! [String: Any]
        raw.removeValue(forKey: "computerLevel")
        raw.removeValue(forKey: "playedCards")
        let legacy = try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: raw))
        XCTAssertNil(legacy.computerLevel)
        XCTAssertEqual(legacy.activeComputerLevel, .expert)
        XCTAssertTrue(legacy.isRestorable)
    }

    func testEveryLevelIgnoresHiddenInformation() {
        for level in ComputerLevel.allCases {
            var g = Game(seed: 9)
            g.turn = 0
            let bid = g.wantsBid(level: level)
            var bidCopy = g
            bidCopy.hands[1] = bidCopy.hands[1].map { Card(id: $0.id, rank: 3, suit: $0.suit) }
            bidCopy.hands[2] = bidCopy.hands[2].map { Card(id: $0.id, rank: 17, suit: $0.suit) }
            XCTAssertEqual(bidCopy.wantsBid(level: level), bid, "\(level)")

            g.bid(true)
            let robSeat = g.turn
            let rob = g.wantsRob(level: level)
            var robCopy = g
            for other in 0..<3 where other != robSeat {
                robCopy.hands[other] = robCopy.hands[other].map { Card(id: $0.id, rank: other == 0 ? 3 : 17, suit: $0.suit) }
            }
            XCTAssertEqual(robCopy.wantsRob(level: level), rob, "\(level)")

            while g.phase == .robbing { g.rob(false) }
            let dblSeat = g.turn
            let dbl = g.wantsDouble(level: level)
            var dblCopy = g
            for other in 0..<3 where other != dblSeat {
                dblCopy.hands[other] = dblCopy.hands[other].map { Card(id: $0.id, rank: other == 1 ? 4 : 16, suit: $0.suit) }
            }
            XCTAssertEqual(dblCopy.wantsDouble(level: level), dbl, "\(level)")

            while g.phase == .doubling { g.double(false) }
            let playSeat = g.turn
            let move = g.suggestedMove(level: level)
            for other in 0..<3 where other != playSeat {
                g.hands[other] = g.hands[other].map { Card(id: $0.id, rank: other == 1 ? 3 : 17, suit: $0.suit) }
            }
            XCTAssertEqual(g.suggestedMove(level: level), move, "\(level)")
        }
    }

    func testExpertDoesNotBreakBombIntoFourSinglesOnLead() {
        var game = Game(seed: 21)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([3, 5, 7, 7, 7, 7, 9, 14, 15]),
            cards([4, 6, 8, 10, 11, 12]),
            cards([4, 6, 8, 10, 11, 13])
        ]
        let move = game.suggestedMove(level: .expert)
        XCTAssertNotEqual(move?.kind, "fourSingles")
        XCTAssertNotEqual(move?.kind, "bomb")
    }

    func testExpertUsesBombInsteadOfWeakSingleAgainstOneCardOpponent() {
        var game = Game(seed: 22)
        game.phase = .playing
        game.landlord = 1
        game.turn = 0
        game.lastPlayer = 1
        game.hands = [
            cards([7, 7, 7, 7, 8, 9, 9]),
            cards([15]),
            cards([3, 4, 5, 6])
        ]
        game.lastMove = Rules.classify(cards([5]))
        let move = game.suggestedMove(level: .expert)
        XCTAssertEqual(move?.kind, "bomb")
    }

    func testExpertDoesNotMistakePlanePlusMixedSingleAndPairForOneTurn() {
        var game = Game(seed: 23)
        game.phase = .playing
        game.landlord = 1
        game.turn = 0
        game.lastPlayer = 1
        // 333444 + 5 + 66 (2 turns) + 9999 bomb; bombing Ace leaves 9 cards (2 turns, NOT 1 turn).
        game.hands = [
            cards([3, 3, 3, 4, 4, 4, 5, 6, 6, 9, 9, 9, 9]),
            cards([7, 8, 10, 11, 12, 13, 14, 15, 15, 16]),
            cards([7, 8, 10, 11, 12, 13, 14, 15])
        ]
        game.lastMove = Rules.classify(cards([14]))
        XCTAssertNil(game.suggestedMove(level: .expert))
    }

    func testExpertBombDominanceRespectsHigherUnseenBombs() {
        var game = Game(seed: 24)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        // Bomb 3333 + pair 55 + single 10, while 4+ cards remain in opponent hands and higher bombs are unseen.
        game.hands = [
            cards([3, 3, 3, 3, 5, 5, 10]),
            cards([4, 6, 7, 8, 9, 11]),
            cards([4, 6, 7, 8, 9, 12])
        ]
        // Should shed normal moves first instead of throwing the smallest bomb 3333 or breaking it into 4+2.
        let move = game.suggestedMove(level: .expert)
        XCTAssertNotEqual(move?.kind, "bomb")
        XCTAssertNotEqual(move?.kind, "fourSingles")
    }

    func testIsRestorableRejectsEmptyHandMidGameAndInconsistentPlayedCards() throws {
        var game = Game(seed: 25)
        game.turn = 0
        game.bid(true)
        while game.phase == .robbing { game.rob(false) }
        while game.phase == .doubling { game.double(false) }
        XCTAssertTrue(game.isRestorable)

        var emptyMidGame = game
        emptyMidGame.hands[1] = []
        XCTAssertFalse(emptyMidGame.isRestorable)

        var badPlayed = game
        badPlayed.playedCards = [game.hands[0][0]]
        XCTAssertFalse(badPlayed.isRestorable)

        var biddingWithMove = Game(seed: 26)
        biddingWithMove.lastMove = Rules.classify(cards([3]))
        XCTAssertFalse(biddingWithMove.isRestorable)

        var doubleEmpty = game
        doubleEmpty.phase = .finished
        doubleEmpty.winner = 0
        doubleEmpty.hands[0] = []
        doubleEmpty.hands[1] = []
        XCTAssertFalse(doubleEmpty.isRestorable)
    }

    func testExpertDecomposesKingAcePlane() {
        var game = Game(seed: 27)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        // KKK AAA + 3, 4 + 5: minimum turns is 2 (KKKAAA+34, 5), should not split KKK and AAA separately.
        game.hands = [
            cards([13, 13, 13, 14, 14, 14, 3, 4, 5]),
            cards([6, 7, 8, 9, 10, 11]),
            cards([6, 7, 8, 9, 10, 12])
        ]
        let move = game.suggestedMove(level: .expert)
        XCTAssertEqual(move?.kind, "planeSingles")
        XCTAssertEqual(move?.strength, 14)
    }

    func testExpertTakesGuaranteedTwoTurnWinOverTeammatePass() {
        var game = Game(seed: 28)
        game.phase = .playing
        game.landlord = 2
        game.turn = 0
        game.lastPlayer = 1
        // Teammate led single(3), turn 0 (next = teammate) holds 大王 + 22 (both dominant: 100% 2-turn win).
        game.hands = [
            cards([17, 15, 15]),
            cards([6, 7, 8, 9]),
            cards([5, 10, 11])
        ]
        game.lastMove = Rules.classify(cards([3]))
        XCTAssertEqual(game.suggestedMove(level: .expert)?.strength, 17)
    }

    func testExpertDoesNotSplitRocketAgainstOneCardOpponent() {
        var game = Game(seed: 29)
        game.phase = .playing
        game.landlord = 1
        game.turn = 0
        game.lastPlayer = 2
        game.hands = [
            cards([16, 17, 4, 4, 5, 5]),
            cards([3]),
            cards([6, 7, 8])
        ]
        game.lastMove = Rules.classify(cards([3]))
        XCTAssertEqual(game.suggestedMove(level: .expert)?.kind, "rocket")
    }

    func testExpertPrunesToKeepIntactStraightOverPairWings() {
        var game = Game(seed: 30)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        // Options > 45 with plane 333444 + pair 55 + straight 78910JQK: should play 333444+55 and leave 7..K intact!
        game.hands = [
            cards([3, 3, 3, 4, 4, 4, 5, 5, 7, 8, 9, 10, 11, 12, 13]),
            cards([6, 8, 9, 11, 14, 15]),
            cards([6, 10, 11, 14, 15, 16])
        ]
        XCTAssertGreaterThan(Rules.legalMoves(hand: game.hands[0], previous: nil).count, 45)
        let move = game.suggestedMove(level: .expert)
        XCTAssertEqual(move?.kind, "planeSingles")
        let ranks = Set(move?.cards.map(\.rank) ?? [])
        XCTAssertEqual(ranks, Set([3, 4, 5]))
    }

    func testRoundActionsPreservePassUntilNewTrickStarts() throws {
        var game = Game(seed: 31)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([3, 4, 5]),
            cards([6, 7]),
            cards([8, 9])
        ]
        try game.play(cards([3]))
        XCTAssertEqual(game.roundActions, ["3", "", ""])
        try game.pass()
        XCTAssertEqual(game.roundActions, ["3", "不出", ""])
        try game.pass()
        // Trick reset to seat 0 free lead; both opponent passes stay visible until seat 0 leads again.
        XCTAssertNil(game.lastMove)
        XCTAssertEqual(game.turn, 0)
        XCTAssertEqual(game.roundActions, ["3", "不出", "不出"])
        try game.play(cards([4]))
        XCTAssertEqual(game.roundActions, ["4", "", ""])
    }

    func testRemainingCardCountsExcludesOwnHandAndPlayedCardsOnly() throws {
        var game = Game(seed: 32)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([15, 15, 17]),
            cards([3, 4, 5]),
            cards([6, 7, 8])
        ]
        let playedTwo = Card.deck.last { $0.rank == 15 }!
        let playedSmallJoker = Card.deck.first { $0.rank == 16 }!
        game.playedCards = [playedSmallJoker, playedTwo]
        let counts = game.remainingCardCounts(for: 0)
        XCTAssertEqual(counts[17], 0)
        XCTAssertEqual(counts[16], 0)
        XCTAssertEqual(counts[15], 1)
        XCTAssertEqual(counts[14], 4)

        // Mutating hidden opponent hands must not alter remainingCardCounts(for: 0).
        game.hands[1] = cards([14, 14, 14])
        game.hands[2] = cards([14, 13, 13])
        XCTAssertEqual(game.remainingCardCounts(for: 0), counts)

        // Revealed opponent hands are still outside seat 0's hand, so remainingCardCounts keeps counting them.
        game.revealed[1] = true
        XCTAssertEqual(game.remainingCardCounts(for: 0), counts)
        XCTAssertEqual(game.remainingCardCounts(for: 99), Array(repeating: 0, count: 18))
    }

    func testLegacyMidGameSaveRemainsRestorableAfterSubsequentPlays() throws {
        var game = Game(seed: 33)
        game.turn = 0
        game.bid(true)
        while game.phase == .robbing { game.rob(false) }
        while game.phase == .doubling { game.double(false) }
        try game.play([game.hands[0].last!])
        // Simulate a legacy save decoded without `playedCards`.
        var raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as! [String: Any]
        raw.removeValue(forKey: "playedCards")
        raw.removeValue(forKey: "roundActions")
        var legacy = try JSONDecoder().decode(Game.self, from: JSONSerialization.data(withJSONObject: raw))
        XCTAssertNil(legacy.playedCards)
        XCTAssertTrue(legacy.isRestorable)

        try legacy.play([legacy.hands[legacy.turn].last!])
        XCTAssertNil(legacy.playedCards)
        XCTAssertTrue(legacy.isRestorable)
    }

    func testRoundActionsValidationAndFollowerTrickReset() throws {
        var game = Game(seed: 34)
        game.phase = .playing
        game.landlord = 0
        game.turn = 0
        game.hands = [
            cards([3, 10]),
            cards([4, 5]),
            cards([6, 7])
        ]
        try game.play(cards([3]))
        try game.pass() // seat 1 passes
        try game.play(cards([6])) // seat 2 wins with 6
        try game.pass() // seat 0 passes
        try game.pass() // seat 1 passes -> seat 2 leads freely
        XCTAssertNil(game.lastMove)
        XCTAssertEqual(game.turn, 2)
        XCTAssertEqual(game.roundActions, ["不出", "不出", "6"])

        var fullGame = Game(seed: 35)
        fullGame.turn = 0
        fullGame.bid(true)
        while fullGame.phase == .robbing { fullGame.rob(false) }
        fullGame.roundActions = ["不出", "", ""]
        XCTAssertFalse(fullGame.isRestorable)
        while fullGame.phase == .doubling { fullGame.double(false) }
        try fullGame.play([fullGame.hands[0].last!])
        fullGame.roundActions![0] = "不出"
        XCTAssertFalse(fullGame.isRestorable)
    }

    func testEveryLevelPlaysCompleteValidRounds() throws {
        for level in ComputerLevel.allCases {
            var game = Game(seed: 17)
            game.computerLevel = level
            for round in 0..<6 {
                try Self.play(&game, hero: level, opponents: level)
                XCTAssertEqual(game.phase, .finished, "\(level) round \(round)")
                XCTAssertTrue(game.isRestorable, "\(level) round \(round)")
                XCTAssertEqual(game.scores.reduce(0, +), 0, "\(level) round \(round)")
                let remaining = game.hands.flatMap(\.self).map(\.id)
                let played = (game.playedCards ?? []).map(\.id)
                XCTAssertEqual(remaining.count + played.count, 54)
                XCTAssertEqual(Set(remaining + played).count, 54)
                game.deal(seed: UInt64(100 + round))
            }
        }
    }

    /// Same deals for every hero level against standard opponents; expert must outperform standard and relaxed.
    func testStrengthOrderingAgainstStandardOpponents() throws {
        let rounds = Int(ProcessInfo.processInfo.environment["DOUDIZHU_BENCH_ROUNDS"] ?? "") ?? 150
        let results = try ComputerLevel.allCases.map { level in
            (level: level, stats: try Self.benchmark(hero: level, opponents: .standard, rounds: rounds))
        }
        for result in results {
            print("hero=\(result.level.rawValue) rounds=\(rounds) " + result.stats.description)
        }
        let score = Dictionary(uniqueKeysWithValues: results.map { ($0.level, $0.stats.heroScore) })
        XCTAssertGreaterThan(score[.expert]!, score[.relaxed]!)
        XCTAssertGreaterThan(score[.expert]!, score[.standard]!)
    }

    /// Fixed-role head-to-head on identical deals: eliminates bidding-frequency bias.
    func testExpertOutperformsStandardInFixedRoles() throws {
        let rounds = Int(ProcessInfo.processInfo.environment["DOUDIZHU_BENCH_ROUNDS"] ?? "") ?? 120
        var expertLandlordScore = 0, standardLandlordScore = 0
        var expertFarmerScore = 0, standardFarmerScore = 0
        var expertLandlordWins = 0, standardLandlordWins = 0
        var expertFarmerWins = 0, standardFarmerWins = 0
        for seed in 1...rounds {
            // Hero as Landlord (seat 0) vs two Standard farmers
            var gE = Self.fixedGame(seed: UInt64(seed) &* 7919, landlord: 0)
            try Self.play(&gE, hero: .expert, opponents: .standard)
            expertLandlordScore += gE.roundDelta ?? 0
            if gE.winner == 0 { expertLandlordWins += 1 }

            var gS = Self.fixedGame(seed: UInt64(seed) &* 7919, landlord: 0)
            try Self.play(&gS, hero: .standard, opponents: .standard)
            standardLandlordScore += gS.roundDelta ?? 0
            if gS.winner == 0 { standardLandlordWins += 1 }

            // Hero as Farmer (seat 0) + Standard farmer vs Standard landlord (seat 1)
            var fE = Self.fixedGame(seed: UInt64(seed) &* 7919, landlord: 1)
            try Self.play(&fE, hero: .expert, opponents: .standard)
            expertFarmerScore += fE.roundDelta ?? 0
            if fE.winner != 1 { expertFarmerWins += 1 }

            var fS = Self.fixedGame(seed: UInt64(seed) &* 7919, landlord: 1)
            try Self.play(&fS, hero: .standard, opponents: .standard)
            standardFarmerScore += fS.roundDelta ?? 0
            if fS.winner != 1 { standardFarmerWins += 1 }
        }
        print("fixedLandlord(\(rounds)): expert=\(expertLandlordScore)(\(expertLandlordWins)W) standard=\(standardLandlordScore)(\(standardLandlordWins)W)")
        print("fixedFarmer(\(rounds)): expert=\(expertFarmerScore)(\(expertFarmerWins)W) standard=\(standardFarmerScore)(\(standardFarmerWins)W)")
        XCTAssertGreaterThan(expertLandlordScore, standardLandlordScore)
        XCTAssertGreaterThan(expertFarmerScore, standardFarmerScore)
    }

    private static func fixedGame(seed: UInt64, landlord: Int) -> Game {
        var g = Game(seed: seed)
        g.turn = landlord
        g.bid(true)
        while g.phase == .robbing { g.rob(false) }
        while g.phase == .doubling { g.double(false) }
        return g
    }

    // MARK: - Harness

    private struct Stats: CustomStringConvertible {
        var heroScore = 0, heroWins = 0, rounds = 0
        var landlordGames = 0, landlordWins = 0, farmerGames = 0, farmerWins = 0
        var decisions = 0, seconds = 0.0
        var description: String {
            let r = Double(max(rounds, 1))
            let lw = Double(landlordWins) * 100 / Double(max(landlordGames, 1))
            let fw = Double(farmerWins) * 100 / Double(max(farmerGames, 1))
            return String(format: "score/round=%.2f win=%.1f%% (L:%d/%.0f%% F:%d/%.0f%%) avgDecision=%.3fms",
                          Double(heroScore) / r, Double(heroWins) * 100 / r,
                          landlordGames, lw, farmerGames, fw,
                          seconds * 1000 / Double(max(decisions, 1)))
        }
    }

    private static func benchmark(hero: ComputerLevel, opponents: ComputerLevel, rounds: Int) throws -> Stats {
        var stats = Stats()
        for seed in 1...rounds {
            var game = Game(seed: UInt64(seed) &* 7919)
            try play(&game, hero: hero, opponents: opponents, stats: &stats)
            guard game.phase == .finished, let winner = game.winner, let landlord = game.landlord else { continue }
            stats.rounds += 1
            stats.heroScore += game.roundDelta ?? 0
            let heroWon = (landlord == 0 && winner == 0) || (landlord != 0 && winner != 0)
            if heroWon { stats.heroWins += 1 }
            if landlord == 0 {
                stats.landlordGames += 1
                if heroWon { stats.landlordWins += 1 }
            } else {
                stats.farmerGames += 1
                if heroWon { stats.farmerWins += 1 }
            }
        }
        return stats
    }

    private static func play(_ game: inout Game, hero: ComputerLevel, opponents: ComputerLevel) throws {
        var ignored = Stats()
        try play(&game, hero: hero, opponents: opponents, stats: &ignored)
    }

    private static func play(_ game: inout Game, hero: ComputerLevel, opponents: ComputerLevel, stats: inout Stats) throws {
        var steps = 0
        var redeals = 0
        while game.phase != .finished && steps < 400 {
            let level = game.turn == 0 ? hero : opponents
            switch game.phase {
            case .bidding:
                game.bid(game.wantsBid(level: level))
                if game.message == "大家都不叫，重新发牌" {
                    redeals += 1
                    if redeals > 5 { game.bid(true) }
                }
            case .robbing:
                game.rob(game.wantsRob(level: level))
            case .doubling:
                game.double(game.wantsDouble(level: level))
            case .playing:
                let start = Date()
                let move = game.suggestedMove(level: level)
                if game.turn == 0 {
                    stats.seconds += Date().timeIntervalSince(start)
                    stats.decisions += 1
                }
                if let move { try game.play(move.cards) }
                else { try game.pass() }
            case .finished:
                break
            }
            steps += 1
        }
    }
}
