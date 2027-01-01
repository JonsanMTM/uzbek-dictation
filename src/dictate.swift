import SwiftUI
import AVFoundation
import AppKit
import Carbon.HIToolbox
import ApplicationServices

// MARK: - Mikrofon (16kHz mono float32)

// AVAudioEngine o'rniga AVCaptureSession: audio qurilma almashganda/uzilganda
// AVAudioEngine.inputNode asosiy oqimni cheksiz qotirib qo'yardi.
final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private var session: AVCaptureSession?
    private let sessionQ = DispatchQueue(label: "rubai.capture.session")
    private let sampleQ = DispatchQueue(label: "rubai.capture.samples")
    var onChunk: (([Float]) -> Void)?          // sampleQ ichida chaqiriladi; start() dan oldin beriladi
    // Quyidagilar faqat asosiy oqimda o'zgaradi
    private(set) var isRecording = false
    private(set) var isBusy = false            // ishga tushish / to'xtash jarayonida

    func start(_ cb: @escaping (Bool) -> Void) {
        isBusy = true
        let finish: (Bool) -> Void = { ok in
            DispatchQueue.main.async {
                self.isBusy = false
                self.isRecording = ok
                cb(ok)
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: sessionQ.async { finish(self.begin()) }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                self.sessionQ.async { finish(ok && self.begin()) }
            }
        default: finish(false)
        }
    }

    private func begin() -> Bool {
        // Har yozishda yangi sessiya — hozirgi standart mikrofon olinadi
        guard let dev = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: dev) else { return false }
        let s = AVCaptureSession()
        let out = AVCaptureAudioDataOutput()
        out.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        guard s.canAddInput(input), s.canAddOutput(out) else { return false }
        s.addInput(input)
        s.addOutput(out)
        out.setSampleBufferDelegate(self, queue: sampleQ)
        s.startRunning()
        guard s.isRunning else { return false }
        session = s
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(sb) else { return }
        let n = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
        guard n > 0 else { return }
        var chunk = [Float](repeating: 0, count: n)
        let st = CMBlockBufferCopyDataBytes(block, atOffset: 0,
                                            dataLength: n * MemoryLayout<Float>.size,
                                            destination: &chunk)
        if st == kCMBlockBufferNoErr { onChunk?(chunk) }
    }

    func stop(_ cb: @escaping () -> Void) {
        guard isRecording else { cb(); return }
        isRecording = false
        isBusy = true
        sessionQ.async {
            self.session?.stopRunning()
            self.session = nil
            self.sampleQ.sync {}                   // oxirgi bo'laklar yetib borsin
            DispatchQueue.main.async { self.isBusy = false; cb() }
        }
    }
}

// MARK: - Suzuvchi overlay oyna (fokusni o'g'irlamaydi)

final class Overlay {
    private var panel: NSPanel?
    private let icon = NSTextField(labelWithString: "")
    private let label = NSTextField(labelWithString: "")
    private let W: CGFloat = 300
    private let H: CGFloat = 56

    func show(_ text: String, recording: Bool) {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                            styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true

            // HUD orqa fon (blur)
            let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: W, height: H))
            bg.material = .hudWindow
            bg.blendingMode = .behindWindow
            bg.state = .active
            bg.wantsLayer = true
            bg.layer?.cornerRadius = 14
            bg.layer?.masksToBounds = true

            // ikona — vertikal markazda
            icon.font = .systemFont(ofSize: 20)
            icon.isBezeled = false; icon.isEditable = false; icon.drawsBackground = false
            icon.alignment = .center
            icon.frame = NSRect(x: 16, y: (H - 26) / 2, width: 26, height: 26)

            // matn — vertikal markazda
            label.font = .systemFont(ofSize: 14, weight: .semibold)
            label.textColor = .labelColor
            label.isBezeled = false; label.isEditable = false; label.drawsBackground = false
            label.alignment = .left
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: 50, y: (H - 18) / 2, width: W - 66, height: 18)

            bg.addSubview(icon)
            bg.addSubview(label)
            p.contentView = bg
            panel = p
        }
        icon.stringValue = recording ? "🔴" : "✍️"
        label.stringValue = text
        if let scr = NSScreen.main {
            let f = scr.visibleFrame
            panel!.setFrameOrigin(NSPoint(x: f.midX - W / 2, y: f.minY + 140))
        }
        panel!.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }
}

// MARK: - Matnni kursor turgan joyga jonli yozish

/// Matnni klaviatura hodisalari bilan yozadi va model fikrini o'zgartirsa, oxirini o'chirib tuzatadi.
/// Foydalanuvchi aralashsa (bosdi, yozdi, oynani almashtirdi) avvalgi matnga qaytib tegmaydi.
final class Typist {
    static let marker: Int64 = 0x52535454          // o'zimiz yuborgan hodisalar belgisi
    private let q = DispatchQueue(label: "rubai.typist", qos: .userInteractive)
    private let source: CGEventSource? = {
        // privateState: bosib turilgan ⌃⌥ yozilayotgan harflarga qo'shilmaydi
        let s = CGEventSource(stateID: .privateState)
        s?.localEventsSuppressionInterval = 0
        return s
    }()
    private var typed = ""                         // tuzatish mumkin bo'lgan matn
    private var skip = 0                           // "muzlatilgan" so'zlar soni
    private var count = 0                          // hozirgacha yozilgan so'zlar

    func reset() { typed = ""; skip = 0; count = 0 }

    func freeze() {
        guard count > skip else { return }
        skip = count; typed = ""
    }

    func set(_ words: [String]) {
        let rest = words.dropFirst(skip).joined(separator: " ")
        let target = skip > 0 && !rest.isEmpty ? " " + rest : rest
        count = max(words.count, skip)
        let edit = Typist.edit(from: typed, to: target)
        typed = target
        send(delete: edit.delete, insert: edit.insert)
    }

    /// Keyingi gap yopishib qolmasligi uchun oxirida bo'sh joy
    func finish() { send(delete: 0, insert: " "); reset() }

    static func edit(from old: String, to new: String) -> (delete: Int, insert: String) {
        let common = zip(old, new).prefix { $0 == $1 }.count
        return (old.count - common, String(new.dropFirst(common)))
    }

    private func send(delete: Int, insert: String) {
        guard delete > 0 || !insert.isEmpty else { return }
        q.async {
            for _ in 0..<delete { self.key(CGKeyCode(kVK_Delete), nil) }
            var part: [UniChar] = []               // bitta hodisaga ko'pi bilan 20 ta UTF-16 belgi
            for c in insert {
                let u = Array(String(c).utf16)
                if part.count + u.count > 20 { self.key(0, part); part = [] }
                part += u
            }
            if !part.isEmpty { self.key(0, part) }
        }
    }

    private func key(_ code: CGKeyCode, _ text: [UniChar]?) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
            if let t = text { e.keyboardSetUnicodeString(stringLength: t.count, unicodeString: t) }
            e.flags = []
            e.setIntegerValueField(.eventSourceUserData, value: Typist.marker)
            e.post(tap: .cgAnnotatedSessionEventTap)
        }
        usleep(1500)                               // ba'zi ilovalar juda tez hodisalarni tashlab yuboradi
    }
}

// MARK: - Global hotkey (Carbon) -> Notification

extension Notification.Name {
    static let rubaiHotkey = Notification.Name("rubaiHotkey")
    static let rubaiAlphabet = Notification.Name("rubaiAlphabet")
}

private enum HotKeyID { static let dictate: UInt32 = 1, alphabet: UInt32 = 2 }

private func hotkeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ ud: UnsafeMutableRawPointer?) -> OSStatus {
    var id = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                      nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
    NotificationCenter.default.post(name: id.id == HotKeyID.alphabet ? .rubaiAlphabet : .rubaiHotkey, object: nil)
    return noErr
}

final class HotKey {
    private var refs: [EventHotKeyRef?] = []
    func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let s1 = InstallEventHandler(GetApplicationEventTarget(), hotkeyHandler, 1, &spec, nil, nil)
        // ⌃⌥D — diktovka, ⌃⌥A — alifboni almashtirish
        for (key, num) in [(kVK_ANSI_D, HotKeyID.dictate), (kVK_ANSI_A, HotKeyID.alphabet)] {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x52535454), id: num) // 'RSTT'
            let s2 = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), id,
                                         GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
            NSLog("[rubai] hotkey \(num) register: handler=\(s1) hotkey=\(s2) (0 = OK)")
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let rec = Recorder()
    private let overlay = Overlay()
    private let hotkey = HotKey()
    private var idleTimer: Timer?

    private enum Phase { case idle, starting, recording, finishing }
    private var phase = Phase.idle
    private var held = false                   // ⌃⌥ bosib turib yozilyapti
    private var stopRequested = false          // mikrofon ochilguncha qo'yib yuborildi
    private var holdTimer: Timer?              // ⌃⌥ bosildi, lekin hali boshlanmadi
    private var releaseTimer: Timer?
    private var live = LiveText()
    private let typist = Typist()
    private var canType = false
    private var alphabetItems: [NSMenuItem] = []
    private var overlayToken = 0               // eskirgan "yashirish" yangi xabarni o'chirmasligi uchun

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu-bar (Dock'da yo'q)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Diktovka")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Diktovka  (⌃⌥D yoki ⌃⌥ bosib turing)", action: #selector(toggle), keyEquivalent: ""))
        menu.addItem(.separator())
        for a in Alphabet.allCases {
            let item = NSMenuItem(title: a.title, action: #selector(pickAlphabet(_:)), keyEquivalent: "")
            item.representedObject = a.rawValue
            alphabetItems.append(item)
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem(title: "Alifboni almashtirish  (⌃⌥A)", action: #selector(switchAlphabet), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Accessibility ruxsatini ochish", action: #selector(openAX), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Chiqish", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
        setAlphabet(.current)

        hotkey.register()
        NotificationCenter.default.addObserver(self, selector: #selector(toggle), name: .rubaiHotkey, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(switchAlphabet), name: .rubaiAlphabet, object: nil)

        // Accessibility tekshiruvi (kerak bo'lsa so'raydi)
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        installMonitors()
    }

    // MARK: ⌃⌥ ni bosib turish

    /// Global kuzatuv faqat Accessibility ruxsati bilan ishlaydi — ruxsat berilguncha kutamiz.
    private func installMonitors() {
        guard AXIsProcessTrusted() else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.installMonitors() }
            return
        }
        NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.flagsChanged(e.modifierFlags) }
        NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] e in
            if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Typist.marker { return }
            self?.holdTimer?.invalidate()          // ⌃⌥ + boshqa tugma: bu diktovka emas
            self?.typist.freeze()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.typist.freeze() }
        NSLog("[rubai] klaviatura kuzatuvi yoqildi")
    }

    private func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        holdTimer?.invalidate()
        guard phase == .idle,
              flags.intersection([.control, .option, .command, .shift, .function]) == [.control, .option] else { return }
        // Qisqa kutish: ⌃⌥D, ⌃⌥A va boshqa ilovalarning ⌃⌥ tugmalariga xalaqit bermaslik uchun
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            guard let self = self, self.phase == .idle, self.keysHeld else { return }
            self.begin(held: true)
            self.releaseTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
                guard let self = self, self.held else { t.invalidate(); return }
                if !self.keysHeld { t.invalidate(); self.stop() }
            }
        }
    }

    /// Klaviaturadagi haqiqiy holat (o'zimiz yuborgan hodisalar ta'sir qilmaydi)
    private var keysHeld: Bool {
        CGEventSource.flagsState(.hidSystemState).isSuperset(of: [.maskControl, .maskAlternate])
    }

    @objc private func openAX() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private func setAlphabet(_ a: Alphabet) {
        Alphabet.current = a
        for item in alphabetItems { item.state = item.representedObject as? String == a.rawValue ? .on : .off }
    }

    @objc private func pickAlphabet(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let a = Alphabet(rawValue: raw) else { return }
        setAlphabet(a)
        alphabetChanged()
    }

    // Yozish paytida ham ishlaydi: shu sessiyada yozilgan matn ham yangi tanlovga o'giriladi
    @objc private func switchAlphabet() {
        holdTimer?.invalidate()
        setAlphabet(Alphabet.current.other)
        alphabetChanged()
    }

    private func alphabetChanged() {
        switch phase {
        case .idle: flash("Alifbo — \(Alphabet.current.short)")
        case .recording: showRecording(); typeLive()
        default: break
        }
    }

    private func typeLive() {
        if canType { typist.set(live.words.map(Alphabet.current.apply)) }
    }

    private func showRecording() { show("Yozilmoqda… (\(Alphabet.current.short))", recording: true) }

    private func show(_ text: String, recording: Bool) {
        overlayToken += 1
        overlay.show(text, recording: recording)
    }

    private func flash(_ text: String, seconds: Double = 1.5) {
        show(text, recording: false)
        let token = overlayToken
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if self?.overlayToken == token { self?.overlay.hide() }
        }
    }

    @objc private func toggle() {
        NSLog("[rubai] toggle fired")
        holdTimer?.invalidate()
        switch phase {
        case .idle: begin(held: false)
        case .starting, .recording:
            if held { held = false } else { stop() }   // bosib turib D bosildi: qo'lsiz davom etadi
        case .finishing: break
        }
    }

    private func begin(held: Bool) {
        phase = .starting
        self.held = held
        stopRequested = false
        idleTimer?.invalidate()
        live = LiveText()
        typist.reset()
        canType = AXIsProcessTrusted()
        Engine.shared.begin { [weak self] committed, open in
            guard let self = self, self.phase != .idle else { return }
            self.live.update(committed: committed, open: open)
            self.typeLive()
        }
        rec.onChunk = { Engine.shared.push($0) }
        rec.start { [weak self] ok in
            guard let self = self else { return }
            NSLog("[rubai] record start ok=\(ok)")
            guard ok else {
                self.phase = .idle
                self.held = false
                Engine.shared.finish { _ in }
                self.flash("Mikrofon ochilmadi (ruxsat?)")
                return
            }
            self.phase = .recording
            self.showRecording()
            if self.stopRequested { self.stop() }
        }
    }

    private func stop() {
        guard phase == .recording else { stopRequested = true; return }
        phase = .finishing
        held = false
        show("Yakunlanmoqda…", recording: false)
        rec.stop { [weak self] in
            Engine.shared.finish { words in self?.finished(words) }
        }
    }

    private func finished(_ words: [String]?) {
        phase = .idle
        scheduleIdleUnload()
        NSLog("[rubai] natija: so'zlar=\(words?.count ?? -1)")
        guard let words = words else { flash("Model ochilmadi (setup.sh)"); return }
        live.finish(words)
        if words.isEmpty { typeLive(); flash("Nutq eshitilmadi"); return }
        if canType {
            typeLive()
            typist.finish()
            overlay.hide()
        } else {                                   // ruxsat yo'q — matn yo'qolmasin
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(words.map(Alphabet.current.apply).joined(separator: " "), forType: .string)
            flash("Ruxsat yo'q — ⌘V bosing", seconds: 4)
        }
    }

    private func scheduleIdleUnload() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { _ in
            Engine.shared.unload()   // 3 daqiqa ishlatilmasa RAM bo'shaydi
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ n: Notification) { Engine.shared.unloadAndWait() }
}

@main
enum Main {
    private static let delegate = AppDelegate()
    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}
