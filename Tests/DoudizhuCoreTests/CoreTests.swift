import XCTest
@testable import DoudizhuCore

final class CoreTests: XCTestCase {
    func testRecordedSoundPathsExist() {
        let workspaceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let gamingRoot = workspaceRoot.appendingPathComponent("CardTableKit/Sources/CardTableKit/Resources/gaming")
        let phrases = ["3","10","J","Q","K","A","2","小王","大王","对J","对Q","对K","对A","三个J","三个A","叫地主","不叫","抢地主","不抢","加倍","不加倍","明牌","不出","要不起","王炸","炸弹","顺子","连对","飞机","飞机带单","飞机带对","三带一","三带一对","四带二","四带两对","只剩一张","只剩两张"]
        for gender in ["male","female"] {
            for phrase in phrases {
                let path = SoundCatalog.voicePath(phrase:phrase,gender:gender)
                XCTAssertNotNil(path)
                XCTAssertTrue(FileManager.default.fileExists(atPath:gamingRoot.appendingPathComponent(path!).path))
            }
        }
        XCTAssertNil(SoundCatalog.voicePath(phrase:"未收录的提示",gender:"female"))
        XCTAssertEqual(SoundCatalog.effectPath(phrase:"这局差一点，再来一局！"), "effects/lose.mp3")
    }

    func testLocalCardSpeech() {
        XCTAssertEqual(CardSpeech.text("A"), "诶斯")
        XCTAssertEqual(CardSpeech.text("对Q"), "对皮蛋")
        XCTAssertEqual(CardSpeech.text("三个K"), "三个老凯")
        XCTAssertEqual(CardSpeech.text("对J"), "对勾")
        XCTAssertEqual(CardSpeech.text("王炸，三带一，10"), "王炸，三带一，10")
    }

    func cards(_ ranks: [Int]) -> [Card] {
        var used: [Int:Int]=[:]
        return ranks.map { rank in let suit=used[rank,default:0];used[rank]=suit+1;return Card.deck.first{$0.rank == rank && ($0.rank >= 16 || $0.suit == suit)}! }
    }
    func testFarmerBlocksWhenLandlordIsNext() throws {
        var game=Game(); game.turn=0; game.bid(true)
        while game.phase == .robbing { game.rob(false) }
        while game.phase == .doubling { game.double(false) }
        game.hands[0]=cards([6]); game.hands[1]=cards([3,4,5]); game.hands[2]=cards([8,9]); game.turn=1
        try game.play([game.hands[1][0]])
        XCTAssertNotNil(game.suggestedMove())
    }
    func testFarmerDoesNotOvertakeTeammateWhenLandlordCannotFinish() {
        var game = Game()
        game.phase = .playing; game.landlord = 2; game.turn = 1; game.lastPlayer = 0
        game.hands = [cards([6, 7]), cards([8, 8, 9]), cards([10])]
        game.lastMove = Rules.classify(cards([5, 5]))
        XCTAssertNil(game.suggestedMove())
    }
    func testFarmerStopsLandlordAboutToFinish() {
        var game = Game()
        game.phase = .playing; game.landlord = 1; game.turn = 0; game.lastPlayer = 2
        game.hands = [cards([7, 14, 15]), cards([9]), cards([3, 4])]
        game.lastMove = Rules.classify(cards([5]))
        XCTAssertEqual(game.suggestedMove()?.strength, 15)
    }
    func testLeadProtectsAgainstNextOpponentWithOneCard() {
        var game = Game()
        game.phase = .playing; game.landlord = 1; game.turn = 0
        game.hands = [cards([3, 4, 8, 8]), cards([9]), cards([5, 6])]
        XCTAssertEqual(game.suggestedMove()?.kind, "pair")
        game.hands[0] = cards([3, 8, 14])
        XCTAssertEqual(game.suggestedMove()?.strength, 14)
    }
    func testFarmerLeadsLowSingleToTeammateWithOneCard() {
        var game = Game()
        game.phase = .playing; game.landlord = 2; game.turn = 0
        game.hands = [cards([4, 7, 9, 9]), cards([8]), cards([5, 6])]
        XCTAssertEqual(game.suggestedMove()?.kind, "single")
        XCTAssertEqual(game.suggestedMove()?.strength, 4)
    }
    func testRoundDeltaWithPersonalDoubles() throws {
        var game=Game(); game.turn=0; game.bid(true)
        while game.phase == .robbing { game.rob(false) }
        game.double(true); game.double(true); game.double(false)
        game.hands[0]=cards([3]); try game.play(game.hands[0])
        XCTAssertEqual(game.roundDelta, 60)
        XCTAssertEqual(game.scores, [60,-40,-20])
    }
    func testBalanceCapRefillAndPersistence() throws {
        var g=Game(); g.turn=0; g.bid(true)
        while g.phase == .robbing { g.rob(false) }
        while g.phase == .doubling { g.double(false) }
        g.humanBalance=35; g.multiplier=200; g.hands[0]=cards([6]); g.hands[1]=cards([3]); g.turn=1
        try g.play(g.hands[1])
        XCTAssertEqual(g.roundDelta, -35); XCTAssertEqual(g.balance, 10_000)
        XCTAssertEqual(g.receivedRefill, true); XCTAssertEqual(g.scores.reduce(0,+), 0)
        let restored=try JSONDecoder().decode(Game.self,from:JSONEncoder().encode(g))
        XCTAssertEqual(restored.balance, 10_000); XCTAssertEqual(restored.roundDelta, -35)
        g.deal(); XCTAssertEqual(g.balance, 10_000); XCTAssertNil(g.roundDelta)
        var h=Game(); h.turn=0; h.bid(true)
        while h.phase == .robbing { h.rob(false) }
        while h.phase == .doubling { h.double(false) }
        h.multiplier=200; h.hands[0]=cards([3]); try h.play(h.hands[0])
        XCTAssertEqual(h.roundDelta, 1_000); XCTAssertEqual(h.balance, 11_000)
        XCTAssertEqual(h.scores.reduce(0,+), 0)
    }
    func testLegacySaveAndAllDeclineKeepBalance() throws {
        var g=Game(); g.humanBalance=1234; g.turn=0
        g.bid(false); g.bid(false); g.bid(false)
        XCTAssertEqual(g.balance, 1234)
        var raw=try JSONSerialization.jsonObject(with:JSONEncoder().encode(g)) as! [String:Any]
        raw.removeValue(forKey:"humanBalance"); raw.removeValue(forKey:"lastRoundDelta"); raw.removeValue(forKey:"receivedRefill")
        let old=try JSONDecoder().decode(Game.self,from:JSONSerialization.data(withJSONObject:raw))
        XCTAssertEqual(old.balance, 10_000); XCTAssertTrue(old.isRestorable)
    }
    func testCorruptInternalStateIsRejected() throws {
        let data = try JSONEncoder().encode(Game())
        var json = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        json["declined"] = []
        let broken = try JSONDecoder().decode(Game.self,from:JSONSerialization.data(withJSONObject:json))
        XCTAssertFalse(broken.isRestorable)
        XCTAssertTrue(Game().isRestorable)
    }
    func testPatternsAndComparisons() {
        let cases: [([Int],String)] = [([16,17],"rocket"),([7,7,7,7],"bomb"),([3],"single"),([4,4],"pair"),([5,5,5],"triple"),([3,3,3,6],"tripleSingle"),([4,4,4,9,9],"triplePair"),([4,5,6,7,8],"straight"),([3,3,4,4,5,5],"pairs"),([3,3,3,4,4,4],"triples"),([3,3,3,4,4,4,5,5],"planeSingles"),([3,3,3,4,4,4,5,5,6,6],"planePairs"),([5,5,5,5,3,3],"fourSingles"),([4,4,4,4,5,5,7,7],"fourPairs")]
        for (ranks,kind) in cases { XCTAssertEqual(Rules.classify(cards(ranks))?.kind,kind,"\(ranks)") }
        XCTAssertNil(Rules.classify(cards([11,12,13,14,15])))
        XCTAssertEqual(Rules.classify(cards([3,3,3,4,4,4,16,17]))?.kind,"planeSingles")
        XCTAssertEqual(Rules.classify(cards([4,4,4,4,16,17]))?.kind,"fourSingles")
        XCTAssertFalse(Rules.beats(Rules.classify(cards([4,5,6,7,8,9]))!,Rules.classify(cards([3,4,5,6,7]))!))
        XCTAssertTrue(Rules.beats(Rules.classify(cards([3,3,3,3]))!,Rules.classify(cards([15]))!))
        XCTAssertFalse(Rules.beats(Rules.classify(cards([3,3,3,3]))!,Rules.classify(cards([16,17]))!))
    }
    func testLegalMoveGeneratorOwnershipAndCoverage() {
        let hand=cards([3,3,3,4,4,4,5,5,6,6,7,8,9,10,11,12,13,14,16,17])
        let moves=Rules.legalMoves(hand:hand,previous:nil)
        XCTAssertTrue(Set(moves.map(\.kind)).isSuperset(of:["planeSingles","planePairs","straight","triples","tripleSingle","triplePair","rocket"]))
        for move in moves { XCTAssertNotNil(Rules.classify(move.cards));XCTAssertTrue(move.cards.allSatisfy{hand.contains($0)}) }
    }
    func testRobbingAndTrickReset() throws {
        var g=Game();g.turn=0;g.bid(true)
        XCTAssertEqual(g.turn,1);g.rob(true);XCTAssertEqual(g.turn,2);g.rob(false);XCTAssertEqual(g.turn,0);g.rob(true)
        XCTAssertEqual(g.phase,.doubling);XCTAssertEqual(g.landlord,0);XCTAssertEqual(g.multiplier,4)
        XCTAssertEqual(g.hands[0].count,20)
        for _ in 0..<3 { g.double(false) }
        XCTAssertThrowsError(try g.pass())
        try g.play([g.hands[0].last!]);try g.pass();try g.pass()
        XCTAssertNil(g.lastMove);XCTAssertEqual(g.turn,0)
        XCTAssertThrowsError(try g.play([g.hands[1][0]]))
    }
    func testDecliningCallerCannotRobAndNoRobKeepsCaller() {
        var g=Game();g.turn=0;g.bid(false);g.bid(true)
        XCTAssertEqual(g.turn,2)
        g.rob(false)
        XCTAssertEqual(g.landlord,1);XCTAssertEqual(g.phase,.doubling)
        XCTAssertEqual(g.multiplier,1)
        var h=Game();h.turn=0;h.bid(false);h.bid(true);h.rob(true)
        XCTAssertEqual(h.turn,1)
        h.rob(false)
        XCTAssertEqual(h.landlord,2);XCTAssertEqual(h.phase,.doubling)
        XCTAssertEqual(h.multiplier,2)
    }
    func testRevealUsesMaximumFactorAndAllDeclineFallback() {
        var g=Game();g.turn=0;g.reveal()
        XCTAssertEqual(g.multiplier,3)
        g.bid(false);g.bid(false);g.bid(false)
        XCTAssertEqual(g.phase,.doubling);XCTAssertEqual(g.landlord,0)
        g.reveal()
        XCTAssertEqual(g.multiplier,3)
        g.double(false);g.reveal()
        XCTAssertEqual(g.multiplier,3)
    }
    func testRedealAndPersistence() throws {
        var g=Game();g.turn=0;g.bid(false);g.bid(false);g.bid(false)
        XCTAssertEqual(g.phase,.bidding)
        XCTAssertEqual(g.hands.map(\.count),[17,17,17])
        g.bid(true)
        while g.phase == .robbing { g.rob(false) }
        while g.phase == .doubling { g.double(false) }
        try g.play([g.hands[g.turn].last!])
        let restored=try JSONDecoder().decode(Game.self,from:JSONEncoder().encode(g))
        XCTAssertEqual(restored.lastMove,g.lastMove)
        XCTAssertEqual(restored.hands,g.hands)
        XCTAssertEqual(restored.turn,g.turn)
        g.scores=[2,-1,-1];g.deal()
        XCTAssertEqual(g.phase,.bidding);XCTAssertNil(g.lastMove)
        XCTAssertEqual(g.scores,[2,-1,-1])
    }
    func testComputerUsesOnlyPublicOpponentInformation() {
        var g=Game();g.turn=0;g.bid(true)
        while g.phase == .robbing { g.rob(false) }
        while g.phase == .doubling { g.double(false) }
        let suggestion=g.suggestedMove()
        g.hands[1]=g.hands[1].map{Card(id:$0.id,rank:3,suit:$0.suit)}
        g.hands[2]=g.hands[2].map{Card(id:$0.id,rank:17,suit:$0.suit)}
        XCTAssertEqual(g.suggestedMove(),suggestion)
    }
    func testFullGamesConserveCardsAndSettleZeroSum() throws {
        for _ in 0..<100 {
            var g=Game();g.bid(true)
            while g.phase == .robbing { g.rob(false) }
            while g.phase == .doubling { g.double(false) }
            var played=Set<Int>(),steps=0
            while g.phase == .playing && steps < 300 {
                if let move=g.suggestedMove() {
                    for c in move.cards { XCTAssertTrue(played.insert(c.id).inserted) }
                    try g.play(move.cards)
                } else { try g.pass() }
                let remaining=g.hands.flatMap{$0}.map(\.id)
                XCTAssertEqual(remaining.count+played.count,54)
                XCTAssertEqual(Set(remaining).count,remaining.count)
                steps += 1
            }
            XCTAssertEqual(g.phase,.finished)
            XCTAssertEqual(g.scores.reduce(0,+),0)
            XCTAssertNotNil(g.winner)
        }
    }
}
