#if PANEL_LIGHTS
import AppKit

// Match the panel's LED command, not its current pad or the displayed color.
// SEQ uses its own correction for equal R/G. Green pulses never enter this path.
enum WarmPad: Int, CaseIterable {
    case orange, yellow
    static func identify(_ raw: NSColor, seq: Bool) -> WarmPad? {
        let r = Int((raw.redComponent * 127).rounded())
        let g = Int((raw.greenComponent * 127).rounded())
        guard raw.blueComponent == 0, r > 0, g > 0 else { return nil }
        if r == g { return seq ? nil : .yellow }
        // 127/59/0 and scaled, rounded versions of that same signal.
        if abs(127 * g - 59 * r) <= 63 { return .orange }
        return nil
    }
    var original: PadTone {
        PadTone(hue: self == .orange ? 60 * 59.0 / 127 : 60, saturation: 100, brightness: 100)
    }
}

struct PadTone: Codable, Equatable {
    var hue, saturation, brightness: Double
    var valid: Bool {
        (0...90).contains(hue) && (0...100).contains(saturation) && (5...100).contains(brightness)
    }
    // Hue runs from red through yellow to yellow-green. Keep the raw dim
    // envelope, even while the Mac's brightness setting is being changed.
    func color(level: CGFloat = 1) -> NSColor {
        let v = level * CGFloat(brightness / 100)
        let s = CGFloat(saturation / 100)
        let h = CGFloat(hue / 60)
        return NSColor(srgbRed: v * (1 - s * max(0, h - 1)),
                       green: v * (1 - s * max(0, 1 - h)), blue: v * (1 - s), alpha: 1)
    }
}

struct PadPalette: Codable, Equatable {
    static let key = "lights.warmPads.v1"
    var orange = PadTone(hue: 44, saturation: 100, brightness: 100)
    var yellow = WarmPad.yellow.original
    subscript(_ which: WarmPad) -> PadTone {
        get { which == .orange ? orange : yellow }
        set { if which == .orange { orange = newValue } else { yellow = newValue } }
    }
    static func load(_ defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(Self.self, from: data),
              stored.orange.valid, stored.yellow.valid else { return Self() }
        return stored
    }
    func store(_ defaults: UserDefaults) -> Bool {
        guard orange.valid, yellow.valid, let data = try? JSONEncoder().encode(self) else { return false }
        defaults.set(data, forKey: Self.key)
        return Self.load(defaults) == self
    }
    static var current: Self = {
        if CommandLine.arguments.contains("--check-replay") || CommandLine.arguments.contains("--check-panel") {
            return Self()
        }
        return load(.standard)
    }()
}

private final class RimComparison: NSView {
    override var isFlipped: Bool { true }
    var original = WarmPad.orange.original
    var adjusted = PadPalette.current.orange
    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.035, green: 0.053, blue: 0.10, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        let labels: [NSAttributedString.Key:Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(white: 0.86, alpha: 1)
        ]
        for (index,tone) in [original,adjusted].enumerated() {
            let center = bounds.width * (index == 0 ? 0.25 : 0.75)
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: center - 40, yBy: 15)
            transform.scale(by: 0.5)
            transform.concat()
            let frame = CGRect(x: 0, y: 0, width: 160, height: 161)
            let face = NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 3), xRadius: 8, yRadius: 8)
            NSGradient(starting: NSColor(white: 0.46, alpha: 1),
                       ending: NSColor(white: 0.56, alpha: 1))?.draw(in: face, angle: 90)
            HardwareView.drawPadRim(frame, color: tone.color())
            NSGraphicsContext.restoreGraphicsState()
            let text = (index == 0 ? "Original" : "Adjusted") as NSString
            text.draw(at: NSPoint(x: center - text.size(withAttributes: labels).width/2, y: 107),
                      withAttributes: labels)
        }
    }
}

// Preview-only changes live in memory until Save. No writes to the MPC.
final class PadCalibration: NSObject, NSWindowDelegate {
    static let shared = PadCalibration()
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 338, height: 440),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let choice = NSSegmentedControl(labels: ["Orange", "Yellow"], trackingMode: .selectOne,
                                             target: nil, action: nil)
    private let activity = NSTextField(labelWithString: "")
    private let preview = RimComparison()
    private var sliders: [NSSlider] = []
    private var values: [NSTextField] = []
    private var saved = PadPalette.current
    private var settings = UserDefaults.standard
    private var selected: WarmPad { WarmPad(rawValue: choice.selectedSegment) ?? .orange }
    private var refresh: Timer?

    private override init() {
        super.init()
        panel.title = "Pad Colors"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        NotificationCenter.default.addObserver(self, selector: #selector(parentClosing(_:)),
                                              name: NSWindow.willCloseNotification, object: win)
        panel.appearance = NSAppearance(named: .darkAqua)
        let page = panel.contentView!
        func add(_ view: NSView, _ x: Int, _ top: Int, _ w: Int, _ h: Int) {
            view.frame = NSRect(x: x, y: 440-top-h, width: w, height: h)
            page.addSubview(view)
        }
        choice.target = self
        choice.action = #selector(selectColor)
        choice.selectedSegment = 0
        choice.segmentDistribution = .fillEqually
        add(choice, 17, 14, 304, 32)
        activity.alignment = .center
        activity.font = .systemFont(ofSize: 12)
        activity.textColor = .secondaryLabelColor
        add(activity, 14, 52, 310, 19)
        add(preview, 20, 78, 298, 134)
        for (i,name) in ["Hue","Saturation","Brightness"].enumerated() {
            let y = 228 + 48*i
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 13, weight: .medium)
            let readout = NSTextField(labelWithString: "")
            readout.alignment = .right
            readout.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            readout.textColor = .secondaryLabelColor
            let slider = NSSlider(value: 50, minValue: i == 2 ? 5 : 0, maxValue: i == 0 ? 90 : 100,
                                  target: self, action: #selector(tune(_:)))
            slider.tag = i
            slider.isContinuous = true
            slider.setAccessibilityLabel(name)
            values.append(readout)
            sliders.append(slider)
            add(label, 20, y, 176, 18)
            add(readout, 238, y, 80, 18)
            add(slider, 17, y+18, 304, 24)
        }
        let reset = NSButton(title: "Reset Color", target: self, action: #selector(resetColor))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelChanges))
        let save = NSButton(title: "Save", target: self, action: #selector(saveChanges))
        cancel.keyEquivalent = "\u{1b}"
        save.keyEquivalent = "\r"
        add(reset, 13, 391, 111, 34)
        add(cancel, 151, 391, 84, 34)
        add(save, 233, 391, 91, 34)
    }
    @objc func showColors() {
        if !panel.isVisible {
            saved = PadPalette.current
            let visible = win.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
            let size = panel.frame.size
            let right = win.frame.maxX + 12
            let x = right + size.width <= visible.maxX ? right : win.frame.minX - 12 - size.width
            let y = min(visible.maxY - size.height, win.frame.maxY - size.height)
            panel.setFrameOrigin(NSPoint(x: max(visible.minX, x), y: max(visible.minY, y)))
            choice.selectedSegment = 0
            selectColor()
            refresh?.invalidate()
            refresh = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                self?.showActive()
            }
        }
        panel.makeKeyAndOrderFront(nil)
    }
    private func showActive() {
        let pads = trial.surface.map { hardware in
            hardware.colors.compactMap { key, color in
                WarmPad.identify(color, seq: hardware.lights[7] == 2) == self.selected ? key+1 : nil
            }.sorted()
        } ?? []
        let text: String
        switch pads.count {
        case 0: text = "Preview only · no matching pad lit"
        case 1: text = "Live on pad " + String(pads[0])
        case 2...5: text = "Live on pads " + pads.map(String.init).joined(separator: ", ")
        default: text = "Live on " + String(pads.count) + " pads"
        }
        if activity.stringValue != text { activity.stringValue = text }
    }
    @objc private func selectColor() {
        let tone = PadPalette.current[selected]
        for (i,value) in [tone.hue,tone.saturation,tone.brightness].enumerated() {
            sliders[i].doubleValue = value
        }
        preview.original = selected.original
        showActive()
        redraw()
    }
    private func redraw() {
        let tone = PadPalette.current[selected]
        for (i,value) in [tone.hue,tone.saturation,tone.brightness].enumerated() {
            values[i].stringValue = String(Int(value.rounded())) + (i == 0 ? "°" : "%")
        }
        preview.adjusted = tone
        preview.needsDisplay = true
        mpcView.needsDisplay = true
    }
    @objc private func tune(_ slider: NSSlider) {
        let value = slider.doubleValue.rounded()
        var tone = PadPalette.current[selected]
        switch slider.tag {
        case 0: tone.hue = value
        case 1: tone.saturation = value
        default: tone.brightness = value
        }
        PadPalette.current[selected] = tone
        redraw()
    }
    @objc private func resetColor() {
        PadPalette.current[selected] = selected.original
        selectColor()
    }
    @objc private func saveChanges() {
        guard PadPalette.current.store(settings) else {
            activity.stringValue = "Couldn’t save these settings"
            NSSound.beep()
            return
        }
        saved = PadPalette.current
        panel.close()
    }
    @objc private func cancelChanges() { panel.close() }
    @objc private func parentClosing(_ notification: Notification) { panel.close() }
    func windowWillClose(_ notification: Notification) {
        refresh?.invalidate()
        refresh = nil
        PadPalette.current = saved
        mpcView.needsDisplay = true
    }
#if REPLAY_CHECK
    // In-process UI regression, with an isolated defaults suite and no device or sharing.
    func checkCalibration() throws {
        let prior = PadPalette.current
        let suite = "local.mpcsample.calibration-test." + UUID().uuidString
        settings = UserDefaults(suiteName: suite)!
        defer {
            settings.removePersistentDomain(forName: suite)
            settings = .standard
            PadPalette.current = prior
            saved = prior
            trial.clear()
        }
        let h = HardwareView()
        trial.surface = h
        func led(_ index: Int) -> NSColor { h.padLight(h.colors[index]!) }
        h.consume([.padRGB(0,127,59,0),.padRGB(1,25,25,0),.padRGB(2,0,0,0),
                   .padRGB(3,0,107,0),.padRGB(4,3,15,20),.padRGB(5,127,127,0),
                   .padRGB(6,31,9,0),.padRGB(7,63,29,0)], on: mpcView)
        let gold = led(0), blue = led(4), deep = led(6), pulse = led(3)
        precondition(abs(gold.greenComponent-44.0/60)<0.00001 && gold.redComponent == 1)
        precondition(led(7).brightnessComponent < gold.brightnessComponent)
        choice.selectedSegment = 0
        selectColor()
        precondition(activity.stringValue == "Live on pads 1, 8")
        if let folder=ProcessInfo.processInfo.environment["LIGHTS_REPLAY_OUTPUT"], let view=panel.contentView {
            let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let url=URL(fileURLWithPath:folder).appendingPathComponent("calibration.png")
            try bitmap.representation(using:.png,properties:[:])!.write(to:url)
        }
        func adjust(_ index: Int, _ value: Double) {
            sliders[index].doubleValue = value
            tune(sliders[index])
        }
        adjust(0, 51); adjust(1, 90); adjust(2, 80)
        let warm=led(0)
        precondition(abs(warm.brightnessComponent - 0.8)<0.00001 && warm.blueComponent > 0)
        precondition(led(3)==pulse && led(4)==blue && led(6)==deep && led(2).brightnessComponent == 0)
        precondition(led(5).redComponent == led(5).greenComponent)
        h.consume([.light(7,2)],on:mpcView)
        let seq=led(1)
        choice.selectedSegment=1; selectColor()
        precondition(activity.stringValue.contains("no matching"))
        adjust(0, 67)
        precondition(led(1)==seq && led(0)==warm && led(3)==pulse)
        h.consume([.light(7,1)],on:mpcView)
        precondition(led(1).redComponent < led(1).greenComponent && led(1).greenComponent < led(5).greenComponent)
        saveChanges()
        let recalled=PadPalette.load(settings)
        precondition(recalled.orange.hue==51 && recalled.yellow.hue==67)
        choice.selectedSegment=0; selectColor()
        resetColor()
        precondition(abs(led(0).greenComponent-59.0/127)<0.00001 && PadPalette.current.yellow.hue==67)
        windowWillClose(Notification(name: NSWindow.willCloseNotification))
        precondition(PadPalette.current==recalled && led(0)==warm)
        settings.set(Data("bad".utf8),forKey:PadPalette.key)
        precondition(PadPalette.load(settings)==PadPalette())
        print("Warm colors, LED isolation, dimming, saved settings, reset and cancel OK")
    }
#endif
}
#endif
