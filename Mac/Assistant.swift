#if PANEL_LIGHTS
import AppKit

private final class SetupBackground:NSView {
    override func draw(_ dirtyRect:NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

final class SetupAssistant: NSObject, NSWindowDelegate {
    static let shared=SetupAssistant()
    enum Stage {case usb,checking,confirm,starting,lcd,done,problem}
    private(set) var stage=Stage.usb
    private let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:548,height:456),
                               styleMask:[.titled,.closable],backing:.buffered,defer:false)
    private let heading=NSTextField(labelWithString:"")
    private let detail=NSTextField(wrappingLabelWithString:"")
    private let mark=NSImageView()
    private let status=NSTextField(wrappingLabelWithString:"")
    private let signal=NSImageView()
    private let label=NSTextField(labelWithString:"")
    private let primary=NSButton()
    private let secondary=NSButton()
    private let ack=NSButton(checkboxWithTitle:"I saved my work and stopped playback and recording.",target:nil,action:nil)
    private let steps=["USB connection","Controls & lights","Live screen"].map {NSTextField(labelWithString:$0)}
    private var scan:Timer?
    private var request=UUID()
    private var screenReady:Bool { mpcView.screen != nil && mpcView.crop != nil }
    private var placed=false
    private override init() {
        super.init()
        panel.title="MPC Sample Lights"
        panel.isReleasedWhenClosed=false;panel.delegate=self
        panel.contentView=SetupBackground(frame:panel.contentView!.bounds)
        let content=panel.contentView!
        func place(_ view:NSView,_ x:Int,_ y:Int,_ w:Int,_ h:Int){
            view.frame=NSRect(x:x,y:y,width:w,height:h)
            content.addSubview(view)
        }
        for (i,s) in steps.enumerated() {
            s.font = .systemFont(ofSize:12,weight:.semibold)
            s.alignment = .center
            place(s,18+i*170,408,170,22)
            if i<2 {
                let arrow=NSImageView()
                arrow.image=NSImage(systemSymbolName:"chevron.right",accessibilityDescription:nil)
                arrow.contentTintColor = .tertiaryLabelColor
                place(arrow,181+i*170,412,16,16)
            }
        }
        let divider=NSBox()
        divider.boxType = .separator
        place(divider,0,394,548,1)
        place(mark,30,326,42,42)
        mark.symbolConfiguration=NSImage.SymbolConfiguration(pointSize:28,weight:.medium)
        heading.font = .systemFont(ofSize:24,weight:.semibold)
        place(heading,82,329,440,34)
        detail.font = .systemFont(ofSize:15)
        detail.maximumNumberOfLines=0
        detail.lineBreakMode = .byWordWrapping
        place(detail,32,164,484,146)
        ack.font = .systemFont(ofSize:14,weight:.medium)
        ack.target=self; ack.action=#selector(checked)
        place(ack,32,163,484,26)
        let card=NSBox()
        card.boxType = .custom;card.cornerRadius=11; card.borderWidth=0
        card.fillColor = .quaternaryLabelColor
        place(card,30,81,488,72)
        place(signal,44,105,24,24)
        signal.symbolConfiguration=NSImage.SymbolConfiguration(pointSize:17,weight:.medium)
        label.font = .systemFont(ofSize:13,weight:.semibold)
        place(label,80,122,423,18)
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize:12.5)
        place(status,80,86,423,34)
        for (b,a) in [(primary,#selector(advance)),(secondary,#selector(dismiss))] {
            b.bezelStyle = .rounded;b.target=self;b.action=a
            b.controlSize = .large
            content.addSubview(b)
        }
        secondary.keyEquivalent="\u{1b}"
        panel.center()
    }
    private func buttons(_ go:String,_ back:String="Cancel") {
        primary.title=go;secondary.title=back
        for b in [primary,secondary] {
            b.isHidden=b.title.isEmpty
            b.sizeToFit()
            b.setFrameSize(NSSize(width:b.frame.width+10,height:max(36,b.frame.height)))
        }
        primary.setFrameOrigin(NSPoint(x:524-primary.frame.width,y:21))
        secondary.setFrameOrigin(NSPoint(x:24,y:21))
        primary.isEnabled=true
        primary.keyEquivalent = (stage == .confirm || stage == .usb || go.isEmpty) ? "" : "\r"
    }
    private func info(_ title:String,_ text:String,_ icon:String="info.circle",_ tint:NSColor = .secondaryLabelColor) {
        label.stringValue=title;status.stringValue=text
        signal.image=NSImage(systemSymbolName:icon,accessibilityDescription:nil);signal.contentTintColor=tint
    }
    private func page(_ value:Stage,_ number:Int,_ icon:String,_ title:String,_ copy:String) {
        scan?.invalidate();scan=nil;request=UUID();stage=value
        panel.standardWindowButton(.closeButton)?.isEnabled = value != .starting
        for (i,s) in steps.enumerated() {
            s.textColor = i==number ? .controlAccentColor : i<number ? .labelColor : .secondaryLabelColor
            s.stringValue=["USB connection","Controls & lights","Live screen"][i]
            s.stringValue=(i<number ? "✓  " : "\(i+1)   ")+s.stringValue
        }
        mark.image=NSImage(systemSymbolName:icon,accessibilityDescription:nil)
        mark.contentTintColor = value == .problem ? .systemOrange : value == .done ? .systemGreen : .controlAccentColor
        heading.stringValue=title; detail.stringValue=copy
        ack.isHidden=value != .confirm;ack.state = .off
        panel.makeFirstResponder(nil)
    }
    @objc func show() {
        if !panel.isVisible {
            if trial.surface != nil {
                if screenReady {finish()} else {connectingDisplay()}
            }
            else if trial.process==nil {welcome()}
        }
        if !placed {panel.center();placed=true}
        panel.makeKeyAndOrderFront(nil)
    }
    private func welcome(autoDetect:Bool=true) {
        page(.usb,0,"cable.connector","Connect your MPC Sample",
             "Open the Akai sampler and connect your MPC by USB. Press SHIFT + pad 8, open Dev Enhancements (Beta), read the warning and enable Developer Mode.\n\nReturn to the sampler before clicking Full setup. Lights will show your entire MPC screen, controls and lights.")
        buttons("Full setup")
        primary.isEnabled=false
        info("Checking USB…","Allow Local Network access if macOS asks. Lights uses it to reach your MPC over USB.")
        if autoDetect {detect()}
    }
    private func renderUSBState(_ state:USBCheck) {
        primary.isEnabled=state == .available
        if primary.isEnabled {
            info(state.rawValue,"Lights needs administrator access on the MPC. Allow Local Network access on your Mac if asked.","checkmark.circle.fill",.systemGreen)
        } else {
            info("Looking for your MPC",state.rawValue,"cable.connector",.systemOrange)
        }
    }
    private func detect() {
        let id=request
        DispatchQueue.global(qos:.userInitiated).async {
            let state=USBCheck.detect()
            DispatchQueue.main.async {
                guard self.request==id,self.stage == .usb else {return}
                self.renderUSBState(state)
                self.scan=Timer.scheduledTimer(withTimeInterval:2,repeats:false){[weak self] _ in self?.detect()}
            }
        }
    }
    @objc private func checked() {primary.isEnabled=ack.state == .on && stage == .confirm}
    @objc private func advance() {
        switch stage {
        case .usb:
            guard primary.isEnabled else {return}
            page(.checking,0,"lock.shield","Checking your MPC",
                 "If prompted, review the USB device fingerprint. Use the password on the MPC for developer access. Leave the password page before clicking Connect. Your whole screen will appear in the preview.\n\nLights will check whether the sampler app is ready. If it needs to restart, you’ll have a chance to save your work first.")
            buttons("","Cancel")
            info("Connecting over USB","This check leaves the sampler app running.")
            let id=request
            DispatchQueue.global(qos:.userInitiated).async {
                let state=USBCheck.detect()
                DispatchQueue.main.async {
                    guard self.stage == .checking,self.request==id else {return}
                    guard state == .available else {self.fail(state);return}
                    do {try trial.connectUSB(USBLink())} catch { self.fail(.invalid) }
                }
            }
        case .confirm:
            guard ack.state == .on, let link=trial.link,link.waiting else {return}
            page(.starting,1,"waveform","Restarting the sampler app",
                 "Leave your MPC on and keep the USB cable connected. Lights will reopen the sampler app for you.\n\nIf the MPC asks to run a startup script, choose No to stay in the Akai sampler.")
            buttons("","")
            info("Checking audio and controls","Allow about a minute. If setup fails, your MPC will try to reopen the sampler app on its own.")
            link.sendAfterConfirmation()
        case .problem: welcome()
        case .done: dismiss()
        default: break
        }
    }
    func confirm() {
        page(.confirm,1,"exclamationmark.triangle","Restart the sampler app?",
             "The Akai sampler app will close and reopen so Lights can show your controls. Your MPC stays on.\n\nSave your project first. You’ll lose any unsaved changes. If you’re sharing storage over USB, stop sharing now.")
        buttons("Restart sampler app","Cancel")
        primary.isEnabled=false
        info("Nothing is installed permanently","Lights runs a temporary helper until you turn off your MPC. Your firmware and SD card stay unchanged.")
    }
    func connected() {
        // Only an explicit Full setup request can reach this panel-ready event.
        guard panel.isVisible, stage == .checking || stage == .starting else {return}
        beginDisplay()
    }
    private func beginDisplay(start:()->Void = { DirectLCD.shared.start() }) {
        guard trial.surface != nil else {return}
        if screenReady {finish();return}
        connectingDisplay()
        if !DirectLCD.shared.active {start()}
    }
    private func connectingDisplay() {
        page(.lcd,2,"display","Connecting your screen",
             "Keep your MPC connected by USB. The preview will appear automatically.\n\nIf asked for the MPC password, enter it on your Mac, then leave the password page on your MPC before clicking Connect.")
        buttons("","Cancel")
        info("Controls and lights connected","Lights will finish setup when it receives the first screen image.","display",.controlAccentColor)
    }
    func lcdChanged() {
        if stage == .lcd, panel.isVisible,screenReady {finish()}
    }
    private func finish(){
        guard screenReady, trial.surface != nil else {return}
        page(.done,2,"checkmark.circle.fill","Your MPC is live",
             "Move each knob and the slider once to show their positions. Tap a pad and check that its light follows the MPC.\n\nUse ⌘, to tune pad colors. Press ⌘E to disconnect everything or start setup again.")
        buttons("Done","")
        info("Controls, lights and screen connected","Quit Lights to stop the preview. The helper stays on your MPC until you turn it off.","checkmark.circle.fill",.systemGreen)
    }
    func fail(_ error:USBCheck) { connectionFailed(error.rawValue) }
    func connectionFailed(_ reason:String) {
        page(.problem,0,"exclamationmark.circle","Connection stopped",reason)
        buttons("Try again")
        info("Reconnect your MPC","Return to a normal sampler page before trying again. Lights will reconnect the screen, controls and lights together.")
        if !panel.isVisible {panel.makeKeyAndOrderFront(nil)}
    }
    func stopped(){
        if panel.isVisible {cancelUI()}
    }
    private func cancelUI() {
        scan?.invalidate();scan=nil;request=UUID()
        panel.orderOut(nil)
    }
    @objc private func dismiss() {
        guard stage != .starting else {return}
        cancelUI()
        if stage != .done && trial.link != nil {trial.stop()}
        win.makeKeyAndOrderFront(nil)
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {dismiss();return false}
    func checkLayout() {
        // Offline checks use the real AppKit controls without presenting a window.
        func verify(){
#if REPLAY_CHECK
            if let folder=ProcessInfo.processInfo.environment["LIGHTS_SNAPSHOTS"],
               let view=panel.contentView,let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:folder).appendingPathComponent("\(stage).png"))
            }
#endif
            for field in [detail,heading,label,status] {
                let size=field.cell!.cellSize(forBounds:NSRect(x:0,y:0,width:field.frame.width,height:1000))
                precondition(size.height<=field.frame.height+2,"Clipped field: "+field.stringValue)
            }
            precondition(secondary.isHidden || secondary.title=="Cancel")
            precondition(panel.contentView!.subviews.compactMap{$0 as? NSButton}.count==3)
        }
        welcome(autoDetect:false);verify()
        precondition(primary.keyEquivalent.isEmpty && primary.title=="Full setup" && !primary.isEnabled)
        for state in [USBCheck.available,.network,.absent,.available] {
            renderUSBState(state);verify()
            precondition(primary.isEnabled == (state == .available))
        }
        let oldScreen=mpcView.screen,oldCrop=mpcView.crop,oldPanel=trial.surface
        defer {mpcView.screen=oldScreen;mpcView.crop=oldCrop;trial.surface=oldPanel}
        var starts=0
        mpcView.screen=nil;mpcView.crop=nil;trial.surface=nil
        beginDisplay { starts+=1 }
        DirectLCD.shared.start()
        precondition(!DirectLCD.shared.active && starts==0 && stage == .usb)
        confirm();verify();precondition(!primary.isEnabled && ack.state == .off)
        precondition(primary.keyEquivalent.isEmpty && secondary.title=="Cancel")
        precondition(primary.frame.minX > secondary.frame.maxX && primary.frame.maxX <= panel.contentView!.bounds.width)
        let bodySize=detail.cell!.cellSize(forBounds:NSRect(x:0,y:0,width:detail.frame.width,height:1000))
        precondition(detail.frame.maxY-bodySize.height >= ack.frame.maxY)
        ack.state = .on;checked();precondition(primary.isEnabled)
        ack.state = .off;checked();precondition(!primary.isEnabled)
        ack.state = .on;checked();confirm();precondition(!primary.isEnabled && ack.state == .off)
        trial.surface=HardwareView()
        beginDisplay { starts+=1 }
        precondition(starts==1 && stage == .lcd)
        precondition(primary.isHidden && secondary.title=="Cancel")
        verify()
        finish();precondition(stage == .lcd)
        mpcView.screen=mpcView.panel.cgImage(forProposedRect:nil,context:nil,hints:nil)
        mpcView.crop=LCDPackets.rect
        trial.surface=nil;finish();precondition(stage == .lcd)
        trial.surface=HardwareView()
        beginDisplay { starts+=1 }
        precondition(starts==1 && stage == .done)
        verify()
        precondition(primary.title=="Done" && secondary.isHidden)
        cancelUI()
        print("Setup layout, restart gate, single connection and automatic screen start OK")
    }
}
#endif
