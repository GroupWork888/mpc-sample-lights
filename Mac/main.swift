import AppKit
#if !PANEL_LIGHTS
import CoreMIDI
import ScreenCaptureKit
import CoreImage
#endif

let root = Bundle.main.resourceURL!
let prefs=UserDefaults.standard
let learnKey="physicalPadNotes"
let defaultNotes=Array(36...51)
let app = NSApplication.shared
class Panel:NSView {
    let panel = NSImage(contentsOf:root.appendingPathComponent("Panel.png"))!
    var screen:CGImage?
    var crop:CGRect?
    var choosing=false
    var manual=false
    var lastAuto:CGRect?
    var candidate:CGRect?
    var manualKey:String {
        guard let f=screen else{return ""}
        let area=lastAuto.map{NSStringFromRect($0)} ?? "unknown"
        return "manual-v2-\(f.width)x\(f.height)-"+area
    }
    func receive(_ image:CGImage, detected:CGRect?) {
        let first=screen==nil
        screen=image
        if !choosing {
            if let next=detected, next != lastAuto, first || candidate==next || lastAuto==nil {
                lastAuto=next;crop=next;manual=false
                if let saved=prefs.string(forKey:manualKey) {
                    let r=NSRectFromString(saved)
                    if r.width>20 && r.height>20 && CGRect(x:0,y:0,width:image.width,height:image.height).contains(r){
                        crop=r;manual=true
                    }
                }
            }
            candidate=detected
            if first && detected==nil {
                if let saved=prefs.string(forKey:manualKey) ?? prefs.string(forKey:"lcd-\(image.width)x\(image.height)") {
                    crop=NSRectFromString(saved);manual=true
                }
            }
        }
        needsDisplay=true
    }
    var begin:CGPoint?
    var drag:CGPoint?
    var levels=[Int:Int]()
    var flashes=[Int:Int]()
    var lastHit=0
    override var isFlipped:Bool {true}
    func hit(_ p:Int, _ v:Int){
        levels[p]=v
        if v>0 {
            lastHit+=1; let id=lastHit; flashes[p]=id
            DispatchQueue.main.asyncAfter(deadline:.now()+0.115){[weak self] in
                if self?.flashes[p]==id {self?.flashes[p]=nil; self?.needsDisplay=true}
            }
        }
        needsDisplay=true
    }
    func box(_ s:CGSize)->CGRect {
        let z=min(bounds.width/s.width,bounds.height/s.height)
        return CGRect(x:(bounds.width-s.width*z)/2,y:(bounds.height-s.height*z)/2,width:s.width*z,height:s.height*z)
    }
    func rect(_ a:CGPoint,_ b:CGPoint)->CGRect{CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))}
    override func mouseDown(with e:NSEvent){if choosing {begin=convert(e.locationInWindow,from:nil);drag=nil}}
    override func mouseDragged(with e:NSEvent){drag=convert(e.locationInWindow,from:nil);needsDisplay=true}
    override func mouseUp(with e:NSEvent){
        guard choosing,let f=screen,let a=begin else{return}
        let s=CGSize(width:f.width,height:f.height),r=box(s)
        let q=rect(a,convert(e.locationInWindow,from:nil)).intersection(r)
        guard q.width>20 && q.height>20 else{return}
        crop=CGRect(x:(q.minX-r.minX)*s.width/r.width,y:(q.minY-r.minY)*s.height/r.height,width:q.width*s.width/r.width,height:q.height*s.height/r.height)
        if let crop {prefs.set(NSStringFromRect(crop),forKey:manualKey);manual=true}
        choosing=false;begin=nil;drag=nil;needsDisplay=true;win.title="MPC Sample • Live screen"
#if PANEL_LIGHTS
        SetupAssistant.shared.lcdChanged()
#endif
    }
    override func draw(_ dirty:NSRect){
        NSColor.clear.setFill();bounds.fill(using:.copy)
        func paint(_ image:CGImage,_ r:CGRect) {
            NSImage(cgImage:image,size:.zero).draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        if choosing,let f=screen{
            NSColor.black.setFill();bounds.fill();paint(f,box(CGSize(width:f.width,height:f.height)))
            if let a=begin,let b=drag {NSColor.cyan.setStroke();NSBezierPath(rect:rect(a,b)).stroke()}
            return
        }
        let dst=box(CGSize(width:1640,height:2000))
        let t=NSAffineTransform();t.translateX(by:dst.minX,yBy:dst.minY);t.scale(by:dst.width/1640);t.concat()
        let lcd=CGRect(x:620,y:303,width:400,height:290)
        NSColor.black.setFill();lcd.fill()
        if let f=screen,let r=crop,let picture=f.cropping(to:r){paint(picture,lcd)}
        else if screen != nil {
            ("⌘K   Set LCD area" as NSString).draw(at:CGPoint(x:660,y:425),withAttributes:[.font:NSFont.systemFont(ofSize:30),.foregroundColor:NSColor.white])
        }
        panel.draw(in:CGRect(x:0,y:0,width:1640,height:2000),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        if screen==nil {
            let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:32,weight:.semibold),.foregroundColor:NSColor.white]
#if PANEL_LIGHTS
            let lines = [trial.surface == nil ? "⌘ E   Full setup" : "Connecting screen…","⌘ /    Setup guide"]
#elseif ENHANCED
            let lines = [trial.surface == nil ? "⌘ E   Test controls" : "⌘ E   Stop test","⌘ R   Add LCD","⌘ /    Setup guide"]
#else
            let lines = ["⌘ /    Setup guide","⌘ R   Add LCD","⌘ L   Remap pads"]
#endif
            for (index,line) in lines.enumerated(){
                (line as NSString).draw(at:CGPoint(x:670,y:355+index*68),withAttributes:attrs)
            }
        }
#if ENHANCED
        (trial.surface ?? trial.neutral).draw(on:self)
#else
        for i in 0..<16 where (levels[i] ?? 0)>0 || flashes[i] != nil {
            let r=CGRect(x:452+192*(i%4),y:1458-192*(i/4),width:160,height:161)
            let shape=NSBezierPath(roundedRect:r, xRadius:13,yRadius:13)
            let c=NSColor(calibratedRed:0.05,green:1,blue:0.78,alpha:1)
            c.withAlphaComponent(0.32+CGFloat(levels[i] ?? 0)/300).setFill();shape.fill()
            NSGraphicsContext.saveGraphicsState()
            let glow=NSShadow();glow.shadowBlurRadius=14;glow.shadowColor=c;glow.shadowOffset = .zero;glow.set()
            c.setStroke();shape.lineWidth=9;shape.stroke();NSGraphicsContext.restoreGraphicsState()
        }
#endif
    }
}
let mpcView=Panel(frame:NSRect(x:0,y:0,width:492,height:600))
let win=NSWindow(contentRect:mpcView.frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
#if !PANEL_LIGHTS
let picker=SCContentSharingPicker.shared
extension Visual:SCContentSharingPickerObserver,SCStreamOutput,SCStreamDelegate {}
#endif
final class Visual:NSObject,NSApplicationDelegate {
#if !PANEL_LIGHTS
    var stream:SCStream?
    let ci=CIContext()
    var notes=(prefs.array(forKey:learnKey) as? [Int]) ?? defaultNotes
    var learning:[Int]?=nil
    var client=MIDIClientRef(),port=MIDIPortRef(),source=MIDIEndpointRef()
    var status:UInt8=0, data=[UInt8]()
#endif
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func applicationDidFinishLaunching(_ note:Notification){
        win.contentView=mpcView;win.isOpaque=false;win.backgroundColor = .clear;win.contentAspectRatio=mpcView.bounds.size
        win.center();win.makeKeyAndOrderFront(nil);app.activate(ignoringOtherApps:true)
#if PANEL_LIGHTS
        trial.refresh()
        SetupAssistant.shared.show()
#else
        picker.add(self);var config=SCContentSharingPickerConfiguration();config.allowedPickerModes=[.singleWindow]
#if ENHANCED && !PANEL_LIGHTS
        config.excludedBundleIDs=["local.mpcsample.stockvisualizer","local.mpcsample.stockvisualizer.enhanced","local.mpcsample.stockvisualizer.lights"]
        config.excludedWindowIDs=[win.windowNumber]
#endif
        picker.defaultConfiguration=config;picker.isActive=true
        MIDIClientCreateWithBlock("MPC Visualizer" as CFString,&client){[weak self] _ in DispatchQueue.main.async{self?.connect()}}
        MIDIInputPortCreateWithBlock(client,"Pads" as CFString,&port){[weak self] list,_ in
            for packet in list.unsafeSequence(){let bytes=Array(packet.bytes());DispatchQueue.main.async{self?.parse(bytes)}}
        }
#if ENHANCED
        if CommandLine.arguments.contains("--trial") { trial.start() }
#endif
        connect()
#endif
    }
#if !PANEL_LIGHTS
    func connect(){
        let endpoints=(0..<MIDIGetNumberOfSources()).map(MIDIGetSource).filter{ s in
            var name:Unmanaged<CFString>?;MIDIObjectGetStringProperty(s,kMIDIPropertyDisplayName,&name)
            return name?.takeRetainedValue() as String? == "MPC Sample"
        }
        let s=endpoints.count==1 ? endpoints[0]:0
        if s != source {
            status=0;data=[];mpcView.levels=[:];mpcView.flashes=[:];mpcView.needsDisplay=true
            if source != 0 {MIDIPortDisconnectSource(port,source)}
            source=0;status=0;data=[];mpcView.levels=[:];mpcView.needsDisplay=true
            if s != 0 && MIDIPortConnectSource(port,s,nil)==0 {source=s}
        }
        update()
    }
    func update(){
        if mpcView.choosing {win.title="Drag around the LCD in this window";return}
        if mpcView.screen != nil && mpcView.crop==nil {win.title="Waiting for LCD • ⌘K to crop";return}
        if let l=learning{win.title="Learning • Press pad \(l.count+1)";return}
#if ENHANCED
        trial.refresh()
#else
        win.title=source==0 ? "Waiting for MPC Sample" : notes.count==16 ? (mpcView.screen==nil ? "MPC Sample • ⌘R to add screen" : (mpcView.manual ? "MPC Sample • Manual LCD" : "MPC Sample • Auto LCD")) : "MPC Sample • ⌘L to learn pads 1–16"
#endif
    }
    func parse(_ bytes:[UInt8]){
#if ENHANCED
        // Raw panel events already include note-on, pressure and release on every page.
        if trial.surface != nil && learning == nil { return }
#endif
        for b in bytes {
            if b>=248 {continue}
            if b>=128 {status=b;data=[];continue}
            let kind=status & 240
            guard [128,144,160,176].contains(kind) else{continue}
            data.append(b);if data.count != 2 {continue}
            let n=Int(data[0]),v=kind==128 ? 0:Int(data[1]);data=[]
            if kind==176 {
                if n==120 || n==123 {mpcView.levels.removeAll();mpcView.flashes.removeAll();mpcView.needsDisplay=true}
                continue
            }
            if kind==160 {
                if let i=(learning ?? notes).firstIndex(of:n), (mpcView.levels[i] ?? 0)>0 {
                    mpcView.levels[i]=max(1,v);mpcView.needsDisplay=true
                }
                continue
            }
            if var l=learning{
                if v>0 && !l.contains(n){
                    l.append(n);learning=l
                    if l.count==16{notes=l;learning=nil;prefs.set(notes,forKey:learnKey)}
                    update()
                }
                if let i=l.firstIndex(of:n){mpcView.hit(i,v)}
            }else if let i=notes.firstIndex(of:n){mpcView.hit(i,v)}
        }
    }
#endif
    @objc func help(){
        let a=NSAlert()
        a.messageText="Connect your MPC Sample"
        #if !PANEL_LIGHTS
        a.informativeText="""
        1. Connect by USB. On the MPC, press SHIFT + pad 8. Set MIDI Port to USB and Pad MIDI Out to Always.

        2. Try the pads. To teach a different layout, press ⌘L and tap pads 1–16 in order with playback stopped.

        3. For the live LCD, enable Remote Screen on the MPC and connect in Akai’s Remote Screen Viewer. Enter the password only in Akai’s app.

        4. Press ⌘R here and choose the viewer window. The LCD is cropped automatically. Use ⌘K to adjust or ⌘J for automatic cropping.
        """
#endif
#if PANEL_LIGHTS
        a.informativeText = """
        1. Connect your MPC by USB. In the Akai sampler, press SHIFT + pad 8 and enable Developer Mode under Dev Enhancements (Beta).

        2. Return to the sampler page. Click Full setup to mirror the entire screen, controls and lights. Save your work and stop playback and recording before confirming a sampler restart.

        3. Move the knobs and slider once to show their positions. Press ⌘, to adjust pad colors.

        4. Press ⌘E to disconnect or start setup again. Press ⌘Q to quit Lights. The temporary helper ends when you turn off your MPC.
        """
#elseif ENHANCED
        a.informativeText = """
        1. Connect the verified stock MPC Sample over USB. Enable Developer Mode. This private build needs the existing trusted SSH setup on this Mac.

        2. With playback and recording stopped, press ⌘E. The test lasts five minutes. Move a knob or slider once to show its position. Press ⌘E again to stop. Button and pad flashes show physical input. LED monitoring is disabled.

        3. Connect Akai’s Remote Screen Viewer and press ⌘R here. Share only its window. Use ⌘K to set the crop or ⌘J to reset it. Enter the screen password only in Akai’s viewer.
        """
#endif
        a.addButton(withTitle:"Done")
#if PANEL_LIGHTS
        a.runModal()
#else
        a.addButton(withTitle:"Open Akai Viewer")
        if a.runModal() == .alertSecondButtonReturn {
            if let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.inmusicbrands.remotescreenviewer"){
                NSWorkspace.shared.open(url)
            } else {NSWorkspace.shared.open(URL(string:"https://github.com/inmusic-software/mpc-remote-screen/releases")!)}
        }
#endif
    }
#if !PANEL_LIGHTS
    @objc func resetPads(){
        prefs.removeObject(forKey:learnKey);learning=nil;notes=defaultNotes
        mpcView.levels=[:];mpcView.flashes=[:];mpcView.needsDisplay=true;update()
    }
    @objc func learn(){if learning != nil {learning=nil;update();return};learning=[];mpcView.levels=[:];mpcView.needsDisplay=true;update()}
    private let viewerBundle = "com.inmusicbrands.remotescreenviewer"
    private func isViewer(_ w:SCWindow)->Bool {
        guard let owner=w.owningApplication else {return false}
        if owner.bundleIdentifier == viewerBundle {return true}
        return NSRunningApplication(processIdentifier:owner.processID)?.bundleIdentifier == viewerBundle
    }
    private func lcdLog(_ text:String) {
#if PANEL_LIGHTS
        if CommandLine.arguments.contains("--trial") {
            FileHandle.standardError.write(Data(("LCD: "+text+"\n").utf8))
        }
#endif
    }
    private func lcdNote(_ text:String?) {
#if ENHANCED
#if PANEL_LIGHTS
        SetupAssistant.shared.lcdNote(text)
#endif
        trial.pickerNote=text
        trial.refresh()
#else
        if let text=text { win.title=text } else { update() }
#endif
    }
#if PANEL_LIGHTS
    func endViewerForUSB() {
        lookupID=UUID()
        let old=stream
        stream=nil
        old?.stopCapture()
    }
    private var lookupID=UUID()
    private func chooseViewer() {
        lcdLog("presenting single-window picker")
        lcdNote("Share Remote Screen - MPC • ⌘R to retry")
        picker.present()
    }
#endif
    @objc func pick(){
#if PANEL_LIGHTS
        DirectLCD.shared.stop()
        let request=UUID()
        lookupID=request
        // Never prompt for full-screen access. If it already exists, target
        // the single connected Akai viewer, otherwise ask for one window.
        guard CGPreflightScreenCaptureAccess() else {chooseViewer();return}
        lcdNote("Looking for the Akai viewer…")
        SCShareableContent.getExcludingDesktopWindows(true,onScreenWindowsOnly:true) { content,_ in
            DispatchQueue.main.async {
                guard self.lookupID==request else{return}
                let matches=content?.windows.filter {
                    $0.windowLayer==0 && self.isViewer($0) && $0.title=="Remote Screen - MPC (320x240)"
                } ?? []
                guard matches.count==1 else {self.chooseViewer();return}
                self.lcdLog("unique Akai viewer with existing access")
                self.startLCD(SCContentFilter(desktopIndependentWindow:matches[0]))
            }
        }
#elseif ENHANCED
        lcdNote("Choose Remote Screen – MPC (320×240)")
        picker.present(using:.window)
#else
        picker.present()
#endif
    }
    @objc func recrop(){
#if PANEL_LIGHTS
        if DirectLCD.shared.active {return}
#endif
        mpcView.choosing=mpcView.screen != nil && !mpcView.choosing;mpcView.begin=nil;mpcView.drag=nil;mpcView.needsDisplay=true;update()}
    @objc func automatic(){
#if PANEL_LIGHTS
        if DirectLCD.shared.active {return}
#endif
        guard let f=mpcView.screen else{return}
        prefs.removeObject(forKey:mpcView.manualKey)
        prefs.removeObject(forKey:"lcd-\(f.width)x\(f.height)")
        mpcView.choosing=false;mpcView.manual=false;mpcView.crop=mpcView.lastAuto;mpcView.needsDisplay=true;update()
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?){
        DispatchQueue.main.async {
            self.lcdLog("picker cancelled")
            self.lcdNote(nil)
        }
    }
    func contentSharingPickerStartDidFailWithError(_ error:Error){
        DispatchQueue.main.async {
            self.lcdLog("picker failed \((error as NSError).code)")
            self.lcdNote("Picker unavailable • ⌘R to retry")
        }
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?){
        DispatchQueue.main.async {
            let windows=filter.includedWindows
            self.lcdLog("picker returned \(windows.count) window(s)")
            guard windows.count==1,self.isViewer(windows[0]) else {
                self.lcdLog("rejected non-viewer or missing owner")
                self.lcdNote("⌘R • Choose Akai’s window with the Host bar")
                return
            }
            self.startLCD(filter)
        }
    }
    private func startLCD(_ filter:SCContentFilter) {
#if PANEL_LIGHTS
        DirectLCD.shared.stop()
#endif
        let c=SCStreamConfiguration()
        c.width=Int(filter.contentRect.width*CGFloat(filter.pointPixelScale))
        c.height=Int(filter.contentRect.height*CGFloat(filter.pointPixelScale))
        guard c.width>0,c.height>0 else {lcdNote("Restore Akai viewer • ⌘R to retry");return}
        c.showsCursor=false;c.pixelFormat=kCVPixelFormatType_32BGRA
        c.scalesToFit=true;c.preservesAspectRatio=true;c.minimumFrameInterval=CMTime(value:1,timescale:24)
        c.capturesAudio=false
        let s=SCStream(filter:filter,configuration:c,delegate:self)
        do {try s.addStreamOutput(self,type:.screen,sampleHandlerQueue:DispatchQueue(label:"viewer"))}
        catch {
            lcdLog("output failed \((error as NSError).code)")
            lcdNote("Cannot read viewer • ⌘R to retry")
            return
        }
        let old=self.stream
        self.stream=s
        old?.stopCapture()
        mpcView.screen=nil;mpcView.choosing=false;mpcView.crop=nil;mpcView.lastAuto=nil;mpcView.manual=false;mpcView.candidate=nil
        mpcView.needsDisplay=true
        lcdNote("Connecting LCD…")
        lcdLog("opening viewer \(c.width)x\(c.height)")
        s.startCapture { error in
            if let error=error {self.stream(s,didStopWithError:error)}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+6) {
            guard self.stream===s,mpcView.screen==nil else{return}
            self.lcdLog("no image yet")
            self.lcdNote("Waiting for viewer • ⌘R to retry")
        }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error){
        DispatchQueue.main.async {
            guard self.stream===stream else{return}
            self.lcdLog("stream ended \((error as NSError).code)")
            self.stream=nil
            mpcView.screen=nil;mpcView.choosing=false;mpcView.needsDisplay=true
            self.lcdNote("LCD stopped • ⌘R to reconnect")
        }
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer b:CMSampleBuffer,of type:SCStreamOutputType){
        guard let buf=b.imageBuffer else{return};let detected=LCDCrop.detect(buf);let im=CIImage(cvPixelBuffer:buf)
        if let f=ci.createCGImage(im,from:im.extent){DispatchQueue.main.async{guard self.stream===stream else{return}
            let hadCrop=mpcView.crop != nil,first=mpcView.screen==nil,manual=mpcView.manual
            mpcView.receive(f,detected:detected)
            if first {self.lcdLog("first frame");self.lcdNote(nil)}
            if !hadCrop && mpcView.crop != nil {
                self.lcdLog("crop ready")
#if PANEL_LIGHTS
                SetupAssistant.shared.lcdChanged()
#endif
            }
            if first || manual != mpcView.manual || hadCrop != (mpcView.crop != nil) {self.update()}}}
    }
#endif
}
let v=Visual(); app.setActivationPolicy(.regular);app.delegate=v
let menu=NSMenu();let m=NSMenu();let item=NSMenuItem();menu.addItem(item);item.submenu=m
#if PANEL_LIGHTS
m.addItem(withTitle:"Setup guide",action:#selector(Visual.help),keyEquivalent:"/").target=v
m.addItem(withTitle:"Quit",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target=app
#else
for (name,action,key) in [("Setup guide",#selector(Visual.help),"/"),("Choose Akai Viewer window",#selector(Visual.pick),"r"),("Adjust LCD crop",#selector(Visual.recrop),"k"),("Automatic LCD crop",#selector(Visual.automatic),"j"),("Learn pads",#selector(Visual.learn),"l"),("Restore default pads",#selector(Visual.resetPads),"d"),("Quit",#selector(NSApplication.terminate(_:)),"q")]{let i=m.addItem(withTitle:name,action:action,keyEquivalent:key);i.target=key=="q" ? app:v}
#endif
#if ENHANCED
#if PANEL_LIGHTS
if CommandLine.arguments.contains("--check-lcd") || CommandLine.arguments.contains("--inspect-lcd") {
    do {try DirectLCD.test(CommandLine.arguments.contains("--inspect-lcd"));exit(0)}
    catch {print("USB LCD check failed");exit(1)}
}
if CommandLine.arguments.contains("--check-setup") || CommandLine.arguments.contains("--inspect-usb") {
    do {try checkSetup(CommandLine.arguments.contains("--inspect-usb"));exit(0)}
    catch {print("Setup package unavailable"); exit(1)}
}
let wizard=NSMenuItem(title:"Full setup…",action:#selector(SetupAssistant.show),keyEquivalent:"e")
wizard.keyEquivalentModifierMask=[.command,.shift]
wizard.target=SetupAssistant.shared
m.insertItem(wizard,at:0)
let panelMenuTitle="Connect or disconnect MPC"
let colorsItem=NSMenuItem(title:"Pad Colors…",action:#selector(PadCalibration.showColors),keyEquivalent:",")
colorsItem.target=PadCalibration.shared
m.insertItem(colorsItem,at:0)
#else
let panelMenuTitle="Start or stop Enhanced test"
#endif
let hw = NSMenuItem(title:panelMenuTitle,action:#selector(Visual.togglePanel),keyEquivalent:"e")
hw.target=v
m.insertItem(hw,at:0)
#if REPLAY_CHECK
if CommandLine.arguments.contains("--check-replay") {try! Regression.verify();exit(0)}
#endif
if CommandLine.arguments.contains("--check-panel") { runPanelTests(); exit(0) }
#endif
app.mainMenu=menu
#if PANEL_LIGHTS
if CommandLine.arguments.contains("--check"){
    precondition(m.items.map{$0.keyEquivalent}.sorted()==[",","/","e","e","q"])
    precondition(mpcView.panel.isValid && trial.surface == nil && !DirectLCD.shared.active)
    print("Full setup menu and panel OK");exit(0)
}
#else
if CommandLine.arguments.contains("--check"){LCDCrop.check();v.notes=defaultNotes
for n in 36...51 {
    let k=UInt8(n)
    v.parse([144,k,119]);precondition(mpcView.levels[n-36]==119)
    v.parse([160,k,62]);precondition(mpcView.levels[n-36]==62)
    v.parse([160,k,1,128,k,0]);precondition(mpcView.levels[n-36]==0)
}
v.parse([144,36,111,37,112,176,123,0,176,64,0]);precondition(mpcView.levels.isEmpty)
v.learning=[]; for n in 36...50 {v.parse([144,UInt8(n),110,UInt8(n),0])};precondition(v.learning?.count==15 && mpcView.levels[14]==0); precondition(mpcView.panel.isValid); print("Panel and MIDI parser OK");exit(0)}
#endif
app.run()
