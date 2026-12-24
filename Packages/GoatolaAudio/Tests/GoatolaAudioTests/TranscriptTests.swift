import Foundation
import GoatolaKit
import Synchronization
import Testing

@testable import GoatolaAudio

/// Hears a voice in anything loud, and answers with one word for each half second.
final class FakeSpeech: SpeechEngine {
    private struct Detector: VoiceDetector {
        func voice(in block: [Float]) -> Float { Speech.rms(block) > 0.05 ? 1 : 0 }
    }

    /// Takes half of the call out of the mic and trails 256 samples behind, as the real model does.
    private final class Canceller: EchoCanceller {
        private var held: [Float] = []
        func clean(mic: [Float], system: [Float]) -> [Float] {
            held += zip(mic, system).map { $0 - $1 / 2 }
            defer { held = held.suffix(256) }
            return held.dropLast(256)
        }
        func finish() -> [Float] {
            defer { held = [] }
            return held
        }
    }

    private let state = Mutex<(asked: [[Float]], cancellers: Int)>(([], 0))
    var asked: [[Float]] { state.withLock { $0.asked } }
    var cancellers: Int { state.withLock { $0.cancellers } }

    func makeVoiceDetector() -> any VoiceDetector { Detector() }
    func makeEchoCanceller() -> any EchoCanceller {
        state.withLock { $0.cancellers += 1 }
        return Canceller()
    }
    func words(in samples: [Float]) -> [HeardWord] {
        state.withLock { $0.asked.append(samples) }
        return (0..<(samples.count / 8_000)).map {
            HeardWord(text: "word\($0)", start: Double($0) / 2, end: Double($0) / 2 + 0.4)
        }
    }
}

@Suite struct SpeechFinderTests {
    private func find(_ samples: [Float]) async throws -> [Utterance] {
        let speech = FakeSpeech()
        var finder = SpeechFinder { speech.makeVoiceDetector() }
        var found: [SpeechFinder.Found] = []
        // Odd pieces, because the echo canceller returns them.
        for start in stride(from: 0, to: samples.count, by: 3_001) {
            found += try await finder.add(Array(samples[start..<min(start + 3_001, samples.count)]))
        }
        found += try await finder.finish()
        return found.compactMap {
            switch $0 {
            case .growing: nil
            case .ended(let utterance), .split(let utterance, _): utterance
            }
        }
    }

    @Test func silenceIsLeftOutAndSpeechKeepsItsPlace() async throws {
        let quiet = [Float](repeating: 0, count: 160_000)
        let voice = tone(3, rate: 16_000)
        let found = try await find(quiet + voice + quiet + voice + quiet)
        #expect(found.count == 2)
        for (utterance, start) in zip(found, [160_000, 368_000]) {
            #expect(utterance.start <= start)
            #expect(utterance.start > start - 3 * Speech.block)
            #expect(utterance.samples.count < voice.count + 5 * Speech.block)
            let first = try #require(utterance.samples.firstIndex { $0 != 0 })
            #expect(abs(utterance.start + first - start) < 3)
        }
    }

    @Test func longSpeechOverlapsWhereItIsSplitAndLosesNoSample() async throws {
        // Every sample has its own value, so a lost or moved one shows.
        let samples = (0..<960_000).map { Float($0 % 2 == 0 ? 1 : -1) * (0.1 + Float($0) / 2_000_000) }
        let found = try await find(samples)
        #expect(found.count > 4)
        #expect(found.allSatisfy { $0.samples.count <= SpeechFinder.longest })
        for one in found {
            let place = one.start..<min(one.start + one.samples.count, samples.count)
            #expect(one.samples.prefix(place.count).elementsEqual(samples[place]))
        }
        for (one, next) in zip(found, found.dropFirst()) {
            #expect(one.start + one.samples.count - 2 * SpeechFinder.lead == next.start)
        }
        #expect(found.last.map { $0.start + $0.samples.count >= samples.count } == true)
    }

    @Test func longSpeechIsSplitAtAPause() async throws {
        var samples = tone(20, rate: 16_000)
        for index in 160_000..<166_400 { samples[index] = 0 }
        let found = try await find(samples)
        #expect(found.count == 2)
        #expect(found[0].samples.count == SpeechFinder.longest)
        #expect((160_000..<166_400).contains(found[1].start + SpeechFinder.lead))
    }

    @Test func aGapInsideAWordIsNotAPause() {
        var samples = tone(14, rate: 16_000)
        // As long as the silence before the t in "captain".
        for index in 160_000..<162_000 { samples[index] = 0 }
        #expect(SpeechFinder.longestPause(in: samples) == nil)
        for index in 180_000..<185_600 { samples[index] = 0 }
        #expect(SpeechFinder.longestPause(in: samples).map { (180_000..<185_600).contains($0) } == true)
    }
}

/// Hears the word that was said at each place. A word cut by an edge comes out wrong, and the timing of the others
/// moves a little from one hearing to the next.
private final class ScriptedSpeech: SpeechEngine {
    /// 0.3 seconds each, one after the other without a gap.
    static let word = 4_800
    private let script: [String]
    private let asked = Mutex(0)

    init(_ script: [String]) { self.script = script }

    /// Each sample tells its own place, so the engine knows what it is given.
    var recording: [Float] { (0..<(script.count * Self.word * 3)).map { 0.1 + Float($0) / 6_000_000 } }
    /// What saving the file does to that place, in samples.
    private static let blur = 100

    private struct Detector: VoiceDetector {
        func voice(in block: [Float]) -> Float { Speech.rms(block) > 0.05 ? 1 : 0 }
    }
    func makeVoiceDetector() -> any VoiceDetector { Detector() }
    func makeEchoCanceller() throws -> any EchoCanceller { throw CocoaError(.featureUnsupported) }
    func words(in samples: [Float]) -> [HeardWord] {
        let turn = asked.withLock { asked in
            asked += 1
            return asked
        }
        let shift = [0.09, -0.08, 0.05][turn % 3]
        // Not the very first sample, because the edge of the file is smoothed.
        let first = Int((samples[1_000] - 0.1) * 2_000_000) - 1_000
        guard let last = samples.lastIndex(where: { $0 > 0.05 }), last > 2 * Self.blur else { return [] }
        let end = first + last + 1
        return script.indices.compactMap { index in
            let place = (index * Self.word)..<((index + 1) * Self.word)
            guard place.overlaps((first + Self.blur)..<(end - Self.blur)) else { return nil }
            let isWhole = place.lowerBound >= first - Self.blur && place.upperBound <= end + Self.blur
            let start = Double(place.lowerBound - first) / 16_000 + shift
            return HeardWord(text: isWhole ? script[index] : "wrong", start: start, end: start + 0.3)
        }
    }
}

@Suite struct SplitTests {
    private func heard(_ script: [String], quiet: Range<Int> = 0..<0) async throws -> [HeardSegment] {
        let speech = ScriptedSpeech(script)
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = try CafWriter(url: RecordingFiles.url(for: .mic, in: folder))
        var recording = speech.recording
        for index in quiet { for third in 0..<3 { recording[index * 3 + third] = 0 } }
        try writer.append(recording)
        try writer.append([Float](repeating: 0, count: 96_000))
        try writer.close()
        var heard: [HeardSegment] = []
        var transcriber = Transcriber(reader: try RecordingReader(folder: folder), engine: speech) { heard.append($0) }
        try await transcriber.run()
        return heard
    }

    @Test func everyWordIsWrittenOnce() async throws {
        for count in stride(from: 60, through: 200, by: 7) {
            let script = (0..<count).map { "word\($0)" }
            let found = try await heard(script)
            #expect(found.count > 1)
            #expect(found.flatMap { $0.text.split(separator: " ").map(String.init) } == script)
        }
    }

    @Test func repeatedWordsAreKept() async throws {
        let script = (0..<150).map { ["very", "very", "very", "good", "no", "no"][$0 % 6] }
        #expect(try await heard(script).flatMap { $0.text.split(separator: " ").map(String.init) } == script)
    }

    @Test func aHesitationInsideAWordDoesNotRepeatIt() async throws {
        // Quiet for 0.4 seconds, from inside one word until inside the next.
        let script = (0..<60).map { "word\($0)" }
        let quiet = (34 * ScriptedSpeech.word + 1_600)..<(34 * ScriptedSpeech.word + 8_000)
        let found = try await heard(script, quiet: quiet)
        #expect(found.count == 2)
        #expect(found.flatMap { $0.text.split(separator: " ").map(String.init) } == script)
    }

    @Test func theSeamFollowsTheWordsWhenTheTimesMove() {
        func words(_ text: String, from start: Double) -> [HeardWord] {
            text.split(separator: " ").enumerated().map {
                HeardWord(text: String($1), start: start + Double($0) * 0.3, end: start + Double($0) * 0.3 + 0.3)
            }
        }
        let (written, seam) = Seam.split(words("the new plan needs a much larger team", from: 10), near: 11.2, reach: 0.4)
        #expect(written.map(\.text) == ["the", "new", "plan", "needs"])
        for shift in [-0.4, -0.2, 0, 0.2, 0.4] {
            let next = words("new plan, Needs a much larger team and time", from: 10.3 + shift)
            #expect(seam.rest(of: next).map(\.text) == ["a", "much", "larger", "team", "and", "time"])
        }
    }
}

@Suite struct EchoTests {
    private func noise(_ count: Int, seed: UInt64) -> [Float] {
        var random = SplitMix(state: seed)
        return (0..<count).map { _ in Float.random(in: -0.3...0.3, using: &random) }
    }

    @Test func aQuietDelayedCopyIsFoundUnderOtherSound() {
        let call = noise(EchoMeter.window, seed: 1)
        let me = noise(EchoMeter.window, seed: 2)
        let delay = 400
        let mic = me.indices.map { 0.5 * me[$0] + ($0 >= delay ? 0.2 * call[$0 - delay] : 0) }
        let found = EchoMeter().echo(mic: mic, system: call)
        #expect(found.lag == delay)
        #expect(found.strength > EchoRemover.heardEcho)
        #expect(EchoMeter().echo(mic: me, system: call).strength < EchoRemover.heardEcho)
    }

    /// Sends blocks through and returns the mic as it came out.
    private func run(_ remover: inout EchoRemover, _ mic: [Float], _ system: [Float]) async throws -> [Float] {
        var out: [Float] = []
        for start in stride(from: 0, to: mic.count, by: Speech.block) {
            let block = start..<(start + Speech.block)
            out += try await remover.clean(mic: Array(mic[block]), system: Array(system[block]))
        }
        return out
    }

    @Test func headphonesTurnItOffAndSpeakersTurnItOnAgain() async throws {
        let speech = FakeSpeech()
        var remover = EchoRemover(engine: speech)
        let count = 40 * Speech.block
        let me = noise(count, seed: 3)
        let call = noise(count, seed: 4)
        let out = try await run(&remover, me, call) + remover.finish()
        #expect(remover.isOnHeadphones)
        #expect(out.count == count)
        // The last part is the mic itself.
        #expect(out.suffix(10 * Speech.block) == me.suffix(10 * Speech.block))

        let echo = zip(me, call).map { $0 + $1 / 2 }
        let cleaned = try await run(&remover, echo, call) + remover.finish()
        #expect(!remover.isOnHeadphones)
        #expect(cleaned.count == count)
        // Nothing moved while the model was switched on.
        let difference = zip(cleaned, me).dropFirst(3 * Speech.block).map { abs($0 - $1) }.max() ?? 1
        #expect(difference < 0.001)
    }

    @Test func aSilentCallLeavesTheMicAlone() async throws {
        let speech = FakeSpeech()
        var remover = EchoRemover(engine: speech)
        let me = noise(20 * Speech.block, seed: 5)
        #expect(try await run(&remover, me, [Float](repeating: 0, count: me.count)) == me)
        #expect(speech.cancellers == 0)
    }
}

@Suite struct RecordingReaderTests {
    @Test func readsAGrowingFileInStepWithTheRecording() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = try CafWriter(url: RecordingFiles.url(for: .mic, in: folder))
        try writer.append(tone(1, rate: 48_000))
        // Not closed, like a recording that is going on or one whose app was killed.
        let reader = try RecordingReader(folder: folder)
        #expect(reader.sources == [.mic])
        #expect(reader.length == 16_000)
        let expected = tone(1, rate: 16_000)
        let whole = try reader.samples(.mic, from: 0, count: 16_000)
        #expect(zip(whole[100..<15_900], expected[100..<15_900]).allSatisfy { abs($0 - $1) < 0.002 })
        // Pieces join without a seam.
        let pieces = try reader.samples(.mic, from: 0, count: 5_000) + reader.samples(.mic, from: 5_000, count: 11_000)
        #expect(pieces == whole)

        try writer.append(tone(1, rate: 48_000, from: 1))
        #expect(reader.length == 32_000)
        #expect(try Speech.rms(reader.samples(.mic, from: 20_000, count: 4_000)) > 0.35)
        #expect(try reader.samples(.mic, from: 40_000, count: 100) == [Float](repeating: 0, count: 100))
    }

    @Test func soundsTooHighForSpeechDoNotFoldBack() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = try CafWriter(url: RecordingFiles.url(for: .system, in: folder))
        try writer.append(tone(1, rate: 48_000, hertz: 11_000))
        let samples = try RecordingReader(folder: folder).samples(.system, from: 1_000, count: 14_000)
        #expect(Speech.rms(samples) < 0.002)
    }

    @Test func anEmptyFolderIsAnError() {
        #expect(throws: CocoaError.self) { try RecordingReader(folder: temporaryFolder()) }
    }
}

@Suite struct LiveTranscriptTests {
    let time = ManualTime(1_000)
    let devices = FakeDevices()
    let folder = temporaryFolder()
    let speech = FakeSpeech()

    private func recorder(_ loadEngine: @escaping SpeechLoader) -> CaptureRecorder {
        var timing = CaptureTiming()
        timing.now = { [time] in time.now }
        timing.poll = .milliseconds(2)
        timing.settle = .milliseconds(2)
        timing.level = .milliseconds(10)
        timing.drain = .milliseconds(20)
        return CaptureRecorder(devices: devices, timing: timing, loadEngine: loadEngine)
    }

    private func play(_ source: AudioSource, seconds: Double) async throws {
        #expect(await eventually { !devices.opened(source).isEmpty })
        let device = try #require(devices.opened(source).last)
        let start = time.now
        time.advance(seconds)
        feed(device.deliver, from: start, seconds: seconds, rate: 48_000)
    }

    private func segments(_ log: EventLog) -> [HeardSegment] {
        log.all.compactMap { if case .segment(let heard) = $0 { heard } else { nil } }
    }

    @Test func draftsGrowAndTheStreamEndsAfterTheLastWords() async throws {
        let recorder = recorder { [speech] in speech }
        let log = EventLog(try await recorder.start(RecordingRequest(meetingID: "m", folder: folder)))
        // The transcript is a little behind on purpose, so play on in small steps.
        for _ in 0..<8 {
            try await play(.mic, seconds: 0.5)
            try await Task.sleep(for: .milliseconds(250))
        }
        #expect(await eventually { !segments(log).isEmpty })
        #expect(segments(log).allSatisfy { !$0.isFinal && $0.source == .mic })
        #expect(try await recorder.stop() == 4_000)
        #expect(await eventually { log.hasEnded })
        let last = try #require(segments(log).last)
        #expect(last.isFinal)
        #expect(last.startMs == 0)
        #expect((3_500...4_300).contains(last.endMs))
        #expect(segments(log).count { $0.isFinal } == 1)
        guard case .segment = log.all.last else { return #expect(Bool(false), "Words come last") }

        // The saved files give the same words again.
        var later: [RecorderEvent] = []
        for try await event in recorder.finishTranscript(in: folder) { later.append(event) }
        #expect(later == [.segment(last)])
    }

    @Test func withoutAModelTheRecordingGoesOn() async throws {
        let recorder = recorder { throw RecorderFailure.code(.modelUnavailable) }
        let log = EventLog(try await recorder.start(RecordingRequest(meetingID: "m", folder: folder)))
        #expect(await eventually { log.count(.error(.modelUnavailable)) == 1 })
        try await play(.mic, seconds: 1)
        #expect(await eventually { !log.levels(.mic).isEmpty })
        #expect(!log.hasEnded)
        #expect(try await recorder.stop() == 1_000)
        #expect(await eventually { log.hasEnded })
        #expect(log.count(.error(.modelUnavailable)) == 1)
        #expect(try read(RecordingFiles.url(for: .mic, in: folder)).rms(0, 1) > 0.3)
        await #expect(throws: RecorderFailure.code(.modelUnavailable)) {
            for try await _ in recorder.finishTranscript(in: folder) {}
        }
    }
}

@Suite struct SpeechModelTests {
    @Test func aMissingModelIsNeverDownloadedByItself() async {
        let folder = temporaryFolder()
        await #expect(throws: RecorderFailure.code(.modelUnavailable)) {
            _ = try await SpeechModels(folder: folder).engine()
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aFailedDownloadIsExplained() {
        let offline = URLError(.notConnectedToInternet)
        #expect(SpeechModelError(offline) == .offline)
        #expect(SpeechModelError(URLError(.timedOut)) == .serverBusy)
        #expect(SpeechModelError(POSIXError(.ENOSPC)) == .diskFull)
        #expect(SpeechModelError(CocoaError(.fileWriteOutOfSpace)) == .diskFull)
        #expect(SpeechModelError(SpeechModelError.damaged) == .damaged)
        #expect(SpeechModelError.offline.localizedDescription.hasPrefix("The speech model could not be downloaded"))
    }
}
