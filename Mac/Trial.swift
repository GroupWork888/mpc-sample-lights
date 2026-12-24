import AppKit
import CryptoKit

// The local diagnostic path remains separate from the user-initiated USB assistant.
final class PanelTrial {
    private(set) var process: Process?
#if PANEL_LIGHTS
    private(set) var link: USBLink?
    func connectUSB(_ session:USBLink) throws {
        guard process==nil else {throw USBCheck.busy}
        link=session
        start()
        if process==nil {throw USBCheck.invalid}
    }
    var status = "Lights • ⌘E to connect"
#else
    var status = "Enhanced • ⌘E to connect"
#endif
    var surface: HardwareView?
    var pickerNote: String?
    private var resetID = UUID()
    private var dataPipe: Pipe?
    private var ready = false
    private var finished = false
    private var setup: DispatchWorkItem?
    private var timeout: DispatchWorkItem?
    private var watchdog: Timer?
    private var lastSeen = 0.0
    private var startedAt = 0.0
    let neutral = HardwareView()
    private func checkFeed() {
        guard ready, process != nil else { return }
        let now=ProcessInfo.processInfo.systemUptime
        if now-lastSeen > 5 {
            report("Idle watchdog expired")
            stop()
            status="Panel feed lost • ⌘E to retry"
        } else {
#if PANEL_LIGHTS
            status="Lights live • ⌘E to stop"
#else
            let remaining=max(0,300-Int(now-startedAt))
            status=String(format:"\(label) • %d:%02d • ⌘E to stop",remaining/60,remaining%60)
#endif
        }
        refresh()
    }
    private let lab = CommandLine.arguments.contains("--trial")
#if PANEL_LIGHTS
    private let duration="live"
    private let label="Lights live"
#else
    private let duration="300"
    private let label="Controls live"
#endif
    private var count = 0
    private var lastReport = Date.distantPast
    private func report(_ message:String) {
        if lab { FileHandle.standardError.write(Data((message+"\n").utf8)) }
    }

    func refresh() {
        if let hint=pickerNote { win.title=hint; return }
        if mpcView.choosing || (mpcView.screen != nil && mpcView.crop==nil) {return}
#if PANEL_LIGHTS
        let title=status + (DirectLCD.shared.active && mpcView.screen != nil ? "  •  USB LCD" : "")
#else
        let title=status + (mpcView.screen == nil ? "  •  ⌘R for LCD" : "  •  LCD")
#endif
        if win.title != title { win.title=title }
    }
    func toggle() {
#if PANEL_LIGHTS
        if process != nil && ready {stop();return}
        SetupAssistant.shared.show()
#else
        if process != nil { stop(); return }
        let a = NSAlert()
        a.messageText = "Test the live MPC panel?"
        a.informativeText = "Use the verified stock MPC Sample on USB with recording and playback stopped. This five-minute test observes physical controls via Developer Mode. Live LED capture is disabled. Nothing is installed to the SD card. Press ⌘E to stop."
        a.addButton(withTitle:"Start test")
        a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn { start() }
#endif
    }
    func clear() {
        surface=nil
        mpcView.levels.removeAll(); mpcView.flashes.removeAll()
        mpcView.needsDisplay=true
    }
    func stop() {
        resetID=UUID()
#if PANEL_LIGHTS
        DirectLCD.shared.stop()
        if let session=link {
            session.close()
            link=nil
            SetupAssistant.shared.stopped()
        }
#endif
        watchdog?.invalidate(); watchdog=nil
        setup?.cancel();timeout?.cancel()
        dataPipe?.fileHandleForReading.readabilityHandler=nil
        if let p=process, p.isRunning { p.terminate() }
        process=nil; dataPipe=nil
        clear()
        status=duration=="live" ? "Lights stopped • ⌘E to connect" : "Enhanced stopped • ⌘E to retry"
        refresh()
    }
    func start() {
        guard process == nil else {return}
#if PANEL_LIGHTS
        guard link != nil else {return}
#endif
        let p = Process(), channel = Pipe()
        do {
#if PANEL_LIGHTS
            let script = try Data(contentsOf:root.appendingPathComponent("listen.sh"))
            guard SHA256.hash(data:script).map({String(format:"%02x",$0)}).joined() == "65fa2639aef7344a523c1f0b29aa0609f534179a87cf0a00f228f3ad89685acb",
                  let body=String(data:script,encoding:.utf8) else {
                throw USBCheck.invalid
            }
#else
            let tool = root.appendingPathComponent("paneldiag")
            let binary = try Data(contentsOf:tool)
            guard SHA256.hash(data:binary).map({String(format:"%02x",$0)}).joined() == "c2002ff0c05212297b17f1633e61bf5bb86f9b82019ef212357157c40e418e78" else {
                status="Hardware diagnostic unavailable"; refresh(); return
            }
            let script = try Data(contentsOf:root.appendingPathComponent("trial.sh"))
            guard SHA256.hash(data:script).map({String(format:"%02x",$0)}).joined() == "ba5c6c304d840e44b1a1fbb78e6ec4e90ceaae7b4632f131c076d6f421360470",
                  let body=String(data:script,encoding:.utf8) else {
                status="Unexpected helper script • stopped"; refresh(); return
            }
#endif
            p.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
            p.arguments=["-T","-F","/dev/null","-o","StrictHostKeyChecking=yes","-o","BatchMode=yes",
                         "-o","ConnectTimeout=4","-o","IdentitiesOnly=yes","-o","ServerAliveInterval=4",
                         "-o","ServerAliveCountMax=2","-o","ClearAllForwardings=yes","-o","ForwardAgent=no",
                         "-b","192.168.155.2","root@192.168.155.1","duration="+duration+"\n"+body]
#if PANEL_LIGHTS
            p.standardInput=FileHandle.nullDevice
#else
            p.standardInput=try FileHandle(forReadingFrom:tool)
#endif
            p.standardOutput=channel
            p.standardError=FileHandle.nullDevice
#if PANEL_LIGHTS
            if let session=link {
                try session.configure(p,reader:body)
            }
#endif
            let id = UUID()
            count=0; lastReport=Date.distantPast
            resetID=id; dataPipe=channel; process=p; ready=false; finished=false
            status="Checking USB panel…"; refresh()
            let reader = PanelReader()
            channel.fileHandleForReading.readabilityHandler = { [weak self] input in
                let data=input.availableData
                if data.isEmpty {
                    input.readabilityHandler=nil
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.resetID==id else { return }
                        let clean = self.finished
                        self.report("Trial ended cleanly \(clean)")
                        let connected = self.ready
#if PANEL_LIGHTS
                        let error = self.link?.failure
#endif
                        self.stop()
#if PANEL_LIGHTS
                        if !connected,let error {SetupAssistant.shared.fail(error)}
#endif
                        self.status = clean ? "Test finished • ⌘E to repeat" :
                            connected ? "Trial stopped • check USB and audio" : "Check MPC USB and Developer Mode • ⌘E"
                        self.refresh()
                    }
                    return
                }
                let events=reader.decode(data)
                guard !events.isEmpty else {return}
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.resetID==id else { return }
                    self.lastSeen=ProcessInfo.processInfo.systemUptime
                    if events == [.heartbeat] {
                        if self.lab && self.count == 1 { self.report("Idle heartbeat OK"); self.count += 1 }
                        return
                    }
                    for event in events {
                        switch event {
#if PANEL_LIGHTS
                        case .setup(let signal):
                            if !self.ready {self.link?.receive(signal)}
#endif
                        case .started:
                            self.setup?.cancel()
                            self.clear()
                            self.surface = HardwareView()
                            self.ready=true; self.startedAt=self.lastSeen
#if PANEL_LIGHTS
                            self.link?.connected()
#endif
                            self.watchdog?.invalidate()
                            self.watchdog=Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
                                self?.checkFeed()
                            }
                            self.status="\(self.label) • ⌘E to stop"
                            self.report("Trial ready • \(self.duration)")
                            self.refresh()
                        case .clean: self.finished=true
                        default: break
                        }
                    }
                    self.surface?.consume(events,on:mpcView)
                    self.count += events.count
                    if self.lab && Date().timeIntervalSince(self.lastReport) > (self.duration=="live" ? 15:2), let h=self.surface {
                        self.lastReport=Date()
                        self.report("Events \(self.count), position IDs \(h.positions.keys.sorted()), known pad colors \(h.colors.count), button light IDs \(h.lights.count), LCD \(mpcView.screen != nil && mpcView.crop != nil)")
                    }
                }
            }
            try p.run()
#if PANEL_LIGHTS
            if let session=link {session.arm(180);return}
#endif
            let setupTimeout=DispatchWorkItem { [weak self] in
                guard let self,self.resetID==id,!self.ready else { return }
                self.stop()
                self.status="Panel connection timed out • ⌘E"
                self.refresh()
            }
            setup=setupTimeout
            DispatchQueue.main.asyncAfter(deadline:.now()+14,execute:setupTimeout)
#if !PANEL_LIGHTS
            let hardStop=DispatchWorkItem { [weak self] in
                guard let self,self.resetID==id else { return }; self.stop()
            }
            timeout=hardStop
            DispatchQueue.main.asyncAfter(deadline:.now()+325,execute:hardStop)
#endif
        } catch { stop(); status="Couldn’t start the panel test • ⌘E";refresh() }
    }
}

private final class PanelReader: @unchecked Sendable {
    private var parser = PanelMessages()
    private let lock = NSLock()
    func decode(_ chunk:Data) -> [SurfaceChange] {
        lock.lock(); defer{lock.unlock()}
        return parser.append(chunk)
    }
}

let trial = PanelTrial()
extension Visual {
    @objc func togglePanel() { trial.toggle() }
    func applicationWillTerminate(_ note:Notification) {
        trial.stop()
    }
}
