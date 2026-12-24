import AppKit

func runPanelTests() {
    let input = [0xb0,16,0,0xb0,17,127,0xb0,18,64,0xb0,20,91,0x90,43,127]
    let block = [0,input.count]+Array(repeating:0,count:14)+input+[0]
    let pad = [240,71,127,92,101,0,4,1,127,59,0,247]
    func sample(_ bytes:[Int],_ read:Bool)->String {
        let prefix=read ? "read(36" : "write(37"
        return "[pid  1234] "+prefix+", \""+bytes.map{String(format:"\\x%02x",$0)}.joined()+"\", 65536) = \(bytes.count)\n"
    }
    let log = "PANEL_READY\n"+sample(block,true)+sample([176,43,2]+pad,false)+"PANEL_CLEAN\n"
    var p=PanelMessages()
    var changes=[SurfaceChange]()
    for byte in log.utf8 { changes += p.append(Data([byte])) }
    precondition(changes == [.started,.position(16,0),.position(17,127),.position(18,64),.position(20,91),.button(43,true),.light(43,2),.padRGB(1,127,59,0),.clean])
    var q=PanelMessages()
    precondition(q.append(Data(sample([0,18]+Array(repeating:0,count:30),true).utf8)).isEmpty)
    precondition(q.append(Data(sample([240,71,127,92,101,0,4,18,127,0,0,247],false).utf8)).isEmpty)
    precondition(q.append(Data(sample(Array(pad.prefix(4)),false).utf8)).isEmpty)
    precondition(q.append(Data(sample(Array(pad.dropFirst(4)),false).utf8)) == [.padRGB(1,127,59,0)])
    precondition(q.append(Data(sample([153,37,80],false).utf8)).isEmpty)
    var monitor=PanelMessages()
    let live="PANEL_READY\nKEY b01000b0117fb0\nLED b02b02f0477f5c650004\nKEY 1240b0145b902b7f\nLED 017f3b00f7\nPANEL_CLEAN\n"
    let events=live.utf8.flatMap{monitor.append(Data([$0]))}
    precondition(events == [.started,.position(16,0),.position(17,127),.light(43,2),.position(18,64),.position(20,91),.button(43,true),.padRGB(1,127,59,0),.clean])
    precondition(monitor.append(Data("LED f0477f5c650004\nLED 73xyz0\nLED 017f3b00f7\n".utf8)).isEmpty)
    precondition(monitor.append(Data("LED 902b7f\nKEY f0477f5c650004017f3b00f7\n".utf8)).isEmpty)
    let h=HardwareView()
    h.consume(changes,on:mpcView)
    precondition(h.positions[20]==91 && h.held.contains(43) && h.colors.count==1)
    h.consume([.hit(15,97),.pressure(15,70),.button(43,false)],on:mpcView)
    precondition(mpcView.levels[15]==70 && h.held.isEmpty)
    h.consume([.hit(15,0)],on:mpcView)
    precondition(mpcView.levels[15]==0)
    if CommandLine.arguments.contains("--render-check") {
        trial.surface=h
        mpcView.setFrameSize(NSSize(width:820,height:1000))
        let bitmap=mpcView.bitmapImageRepForCachingDisplay(in:mpcView.bounds)!
        mpcView.cacheDisplay(in:mpcView.bounds,to:bitmap)
        let url=URL(fileURLWithPath:"Diagnostics/.local/preview.png")
        try! bitmap.representation(using:.png,properties:[:])!.write(to:url)
    }
    print("Enhanced positions, buttons, colors and fragmented input OK")
}
