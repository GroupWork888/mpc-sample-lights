import AppKit

final class HardwareView {
    // Coordinates on the 1640x2000 render. The keys are the physical panel's IDs.
    static let keys:[Int:[Int]] = [
        6:[118,673],7:[272,673],1:[118,772],0:[272,772],49:[118,905],35:[272,905],
        9:[118,1551],11:[272,1551],12:[640,209,92,52],13:[774,209,92,52],14:[908,209,92,52],
        75:[1249,673],43:[1403,673],74:[1249,772],40:[1403,772],36:[1249,905],53:[1403,905],
        55:[1249,1285],54:[1403,1285],73:[1249,1413,117,85],80:[1403,1413,117,85],
        81:[1249,1533,117,85],82:[1403,1533,117,85],111:[1302,1071,166,166]
    ]
    var positions = [Int:Int]()
    var held = Set<Int>()
    var lights = [Int:Int]()
    var colors = [Int:NSColor]()
    var wheel = 0
    private var generation = 0

    func consume(_ events:[SurfaceChange], on panel:Panel) {
        for event in events {
            switch event {
#if PANEL_LIGHTS
            case .setup: break
#endif
            case .started, .clean, .heartbeat: break
            case .position(let k,let v): positions[k] = v
            case .light(let k,let v): lights[k] = v
            case .padRGB(let i,let r,let g,let b):
                colors[i] = NSColor(srgbRed:CGFloat(r)/127,green:CGFloat(g)/127,blue:CGFloat(b)/127,alpha:1)
            case .button(let k,let down):
                if down { held.insert(k) } else { held.remove(k) }
            case .wheel(let delta):
                generation += 1
                let id = generation
                wheel = delta
                DispatchQueue.main.asyncAfter(deadline:.now()+0.145) { [weak self,weak panel] in
                    guard let self, self.generation == id else { return }
                    self.wheel=0; panel?.needsDisplay=true
                }
            case .hit(let i,let v): panel.hit(i,v)
            case .pressure(let i,let v):
                if (panel.levels[i] ?? 0) > 0 {panel.levels[i] = max(v,1)}
            }
        }
        panel.needsDisplay=true
    }

#if PANEL_LIGHTS
    // Preserve the reported colors for diagnostics. Calibrate only the
    // rendered rim, using the current mode lamp rather than a pad number.
    func padLight(_ raw:NSColor)->NSColor {
        let r=raw.redComponent,g=raw.greenComponent,b=raw.blueComponent
        let peak=max(r,g,b)
        guard peak>0 else { return raw }
        // A pure green signal includes the sampler's animated SEQ pulse.
        // Its entire brightness envelope, including zero, passes through.
        if r==0 && b==0 { return raw }
        // Low panel levels are nearly invisible against the dark backplate
        // when treated as encoded sRGB. Lift the peak, retaining channel ratios.
        let light=pow(peak,0.30)
        if lights[7]==2 && r==g && b==0 {
            // SEQ's equal R/G commands look green on this physical panel.
            return NSColor(srgbRed:0.16*light,green:light,blue:0.36*light,alpha:1)
        }
        if let signal = WarmPad.identify(raw, seq: lights[7] == 2) {
            return PadPalette.current[signal].color(level:light)
        }
        let scale=light/peak
        return NSColor(srgbRed:min(1,r*scale),green:min(1,g*scale),blue:min(1,b*scale),alpha:1)
    }

    static func drawPadRim(_ rect:CGRect, color:NSColor) {
        // The translucent skirt is wider below the opaque rubber face.
        // Clip the glow to the pad cell to keep adjacent unlit pads dark.
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect:rect.insetBy(dx:-12,dy:-8)).addClip()
        let skirt=NSBezierPath(roundedRect:rect.insetBy(dx:-5,dy:-4),xRadius:12,yRadius:12)
        skirt.append(NSBezierPath(roundedRect:CGRect(x:rect.minX+3,y:rect.minY+1,
            width:rect.width-6,height:rect.height-8),xRadius:8,yRadius:8))
        skirt.windingRule = .evenOdd
        let halo=NSShadow()
        halo.shadowOffset = .zero
        halo.shadowBlurRadius=6
        halo.shadowColor=color.withAlphaComponent(0.58)
        halo.set()
        color.withAlphaComponent(0.72).setFill()
        skirt.fill()
        // A gentle falloff matches the way light escapes beneath each pad.
        let edge=color.blended(withFraction:0.13,of:.white) ?? color
        NSGradient(colors:[color.withAlphaComponent(0.10),color.withAlphaComponent(0.63),edge])?.draw(in:skirt,angle:90)
    }
#endif

    func draw(on panel:Panel) {
        func paint(_ code:Int)->NSColor {
            NSColor(srgbRed:CGFloat(code>>16 & 255)/255,green:CGFloat(code>>8 & 255)/255,blue:CGFloat(code & 255)/255,alpha:1)
        }
        func rounded(_ r:CGRect,_ radius:CGFloat)->NSBezierPath {
            NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius)
        }
        func fill(_ r:CGRect,_ radius:CGFloat,_ color:NSColor) {
            color.setFill(); rounded(r,radius).fill()
        }
        func glow(_ path:NSBezierPath,_ color:NSColor,_ width:CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            let shade = NSShadow()
            shade.shadowBlurRadius=10
            shade.shadowColor=color.withAlphaComponent(0.7)
            shade.shadowOffset = .zero
            shade.set(); color.setStroke(); path.lineWidth=width; path.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
        // Remove the rendered markers. A new connection has no position snapshot.
        for (index,center) in [[531,754,55],[820,754,52],[1106,754,53],[255,454,55]].enumerated() {
            let x=CGFloat(center[0]),y=CGFloat(center[1]),r=CGFloat(center[2])
            let disc=NSBezierPath(ovalIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
            NSGradient(colors:[paint(0xa9b6c0),paint(0x8092a3),paint(0x617483)])!.draw(in:disc,angle:80)
            paint(0xeee8d7).setStroke(); disc.lineWidth=4; disc.stroke()
            guard let raw=positions[16+index] else {continue}
            let a=(CGFloat(raw)/127-0.5)*CGFloat.pi*1.5
            let mark=NSBezierPath(); mark.lineCapStyle = .round
            mark.move(to:CGPoint(x:x+sin(a)*4,y:y-cos(a)*4))
            mark.line(to:CGPoint(x:x+sin(a)*(r+6),y:y-cos(a)*(r+6)))
            paint(0x576573).setStroke(); mark.lineWidth=16; mark.stroke()
            paint(0xfff6da).setStroke(); mark.lineWidth=12; mark.stroke()
        }
        let slot=rounded(CGRect(x:203,y:1052,width:104,height:413),12)
        NSGradient(colors:[paint(0xb2a994),paint(0xeee9da),paint(0xe6dfcc),paint(0xc6bfae)])!.draw(in:slot,angle:92)
        fill(CGRect(x:233,y:1105,width:42,height:310),4,paint(0x0b0e14))
        if let value=positions[20] {
            let y=1181+CGFloat(127-2*value)*0.98
            fill(CGRect(x:219,y:y+6,width:81,height:157),9,NSColor.black.withAlphaComponent(0.28))
            let fader=rounded(CGRect(x:216,y:y,width:77,height:157),7)
            NSGradient(colors:[paint(0xd3cbb8),paint(0xfffaeb),paint(0xe4dcc7),paint(0xfcf5e0),paint(0xafa790)])!.draw(in:fader,angle:90)
            fill(CGRect(x:216,y:y+74,width:77,height:10),1,paint(0x485f70))
            for dy in [15,21,27,33,124,130,136,142]{
                fill(CGRect(x:222,y:y+CGFloat(dy),width:65,height:2),1,NSColor.black.withAlphaComponent(0.13))
            }
        }
        // Bank LEDs arrive independently of presses. Cover the printed A
        // only after the surface has reported a bank, including an all-off state.
        if (57...64).contains(where:{lights[$0] != nil}) {
            fill(CGRect(x:390,y:371,width:160,height:98),9,paint(0x03050a))
            for (i,letter) in "ABCDEFGH".enumerated() {
                let on=(lights[57+i] ?? 0)>0
                let attrs:[NSAttributedString.Key:Any]=[
                    .font:NSFont.systemFont(ofSize:30,weight:.bold),
                    .foregroundColor:on ? paint(0xf4f9ff):paint(0x1c2437)]
                let text=String(letter) as NSString
                let size=text.size(withAttributes:attrs)
                let mid=CGPoint(x:414+36*(i%4),y:i<4 ? 440:400)
                text.draw(at:CGPoint(x:mid.x-size.width/2,y:mid.y-size.height/2),withAttributes:attrs)
            }
        }
        // Suppress pre-rendered static meter segments while feedback is unknown.
        for x in [1102,1142] {
            for y in [323,384,444,505,566] {
                fill(CGRect(x:x-13,y:y-23,width:26,height:46),2,paint(0x04060e))
                fill(CGRect(x:x-8,y:y-19,width:16,height:38),2,paint(0x0e1421))
            }
        }
        for i in 0..<16 {
            let r=CGRect(x:452+192*(i%4),y:1458-192*(i/4),width:160,height:161)
            let rim=rounded(r.insetBy(dx:-1,dy:-1),12)
            paint(0x0c1425).setStroke(); rim.lineWidth=13; rim.stroke()
            let v=panel.levels[i] ?? 0
            let hit=v>0 || panel.flashes[i] != nil
            if let color=colors[i], color.brightnessComponent>0 {
#if PANEL_LIGHTS
                Self.drawPadRim(r,color:padLight(color))
#else
                glow(rim,color,8)
#endif
            }
            if hit {
                // A hit is shown on the pad face, independently of its reported rim color.
                fill(r.insetBy(dx:5,dy:5),8,NSColor.white.withAlphaComponent(0.18+CGFloat(v)/350))
                glow(rounded(r.insetBy(dx:5,dy:5),8),.white,3)
            }
        }
        for (key,p) in Self.keys {
            let x=p[0],y=p[1],w=p.count>2 ? p[2] : 117,h=p.count>3 ? p[3] : 64
            let active = held.contains(key)
            let level = lights[key] ?? 0
            let color:NSColor = (key==73 || key==80) ? paint(0xff453e) : key==82 ? paint(0x40ff91) : .white
            if [73,80,81,82].contains(key) {
                fill(CGRect(x:x+6,y:y+56,width:104,height:17),4,paint(0x232834))
                if level>0 { fill(CGRect(x:x+9,y:y+59,width:98,height:11),3,color.withAlphaComponent(level==1 ? 0.32:1)) }
            }
            let bounds=CGRect(x:x+1,y:y+1,width:w-2,height:h-2)
            let face=key==111 ? NSBezierPath(ovalIn:bounds) : rounded(bounds,9)
            // CC 0 is off, 1 is dim and 2 is bright on the observed mode
            // buttons. The surface supplies brightness. Tint comes from the
            // button artwork. A held control keeps its distinct gold highlight.
            if !active && level>0 && ![73,80,81,82].contains(key) {
                let bright=level>=2
                let tint:NSColor
                switch key {
                case 0,1: tint=paint(0xff8537)
                case 40,43,74,75: tint=paint(0x43caff)
                case 53: tint=paint(0xf6fbff)
                default: tint=paint(0xf7fbff)
                }
                let lit=tint.withAlphaComponent(bright ? 1:0.33)
                glow(face,lit,bright ? 5:2.5)
                tint.withAlphaComponent(bright ? 0.22:0.045).setFill()
                face.fill()
            }
            if active || (key==111 && wheel != 0) {
                let c = active ? paint(0xffdf82) : key==111 ? paint(0x22c8fc) : color
                glow(face,c,active ? 6:4)
                c.withAlphaComponent(active ? 0.22:0.09).setFill();face.fill()
            }
        }
    }
}
