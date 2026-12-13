import Foundation
import AVFoundation
import MediaPlayer
import MagicBooksCore

/// ZMF Voice of Destiny: offline narration with Apple's on-device voices.
@MainActor
final class AudiobookPlayer: NSObject, ObservableObject, @preconcurrency AVSpeechSynthesizerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var chapter: Chapter?
    @Published private(set) var progress: Double = 0
    @Published var sleepTimerEnd: Date?
    @Published private(set) var exporting = false

    var rate: Float = 0.48
    var voiceIdentifier: String?
    /// Supplies the next chapter for automatic transitions.
    var nextChapterProvider: ((Chapter) -> Chapter?)?

    private let synth = AVSpeechSynthesizer()
    private var totalLength = 1
    private var sleepTimer: Timer?
    private var title = ""
    private var renderSynth: AVSpeechSynthesizer?

    override init() {
        super.init()
        synth.delegate = self
        setupRemoteCommands()
    }

    static var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }.sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    }

    private func utterance(_ text: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.rate = rate
        u.pitchMultiplier = 1.0
        u.postUtteranceDelay = 0.2
        if let id = voiceIdentifier, let v = AVSpeechSynthesisVoice(identifier: id) { u.voice = v }
        else { u.voice = AVSpeechSynthesisVoice(language: "en-US") }
        return u
    }

    func play(_ c: Chapter, seriesTitle: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        synth.stopSpeaking(at: .immediate)
        chapter = c
        title = seriesTitle
        let text = "Chapter \(c.number). \(c.title).\n\n\(c.narrative)"
        totalLength = max(1, text.count)
        progress = 0
        synth.speak(utterance(text))
        isPlaying = true
        updateNowPlaying()
    }

    func togglePause() {
        if synth.isPaused { synth.continueSpeaking(); isPlaying = true }
        else if synth.isSpeaking { synth.pauseSpeaking(at: .word); isPlaying = false }
        updateNowPlaying()
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        isPlaying = false
        chapter = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        guard let m = minutes else { sleepTimerEnd = nil; return }
        sleepTimerEnd = Date().addingTimeInterval(Double(m) * 60)
        sleepTimer = Timer.scheduledTimer(withTimeInterval: Double(m) * 60, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.togglePauseIfPlaying(); self?.sleepTimerEnd = nil }
        }
    }

    private func togglePauseIfPlaying() { if synth.isSpeaking && !synth.isPaused { togglePause() } }

    // MARK: delegate

    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        guard s === synth else { return }
        progress = Double(r.location) / Double(totalLength)
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard s === synth else { return }
        progress = 1
        isPlaying = false
        // Automatic chapter transition.
        if let c = chapter, let next = nextChapterProvider?(c), sleepTimerEnd == nil || sleepTimerEnd! > Date() {
            play(next, seriesTitle: title)
        }
    }

    // MARK: lock screen

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.synth.isPaused == true { self?.togglePause() } }; return .success }
        cc.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.togglePauseIfPlaying() }; return .success }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.togglePause() }; return .success }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, let c = self.chapter, let n = self.nextChapterProvider?(c) else { return }
                self.play(n, seriesTitle: self.title)
            }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let c = chapter else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Chapter \(c.number): \(c.title)",
            MPMediaItemPropertyAlbumTitle: title,
            MPMediaItemPropertyArtist: "ZMF Magic Books",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
    }

    // MARK: downloaded audiobook chapters

    static var audioDirectory: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Audiobooks", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func audioURL(for c: Chapter) -> URL { audioDirectory.appendingPathComponent("\(c.id.uuidString).caf") }

    /// Renders the chapter narration to an audio file for offline playback / sharing.
    func download(_ c: Chapter) async -> URL? {
        exporting = true
        defer { exporting = false }
        let url = Self.audioURL(for: c)
        try? FileManager.default.removeItem(at: url)
        let synth = AVSpeechSynthesizer()
        renderSynth = synth
        let u = utterance("Chapter \(c.number). \(c.title).\n\n\(c.narrative)")
        final class Box: @unchecked Sendable { var file: AVAudioFile?; var done = false }
        let box = Box()
        return await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            synth.write(u) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    if !box.done { box.done = true; cont.resume(returning: box.file == nil ? nil : url) }
                    return
                }
                if box.file == nil { box.file = try? AVAudioFile(forWriting: url, settings: pcm.format.settings, commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved) }
                try? box.file?.write(from: pcm)
            }
        }
    }
}
