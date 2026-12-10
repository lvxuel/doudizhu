/// Paths relative to the pinned gaming audio resource directory.
public enum SoundCatalog {
    public static func voicePath(phrase: String, gender: String) -> String? {
        let voice = gender == "male" ? "male" : "female"
        let fixed: [String:String] = [
            "叫地主":"bid/bid_call", "不叫":"bid/bid_nocall", "抢地主":"bid/bid_grab",
            "不抢":"bid/bid_nograb", "加倍":"bid/double", "不加倍":"bid/nodouble",
            "不出":"pass/pass_buyao", "要不起": voice == "male" ? "pass/pass" : "pass/pass_yaobuqi",
            "王炸":"type/type_rocket", "炸弹":"type/type_bomb", "顺子":"type/type_straight",
            "连对":"type/type_pairstraight", "飞机":"type/type_plane", "飞机带单":"type/type_plane",
            "飞机带对":"type/type_plane", "三带一":"type/type_trio_single", "三带一对":"type/type_trio_pair",
            "四带二":"type/type_four_two", "四带两对":"type/type_four_twopair",
            "只剩一张":"alert/last1", "只剩两张":"alert/last2", "剩一张":"alert/last1", "剩两张":"alert/last2"
        ]
        if phrase.contains("明牌") { return "voices/female/misc/reveal.mp3" }
        if let path = fixed[phrase] { return "voices/\(voice)/\(path).mp3" }
        var rank = phrase
        var category = "single"
        if phrase.hasPrefix("对") { rank = String(phrase.dropFirst()); category = "pair" }
        else if phrase.hasPrefix("三个") { rank = String(phrase.dropFirst(2)); category = "trio" }
        let aliases = ["大王":"joker_big", "小王":"joker_small", "勾":"J", "皮蛋":"Q", "老凯":"K", "老kei":"K", "诶斯":"A"]
        rank = aliases[rank] ?? rank
        let allowed = ["3","4","5","6","7","8","9","10","J","Q","K","A","2"]
        guard allowed.contains(rank) || (category == "single" && ["joker_big","joker_small"].contains(rank)) else { return nil }
        return "voices/\(voice)/\(category)/\(category)_\(rank).mp3"
    }
    public static func effectPath(phrase: String) -> String? {
        if phrase.contains("赢") || phrase.contains("胜利") { return "effects/win.mp3" }
        if phrase.contains("差一点") || phrase.contains("输了") { return "effects/lose.mp3" }
        if phrase.contains("新的一局") || phrase == "发牌" { return "effects/deal.mp3" }
        if phrase.contains("明牌") { return "effects/reveal.mp3" }
        if phrase.contains("炸") { return "effects/bomb.mp3" }
        if phrase.contains("飞机") { return "effects/plane.mp3" }
        if phrase == "顺子" || phrase == "连对" { return "effects/straight.mp3" }
        if ["只剩一张","只剩两张","剩一张","剩两张"].contains(phrase) { return "effects/warning.mp3" }
        if voicePath(phrase: phrase, gender: "female") != nil { return "effects/play.mp3" }
        return nil
    }
}
