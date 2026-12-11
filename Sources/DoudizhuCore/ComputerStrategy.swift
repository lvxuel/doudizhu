import Foundation

/// Computer playing strength. Every level sees only public information plus its own hand.
public enum ComputerLevel: String, Codable, CaseIterable, Sendable {
    /// Plays casually with light repeatable slack; rarely passes or coordinates tightly.
    case relaxed
    /// The original lightweight heuristic: card count, singleton penalty, and basic 1-card blocking.
    case standard
    /// Hand-structure decomposition (min turns), card counting, bomb/control discipline, and role coordination.
    case expert

    public static let defaultLevel: ComputerLevel = .expert

    public var label: String {
        switch self {
        case .relaxed: return "轻松"
        case .standard: return "标准"
        case .expert: return "高手"
        }
    }

    public var summary: String {
        switch self {
        case .relaxed: return "电脑出牌更随和，较少拦牌和配合，适合轻松玩。"
        case .standard: return "原来的电脑水平：按牌型和单张简单出牌，会基础拦牌。"
        case .expert: return "电脑会规划整手牌型与手数、记已出的牌，并配合队友拦住地主。"
        }
    }
}

extension Game {
    public var activeComputerLevel: ComputerLevel { computerLevel ?? .defaultLevel }

    public func wantsBid(level: ComputerLevel = .expert) -> Bool {
        switch level {
        case .relaxed: return relaxedBid()
        case .standard: return standardBid()
        case .expert: return expertBid(isRob: false)
        }
    }

    public func wantsRob(level: ComputerLevel = .expert) -> Bool {
        switch level {
        case .relaxed: return relaxedBid()
        case .standard: return standardBid()
        case .expert: return expertBid(isRob: true)
        }
    }

    public func wantsDouble(level: ComputerLevel = .expert) -> Bool {
        switch level {
        case .relaxed: return relaxedDouble()
        case .standard: return standardDouble()
        case .expert: return expertDouble()
        }
    }

    /// Counts of each rank (indices 3...17) remaining outside `seat`'s hand (deck minus `hands[seat]` minus `playedCards`).
    /// Does not subtract revealed opponent hands so the player's card tracker accurately shows cards still held outside.
    public func remainingCardCounts(for seat: Int = 0) -> [Int] {
        guard (0..<3).contains(seat) else { return Array(repeating: 0, count: 18) }
        var counts = Array(repeating: 0, count: 18)
        for r in 3...15 { counts[r] = 4 }
        counts[16] = 1
        counts[17] = 1
        var seenIDs = Set<Int>()
        for card in hands[seat] {
            if seenIDs.insert(card.id).inserted { counts[card.rank] = max(0, counts[card.rank] - 1) }
        }
        for card in playedCards ?? [] {
            if seenIDs.insert(card.id).inserted { counts[card.rank] = max(0, counts[card.rank] - 1) }
        }
        return counts
    }

    /// Suggested move for `turn`. Uses only `hands[turn]` and public table state.
    /// Defaults to `.expert` so player hints always reflect the strongest play.
    public func suggestedMove(level: ComputerLevel = .expert) -> Move? {
        guard phase == .playing, (0..<3).contains(turn), !hands[turn].isEmpty else { return nil }
        switch level {
        case .relaxed: return relaxedMove()
        case .standard: return standardMove()
        case .expert: return expertMove()
        }
    }
}

// MARK: - Public-Information Helpers

private extension Game {
    /// Counts of each rank (indices 3...17) not seen by `turn`.
    /// Uses only `hands[turn]`, `playedCards`, and any revealed opponent hands.
    func unseenRankCounts(for seat: Int) -> [Int] {
        var counts = Array(repeating: 0, count: 18)
        for r in 3...15 { counts[r] = 4 }
        counts[16] = 1
        counts[17] = 1
        var seenIDs = Set<Int>()
        for card in hands[seat] {
            if seenIDs.insert(card.id).inserted { counts[card.rank] = max(0, counts[card.rank] - 1) }
        }
        for card in playedCards ?? [] {
            if seenIDs.insert(card.id).inserted { counts[card.rank] = max(0, counts[card.rank] - 1) }
        }
        for other in 0..<3 where other != seat && revealed[other] {
            for card in hands[other] {
                if seenIDs.insert(card.id).inserted { counts[card.rank] = max(0, counts[card.rank] - 1) }
            }
        }
        return counts
    }

    func rankCounts(_ cards: [Card]) -> [Int] {
        var counts = Array(repeating: 0, count: 18)
        for card in cards { counts[card.rank] += 1 }
        return counts
    }

    func removing(_ cards: [Card], from hand: [Card]) -> [Card] {
        let ids = Set(cards.map(\.id))
        return hand.filter { !ids.contains($0.id) }
    }

    /// Repeatable FNV-1a noise from own hand and public state only.
    func deterministicNoise(for seat: Int, salt: Int) -> Double {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: Int) {
            h = (h ^ UInt64(bitPattern: Int64(value))) &* 0x0000_0100_0000_01B3
        }
        mix(seat)
        mix(salt)
        mix(phase.hashValue)
        mix(landlord ?? -1)
        mix(passes)
        mix(lastPlayer ?? -1)
        for c in hands[seat] { mix(c.id) }
        for c in playedCards ?? [] { mix(c.id) }
        for c in lastMove?.cards ?? [] { mix(c.id) }
        for s in 0..<3 { mix(hands[s].count) }
        h ^= h >> 30
        h &*= 0xBF58_476D_1CE4_E5B9
        h ^= h >> 27
        h &*= 0x94D0_49BB_1331_11EB
        h ^= h >> 31
        return Double(h >> 11) / Double(UInt64(1) << 53)
    }

    var maxOpponentCards: Int {
        guard let landlord else { return 17 }
        if turn == landlord {
            return max(hands[(turn + 1) % 3].count, hands[(turn + 2) % 3].count)
        }
        return hands[landlord].count
    }

    var minOpponentCards: Int {
        guard let landlord else { return 17 }
        if turn == landlord {
            return min(hands[(turn + 1) % 3].count, hands[(turn + 2) % 3].count)
        }
        return hands[landlord].count
    }

    func isDominant(_ move: Move, unseen: [Int], maxOppCards: Int, allowBombs: Bool) -> Bool {
        if move.kind == "rocket" { return true }
        let checkHigherBombs = !allowBombs || move.kind == "bomb"
        if checkHigherBombs {
            if maxOppCards >= 2 && unseen[16] >= 1 && unseen[17] >= 1 { return false }
            if maxOppCards >= 4 {
                let minBombRank = move.kind == "bomb" ? move.strength + 1 : 3
                if minBombRank <= 15 && (minBombRank...15).contains(where: { unseen[$0] == 4 }) { return false }
            }
        }
        if move.kind == "bomb" { return true }
        if maxOppCards < move.cards.count { return true }
        switch move.kind {
        case "single":
            return move.strength >= 17 || !((move.strength + 1)...17).contains(where: { unseen[$0] >= 1 })
        case "pair":
            return move.strength >= 15 || !((move.strength + 1)...15).contains(where: { unseen[$0] >= 2 })
        case "triple", "tripleSingle", "triplePair":
            return move.strength >= 15 || !((move.strength + 1)...15).contains(where: { unseen[$0] >= 3 })
        case "fourSingles", "fourPairs":
            return move.strength >= 15 || !((move.strength + 1)...15).contains(where: { unseen[$0] == 4 })
        case "straight":
            return !hasHigherSequence(minMultiplicity: 1, length: move.length, strength: move.strength, unseen: unseen)
        case "pairs":
            return !hasHigherSequence(minMultiplicity: 2, length: move.length, strength: move.strength, unseen: unseen)
        case "triples", "planeSingles", "planePairs":
            return !hasHigherSequence(minMultiplicity: 3, length: move.length, strength: move.strength, unseen: unseen)
        default:
            return false
        }
    }

    func hasHigherSequence(minMultiplicity m: Int, length: Int, strength: Int, unseen: [Int]) -> Bool {
        let startMin = strength - length + 2
        let startMax = 14 - length + 1
        guard startMin <= startMax else { return false }
        for start in startMin...startMax {
            if (start..<(start + length)).allSatisfy({ unseen[$0] >= m }) { return true }
        }
        return false
    }
}

// MARK: - Relaxed

private extension Game {
    func relaxedBid() -> Bool {
        let score = hands[turn].reduce(0) { $0 + max(0, $1.rank - 12) }
        return score >= 14 && deterministicNoise(for: turn, salt: 11) < 0.75
    }

    func relaxedDouble() -> Bool {
        hands[turn].filter { $0.rank >= 15 }.count >= 2 && deterministicNoise(for: turn, salt: 12) < 0.45
    }

    func relaxedMove() -> Move? {
        let options = Rules.legalMoves(hand: hands[turn], previous: lastMove)
        if let win = options.first(where: { $0.cards.count == hands[turn].count }) { return win }
        guard !options.isEmpty else { return nil }
        // Occasionally pass on a teammate or against high plays so the game stays forgiving.
        if let lastPlayer, let landlord, turn != landlord, lastPlayer != landlord {
            if deterministicNoise(for: turn, salt: 13) < 0.8 { return nil }
        } else if let previous = lastMove, previous.strength >= 13, hands[turn].count > 5,
                  deterministicNoise(for: turn, salt: 14) < 0.45 {
            return nil
        }
        let nonBomb = options.filter { $0.kind != "bomb" && $0.kind != "rocket" }
        let pool = nonBomb.isEmpty ? options : nonBomb
        // Rank lightly by cards shed and pick among the top few candidates.
        let sorted = pool.sorted { a, b in
            let sa = Double(a.cards.count) * 3 - Double(a.strength) * 0.5
            let sb = Double(b.cards.count) * 3 - Double(b.strength) * 0.5
            return sa > sb
        }
        let topCount = min(sorted.count, lastMove == nil ? 4 : 3)
        let idx = min(topCount - 1, Int(deterministicNoise(for: turn, salt: 15) * Double(topCount)))
        return sorted[idx]
    }
}

// MARK: - Standard (original heuristic)

private extension Game {
    func standardBid() -> Bool {
        let groups = Dictionary(grouping: hands[turn], by: \.rank)
        return hands[turn].reduce(0) { $0 + max(0, $1.rank - 12) } + groups.values.filter { $0.count == 4 }.count * 7 >= 16
    }

    func standardDouble() -> Bool {
        hands[turn].filter { $0.rank >= 15 }.count >= 3
    }

    func standardMove() -> Move? {
        let options = Rules.legalMoves(hand: hands[turn], previous: lastMove)
        if let win = options.first(where: { $0.cards.count == hands[turn].count }) { return win }
        let groups = Dictionary(grouping: hands[turn], by: \.rank)
        let next = (turn + 1) % 3
        if let previous = lastMove, let lastPlayer, let landlord, turn != landlord, lastPlayer != landlord {
            let remaining = hands[landlord].count
            let hasJoker = hands[turn].contains { $0.rank >= 16 } || previous.cards.contains { $0.rank >= 16 }
            let rocketPossible = remaining == 2 && !hasJoker && previous.kind != "rocket"
            let matchingFinish = remaining == previous.cards.count && !(remaining == 1 && previous.strength == 17)
            if next != landlord || !(matchingFinish || rocketPossible) { return nil }
        }
        if lastMove == nil, let landlord {
            let nextIsOpponent = turn == landlord || next == landlord
            if hands[next].count == 1 && nextIsOpponent {
                let safe = options.filter { $0.kind != "single" && $0.kind != "bomb" && $0.kind != "rocket" }
                if !safe.isEmpty { return safe.max { $0.cards.count < $1.cards.count } }
                let singles = options.filter { $0.kind == "single" && groups[$0.strength]?.count != 4 }
                if let high = singles.max(by: { $0.strength < $1.strength }) { return high }
            } else if turn != landlord && next != landlord && hands[next].count == 1 {
                let singles = options.filter { $0.kind == "single" && groups[$0.strength]?.count != 4 }
                if let low = singles.min(by: { $0.strength < $1.strength }) { return low }
            }
        }
        if let previous = lastMove, previous.kind == "single", let landlord,
           next != turn, hands[next].count == 1, (turn == landlord || next == landlord) {
            let singles = options.filter { $0.kind == "single" && groups[$0.strength]?.count != 4 }
            if let high = singles.max(by: { $0.strength < $1.strength }) { return high }
        }
        func value(_ move: Move) -> Double {
            let rest = removing(move.cards, from: hands[turn])
            let remaining = Dictionary(grouping: rest, by: \.rank)
            let singletons = remaining.values.filter { $0.count == 1 }.count
            let brokenBomb = groups.filter { $0.value.count == 4 && (remaining[$0.key]?.count ?? 0) > 0 && (remaining[$0.key]?.count ?? 0) < 4 }.count
            let bombPenalty = (move.kind == "bomb" || move.kind == "rocket") ? 22.0 : 0
            let emergency = landlord.map { turn == $0 ? (0..<3).filter { $0 != turn }.contains { hands[$0].count <= 2 } : hands[$0].count <= 2 } ?? false
            return Double(move.cards.count) * 5 - Double(singletons) * 1.6 - Double(move.strength) * 0.4 - Double(brokenBomb) * 18 - (emergency ? bombPenalty * 0.15 : bombPenalty)
        }
        return options.max { value($0) < value($1) }
    }
}

// MARK: - Expert (Hand Decomposition + Card Counting + Role Tactics)

private struct HandEvaluation {
    var turns: Int
    var bombs: Int
    var weakSingles: Int
    var controlScore: Double
    var score: Double
}

private enum HandEvaluator {
    static func evaluate(counts: [Int], unseen: [Int]) -> HandEvaluation {
        var c = counts
        var nodes = 0
        return search(&c, minRank: 3, sequenceTurns: 0, planeMask: 0, seqControl: 0, unseen: unseen, nodes: &nodes)
    }

    private static func search(
        _ c: inout [Int],
        minRank: Int,
        sequenceTurns: Int,
        planeMask: UInt64,
        seqControl: Double,
        unseen: [Int],
        nodes: inout Int
    ) -> HandEvaluation {
        var best = evaluateLeaf(c, sequenceTurns: sequenceTurns, planeMask: planeMask, seqControl: seqControl, unseen: unseen)
        guard nodes < 128 else { return best }
        var r = minRank
        while r <= 13 {
            // Do not break bombs during sequence search.
            if c[r] >= 3 && c[r] < 4 && c[r + 1] >= 3 && c[r + 1] < 4 {
                var end = r + 1
                while end + 1 <= 14 && c[end + 1] >= 3 && c[end + 1] < 4 { end += 1 }
                for length in stride(from: end - r + 1, through: 2, by: -1) {
                    guard nodes < 128 else { break }
                    nodes += 1
                    for k in r..<(r + length) { c[k] -= 3 }
                    let bonus = Double(length) * 0.6 + (r + length - 1 >= 12 ? 3.5 : 1.0)
                    let nextMask = (planeMask << 4) | UInt64(length & 0xF)
                    let cand = search(&c, minRank: r, sequenceTurns: sequenceTurns + 1, planeMask: nextMask, seqControl: seqControl + bonus, unseen: unseen, nodes: &nodes)
                    if cand.score > best.score { best = cand }
                    for k in r..<(r + length) { c[k] += 3 }
                }
            }
            if c[r] >= 2 && c[r] < 4 && r <= 12 && c[r + 1] >= 2 && c[r + 1] < 4 && c[r + 2] >= 2 && c[r + 2] < 4 {
                var end = r + 2
                while end + 1 <= 14 && c[end + 1] >= 2 && c[end + 1] < 4 { end += 1 }
                for length in stride(from: end - r + 1, through: 3, by: -1) {
                    guard nodes < 128 else { break }
                    nodes += 1
                    for k in r..<(r + length) { c[k] -= 2 }
                    let bonus = Double(length) * 0.4 + (r + length - 1 >= 12 ? 2.5 : 0.6)
                    let cand = search(&c, minRank: r, sequenceTurns: sequenceTurns + 1, planeMask: planeMask, seqControl: seqControl + bonus, unseen: unseen, nodes: &nodes)
                    if cand.score > best.score { best = cand }
                    for k in r..<(r + length) { c[k] += 2 }
                }
            }
            if c[r] >= 1 && c[r] < 4 && r <= 10 {
                var end = r
                while end + 1 <= 14 && c[end + 1] >= 1 && c[end + 1] < 4 { end += 1 }
                let maxLen = end - r + 1
                if maxLen >= 5 {
                    for length in stride(from: maxLen, through: 5, by: -1) {
                        guard nodes < 128 else { break }
                        nodes += 1
                        for k in r..<(r + length) { c[k] -= 1 }
                        let bonus = Double(length) * 0.25 + (r + length - 1 >= 13 ? 1.8 : 0.3)
                        let cand = search(&c, minRank: r, sequenceTurns: sequenceTurns + 1, planeMask: planeMask, seqControl: seqControl + bonus, unseen: unseen, nodes: &nodes)
                        if cand.score > best.score { best = cand }
                        for k in r..<(r + length) { c[k] += 1 }
                    }
                }
            }
            r += 1
        }
        return best
    }

    private static func evaluateLeaf(
        _ c: [Int],
        sequenceTurns: Int,
        planeMask: UInt64,
        seqControl: Double,
        unseen: [Int]
    ) -> HandEvaluation {
        var bombs = 0
        var hasRocket = false
        var triples = 0
        var pairs = 0
        var singles = 0
        var weakSingles = 0
        var control = seqControl
        var rankPenalty = 0.0

        if c[16] == 1 && c[17] == 1 {
            hasRocket = true
            bombs += 1
            control += 28.0
        } else {
            if c[16] == 1 { singles += 1; control += 7.5 }
            if c[17] == 1 { singles += 1; control += 9.5 }
        }

        let maxUnseenSingle = (3...17).last { unseen[$0] >= 1 } ?? 0
        let maxUnseenPair = (3...15).last { unseen[$0] >= 2 } ?? 0

        for r in 3...15 {
            switch c[r] {
            case 4:
                bombs += 1
                control += 22.0 + Double(r) * 0.25
            case 3:
                triples += 1
                if r == 15 { control += 8.5 }
                else if r == 14 { control += 5.5 }
                else if r == 13 { control += 3.2 }
                else if r == 12 { control += 1.8 }
                else { rankPenalty += Double(12 - r) * 0.18 }
            case 2:
                pairs += 1
                if r >= maxUnseenPair && maxUnseenPair > 0 { control += 7.5 }
                else if r == 15 { control += 6.8 }
                else if r == 14 { control += 4.2 }
                else if r == 13 { control += 2.2 }
                else if r == 12 { control += 1.2 }
                else { rankPenalty += Double(12 - r) * 0.22 }
            case 1:
                singles += 1
                if r >= maxUnseenSingle && maxUnseenSingle > 0 {
                    control += 8.0
                } else if r == 15 {
                    control += 6.2
                } else if r == 14 {
                    control += 3.2
                } else if r == 13 {
                    control += 1.4
                } else {
                    weakSingles += 1
                    rankPenalty += Double(13 - r) * 0.28
                }
            default:
                break
            }
        }

        // Planes require uniform wings (w singles or w pairs); standalone triples take 1 single or 1 pair.
        var remSingles = singles
        var remPairs = pairs
        var absorbedSingles = 0
        var absorbedPairs = 0
        var mask = planeMask
        while mask != 0 {
            let w = Int(mask & 0xF)
            mask >>= 4
            if w > 0 {
                if remSingles >= w {
                    remSingles -= w
                    absorbedSingles += w
                } else if remPairs >= w {
                    remPairs -= w
                    absorbedPairs += w
                } else if remSingles + remPairs * 2 >= w {
                    // Use full pairs as single wings first to avoid splitting pairs into orphan singles.
                    let pairsForWings = min(remPairs, w / 2)
                    let coveredByPairs = pairsForWings * 2
                    let neededFromSingles = w - coveredByPairs
                    if remSingles >= neededFromSingles {
                        remPairs -= pairsForWings
                        remSingles -= neededFromSingles
                        absorbedSingles += w
                    } else {
                        let extraPairs = (neededFromSingles - remSingles + 1) / 2
                        remPairs -= (pairsForWings + extraPairs)
                        remSingles = extraPairs * 2 - (neededFromSingles - remSingles)
                        absorbedSingles += w
                    }
                }
            }
        }
        let sTriples = min(triples, remSingles)
        remSingles -= sTriples
        absorbedSingles += sTriples
        let pTriples = min(triples - sTriples, remPairs)
        remPairs -= pTriples
        absorbedPairs += pTriples

        let turns = sequenceTurns + (hasRocket ? 1 : 0) + (bombs - (hasRocket ? 1 : 0)) + triples + remPairs + remSingles
        let wingRelief = Double(absorbedSingles) * 1.4 + Double(absorbedPairs) * 1.1
        let score = -Double(turns) * 14.0 + control - rankPenalty + wingRelief
        return HandEvaluation(turns: turns, bombs: bombs, weakSingles: remSingles, controlScore: control, score: score)
    }
}

private extension Game {
    func handStructureScore(for seat: Int, unseen: [Int]) -> Double {
        let counts = rankCounts(hands[seat])
        let eval = HandEvaluator.evaluate(counts: counts, unseen: unseen)
        var highPoints = 0.0
        for card in hands[seat] {
            switch card.rank {
            case 17: highPoints += 5.5
            case 16: highPoints += 4.5
            case 15: highPoints += 3.4
            case 14: highPoints += 1.6
            case 13: highPoints += 0.7
            default: break
            }
        }
        return highPoints + Double(eval.bombs) * 6.5 + Double(max(0, 8 - eval.turns)) * 2.4 - Double(eval.weakSingles) * 0.9
    }

    func expertBid(isRob: Bool) -> Bool {
        let unseen = unseenRankCounts(for: turn)
        let strength = handStructureScore(for: turn, unseen: unseen)
        var threshold = isRob ? 17.5 : 15.0
        if isRob, revealed.contains(true) { threshold += 1.5 }
        return strength >= threshold
    }

    func expertDouble() -> Bool {
        let unseen = unseenRankCounts(for: turn)
        let eval = HandEvaluator.evaluate(counts: rankCounts(hands[turn]), unseen: unseen)
        let strength = handStructureScore(for: turn, unseen: unseen)
        if turn == landlord {
            return eval.turns <= 5 || strength >= 21.0
        }
        if eval.bombs >= 2 || (eval.bombs >= 1 && strength >= 16.0) { return true }
        if let landlord, doubled[(0..<3).first { $0 != turn && $0 != landlord } ?? turn] {
            return strength >= 15.5 || eval.turns <= 5
        }
        return strength >= 18.5 || (eval.turns <= 5 && hands[turn].contains { $0.rank >= 15 })
    }

    func pruneCandidates(_ options: [Move], counts: [Int]) -> [Move] {
        guard options.count > 45 else { return options }
        // Keep all non-wing moves; for wing-bearing combos keep the top 4 with lowest wing disruption.
        var straightMask = Array(repeating: false, count: 18)
        for start in 3...10 {
            var end = start
            while end <= 14 && counts[end] >= 1 {
                if end - start + 1 >= 5 {
                    for r in start...end { straightMask[r] = true }
                }
                end += 1
            }
        }
        func wingCost(_ move: Move) -> Int {
            // Approximate disruption from all cards in move; body ranks are identical within a bucket.
            var cost = 0
            for card in move.cards {
                let c = counts[card.rank]
                let multPenalty = c == 4 ? 1000 : (c == 3 ? 120 : (c == 2 ? 20 : 0))
                let seqPenalty = (c < 2 && straightMask[card.rank]) ? 35 : (straightMask[card.rank] ? 15 : 0)
                cost += card.rank + multPenalty + seqPenalty
            }
            return cost
        }
        var kept: [Move] = []
        var buckets: [String: [(Move, Int)]] = [:]
        for move in options {
            switch move.kind {
            case "tripleSingle", "triplePair", "planeSingles", "planePairs", "fourSingles", "fourPairs":
                let key = "\(move.kind)-\(move.strength)-\(move.length)"
                buckets[key, default: []].append((move, wingCost(move)))
            default:
                kept.append(move)
            }
        }
        for group in buckets.values {
            let top = group.sorted { $0.1 < $1.1 }.prefix(4).map(\.0)
            kept.append(contentsOf: top)
        }
        return kept
    }

    func expertMove() -> Move? {
        let hand = hands[turn]
        let options = Rules.legalMoves(hand: hand, previous: lastMove)
        if let win = options.first(where: { $0.cards.count == hand.count }) { return win }
        guard !options.isEmpty else { return nil }

        let counts = rankCounts(hand)
        let unseen = unseenRankCounts(for: turn)
        let next = (turn + 1) % 3
        let maxOpp = maxOpponentCards
        let minOpp = minOpponentCards

        // 1. Teammate cooperation when following another farmer.
        if let previous = lastMove, let lastPlayer, let landlord, turn != landlord, lastPlayer != landlord {
            // Allow overtaking a teammate for a 100% guaranteed 2-turn win where both moves are dominant.
            let twoTurnWin = options.first { move in
                let rest = removing(move.cards, from: hand)
                guard let restMove = Rules.classify(rest) else { return false }
                return isDominant(move, unseen: unseen, maxOppCards: maxOpp, allowBombs: false) &&
                       isDominant(restMove, unseen: unseen, maxOppCards: maxOpp, allowBombs: false)
            }
            if let twoTurnWin { return twoTurnWin }

            let remaining = hands[landlord].count
            let hasJoker = hand.contains { $0.rank >= 16 } || previous.cards.contains { $0.rank >= 16 }
            let rocketPossible = remaining == 2 && !hasJoker && previous.kind != "rocket"
            let matchingFinish = remaining == previous.cards.count && !(remaining == 1 && previous.strength == 17)
            if next != landlord || !(matchingFinish || rocketPossible) { return nil }
            // Do not waste a high card if no unseen card can beat our teammate's single.
            if remaining == 1 && previous.kind == "single" && (previous.strength >= 17 || !((previous.strength + 1)...17).contains(where: { unseen[$0] >= 1 })) {
                return nil
            }
        }

        // 2. Guaranteed 2-turn win check: if move is unbeatable and the remainder is a single valid move.
        for move in options {
            let rest = removing(move.cards, from: hand)
            if Rules.classify(rest) != nil && isDominant(move, unseen: unseen, maxOppCards: maxOpp, allowBombs: false) {
                return move
            }
        }
        if lastMove == nil {
            for move in options {
                let rest = removing(move.cards, from: hand)
                if let restMove = Rules.classify(rest),
                   isDominant(restMove, unseen: unseen, maxOppCards: maxOpp, allowBombs: true) &&
                   isDominant(move, unseen: unseen, maxOppCards: maxOpp, allowBombs: true) {
                    return move
                }
            }
        }

        // 3. Urgent 1-card opponent / 1-card teammate tactics (without splitting a bomb or rocket).
        let holdsRocket = counts[16] == 1 && counts[17] == 1
        func isCleanSingle(_ move: Move) -> Bool {
            move.kind == "single" && counts[move.strength] != 4 && !(holdsRocket && move.strength >= 16)
        }
        if lastMove == nil, let landlord {
            let nextIsOpponent = turn == landlord || next == landlord
            if hands[next].count == 1 && nextIsOpponent {
                let safe = options.filter { !["single", "bomb", "rocket", "fourSingles", "fourPairs"].contains($0.kind) }
                if !safe.isEmpty {
                    let before = HandEvaluator.evaluate(counts: counts, unseen: unseen)
                    let scored = safe.map { move -> (move: Move, score: Double) in
                        let ev = HandEvaluator.evaluate(counts: rankCounts(removing(move.cards, from: hand)), unseen: unseen)
                        return (move, ev.score - before.score + Double(move.cards.count) * 0.4)
                    }
                    if let bestSafe = scored.max(by: { $0.score < $1.score }) { return bestSafe.move }
                }
                let singles = options.filter(isCleanSingle)
                if let high = singles.max(by: { $0.strength < $1.strength }) { return high }
            } else if turn != landlord && next != landlord && hands[next].count == 1 {
                let singles = options.filter(isCleanSingle)
                if let low = singles.min(by: { $0.strength < $1.strength }) { return low }
            }
        }
        if let previous = lastMove, previous.kind == "single", let landlord,
           next != turn, hands[next].count == 1, (turn == landlord || next == landlord) {
            let singles = options.filter(isCleanSingle)
            let hasBomb = options.contains { $0.kind == "bomb" || $0.kind == "rocket" }
            if let high = singles.max(by: { $0.strength < $1.strength }),
               !hasBomb || isDominant(high, unseen: unseen, maxOppCards: 1, allowBombs: true) {
                return high
            }
        }

        // 4. Score pruned candidate moves with HandEvaluator + tactical adjustments.
        let candidates = pruneCandidates(options, counts: counts)
        let before = HandEvaluator.evaluate(counts: counts, unseen: unseen)

        func scoreMove(_ move: Move) -> Double {
            let rest = removing(move.cards, from: hand)
            let restCounts = rankCounts(rest)
            let after = HandEvaluator.evaluate(counts: restCounts, unseen: unseen)
            var score = after.score - before.score
            let isBomb = move.kind == "bomb" || move.kind == "rocket"
            let breaksBomb = isBomb || move.kind == "fourSingles" || move.kind == "fourPairs"

            // Two-turn non-bomb-dominant bonus (already checked strict dominance above).
            if Rules.classify(rest) != nil && isDominant(move, unseen: unseen, maxOppCards: maxOpp, allowBombs: true) {
                score += 65.0
            }

            if lastMove == nil {
                // Leading: favor shedding multi-card combos and low-rank turns, while saving bombs & high control.
                if !breaksBomb {
                    score += min(Double(move.cards.count), 8.0) * 0.75
                    score -= Double(move.strength) * 0.25
                    if isDominant(move, unseen: unseen, maxOppCards: maxOpp, allowBombs: true) && after.turns >= 2 {
                        score -= 4.5
                    }
                } else {
                    score -= 24.0
                }
                if let landlord {
                    // Protect against 2-card opponent.
                    let nextIsOpp = turn == landlord || next == landlord
                    let danger2 = nextIsOpp ? hands[next].count == 2 : (turn == landlord && minOpp == 2)
                    if danger2 && move.kind == "pair" && !isDominant(move, unseen: unseen, maxOppCards: maxOpp, allowBombs: true) {
                        score -= 18.0
                    }
                    // Landlord watching a 1-card downstream or upstream farmer.
                    if turn == landlord && minOpp == 1 && move.kind == "single" && move.strength < 14 {
                        score -= 22.0
                    }
                    // Farmer feeding a 2-card teammate.
                    if turn != landlord && next != landlord && hands[next].count == 2 && move.kind == "pair" && move.strength <= 12 {
                        score += 12.0
                    }
                }
                return score
            }

            // Following: compare against passing (threshold = 0).
            let threatCards = lastPlayer.map { hands[$0].count } ?? minOpp
            let isLastDefenseBeforeLandlord = landlord != nil && turn != landlord && next == landlord && lastPlayer == landlord
            var urgency: Double
            if minOpp <= 2 || threatCards <= 2 { urgency = 42.0 }
            else if threatCards <= 4 || minOpp <= 4 { urgency = 18.0 }
            else if threatCards <= 7 { urgency = 10.0 }
            else { urgency = 4.5 }
            if isLastDefenseBeforeLandlord { urgency += 5.5 }

            score += urgency

            if breaksBomb {
                if after.turns <= 1 {
                    score += 36.0
                } else if threatCards <= 4 || minOpp <= 3 {
                    score += isBomb ? 8.0 : 2.0
                } else if threatCards <= 6 {
                    score -= 12.0
                } else {
                    score -= 32.0
                }
            } else {
                // Small tie-breaker toward lower winning plays without double-counting control loss.
                score -= Double(move.strength) * 0.05
                if let landlord, (turn == landlord || next == landlord), hands[next].count == 1,
                   lastMove?.kind == "single", move.kind == "single",
                   !isDominant(move, unseen: unseen, maxOppCards: 1, allowBombs: true) {
                    // A non-dominant single risks letting the 1-card next opponent go out immediately.
                    score -= 26.0
                }
                if move.strength >= 15 && threatCards >= 8 && (lastMove?.strength ?? 0) <= 12 && after.turns >= 3 && !isLastDefenseBeforeLandlord {
                    score -= 4.5
                }
                // Downstream farmer blocking ("顶牌"): force landlord's high cards on low singles.
                if isLastDefenseBeforeLandlord,
                   lastMove?.kind == "single", (lastMove?.strength ?? 0) <= 10, hands[landlord!].count <= 12 {
                    if (10...14).contains(move.strength) && counts[move.strength] == 1 {
                        score += 5.0
                    }
                }
            }
            return score
        }

        var bestMove: Move?
        var bestScore = -Double.infinity
        for move in candidates {
            let s = scoreMove(move)
            if s > bestScore { bestScore = s; bestMove = move }
        }

        if lastMove != nil {
            // Pass if every reply hurts our hand more than the trick is worth.
            if bestScore < 0 { return nil }
        }
        return bestMove
    }
}
