import Foundation

// MARK: - Alifbo (eski: sh, ch, o', g'  |  yangi: ş, ç, ö, ğ)

enum Alphabet: String, CaseIterable {
    case old, new

    private static let key = "alphabet"
    static var current: Alphabet {
        get { Alphabet(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .old }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    var title: String { self == .old ? "Eski alifbo (sh, ch, o', g')" : "Yangi alifbo (ş, ç, ö, ğ)" }
    var short: String { self == .old ? "eski: sh, o'" : "yangi: ş, ö" }
    var other: Alphabet { self == .old ? .new : .old }

    /// TinyASR matnni yangi alifboda qaytaradi; kerak bo'lsa eskisiga o'giradi.
    func apply(_ s: String) -> String {
        let text = s.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\u{02BC}", with: "'")   // tutuq belgisi
        guard self == .old else { return text }
        let map: [Character: String] = ["ş": "sh", "ç": "ch", "ö": "o'", "ğ": "g'",
                                        "Ş": "Sh", "Ç": "Ch", "Ö": "O'", "Ğ": "G'"]
        let chars = Array(text)
        var out = ""
        for (i, c) in chars.enumerated() {
            guard let r = map[c] else { out.append(c); continue }
            // BOSH HARFLI so'z ichida: Ş -> SH (Sh emas)
            let next = i + 1 < chars.count && chars[i + 1].isLetter ? chars[i + 1] : nil
            let prev = i > 0 && chars[i - 1].isLetter ? chars[i - 1] : nil
            let caps = c.isUppercase && (next ?? prev)?.isUppercase == true
            out += caps ? r.uppercased() : r
        }
        return out
    }
}

// MARK: - TinyASR (o'zbekcha model) yadrosi

final class Engine {
    static let shared = Engine()
    private var models: OpaquePointer?            // faqat q ichida
    private let q = DispatchQueue(label: "rubai.engine", qos: .userInitiated)
    private let dir = NSHomeDirectory() + "/rubai-stt/models/"

    private func load() -> Bool {
        if models != nil { return true }
        var err = [CChar](repeating: 0, count: 512)
        models = tinyasr_load_file(dir + "uz.tzf", dir + "silero_vad.onnx", &err, err.count)
        guard models != nil else {
            NSLog("[rubai] model yuklanmadi: \(String(cString: err))")
            return false
        }
        var cores: Int32 = 0                       // tezkor (performance) yadrolar soni
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) != 0 || cores < 1 { cores = 4 }
        tinyasr_set_threads(models, UInt32(cores))
        return true
    }

    // MARK: jonli sessiya — hamma holat faqat q ichida

    private var session: OpaquePointer?
    private var pending: [Float] = []
    private var committed: [String] = []
    private var onUpdate: (([String], [String]) -> Void)?
    private let chunk = 320                       // 20 ms: model bo'lagi to'lishi bilan hisoblanadi

    private struct Word: Decodable { let text: String; let join: Bool? }
    private struct Event: Decodable { let type: String; let words, open, tail: [Word]? }

    /// Har o'zgarishda asosiy oqimda onUpdate(yakuniy so'zlar, hali o'zgarishi mumkin bo'lganlari).
    func begin(_ onUpdate: @escaping ([String], [String]) -> Void) {
        q.async {
            self.endSession()
            self.onUpdate = onUpdate
            guard self.load() else { return }
            var err = [CChar](repeating: 0, count: 512)
            self.session = tinyasr_session_new(self.models, "uz-Latn", nil, 0, 0, &err, err.count)
            if self.session == nil { NSLog("[rubai] sessiya ochilmadi: \(String(cString: err))") }
        }
    }

    /// 16kHz mono float32
    func push(_ samples: [Float]) {
        q.async {
            guard self.session != nil else { return }
            self.pending += samples
            var i = 0
            while self.pending.count - i >= self.chunk {
                let json = self.pending.withUnsafeBufferPointer {
                    tinyasr_session_push(self.session, $0.baseAddress! + i, self.chunk)
                }
                self.handle(json)
                i += self.chunk
            }
            self.pending.removeFirst(i)
        }
    }

    /// Yakuniy so'zlar. nil = model ochilmadi, [] = nutq topilmadi.
    func finish(_ done: @escaping ([String]?) -> Void) {
        q.async {
            var result: [String]?
            if self.session != nil {
                if !self.pending.isEmpty {
                    self.handle(self.pending.withUnsafeBufferPointer {
                        tinyasr_session_push(self.session, $0.baseAddress, $0.count)
                    })
                }
                self.handle(tinyasr_session_finish(self.session))
                result = self.committed
            }
            self.endSession()
            DispatchQueue.main.async { done(result) }
        }
    }

    private func handle(_ json: UnsafePointer<CChar>?) {
        guard let json = json else { return }
        let s = String(cString: json)
        guard s != "[]" else { return }
        guard let events = try? JSONDecoder().decode([Event].self, from: Data(s.utf8)) else {
            NSLog("[rubai] natijani o'qib bo'lmadi"); return
        }
        var open: [String] = [], changed = false
        for e in events {
            switch e.type {
            case "commit": Self.append(e.words, to: &committed); open = []; changed = true
            case "replace": committed = []; Self.append(e.words, to: &committed); open = []; changed = true
            case "partial": open = []; Self.append((e.open ?? []) + (e.tail ?? []), to: &open); changed = true
            default: break
            }
        }
        if changed, let cb = onUpdate {
            let c = committed
            DispatchQueue.main.async { cb(c, open) }
        }
    }

    private static func append(_ words: [Word]?, to list: inout [String]) {
        for w in words ?? [] {
            if w.join == true, let last = list.popLast() { list.append(last + w.text) } else { list.append(w.text) }
        }
    }

    private func endSession() {
        tinyasr_session_free(session)
        session = nil; onUpdate = nil; pending = []; committed = []
    }

    func unload() { q.async { self.free() } }
    func unloadAndWait() { q.sync { self.free() } }
    private func free() { endSession(); tinyasr_free(models); models = nil }
}

// MARK: - Jonli matnni barqarorlashtirish

/// Yangi so'zlar va oxirgi 2 so'z ichidagi tuzatishlar darhol chiqadi (kechikish ~0,2 s).
/// Undan chuqurroq o'zgarish ketma-ket ikki natijada tasdiqlansagina qo'llanadi —
/// aks holda butun gap qayta-qayta o'chirilib yozilardi.
struct LiveText {
    private static let freeDepth = 2
    private var previous: [String] = []
    private(set) var words: [String] = []

    mutating func update(committed: [String], open: [String]) {
        var now = committed + open
        if !open.isEmpty, let last = now.popLast() {       // oxirgi so'zdagi nuqta vaqtinchalik
            var w = last
            while let c = w.last, ".,?!…".contains(c) { w.removeLast() }
            if !w.isEmpty { now.append(w) }
        }
        defer { previous = now }
        if words.count - Self.common(now, words) <= Self.freeDepth { words = now; return }
        let stable = Array(now.prefix(max(Self.common(now, previous), committed.count)))
        if !words.starts(with: stable) { words = stable }
    }

    private static func common(_ a: [String], _ b: [String]) -> Int {
        zip(a, b).prefix { $0 == $1 }.count
    }

    mutating func finish(_ final: [String]) { words = final }
}
