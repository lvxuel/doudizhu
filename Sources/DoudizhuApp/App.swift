import SwiftUI
import AVFoundation
import ImageIO
import DoudizhuCore
#if os(macOS)
import AppKit
#endif

@main
struct DoudizhuApplication: App {
    @StateObject private var session = TableSession()
    var body: some Scene {
        WindowGroup {
            TableView(session: session)
                #if os(macOS)
                .frame(minWidth: 760, minHeight: 680)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 800)
        #endif
    }
}

@MainActor
final class TableAudio: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private struct Cue { let text: String; let gender: String; var voice = true }
    private let speech = AVSpeechSynthesizer()
    private var voicePlayer: AVAudioPlayer?
    private var effectPlayer: AVAudioPlayer?
    private var dealPlayer: AVAudioPlayer?
    private var musicPlayer: AVAudioPlayer?
    private var queue: [Cue] = []
    private var effectOnlyID: ObjectIdentifier?
    private var utteranceID: ObjectIdentifier?
    private var processing = false
    private var active = true
    var voiceVolume: Float = 0.85 { didSet { voicePlayer?.volume = voiceVolume } }
    var effectVolume: Float = 0.6 { didSet { effectPlayer?.volume = effectVolume } }
    var musicVolume: Float = 0 { didSet { updateMusic() } }
    override init() {
        super.init()
        speech.delegate = self
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }
    private func asset(_ path: String) -> URL? {
        if let packaged = Bundle.main.resourceURL?.appendingPathComponent("gaming").appendingPathComponent(path), FileManager.default.fileExists(atPath: packaged.path) { return packaged }

        #if SWIFT_PACKAGE
        let root = Bundle.module.url(forResource: "gaming", withExtension: nil)
        #else
        let root = Bundle.main.url(forResource: "gaming", withExtension: nil)
        #endif
        guard let url = root?.appendingPathComponent(path), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
    private func updateMusic() {
        guard active, musicVolume > 0 else { musicPlayer?.pause(); return }
        if musicPlayer == nil, let url = asset("bgm/bgm_normal.mp3") {
            musicPlayer = try? AVAudioPlayer(contentsOf: url)
            musicPlayer?.numberOfLoops = -1
        }
        musicPlayer?.volume = musicVolume * (processing ? 0.2 : 1)
        if musicPlayer?.isPlaying != true { musicPlayer?.play() }
    }
    func setActive(_ value: Bool) {
        active = value
        if !value {
            silenceVoice(); dealPlayer?.stop(); musicPlayer?.pause()
        } else { updateMusic() }
    }
    func silenceVoice() {
        queue.removeAll(); processing = false; utteranceID = nil; effectOnlyID = nil
        voicePlayer?.stop(); voicePlayer = nil; effectPlayer?.stop(); effectPlayer = nil
        speech.stopSpeaking(at: .immediate)
        updateMusic()
    }
    var isSpeaking: Bool { processing || !queue.isEmpty || speech.isSpeaking || voicePlayer?.isPlaying == true || effectPlayer?.isPlaying == true }
    func announce(_ text: String, seat: Int = 0) {
        guard active else { return }
        queue.append(Cue(text: text, gender: seat == 2 ? "female" : "male"))
        pump()
    }
    func result(_ won: Bool) {
        guard active else { return }
        queue.append(Cue(text: won ? "胜利" : "输了", gender: "female", voice: false)); pump()
    }
    func playEffect(_ phrase: String) {
        guard active, effectVolume > 0, let path = SoundCatalog.effectPath(phrase: phrase), let url = asset(path) else { return }
        effectPlayer = try? AVAudioPlayer(contentsOf: url)
        effectPlayer?.volume = effectVolume; effectPlayer?.play()
    }
    func playDeal() -> Double {
        guard active, effectVolume > 0, let url = asset("effects/deal.mp3"),
              let player = try? AVAudioPlayer(contentsOf: url) else { return 1.8 }
        dealPlayer = player; player.volume = effectVolume
        return player.play() ? player.duration : 1.8
    }
    private func pump() {
        guard active, !processing else { return }
        guard !queue.isEmpty else { updateMusic(); return }
        let cue = queue.removeFirst()
        processing = true; updateMusic(); playEffect(cue.text)
        guard cue.voice && voiceVolume > 0 else {
            if let effectPlayer, effectPlayer.isPlaying {
                effectOnlyID = ObjectIdentifier(effectPlayer); effectPlayer.delegate = self
            } else { finish() }
            return
        }
        if let path = SoundCatalog.voicePath(phrase: cue.text, gender: cue.gender), let url = asset(path), let player = try? AVAudioPlayer(contentsOf: url) {
            voicePlayer = player; player.delegate = self; player.volume = voiceVolume
            if player.play() { return }
            voicePlayer = nil
        }
        let utterance = AVSpeechUtterance(string: CardSpeech.text(cue.text))
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.43; utterance.volume = voiceVolume
        utteranceID = ObjectIdentifier(utterance)
        speech.speak(utterance)
    }
    private func finish() { processing = false; voicePlayer = nil; utteranceID = nil; effectOnlyID = nil; pump() }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.voicePlayer.map(ObjectIdentifier.init) == id || self.effectOnlyID == id else { return }
            self.finish()
        }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.utteranceID == id else { return }
            self.finish()
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        speechSynthesizer(synthesizer, didFinish: utterance)
    }
}

@MainActor
final class TableSession: ObservableObject {
    @Published var game: Game
    @Published var dealing = false
    @Published var dealtCount = 17
    private var dealTask: Task<Void, Never>?
    private var initialDealPending = false
    @Published var selected: Set<Int> = []
    @Published var error = ""
    @Published var tip = ""
    @Published var settings = false
    @Published var showRules = false
    @Published var showTracker = false
    @Published var showPointsInfo = false
    @Published var confirmRestart = false
    struct UndoEntry { let game: Game; let wasPass: Bool }
    @Published private(set) var undoStack: [UndoEntry] = []
    @Published var doubleRow: Bool { didSet { defaults.set(doubleRow, forKey: "doubleRow") } }
    @Published var voice: Double { didSet { audio.voiceVolume = Float(voice); defaults.set(voice, forKey: "voiceVolume") } }
    @Published var effects: Double { didSet { audio.effectVolume = Float(effects); defaults.set(effects, forKey: "effectVolume") } }
    @Published var music: Double { didSet { audio.musicVolume = Float(music); defaults.set(music, forKey: "recordedMusicVolumeV2") } }
    @Published var slow: Bool { didSet { defaults.set(slow, forKey: "slow") } }
    /// Applies immediately, including to the table in progress.
    @Published var computerLevel: ComputerLevel { didSet {
        defaults.set(computerLevel.rawValue, forKey: "computerLevel")
        guard game.computerLevel != computerLevel else { return }
        game.computerLevel = computerLevel; save()
    } }
    private let audio = TableAudio()
    private var task: Task<Void, Never>?
    private var active = true
    private var hintIndex = 0
    private let defaults: UserDefaults
    private let saveKey = "doudizhu.game.v1"
    private let backupKey = "doudizhu.game.v1.backup"
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedLevel = defaults.string(forKey: "computerLevel").flatMap(ComputerLevel.init(rawValue:))
        var resolvedLevel = storedLevel ?? .defaultLevel
        computerLevel = resolvedLevel
        if let saved = Self.decodeSave(defaults.data(forKey: saveKey)) {
            game = saved
            if storedLevel == nil, let savedLevel = saved.computerLevel {
                resolvedLevel = savedLevel
                computerLevel = savedLevel
            }
        } else if let backup = defaults.data(forKey: backupKey), let saved = Self.decodeSave(backup) {
            game = saved
            defaults.set(backup, forKey: saveKey)
            if storedLevel == nil, let savedLevel = saved.computerLevel {
                resolvedLevel = savedLevel
                computerLevel = savedLevel
            }
            error = "上局主存档损坏，已从备用存档恢复"
        } else if defaults.data(forKey: saveKey) != nil {
            game = Game(); initialDealPending = true; error = "上局存档无法恢复，已开始新局"
        } else {
            game = Game(); initialDealPending = true
        }
        doubleRow = defaults.object(forKey: "doubleRow") as? Bool ?? false
        voice = defaults.object(forKey: "voiceVolume") as? Double ?? 0.85
        effects = defaults.object(forKey: "effectVolume") as? Double ?? 0.6
        music = defaults.object(forKey: "recordedMusicVolumeV2") as? Double ?? 0.2
        slow = defaults.bool(forKey: "slow")
        game.computerLevel = resolvedLevel
        audio.voiceVolume = Float(voice); audio.effectVolume = Float(effects); audio.musicVolume = Float(music)
    }
    private static func decodeSave(_ data: Data?) -> Game? {
        guard let data, let game = try? JSONDecoder().decode(Game.self, from: data), valid(game) else { return nil }
        return game
    }
    private static func valid(_ game: Game) -> Bool { game.isRestorable }
    var humanTurn: Bool { !dealing && game.turn == 0 && game.phase != .finished }
    var selectedCards: [Card] { game.hands[0].filter { selected.contains($0.id) } }
    var selectionName: String {
        guard !selected.isEmpty else { return "点选或滑选手牌，再点出牌" }
        guard let move = Rules.classify(selectedCards) else { return "这些牌还不能组成牌型" }
        guard Rules.beats(move, game.lastMove) else { return "需要相同牌型且更大的牌" }
        return move.name
    }
    var canPlay: Bool {
        guard humanTurn, game.phase == .playing, let move = Rules.classify(selectedCards) else { return false }
        return Rules.beats(move, game.lastMove)
    }
    var canUndo: Bool { !dealing && game.phase == .playing && !undoStack.isEmpty }
    func toggle(_ card: Card) { guard humanTurn && game.phase == .playing else { return }; if selected.contains(card.id) { selected.remove(card.id) } else { selected.insert(card.id) }; error = ""; tip = "" }
    func clear() { selected = []; hintIndex = 0; error = ""; tip = "" }
    func hint() {
        let moves = Rules.legalMoves(hand: game.hands[0], previous: game.lastMove)
        guard !moves.isEmpty else { error = "没有更大的牌，可以点“不出”"; tip = ""; return }
        let preferred = game.suggestedMove(level: .expert)
        if preferred == nil && game.lastMove != nil && hintIndex == 0 {
            selected = []; tip = "建议本轮“不出”（再点提示可看可出牌型）"; hintIndex += 1; error = ""
            return
        }
        let ordered = (preferred.map { [$0] } ?? []) + moves.filter { $0.cards.map(\.id).sorted() != preferred?.cards.map(\.id).sorted() }
        guard !ordered.isEmpty else { return }
        let moveIndex = preferred == nil && game.lastMove != nil ? (hintIndex - 1) : hintIndex
        selected = Set(ordered[max(0, moveIndex) % ordered.count].cards.map(\.id)); hintIndex += 1; error = ""; tip = ""
    }
    func audition() { for rank in ["J", "Q", "K", "A"] { audio.announce(rank, seat: 0) } }
    func bid(_ value: Bool) { let seat = game.turn; commit { $0.bid(value) }; audio.announce(value ? "叫地主" : "不叫", seat: seat) }
    func rob(_ value: Bool) { let seat = game.turn; commit { $0.rob(value) }; audio.announce(value ? "抢地主" : "不抢", seat: seat) }
    func double(_ value: Bool) { let seat = game.turn; commit { $0.double(value) }; audio.announce(value ? "加倍" : "不加倍", seat: seat) }
    func reveal() { let seat = game.turn; commit { $0.reveal() }; audio.announce("明牌", seat: seat) }
    func play() {
        let seat = game.turn
        let cards = selectedCards
        let name = Rules.classify(cards)?.name ?? "出牌"
        let snapshot = game
        commit { try $0.play(cards) }
        if error.isEmpty {
            if game.phase == .playing { pushUndo(UndoEntry(game: snapshot, wasPass: false)) } else { undoStack.removeAll() }
            audio.announce(name, seat: seat); announceRemaining(seat); celebrate()
        }
    }
    func pass() {
        let seat = game.turn
        let snapshot = game
        commit { try $0.pass() }
        if error.isEmpty {
            pushUndo(UndoEntry(game: snapshot, wasPass: true))
            audio.announce("不出", seat: seat)
        }
    }
    func undo() {
        guard canUndo else { return }
        task?.cancel(); task = nil
        audio.silenceVoice()
        let entry = undoStack.removeLast()
        var previous = entry.game
        previous.computerLevel = computerLevel
        game = previous
        selected = []; hintIndex = 0; error = ""
        tip = entry.wasPass ? "已退回您刚才点“不出”之前" : "已退回您上一步出牌前"
        save()
    }
    private func pushUndo(_ entry: UndoEntry) {
        undoStack.append(entry)
        if undoStack.count > 20 { undoStack.removeFirst(undoStack.count - 20) }
    }
    func restart() { task?.cancel(); audio.setActive(false); audio.setActive(active); undoStack.removeAll(); game.deal(); clear(); save(); startDeal() }
    private func startDeal() {
        dealTask?.cancel(); task?.cancel(); dealing = true; dealtCount = 0
        let interval = audio.playDeal() / 17
        dealTask = Task { [weak self] in
            for count in 1...17 {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { return }
                self.dealtCount = count
            }
            guard let self, !Task.isCancelled else { return }
            self.dealing = false; self.dealTask = nil; self.schedule()
        }
    }
    func lifecycle(_ isActive: Bool) {
        active = isActive; audio.setActive(isActive)
        if isActive {
            if initialDealPending { initialDealPending = false; startDeal() } else { schedule() }
        } else {
            task?.cancel(); task = nil; dealTask?.cancel(); dealTask = nil
            if dealing { dealing = false; dealtCount = 17 }
            save()
        }
    }
    func modalChanged() { if settings || showRules || showTracker || showPointsInfo || confirmRestart { task?.cancel(); task = nil } else { schedule() } }
    private func commit(_ action: (inout Game) throws -> Void) {
        do { try action(&game); clear(); save(); if game.message == "大家都不叫，重新发牌" { undoStack.removeAll(); startDeal() } else { schedule() } } catch { self.error = error.localizedDescription }
    }
    func save() {
        guard game.isRestorable, let data = try? JSONEncoder().encode(game) else { return }
        if let previous = defaults.data(forKey: saveKey), Self.decodeSave(previous) != nil {
            defaults.set(previous, forKey: backupKey)
        } else if Self.decodeSave(defaults.data(forKey: backupKey)) == nil {
            defaults.set(data, forKey: backupKey)
        }
        defaults.set(data, forKey: saveKey)
    }
    private func celebrate() {
        guard game.phase == .finished, let winner = game.winner else { return }
        let won = winner == game.landlord ? game.landlord == 0 : game.landlord != 0
        audio.result(won)
    }
    private func announceRemaining(_ seat: Int) {
        let count = game.hands[seat].count
        if count == 1 || count == 2 { audio.announce(count == 1 ? "只剩一张" : "只剩两张", seat: seat) }
    }
    private func schedule() {
        task?.cancel(); task = nil
        guard active, !dealing, !settings, !showRules, !showTracker, !showPointsInfo, !confirmRestart, game.turn != 0, game.phase != .finished else { return }
        task = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(self.slow ? 1900 : 1100))
            var waitedMs = 0
            while self.audio.isSpeaking && waitedMs < 5000 && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                waitedMs += 100
            }
            guard !Task.isCancelled, self.active else { return }
            self.error = ""
            let seat = self.game.turn
            var phrase = ""
            var played = false
            let level = self.game.activeComputerLevel
            do {
                switch self.game.phase {
                case .bidding: let yes = self.game.wantsBid(level: level); self.game.bid(yes); phrase = yes ? "叫地主" : "不叫"
                case .robbing: let yes = self.game.wantsRob(level: level); self.game.rob(yes); phrase = yes ? "抢地主" : "不抢"
                case .doubling: let yes = self.game.wantsDouble(level: level); self.game.double(yes); phrase = yes ? "加倍" : "不加倍"
                case .playing:
                    if let move = self.game.suggestedMove(level: level) { try self.game.play(move.cards); phrase = move.name; played = true } else { let canBeat = !Rules.legalMoves(hand: self.game.hands[seat], previous: self.game.lastMove).isEmpty; try self.game.pass(); phrase = canBeat ? "不出" : "要不起" }
                case .finished: return
                }
                if self.game.phase == .finished { self.undoStack.removeAll() }
                self.audio.announce(phrase, seat: seat); if played { self.announceRemaining(seat) }; self.save(); self.celebrate(); if self.game.message == "大家都不叫，重新发牌" { self.undoStack.removeAll(); self.startDeal() } else { self.schedule() }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private let ink = Color(red: 0.28, green: 0.16, blue: 0.07)
private let gold = Color(red: 1, green: 0.71, blue: 0.16)

@MainActor
private enum GameArtwork {
    private static var cache: [String: CGImage] = [:]
    static func image(_ path: String) -> CGImage? {
        if let image = cache[path] { return image }
        var url = Bundle.main.resourceURL?.appendingPathComponent(path)
        #if SWIFT_PACKAGE
        if url.map({ !FileManager.default.fileExists(atPath: $0.path) }) ?? true { url = Bundle.module.resourceURL?.appendingPathComponent(path) }
        #endif
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL,nil), let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { return nil }
        cache[path] = image
        return image
    }
    static func character(_ index: Int) -> CGImage? {
        let key = "character-\(index)"
        if let image = cache[key] { return image }
        guard let atlas = image("art/characters.png") else { return nil }
        let width = atlas.width / 3
        guard let crop = atlas.cropping(to: CGRect(x:index * width,y:0,width:width,height:atlas.height)) else { return nil }
        cache[key] = crop
        return crop
    }
}

struct TableView: View {
    @ObservedObject var session: TableSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var draggingHand = false
    @State private var selectionBeforeDrag: Set<Int>?
    @State private var victoryDismissed = false
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red:0.28,green:0.12,blue:0.06).ignoresSafeArea()
                if let background = GameArtwork.image("art/courtyard.png") {
                    Image(decorative:background,scale:1).resizable().scaledToFill()
                        .frame(width:geometry.size.width,height:geometry.size.height).clipped().ignoresSafeArea()
                } else { Color(red:0.42,green:0.73,blue:0.88).ignoresSafeArea() }
                ScrollView(.vertical) {
                    stage(width:geometry.size.width,height:max(680,geometry.size.height))
                }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .sheet(isPresented: $session.settings) { settings }
        .sheet(isPresented: $session.showRules) { rules }
        .sheet(isPresented: $session.showTracker) { trackerSheet }
        .alert("欢乐积分", isPresented: $session.showPointsInfo) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("积分仅供娱乐。初始 10,000 分，底分 10 分；您每局最多赢或输 1,000 分。积分用完后自动补到 10,000 分。")
        }
        .confirmationDialog("要重新开始这一局吗？", isPresented: $session.confirmRestart, titleVisibility: .visible) {
            Button("重来", role:.destructive) { session.restart() }
            Button("继续这一局",role:.cancel) {}
        } message: {
            Text("当前牌局会结束，欢乐积分保持不变。")
        }
        .onChange(of: session.settings) { _, _ in session.modalChanged() }
        .onChange(of: session.showRules) { _, _ in session.modalChanged() }
        .onChange(of: session.showTracker) { _, _ in session.modalChanged() }
        .onChange(of: session.showPointsInfo) { _, _ in session.modalChanged() }
        .onChange(of: session.confirmRestart) { _, _ in session.modalChanged() }
        .onChange(of: session.game.phase) { _, phase in
            if phase != .finished { victoryDismissed = false }
        }
        .onChange(of: scenePhase) { _, phase in session.lifecycle(phase == .active) }
        .onAppear {
            #if os(macOS)
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
               let icon = NSImage(contentsOf: url) {
                NSApplication.shared.applicationIconImage = icon
            }
            #endif
            session.lifecycle(true)
        }
    }
    private func stage(width: CGFloat, height: CGFloat) -> some View {
        let sprite = min(280,max(215,height * 0.33))
        let humanWidth = min(220,width * 0.18)
        let handWidth = width - humanWidth - 32
        let compact = height < 760
        let isLargeMove = (session.game.lastMove?.cards.count ?? 0) > 10
        let showTrackerStrip = session.game.phase == .playing && !session.dealing && session.game.playedCards != nil && !(compact && isLargeMove)
        let playY: CGFloat = showTrackerStrip ? (compact ? 174 : height * (isLargeMove ? 0.275 : 0.305)) : (compact ? (isLargeMove ? 160 : 174) : height * (isLargeMove ? 0.245 : 0.305))
        let showingResult = session.game.phase == .finished && !victoryDismissed
        return ZStack {
            Group {
                header.frame(width:width - 32).position(x:width / 2,y:compact ? 44 : 49)
                opponent(2,index:0,height:sprite).position(x:width * 0.105,y:height * 0.28)
                opponent(1,index:2,height:sprite).position(x:width * 0.895,y:height * 0.28)
                if showTrackerStrip {
                    trackerStrip
                        .frame(maxWidth: max(260, width - 40))
                        .position(x:width / 2,y:compact ? 98 : 104)
                }
                currentPlay(compact: compact).frame(width:min(480,width * 0.47)).position(x:width / 2,y:playY)
                if !showingResult {
                    Text(session.dealing ? "正在发牌…" : session.game.phase == .finished ? result : session.humanTurn ? "轮到您了，慢慢来" : "\(name(session.game.turn))正在思考…")
                        .font(.system(size:25,weight:.bold)).foregroundStyle(ink)
                        .padding(.horizontal,20).padding(.vertical,7)
                        .background(Color(red:1,green:0.94,blue:0.75).opacity(0.94),in:Capsule())
                        .accessibilityAddTraits(.isHeader)
                        .position(x:width / 2,y:height * (session.doubleRow ? 0.395 : 0.47))
                }
                controls.position(x:width / 2,y:height * (session.doubleRow ? 0.468 : 0.565))
                VStack(spacing:8) {
                    character(index:1).frame(width:humanWidth + 35,height:min(250,height * 0.32))
                        .overlay(alignment: .top) { landlordBadge(0) }
                    nameplate(0)
                }.position(x:humanWidth * 0.47,y:height - (min(250,height * 0.32) + 46) / 2 - 65)
                HStack {
                    Text("您的手牌 · \(session.game.hands[0].count) 张").font(.system(size:19,weight:.bold))
                    Spacer()
                    Button { session.doubleRow.toggle() } label: {
                        Text(session.doubleRow ? "单排手牌" : "双排大牌")
                            .font(.system(size:19,weight:.heavy)).foregroundStyle(ink)
                            .padding(.horizontal,18).frame(minHeight:44)
                            .background(LinearGradient(colors:[Color(red:1,green:0.94,blue:0.57),gold,Color(red:0.94,green:0.52,blue:0.08)],startPoint:.top,endPoint:.bottom),in:Capsule())
                            .overlay(Capsule().strokeBorder(Color(red:0.48,green:0.25,blue:0.06),lineWidth:2))
                    }.buttonStyle(.plain)
                }.foregroundStyle(ink).frame(width:handWidth - 10)
                    .position(x:humanWidth + handWidth / 2,y:height * (session.doubleRow ? 0.542 : 0.655))
                hand(width:handWidth, compactDoubleRow: compact).frame(width:handWidth)
                    .position(x:humanWidth + handWidth / 2,y:height * (session.doubleRow ? 0.738 : 0.79))
                Text(session.error.isEmpty ? (session.tip.isEmpty ? (session.selected.isEmpty && !session.doubleRow && session.game.hands[0].count >= 17 && handWidth < 800 ? "手牌较密，可点右侧“双排大牌”" : session.selectionName) : session.tip) : session.error)
                    .font(.system(size:18,weight:.semibold)).foregroundStyle(session.error.isEmpty ? ink : Color(red:0.64,green:0.05,blue:0.03))
                    .padding(.horizontal,15).padding(.vertical,4)
                    .background(Color(red:1,green:0.94,blue:0.77).opacity(0.95),in:Capsule())
                    .position(x:humanWidth + handWidth / 2,y:height - 66)
                footer.frame(width:width - 30).position(x:width / 2,y:height - 23)
            }
            .accessibilityHidden(showingResult)
            if showingResult {
                Color.black.opacity(0.45).frame(width:width,height:height).ignoresSafeArea()
                RoundResultPanel(won: humanWon,
                                 landlordWon: session.game.winner == session.game.landlord,
                                 score: session.game.roundDelta ?? 0,
                                 multiplier: session.game.multiplier,
                                 refilled: session.game.receivedRefill == true,
                                 showTable: { victoryDismissed = true },
                                 restart: { session.restart() })
                    .frame(width:min(520, width - 40))
                    .position(x:width / 2,y:height / 2)
                    .accessibilityAddTraits(.isModal)
            }
        }.frame(width:width,height:height)
    }
    private var header: some View {
        HStack(spacing:16) {
            VStack(alignment:.leading,spacing:2) {
                Text("亲友斗地主").font(.system(size:27,weight:.heavy))
                Text("离线单机 · 不限时 · 电脑：\(session.computerLevel.label)")
                    .font(.system(size:14,weight:.semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }.foregroundStyle(Color(red:1,green:0.94,blue:0.72))
                .padding(.horizontal,15).padding(.vertical,8)
                .background(Color(red:0.31,green:0.13,blue:0.08).opacity(0.9),in:RoundedRectangle(cornerRadius:15))
            Spacer()
            HStack(spacing:5) {
                Text("底牌").font(.system(size:19,weight:.bold)).foregroundStyle(.white)
                ForEach(session.game.bottom) { card in
                    if ![.doubling,.playing,.finished].contains(session.game.phase) {
                        Text("♠").font(.title).frame(width:42,height:59)
                            .background(Color(red:0.15,green:0.41,blue:0.69).gradient,in:RoundedRectangle(cornerRadius:6))
                            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(.white,lineWidth:2))
                            .foregroundStyle(.white).accessibilityLabel("底牌未公开")
                    } else { CardFace(card:card,large:false).frame(width:42,height:59) }
                }
            }.padding(7).background(Color(red:0.2,green:0.16,blue:0.1).opacity(0.65),in:RoundedRectangle(cornerRadius:12))
            Spacer()
            HStack(spacing:8) {
                Button("重来") { session.confirmRestart = true }
                    .accessibilityHint("结束当前牌局并重新发牌，欢乐积分保持不变")
                Button("记牌") { session.showTracker = true }
                    .disabled(session.dealing)
                    .accessibilityHint("放大查看外面还剩哪些牌和已经打出的牌")
                Button("牌桌设置") { session.settings = true }
            }
            .font(.system(size:18,weight:.bold)).buttonStyle(.borderedProminent)
            .tint(Color(red:0.43,green:0.25,blue:0.09)).controlSize(.large)
        }
    }
    private var trackerStrip: some View {
        let counts = session.game.remainingCardCounts(for: 0)
        let keys: [(rank: Int, label: String)] = [(17, "大王"), (16, "小王"), (15, "2"), (14, "A"), (13, "K"), (12, "Q")]
        return Button { session.showTracker = true } label: {
            HStack(spacing: 12) {
                Text("外面剩")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(red: 1, green: 0.9, blue: 0.6))
                ForEach(keys, id: \.rank) { item in
                    let count = counts[item.rank]
                    HStack(spacing: 3) {
                        Text(item.label)
                            .font(.system(size: 17, weight: .heavy))
                        Text("\(count)")
                            .font(.system(size: 18, weight: .heavy))
                            .monospacedDigit()
                            .foregroundStyle(count == 0 ? Color.white.opacity(0.42) : (count == 4 ? gold : .white))
                    }
                    .opacity(count == 0 ? 0.55 : 1)
                }
                Text("全部 ▸")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(gold)
            }
            .foregroundStyle(Color(red: 1, green: 0.96, blue: 0.85))
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(Color(red: 0.24, green: 0.12, blue: 0.07).opacity(0.88), in: Capsule())
            .overlay(Capsule().strokeBorder(Color(red: 0.93, green: 0.72, blue: 0.32).opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("记牌器，点开查看全部余牌和已出牌")
    }
    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                Text("欢乐积分  \(session.game.balance)")
                Button("积分说明") { session.showPointsInfo = true }
                    .font(.system(size:15,weight:.bold)).frame(minHeight: 44).contentShape(Rectangle())
                    .accessibilityLabel("欢乐积分说明")
            }
            Spacer()
            Text("本局  ×\(session.game.multiplier)\(session.game.doubled[0] ? " · 您已加倍" : "")")
            Spacer()
            HStack(spacing: 8) {
                Button("悔牌") { session.undo() }
                    .disabled(!session.canUndo)
                    .buttonStyle(.plain).padding(.horizontal,14).frame(minHeight: 44)
                    .foregroundStyle(session.canUndo ? Color(red:1,green:0.94,blue:0.72) : Color.white.opacity(0.4))
                    .background(session.canUndo ? Color(red:0.48,green:0.29,blue:0.14) : Color(red:0.3,green:0.18,blue:0.1).opacity(0.6),in:Capsule())
                    .accessibilityHint("退回到您上一次出牌或不出之前")
                Button("取消选牌") { session.clear() }.buttonStyle(.plain).padding(.horizontal,14).frame(minHeight: 44)
                    .background(Color(red:0.48,green:0.29,blue:0.14),in:Capsule())
            }
        }.font(.system(size:19,weight:.bold)).foregroundStyle(Color(red:1,green:0.94,blue:0.72))
            .padding(.horizontal,16).padding(.vertical,7)
            .background(Color(red:0.24,green:0.12,blue:0.07).opacity(0.93),in:RoundedRectangle(cornerRadius:13))
    }
    private func character(index: Int) -> some View {
        Group {
            if let image = GameArtwork.character(index) { Image(decorative:image,scale:1).resizable().scaledToFit() }
        }.accessibilityHidden(true)
    }
    private func nameplate(_ seat: Int) -> some View {
        Text("\(name(seat)) · \(role(seat))\(session.game.doubled[seat] ? " · 加倍" : "")")
            .font(.system(size:20,weight:.bold)).foregroundStyle(Color(red:1,green:0.96,blue:0.78))
            .padding(.horizontal,14).padding(.vertical,6)
            .background(isLandlord(seat) ? Color(red:0.62,green:0.08,blue:0.06) : Color(red:0.28,green:0.15,blue:0.09).opacity(0.94),in:Capsule())
            .overlay(Capsule().strokeBorder(Color(red:0.93,green:0.72,blue:0.32),lineWidth:isLandlord(seat) ? 2.5 : 1.5))
    }
    private func isLandlord(_ seat: Int) -> Bool {
        !session.dealing && [.doubling, .playing, .finished].contains(session.game.phase) && session.game.landlord == seat
    }
    @ViewBuilder private func landlordBadge(_ seat: Int) -> some View {
        if isLandlord(seat) {
            Text("地  主")
                .font(.system(size: 25, weight: .heavy))
                .foregroundStyle(Color(red:1,green:0.96,blue:0.78))
                .padding(.horizontal, 18).padding(.vertical, 6)
                .background(Color(red:0.68,green:0.06,blue:0.04), in: Capsule())
                .overlay(Capsule().strokeBorder(Color(red:1,green:0.82,blue:0.35), lineWidth: 3))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                .accessibilityLabel("\(name(seat))是地主")
        }
    }
    private func opponent(_ seat: Int, index: Int, height: CGFloat) -> some View {
        VStack(spacing:4) {
            character(index:index).frame(width:height,height:height)
                .overlay(alignment: .top) { landlordBadge(seat) }
            HStack(spacing:6) {
                nameplate(seat)
                Text("\(session.dealing ? session.dealtCount : session.game.hands[seat].count)")
                    .font(.system(size:27,weight:.heavy)).foregroundStyle(.white).frame(width:39,height:48)
                    .background(Color(red:0.12,green:0.39,blue:0.65).gradient,in:RoundedRectangle(cornerRadius:5))
                    .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(Color(red:0.8,green:0.94,blue:1),lineWidth:2))
                    .accessibilityLabel("剩余\(session.game.hands[seat].count)张")
            }
            Group {
                if session.game.turn == seat && session.game.phase != .finished {
                    Text(session.dealing ? "发牌中" : session.game.phase == .bidding ? "正在叫地主" : session.game.phase == .robbing ? "正在抢地主" : session.game.phase == .doubling ? "正在选择加倍" : "正在出牌").font(.system(size:16,weight:.bold)).foregroundStyle(.white)
                        .padding(.horizontal,12).padding(.vertical,3).background(Color(red:0.42,green:0.16,blue:0.06),in:Capsule())
                } else if session.game.phase == .playing && session.game.turn != seat && session.game.roundActions?[safe: seat] == "不出" {
                    Text("不出").font(.system(size:20,weight:.bold)).foregroundStyle(.white)
                        .padding(.horizontal,12).padding(.vertical,4).background(Color.brown,in:Capsule())
                }
            }
            .frame(height: 32)
            if session.game.revealed[seat] {
                Text(session.game.hands[seat].map(\.rankText).joined(separator:" "))
                    .font(.callout.bold()).foregroundStyle(ink).padding(5).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
                    .frame(maxWidth:200).accessibilityLabel("明牌手牌")
            }
        }
    }
    private func currentPlay(compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 10) {
            if let move = session.game.lastMove {
                Text("\(name(session.game.lastPlayer ?? 0))：\(move.name)")
                    .font(.system(size:21,weight:.bold)).foregroundStyle(ink)
                    .padding(.horizontal,14).padding(.vertical,5)
                    .background(Color(red:1,green:0.95,blue:0.8).opacity(0.92),in:Capsule())
                VStack(spacing: -35) {
                    ForEach(0..<(move.cards.count > 10 ? 2 : 1), id: \.self) { row in
                        let perRow = move.cards.count > 10 ? (move.cards.count + 1) / 2 : move.cards.count
                        let start = row * perRow
                        let end = min(start + perRow, move.cards.count)
                        HStack(spacing: -16) {
                            ForEach(Array(move.cards[start..<end])) { card in
                                CardFace(card:card,large:false,tableCard:true).frame(width:60,height:(move.cards.count > 10 || compact) ? 78 : 94)
                                    .accessibilityLabel("\(card.rankText)\(card.suitText)")
                            }
                        }
                    }
                }.frame(maxWidth:460)
            } else {
                Text(session.game.message).font(.system(size:24,weight:.bold)).multilineTextAlignment(.center)
                    .foregroundStyle(ink).padding(14)
                    .background(Color(red:1,green:0.96,blue:0.81).opacity(0.93),in:RoundedRectangle(cornerRadius:16))
            }
        }
    }
    @ViewBuilder private var controls: some View {
        if session.dealing {
            Text("正在发牌，请稍等").font(.title3.bold()).foregroundStyle(ink).frame(height:58)
        } else if session.game.phase == .finished {
            GoldButton("再来一局") { session.restart() }
        } else if !session.humanTurn {
            Text("喝口茶，看看牌 ☕").font(.title3).foregroundStyle(ink).frame(height:58)
        } else {
            HStack(spacing:20) {
                switch session.game.phase {
                case .bidding:
                    GoldButton("不叫", secondary:true) { session.bid(false) }; GoldButton("叫地主") { session.bid(true) }
                    if !session.game.revealed[0] { GoldButton("明牌 ×3") { session.reveal() } }
                case .robbing: GoldButton("不抢", secondary:true) { session.rob(false) }; GoldButton("抢地主") { session.rob(true) }
                case .doubling:
                    GoldButton("不加倍",secondary:true) { session.double(false) }; GoldButton("加倍") { session.double(true) }
                    if session.game.landlord == 0 && !session.game.revealed[0] { GoldButton("明牌 ×2") { session.reveal() } }
                case .playing:
                    GoldButton("不出",secondary:true) { session.pass() }.disabled(session.game.lastMove == nil)
                    GoldButton("提示") { session.hint() }
                    GoldButton("出牌") { session.play() }.disabled(!session.canPlay)
                case .finished: EmptyView()
                }
            }
        }
    }
    private func hand(width: CGFloat, compactDoubleRow: Bool = false) -> some View {
        let cards = session.dealing ? Array(session.game.hands[0].prefix(session.dealtCount)) : session.game.hands[0]
        let rows = session.doubleRow ? 2 : 1
        let count = max(1, Int(ceil(Double(cards.count) / Double(rows))))
        let stride = max(20, min(74, (width - 88) / CGFloat(max(1,count - 1))))
        let rowHeight: CGFloat = session.doubleRow ? (compactDoubleRow ? 90 : 103) : 166
        let rowSpacing: CGFloat = compactDoubleRow ? 12 : 20
        return VStack(spacing: rowSpacing) {
            ForEach(0..<rows,id:\.self) { row in
                let start = min(row * count,cards.count)
                let end = min(start + count,cards.count)
                HStack(spacing:0) {
                    ForEach(Array(cards[start..<end].enumerated()),id:\.element.id) { index, card in
                        Button { session.toggle(card) } label: {
                            CardFace(card:card,large:true)
                                .overlay(RoundedRectangle(cornerRadius:8).stroke(session.selected.contains(card.id) ? Color.orange : Color.clear,lineWidth:4))
                                .offset(y:session.selected.contains(card.id) ? -14 : 0)
                        }.buttonStyle(.plain).frame(width:index == end - start - 1 ? 88 : stride,height:rowHeight,alignment:.leading)
                            .transition(reduceMotion ? .identity : .opacity)
                            .accessibilityLabel("\(card.rankText)\(card.suitText)\(session.selected.contains(card.id) ? "，已选中" : "")")
                            .accessibilityAddTraits(session.selected.contains(card.id) ? .isSelected : [])
                    }
                }
                .frame(width: end > start ? CGFloat(end - start - 1) * stride + 88 : 0)
                .contentShape(Rectangle())
                .highPriorityGesture(handDrag(cards: Array(cards[start..<end]), stride: stride))
            }
        }.frame(maxWidth:.infinity,minHeight:session.doubleRow ? (rowHeight * 2 + rowSpacing) : 176,alignment:.center)
            .animation(session.dealing && !reduceMotion ? .easeInOut(duration: 0.16) : nil, value: session.dealtCount)
            .onChange(of: draggingHand) { _, dragging in
                if !dragging { selectionBeforeDrag = nil }
            }
    }
    private func handDrag(cards: [Card], stride: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($draggingHand) { _, state, _ in state = true }
            .onChanged { value in
                guard session.humanTurn, session.game.phase == .playing, !cards.isEmpty else { return }
                let start = min(cards.count - 1, max(0, Int(max(0, value.startLocation.x) / stride)))
                let end = min(cards.count - 1, max(0, Int(max(0, value.location.x) / stride)))
                if selectionBeforeDrag == nil { selectionBeforeDrag = session.selected }
                guard let initial = selectionBeforeDrag else { return }
                let ids = Set(cards[min(start,end)...max(start,end)].map(\.id))
                session.selected = initial.contains(cards[start].id) ? initial.subtracting(ids) : initial.union(ids)
                session.error = ""
                session.tip = ""
            }
            .onEnded { _ in selectionBeforeDrag = nil }
    }
    private var result: String {
        guard let winner = session.game.winner else { return "本局结束" }
        let won = winner == session.game.landlord ? session.game.landlord == 0 : session.game.landlord != 0
        let delta = session.game.roundDelta ?? 0
        let score = delta >= 0 ? "+\(delta)" : "\(delta)"
        return (won ? "🎉 您赢啦！" : "这局差一点！") + " 本局积分 \(score)"
    }
    private var humanWon: Bool {
        guard let winner = session.game.winner else { return false }
        return winner == session.game.landlord ? session.game.landlord == 0 : session.game.landlord != 0
    }
    private func role(_ seat: Int) -> String {
        if session.game.phase == .bidding { return "等待叫牌" }
        if session.game.phase == .robbing { return session.game.landlord == seat ? "暂时领先" : "抢地主" }
        return session.game.landlord == seat ? "地主" : (session.game.landlord != 0 && seat != 0 ? "队友" : "农民")
    }
    private func name(_ seat: Int) -> String { seat == 0 ? "您" : seat == 1 ? "小周" : "小兰" }
    private var settings: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("电脑水平").font(.title2.bold())
                        HStack(spacing: 12) {
                            ForEach(ComputerLevel.allCases, id: \.self) { level in
                                let selected = session.computerLevel == level
                                Button { session.computerLevel = level } label: {
                                    Text(level.label)
                                        .font(.title3.bold())
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .foregroundStyle(selected ? ink : .primary)
                                        .background(selected ? gold : Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color(red: 0.48, green: 0.25, blue: 0.06) : Color.secondary.opacity(0.35), lineWidth: selected ? 2.5 : 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityHint(level.summary)
                            }
                        }
                        Text(session.computerLevel.summary + "立即生效，当前这一局也会改变。")
                            .font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 18) {
                        Text("牌桌声音").font(.title2.bold())
                        volume("报牌声音", value: $session.voice)
                        volume("牌桌音效", value: $session.effects)
                        volume("背景音乐", value: $session.music)
                        Divider()
                        Text("原声报牌").font(.headline)
                        Text("J  勾     Q  皮蛋     K  老kei     A  es")
                            .font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Button("试听：勾、皮蛋、老kei、es") { session.audition() }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        Text("报牌与音效使用本地原声素材，支持离线播放。点击试听可听 J、Q、K、A 的实际录音；未包含的台词由系统中文语音补充。素材口音不等同于湖州方言。背景音乐默认音量为20%，可单独调节。")
                            .font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 18) {
                        Text("看得清、慢慢玩").font(.title2.bold())
                        Toggle("超大字双排手牌", isOn: $session.doubleRow)
                        Toggle("电脑慢一点出牌", isOn: $session.slow)
                        Button("查看游戏规则") { session.settings = false; session.showRules = true }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 18) {
                        Text("电脑采用本地规则策略，不读取其他玩家未公开的手牌。无需账号，欢乐积分不涉及金钱。")
                            .font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("重新发牌", role: .destructive) { session.settings = false; session.confirmRestart = true }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                }
                .font(.title3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
            }
            .navigationTitle("牌桌设置")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { session.settings = false } } }
        }
        #if os(macOS)
        .frame(width: 640, height: 660)
        #else
        .presentationDetents([.large])
        #endif
    }
    private func volume(_ title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(title); Spacer(); Text("\(Int(value.wrappedValue * 100))%").monospacedDigit() }
            Slider(value: value, in: 0...1).accessibilityLabel(title).padding(.horizontal, 4)
        }.padding(.vertical, 4)
    }
    private var rules: some View {
        NavigationStack {
            ScrollView {
                Text("一副牌54张，每人17张，地主获得3张底牌。地主先出，按您→小周→小兰的顺序轮流出牌。\n\n依次叫地主，全部不叫就重新发牌。叫牌后可以抢地主，抢一次倍数翻倍；之前不叫的人不能抢。地主拿底牌后，三人分别选择是否加倍。地主可在出牌前明牌，倍数翻倍。\n\n单牌、对子、三张、三带一或一对、顺子、连对、连续三张、飞机带单或带对、四带两单或两对均可出。顺子至少5张，连对至少3对，连续三张至少2组；2和大小王不加入连续主体。四带二不是炸弹。\n\n普通牌须同牌型、同张数才能比较。炸弹压普通牌，王炸最大。连续两家不出后，上一位出牌者自由领牌。\n\n地主先出完则地主获胜，任一农民先出完则两位农民共同获胜。炸弹和王炸翻倍；积分底分10分，按双方个人加倍计算；您每局最多赢或输1000分，积分用完自动补至10000分。\n\n选牌后点“出牌”才会打出；“提示”只选牌，不会自动出牌。游戏不限时，离开应用自动暂停和保存。")
                    .font(.system(size:23)).lineSpacing(10).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,28).padding(.vertical,24)
            }.navigationTitle("游戏规则").toolbar { ToolbarItem(placement:.confirmationAction) { Button("知道了") { session.showRules = false } } }
        }
        #if os(macOS)
        .frame(width:640,height:660)
        #else
        .presentationDetents([.large])
        #endif
    }
    private var trackerSheet: some View {
        let counts = session.game.remainingCardCounts(for: 0)
        let ranks = Array((3...17).reversed())
        let played = (session.game.playedCards ?? []).sorted { $0.rank == $1.rank ? $0.id < $1.id : $0.rank > $1.rank }
        let recent = Array(session.game.history.reversed().prefix(24))
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("外面还剩几张（不含您的手牌）").font(.title2.bold())
                        if session.game.playedCards == nil {
                            Text("旧版续局未记录本局已出牌，下一局起将自动为您完整记牌。")
                                .font(.title3).foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94, maximum: 120), spacing: 12)], spacing: 12) {
                            ForEach(ranks, id: \.self) { rank in
                                let count = counts[rank]
                                let title = [11:"J",12:"Q",13:"K",14:"A",15:"2",16:"小王",17:"大王"][rank] ?? String(rank)
                                VStack(spacing: 4) {
                                    Text(title)
                                        .font(.system(size: rank >= 16 ? 21 : 28, weight: .heavy))
                                        .foregroundStyle(rank >= 16 ? Color(red: 0.72, green: 0.1, blue: 0.08) : ink)
                                    Text("剩 \(count) 张")
                                        .font(.system(size: 19, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(count == 4 ? Color(red: 0.72, green: 0.1, blue: 0.08) : .secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 76)
                                .background(count == 4 ? Color.orange.opacity(0.16) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(count == 4 ? Color.orange : Color.clear, lineWidth: 2))
                                .opacity(count == 0 ? 0.35 : 1)
                                .accessibilityLabel("\(title)外面还剩\(count)张")
                            }
                        }
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("已经打出的牌（共 \(played.count) 张）").font(.title2.bold())
                        if played.isEmpty {
                            Text("这一局还没有出过牌。").font(.title3).foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56, maximum: 62), spacing: 8)], alignment: .leading, spacing: 10) {
                                ForEach(played) { card in
                                    CardFace(card: card, large: false, tableCard: true).frame(width: 56, height: 80)
                                }
                            }
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("最近出牌记录（从新到旧）").font(.title2.bold())
                        if recent.isEmpty {
                            Text("暂无出牌记录。").font(.title3).foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(recent.enumerated()), id: \.offset) { _, entry in
                                Text(entry).font(.system(size: 21, weight: .medium))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
            }
            .navigationTitle("记牌与已出牌")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("回牌桌") { session.showTracker = false }.font(.title3.bold()) } }
        }
        #if os(macOS)
        .frame(width: 680, height: 680)
        #else
        .presentationDetents([.large])
        #endif
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

struct CardFace: View {
    let card: Card
    let large: Bool
    var tableCard = false
    private var color: Color { card.isRed ? Color(red:0.75,green:0.08,blue:0.06) : Color(red:0.1,green:0.13,blue:0.15) }
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment:.topLeading) {
                if card.rank >= 16 {
                    let font: CGFloat = large ? (geometry.size.height < 125 ? 16 : 23) : (tableCard ? 13 : 10)
                    VStack(spacing: -2) {
                        ForEach(Array("JOKER".enumerated()),id:\.offset) { _, letter in
                            Text(String(letter)).font(.system(size:font,weight:.heavy,design:.serif))
                        }
                    }.foregroundStyle(color).padding(.leading,large ? 6 : 3).padding(.top,large ? 8 : 4)
                    if let image = GameArtwork.image(card.rank == 17 ? "cards/red_joker.png" : "cards/black_joker.png"),
                       let figure = image.cropping(to:CGRect(x:Double(image.width) * 0.12,y:Double(image.height) * 0.13,width:Double(image.width) * 0.76,height:Double(image.height) * 0.75)) {
                        Image(decorative:figure,scale:1).resizable().scaledToFit()
                            .frame(width:max(14,geometry.size.width - (large ? 29 : 13)),height:geometry.size.height - 12)
                            .position(x:geometry.size.width * 0.67,y:geometry.size.height / 2)
                    }
                } else {
                    VStack(alignment:.leading,spacing:0) {
                        Text(card.rankText).font(.system(size:large ? 40 : (tableCard ? 32 : 25),weight:.bold,design:.serif))
                        Text(card.suitText).font(.system(size:large ? 30 : (tableCard ? 23 : 18),weight:.semibold))
                        Spacer(minLength:0)
                    }.foregroundStyle(color).padding(large ? 7 : 4)
                }
            }.frame(width:geometry.size.width,height:geometry.size.height,alignment:.topLeading)
        }
        .frame(width:large ? 88 : nil)
        .background(LinearGradient(colors:[Color.white,Color(red:0.96,green:0.94,blue:0.87)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:7))
        .clipShape(RoundedRectangle(cornerRadius:7))
        .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(Color(red:0.65,green:0.58,blue:0.46),lineWidth:1))
        .accessibilityLabel("\(card.rankText)\(card.suitText)")
    }
}
private struct RoundResultPanel: View {
    let won: Bool
    let landlordWon: Bool
    let score: Int
    let multiplier: Int
    let refilled: Bool
    let showTable: () -> Void
    let restart: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let scoreText = score >= 0 ? "+\(score)" : "\(score)"
        VStack(spacing: 14) {
            Text(won ? "✨  🏆  ✨" : "☕  🌿  ☕")
                .font(.system(size: 48))
                .scaleEffect(appeared ? 1 : 0.7)
                .accessibilityHidden(true)
            Text(won ? "您赢啦！" : "这局差一点")
                .font(.system(size: won ? 56 : 48, weight: .heavy))
                .foregroundStyle(won ? Color(red:0.68,green:0.06,blue:0.04) : ink)
                .accessibilityAddTraits(.isHeader)
            if !won {
                Text("\(landlordWon ? "地主" : "农民")本局领先 · 下局好牌就来")
                    .font(.system(size: 21, weight: .semibold)).foregroundStyle(ink.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
            Text("本局积分  \(scoreText)   ·   倍数 ×\(multiplier)")
                .font(.system(size: 25, weight: .bold)).foregroundStyle(ink)
            if refilled {
                Text("积分已用完，已自动为您补满 10,000 分")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color(red:0.62,green:0.26,blue:0.03))
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 18) {
                GoldButton("查看牌局", secondary: true, action: showTable)
                GoldButton("再来一局", action: restart)
            }.padding(.top, 8)
        }
        .padding(.horizontal, 24).padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background(Color(red:1,green:0.95,blue:0.78), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(gold, lineWidth: 5))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 7)
        .scaleEffect(appeared ? 1 : 0.92)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            if reduceMotion { appeared = true }
            else { withAnimation(.spring(duration: 0.6, bounce: 0.24)) { appeared = true } }
        }
    }
}

struct GoldButton: View {
    let title: String
    var secondary = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, secondary: Bool = false, action: @escaping () -> Void) { self.title = title; self.secondary = secondary; self.action = action }
    var body: some View {
        Button(action:action) {
            Text(title).font(.system(size:28,weight:.heavy)).foregroundStyle(secondary ? Color(red:0.13,green:0.28,blue:0.36) : ink)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal,24).frame(minWidth:105,minHeight:58)
                .background(LinearGradient(colors:!enabled ? [Color(red:0.89,green:0.86,blue:0.78),Color(red:0.83,green:0.79,blue:0.7)] : secondary ? [Color(red:0.84,green:0.96,blue:1),Color(red:0.46,green:0.74,blue:0.89)] : [Color(red:1,green:0.94,blue:0.57),gold,Color(red:0.94,green:0.52,blue:0.08)],startPoint:.top,endPoint:.bottom),in:Capsule())
                .overlay(Capsule().strokeBorder(secondary ? Color(red:0.16,green:0.35,blue:0.45) : Color(red:0.48,green:0.25,blue:0.06),lineWidth:2))
        }.buttonStyle(.plain)
    }
}
