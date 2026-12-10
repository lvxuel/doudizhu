import Foundation

public struct Card: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let rank: Int
    public let suit: Int
    public init(id: Int, rank: Int, suit: Int) { self.id = id; self.rank = rank; self.suit = suit }
    public var rankText: String { [11:"J",12:"Q",13:"K",14:"A",15:"2",16:"小王",17:"大王"][rank] ?? String(rank) }
    public var suitText: String { rank >= 16 ? "" : ["♠","♥","♣","♦"][suit] }
    public var isRed: Bool { rank == 17 || (rank < 16 && (suit == 1 || suit == 3)) }
    public static var deck: [Card] {
        (3...15).flatMap { rank in (0..<4).map { Card(id:(rank-3)*4+$0, rank:rank, suit:$0) } } + [Card(id:52,rank:16,suit:0), Card(id:53,rank:17,suit:1)]
    }
}

public struct Move: Codable, Equatable, Sendable {
    public let cards: [Card]
    public let name: String
    public let kind: String
    public let strength: Int
    public let length: Int
}

public enum Rules {
    public static func classify(_ cards: [Card]) -> Move? {
        guard !cards.isEmpty, Set(cards.map(\.id)).count == cards.count else { return nil }
        let groups = Dictionary(grouping:cards, by:\.rank)
        let ranks = groups.keys.sorted()
        let counts = groups.mapValues(\.count)
        let n = cards.count
        func move(_ kind: String, _ name: String, _ strength: Int, _ length: Int = 1) -> Move {
            Move(cards:cards.sorted { $0.rank == $1.rank ? $0.id < $1.id : $0.rank < $1.rank },name:name,kind:kind,strength:strength,length:length)
        }
        func continuous(_ rs: [Int]) -> Bool { rs.last! <= 14 && zip(rs,rs.dropFirst()).allSatisfy { $1 == $0 + 1 } }
        if n == 2 && ranks == [16,17] { return move("rocket","王炸",17) }
        if ranks.count == 1 {
            let r = ranks[0]
            if n == 1 { return move("single",cards[0].rankText,r) }
            if n == 2 { return move("pair","对" + cards[0].rankText,r) }
            if n == 3 { return move("triple","三个" + cards[0].rankText,r) }
            if n == 4 { return move("bomb","炸弹",r) }
        }
        if let r = ranks.first(where:{counts[$0] == 3}), ranks.count == 2 {
            if n == 4 { return move("tripleSingle","三带一",r) }
            if n == 5 { return move("triplePair","三带一对",r) }
        }
        if let r = ranks.first(where:{counts[$0] == 4}) {
            if n == 6 && !(ranks.contains(16) && ranks.contains(17)) { return move("fourSingles","四带二",r) }
            if n == 8 && ranks.count == 3 && ranks.filter({$0 != r}).allSatisfy({counts[$0] == 2}) { return move("fourPairs","四带两对",r) }
        }
        if n >= 5 && ranks.count == n && continuous(ranks) { return move("straight","顺子",ranks.last!,n) }
        if ranks.count >= 3 && counts.values.allSatisfy({$0 == 2}) && continuous(ranks) { return move("pairs","连对",ranks.last!,ranks.count) }
        if ranks.count >= 2 && counts.values.allSatisfy({$0 == 3}) && continuous(ranks) { return move("triples","飞机",ranks.last!,ranks.count) }
        for width in stride(from:5,through:2,by:-1) {
            guard n == width*4 || n == width*5 else { continue }
            for start in 3...(15-width) {
                let body = Array(start..<(start+width))
                guard body.allSatisfy({counts[$0] == 3}) else { continue }
                let wings = ranks.filter { !body.contains($0) }
                if n == width*4 && !(wings.contains(16) && wings.contains(17)) && wings.allSatisfy({counts[$0]! <= 2}) {
                    return move("planeSingles","飞机带单",body.last!,width)
                }
                if n == width*5 && wings.count == width && wings.allSatisfy({counts[$0] == 2}) { return move("planePairs","飞机带对",body.last!,width) }
            }
        }
        return nil
    }

    public static func beats(_ move: Move, _ previous: Move?) -> Bool {
        guard let previous else { return true }
        if previous.kind == "rocket" { return false }
        if move.kind == "rocket" { return true }
        if move.kind == "bomb" && previous.kind != "bomb" { return true }
        return move.kind == previous.kind && move.cards.count == previous.cards.count && move.length == previous.length && move.strength > previous.strength
    }

    public static func legalMoves(hand: [Card], previous: Move?) -> [Move] {
        let groups = Dictionary(grouping:hand,by:\.rank).mapValues { $0.sorted { $0.id < $1.id } }
        let ranks = groups.keys.sorted()
        var moves: [String: Move] = [:]
        func add(_ cards: [Card]) {
            if let m = classify(cards), beats(m,previous) { moves[m.cards.map { String($0.id) }.joined(separator:",")] = m }
        }
        func choose(_ rs: [Int], _ count: Int, _ multiplicity: Int, _ index: Int = 0, _ chosen: [Card] = [], _ body: [Card]) {
            if count == 0 { add(body+chosen); return }
            guard index < rs.count else { return }
            let r = rs[index], available = min(groups[r]!.count/multiplicity,count)
            for number in 0...available {
                // Pair wings must have distinct ranks; single wings allow a pair, not triples.
                if (multiplicity == 2 && number > 1) || (multiplicity == 1 && number > 2) { continue }
                choose(rs,count-number,multiplicity,index+1,chosen+Array(groups[r]!.prefix(number*multiplicity)),body)
            }
        }
        for r in ranks {
            for count in 1...groups[r]!.count { add(Array(groups[r]!.prefix(count))) }
            if groups[r]!.count >= 3 {
                let body = Array(groups[r]!.prefix(3))
                for wing in ranks where wing != r { add(body+Array(groups[wing]!.prefix(1))); if groups[wing]!.count >= 2 { add(body+Array(groups[wing]!.prefix(2))) } }
            }
            if groups[r]!.count == 4 {
                let rs = ranks.filter { $0 != r }
                choose(rs,2,1,0,[],groups[r]!); choose(rs,2,2,0,[],groups[r]!)
            }
        }
        if let small=groups[16]?.first, let big=groups[17]?.first { add([small,big]) }
        for repeatCount in 1...3 {
            let minimum = repeatCount == 1 ? 5 : (repeatCount == 2 ? 3 : 2)
            for start in 3...14 {
                var body: [Card] = []
                for end in start...14 {
                    guard let g=groups[end],g.count >= repeatCount else { break }
                    body += Array(g.prefix(repeatCount))
                    let width = end-start+1
                    if width >= minimum { add(body) }
                    if repeatCount == 3 && width >= 2 {
                        let rs = ranks.filter { $0 < start || $0 > end }
                        choose(rs,width,1,0,[],body); choose(rs,width,2,0,[],body)
                    }
                }
            }
        }
        return moves.values.sorted { a,b in
            if a.cards.count != b.cards.count { return a.cards.count > b.cards.count }
            if a.strength != b.strength { return a.strength < b.strength }
            if a.kind != b.kind { return a.kind < b.kind }
            return a.cards.map(\.id).lexicographicallyPrecedes(b.cards.map(\.id))
        }
    }
}
