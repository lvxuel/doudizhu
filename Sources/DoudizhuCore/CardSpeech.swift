/// Local card names requested by the family. These phonetic spellings are fed to
/// system Mandarin TTS; authentic Huzhou pronunciation requires recorded clips.
public enum CardSpeech {
    public static func text(_ phrase: String) -> String {
        phrase.reduce(into: "") { result, character in
            switch character {
            case "A": result += "诶斯"
            case "Q": result += "皮蛋"
            case "K": result += "老凯"
            case "J": result += "勾"
            default: result.append(character)
            }
        }
    }
}
