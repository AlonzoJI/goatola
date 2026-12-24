import Foundation
import GoatolaAudio
import GoatolaKit

/// Commands that only touch files and the speech model. They need no permission, so they run without the recorder app.
enum Transcribing {
    static func getModel() async -> Int32 {
        do {
            var shown = -1
            for try await progress in CaptureRecorder().prepareSpeechModel() where Int(progress * 100) > shown {
                shown = Int(progress * 100)
                Swift.print(#"{"percent":\#(shown),"type":"model"}"#)
                fflush(stdout)
            }
            return 0
        } catch {
            print(Reply.failed(error.localizedDescription))
            return 1
        }
    }

    static func transcribe(_ folder: String) async -> Int32 {
        let started = ContinuousClock.now
        do {
            for try await event in CaptureRecorder().finishTranscript(in: URL(filePath: folder)) { print(event) }
        } catch RecorderFailure.code(.modelUnavailable) {
            print(Reply.failed("The speech model is not ready. Run the model command first"))
            return 1
        } catch {
            print(Reply.failed(error.localizedDescription))
            return 1
        }
        let took = ContinuousClock.now - started
        print(Reply.transcribed(seconds: took / .seconds(1), cpuSeconds: cpuSeconds, peakMB: peakMB))
        return 0
    }

    private static var cpuSeconds: Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return [usage.ru_utime, usage.ru_stime].reduce(0) { $0 + Double($1.tv_sec) + Double($1.tv_usec) / 1e6 }
    }

    /// The number Activity Monitor shows as memory, at its highest.
    private static var peakMB: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Int(info.ledger_phys_footprint_peak) / 1_048_576 : 0
    }

    private static func print(_ value: some Encodable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        guard let line = try? encoder.encode(value) else { return }
        Swift.print(String(decoding: line, as: UTF8.self))
        fflush(stdout)
    }
}
