import Foundation

public enum Phase: String, Codable, Sendable { case bidding, robbing, doubling, playing, finished }
public enum GameError: String, LocalizedError { case wrongPhase = "现在还不能出牌", ownership = "请选择自己手中的牌", invalid = "这几张牌不能组成有效牌型", tooSmall = "需要出同样牌型且更大的牌", cannotPass = "由您先出牌，不能不出"
    public var errorDescription: String? { rawValue }
}
public struct Game: Codable, Sendable {
    public var phase: Phase = .bidding
    public var hands: [[Card]] = [[],[],[]]
    public var bottom: [Card] = []
    public var turn: Int = 0
    public var landlord: Int?
    public var lastMove: Move?
    public var lastPlayer: Int?
    public var passes = 0
    public var winner: Int?
    public var multiplier = 1
    public var message = "请选择叫地主或不叫"
    public var scores = [0,0,0]
    // Optional fields keep existing saved games decodable.
    public var humanBalance: Int?
    public var lastRoundDelta: Int?
    public var receivedRefill: Bool?
    public var computerLevel: ComputerLevel?
    public var playedCards: [Card]? = []
    public var roundActions: [String]? = ["", "", ""]
    public var balance: Int { humanBalance ?? 10_000 }
    public var doubled = [false,false,false]
    public var revealed = [false,false,false]
    public var history: [String] = []
    private var declined = [false,false,false]
    private var callCount = 0
    private var caller: Int?
    private var robQueue: [Int] = []
    private var anyRob = false
    private var doubleCount = 0
    private var revealFactor = 1
    public init() { shuffleDeal() }
    public init(seed: UInt64) {
        var rng = SeededGenerator(state: seed)
        shuffleDeal(using: &rng)
    }
    public mutating func deal() {
        let savedScores = scores, savedBalance = balance, savedLevel = computerLevel
        self = Game(); scores = savedScores; humanBalance = savedBalance; computerLevel = savedLevel
    }
    public mutating func deal(seed: UInt64) {
        let savedScores = scores, savedBalance = balance, savedLevel = computerLevel
        self = Game(seed: seed); scores = savedScores; humanBalance = savedBalance; computerLevel = savedLevel
    }
    private mutating func shuffleDeal() {
        var rng = SystemRandomNumberGenerator()
        shuffleDeal(using: &rng)
    }
    private mutating func shuffleDeal<R: RandomNumberGenerator>(using rng: inout R) {
        let deck = Card.deck.shuffled(using: &rng)
        hands = (0..<3).map { seat in Self.sorted(Array(deck[(seat*17)..<(seat*17+17)])) }
        bottom = Array(deck.suffix(3)); turn = Int.random(in: 0..<3, using: &rng)
        playedCards = []
        roundActions = ["", "", ""]
    }
    private static func sorted(_ cards: [Card]) -> [Card] { cards.sorted { $0.rank == $1.rank ? $0.id < $1.id : $0.rank > $1.rank } }
    private var seatName: String { turn == 0 ? "您" : (turn == 1 ? "小周" : "小兰") }
    private mutating func record(_ text: String) { message=text; history.append(text); if history.count > 100 { history.removeFirst(history.count-100) } }
    public mutating func bid(_ yes: Bool) {
        guard phase == .bidding else { return }
        record(seatName + (yes ? "：叫地主" : "：不叫"))
        if yes {
            caller=turn; landlord=turn; phase = .robbing
            robQueue=[(turn+1)%3,(turn+2)%3].filter { !declined[$0] }
            nextRob()
        } else {
            declined[turn]=true; callCount += 1
            if callCount == 3 {
                if let forced=firstRevealer { landlord=forced; finishRob(); return }
                let oldScores=scores, savedBalance=balance, savedLevel=computerLevel
                self=Game(); scores=oldScores; humanBalance=savedBalance; computerLevel=savedLevel; record("大家都不叫，重新发牌")
            } else { turn=(turn+1)%3 }
        }
    }
    private var firstRevealer: Int?
    private mutating func nextRob() {
        if robQueue.isEmpty { finishRob() } else { turn=robQueue.removeFirst() }
    }
    public mutating func rob(_ yes: Bool) {
        guard phase == .robbing else { return }
        record(seatName + (yes ? "：抢地主" : "：不抢"))
        if yes { landlord=turn; multiplier *= 2; anyRob=true }
        if robQueue.isEmpty, anyRob, let caller, turn != caller { robQueue=[caller] }
        nextRob()
    }
    private mutating func finishRob() {
        guard let landlord else { return }
        hands[landlord]=Self.sorted(hands[landlord]+bottom)
        roundActions = ["", "", ""]
        phase = .doubling; turn=landlord; doubleCount=0; record((landlord == 0 ? "您" : (landlord == 1 ? "小周" : "小兰"))+"成为地主，可以选择加倍")
    }
    public mutating func double(_ yes: Bool) {
        guard phase == .doubling else { return }
        doubled[turn]=yes; record(seatName + (yes ? "：加倍" : "：不加倍")); doubleCount += 1
        if doubleCount == 3 { roundActions = ["", "", ""]; phase = .playing; turn=landlord!; record("地主先出牌") } else { turn=(turn+1)%3 }
    }
    public mutating func reveal() {
        guard !revealed[turn], phase == .bidding || phase == .doubling else { return }
        revealed[turn]=true
        if firstRevealer == nil { firstRevealer=turn }
        let factor = phase == .bidding ? 3 : 2
        if factor > revealFactor { multiplier=multiplier/revealFactor*factor; revealFactor=factor }
        record(seatName+"：明牌")
    }
    public mutating func play(_ cards: [Card]) throws {
        guard phase == .playing else { throw GameError.wrongPhase }
        guard !cards.isEmpty,Set(cards.map(\.id)).count == cards.count,cards.allSatisfy({hands[turn].contains($0)}) else { throw GameError.ownership }
        guard let move=Rules.classify(cards) else { throw GameError.invalid }
        guard Rules.beats(move,lastMove) else { throw GameError.tooSmall }
        let wasLeading = lastMove == nil
        hands[turn].removeAll { cards.contains($0) }; lastMove=move;lastPlayer=turn;passes=0
        if playedCards != nil {
            playedCards!.append(contentsOf: cards)
        }
        var actions = wasLeading ? ["", "", ""] : (roundActions?.count == 3 ? roundActions! : ["", "", ""])
        actions[turn] = move.name
        roundActions = actions
        if move.kind == "bomb" || move.kind == "rocket" { multiplier *= 2 }
        record(seatName+"："+move.name)
        if hands[turn].isEmpty { winner=turn;phase = .finished;settle();return }
        turn=(turn+1)%3
    }
    public mutating func pass() throws {
        guard phase == .playing else { throw GameError.wrongPhase }
        guard lastMove != nil else { throw GameError.cannotPass }
        var actions = roundActions?.count == 3 ? roundActions! : ["", "", ""]
        actions[turn] = "不出"
        roundActions = actions
        record(seatName+"：不出");passes += 1;turn=(turn+1)%3
        if passes == 2 { lastMove=nil;lastPlayer=nil;passes=0 }
    }
    private mutating func settle() {
        guard let landlord, let winner else { return }
        let sign = winner == landlord ? 1 : -1
        let farmers = (0..<3).filter { $0 != landlord }
        // Values above the cap have the same settlement, so clamp before multiplication.
        func stake(_ seat: Int) -> Int {
            min(1_000, min(multiplier, 100) * 10 * (doubled[seat] ? 2 : 1) * (doubled[landlord] ? 2 : 1))
        }
        var amounts = farmers.map { stake($0) }
        let humanLoses = (landlord == 0 && sign < 0) || (landlord != 0 && sign > 0)
        let limit = humanLoses ? min(1_000, balance) : 1_000
        if landlord == 0 {
            let total = amounts.reduce(0,+)
            if total > limit {
                let first = amounts[0] * limit / total
                amounts = [first, limit - first]
            }
        } else if let index = farmers.firstIndex(of: 0) {
            amounts[index] = min(amounts[index], limit)
        }
        let oldHumanScore = scores[0]
        for (index, seat) in farmers.enumerated() {
            scores[seat] -= sign * amounts[index]
            scores[landlord] += sign * amounts[index]
        }
        let delta = scores[0] - oldHumanScore
        lastRoundDelta = delta
        let newBalance = balance + delta
        receivedRefill = newBalance == 0
        humanBalance = newBalance == 0 ? 10_000 : newBalance
        record(winner == landlord ? "地主胜利！再来一局吧" : "农民胜利！配合得漂亮")
    }
    /// Recorded settlement preserves capped results and is absent in legacy saves.
    public var roundDelta: Int? {
        guard phase == .finished else { return nil }
        if let lastRoundDelta { return lastRoundDelta }
        guard let landlord, let winner else { return nil }
        let sign = winner == landlord ? 1 : -1
        func amount(_ farmer: Int) -> Int { multiplier * (doubled[farmer] ? 2 : 1) * (doubled[landlord] ? 2 : 1) }
        return landlord == 0 ? (1...2).reduce(0) { $0 + sign * amount($1) } : -sign * amount(0)
    }
    /// Validates persisted state before any indexed access or state transition.
    public var isRestorable: Bool {
        guard hands.count == 3, scores.count == 3, doubled.count == 3, revealed.count == 3,
              declined.count == 3, (1...Int.max).contains(balance), (0..<3).contains(turn), bottom.count == 3,
              Set(bottom.map(\.id)).count == 3, (0...1).contains(passes), multiplier > 0,
              (0...3).contains(callCount), (0...3).contains(doubleCount), [1,2,3,4,5].contains(revealFactor),
              robQueue.allSatisfy({ (0..<3).contains($0) }), Set(robQueue).count == robQueue.count,
              (roundActions?.count ?? 3) == 3,
              [landlord,winner,lastPlayer,caller,firstRevealer].allSatisfy({ $0.map { (0..<3).contains($0) } ?? true }),
              hands.allSatisfy({ $0.count <= 20 }) else { return false }
        let cards = hands.flatMap { $0 }
        let canonical = Dictionary(uniqueKeysWithValues: Card.deck.map { ($0.id,$0) })
        let played = playedCards ?? []
        let cardIDs = Set(cards.map(\.id))
        let playedIDs = Set(played.map(\.id))
        let bottomIDs = Set(bottom.map(\.id))
        guard cardIDs.count == cards.count,
              playedIDs.count == played.count,
              cardIDs.isDisjoint(with: playedIDs),
              (cards + bottom + played + (lastMove?.cards ?? [])).allSatisfy({ canonical[$0.id] == $0 }),
              (lastMove == nil) == (lastPlayer == nil),
              lastMove.map({ Rules.classify($0.cards) == $0 }) ?? true else { return false }
        if [.bidding, .robbing].contains(phase) {
            guard played.isEmpty, lastMove == nil, lastPlayer == nil,
                  hands.allSatisfy({ $0.count == 17 }),
                  roundActions.map({ $0.allSatisfy(\.isEmpty) }) ?? true,
                  cardIDs.isDisjoint(with: bottomIDs), cards.count + bottom.count == 54 else { return false }
        }
        if phase == .doubling {
            guard roundActions.map({ $0.allSatisfy(\.isEmpty) }) ?? true else { return false }
        }
        if [.doubling, .playing, .finished].contains(phase) {
            guard landlord != nil else { return false }
            if playedCards != nil {
                guard cards.count + played.count == 54,
                      lastMove.map({ Set($0.cards.map(\.id)).isSubset(of: playedIDs) }) ?? true else { return false }
            }
        }
        if phase == .playing {
            if lastMove == nil && playedCards != nil && played.isEmpty {
                guard roundActions.map({ $0.allSatisfy(\.isEmpty) }) ?? true else { return false }
            }
            if let lastPlayer {
                guard roundActions?[lastPlayer] != "不出" else { return false }
            }
        }
        if phase == .finished {
            return winner.map { w in (0..<3).filter { hands[$0].isEmpty } == [w] } ?? false
        }
        guard hands.allSatisfy({ !$0.isEmpty }) else { return false }
        return winner == nil
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
