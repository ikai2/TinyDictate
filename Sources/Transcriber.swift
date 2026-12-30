import Darwin
import Foundation

/// Thin wrapper around the tinyasr C API (include/tinyasr.h).
final class Transcriber {
    /// The languages the app offers and the bundled pack that has each. The packs know more
    /// codes (en.tzf: ru, uk; ar.tzf: standard and other dialects); they are never exposed.
    private static let packs = [("en", "en.tzf"), ("ar-EG", "ar.tzf")]
    private var models: [String: OpaquePointer] = [:]
    private let beam: UInt32

    init(modelDir: URL, threads: UInt32, beam: UInt32 = 8) {
        self.beam = beam
        let vad = modelDir.appendingPathComponent("silero_vad.onnx").path
        let para = modelDir.appendingPathComponent("tinypar.tpar").path
        var err = [CChar](repeating: 0, count: 512)
        for (lang, file) in Self.packs {
            guard let m = tinyasr_load_file(modelDir.appendingPathComponent(file).path, vad, &err, 512) else {
                fputs("tinyasr load failed (\(file)): \(String(cString: err))\n", stderr)
                continue
            }
            if tinyasr_set_para_file(m, para, &err, 512) == 0 {
                fputs("tinypar load failed (continuing): \(String(cString: err))\n", stderr)
            }
            tinyasr_set_threads(m, max(1, threads))
            models[lang] = m
        }
    }

    deinit { models.values.forEach { tinyasr_free($0) } }

    var languages: [String] { Self.packs.map(\.0).filter { models[$0] != nil } }

    /// Transcribe 16 kHz mono floats. `lang` must be one code of `languages`.
    /// `contextTitle` (e.g. the focused window's title) and `contextText`
    /// (text around the caret) are handed to tinyasr's context biasing, which
    /// nudges recognition toward the names they contain.
    func transcribe(_ samples: [Float], lang: String, contextTitle: String? = nil,
                    contextText: String? = nil, contextScore: Float = 0,
                    vocabulary: [String] = []) -> String? {
        guard let m = models[lang], !samples.isEmpty else { return nil }
        var err = [CChar](repeating: 0, count: 512)
        guard let f = tinyasr_file_new(m, lang, beam, &err, 512) else {
            fputs("tinyasr_file_new failed: \(String(cString: err))\n", stderr)
            return nil
        }
        defer { tinyasr_file_free(f) }
        let title = (contextTitle?.isEmpty ?? true) ? nil : contextTitle
        let text = (contextText?.isEmpty ?? true) ? nil : contextText
        let names = vocabulary.isEmpty ? nil : vocabulary.joined(separator: "\n")
        if title != nil || text != nil || names != nil {
            tinyasr_file_set_context(f, title, text, names, contextScore)
        }
        // Silence padding: tinyasr's VAD and end-of-turn head need a little
        // silence around a very short utterance to decode it ("Cool.", "Hi"
        // otherwise come back empty), and a trailing pause lets a finished
        // sentence close with "." instead of "...".
        let lead = [Float](repeating: 0, count: 4800)   // 0.3 s
        lead.withUnsafeBufferPointer { buf in
            tinyasr_file_push(f, buf.baseAddress, buf.count)
        }
        samples.withUnsafeBufferPointer { buf in
            tinyasr_file_push(f, buf.baseAddress, buf.count)
        }
        let tail = [Float](repeating: 0, count: 9600)   // 0.6 s
        tail.withUnsafeBufferPointer { buf in
            tinyasr_file_push(f, buf.baseAddress, buf.count)
        }
        tinyasr_file_finish(f)

        var pieces: [String] = []
        while let json = tinyasr_file_next(f) {
            let s = String(cString: json)
            guard let data = s.data(using: .utf8),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            for obj in arr {
                if let t = obj["text"] as? String, !t.isEmpty { pieces.append(t) }
            }
        }
        return pieces.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
