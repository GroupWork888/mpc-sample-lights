#if PANEL_LIGHTS
import AppKit
import CryptoKit
import zlib

enum LCDProblem:Error {
    case malformed, disconnected, package
}

// One frame per independent compressed record. Fixed output dimensions keep
// memory bounded, including for malformed or fragmented USB packets.
struct LCDPackets {
    static let size=320*240*4
    static let rect=CGRect(x:0,y:0,width:320,height:240)
    private var pending=Data()
    private(set) var beats=0, frames=0
    mutating func receive(_ input:Data) throws -> Data? {
        guard input.count<=65536 else {throw LCDProblem.malformed}
        pending.append(input)
        var latest:Data?
        while pending.count>=8 {
            guard pending.prefix(4).elementsEqual([76,67,68,49]) else {throw LCDProblem.malformed}
            let n=pending.dropFirst(4).prefix(4).reduce(0){($0 << 8)|Int($1)}
            guard n<=Self.size+4096 else {throw LCDProblem.malformed}
            if pending.count < 8+n {break}
            if n==0 {beats+=1}
            else {
                var pixels=Data(count:Self.size)
                var amount=uLongf(Self.size)
                let result=try pending.withUnsafeBytes{ (src:UnsafeRawBufferPointer) in
                    try pixels.withUnsafeMutableBytes{ (dst:UnsafeMutableRawBufferPointer) -> Int32 in
                        guard let output=dst.bindMemory(to:UInt8.self).baseAddress,
                              let input=src.bindMemory(to:UInt8.self).baseAddress else {throw LCDProblem.malformed}
                        return uncompress(output,&amount,input+8,uLong(n))
                    }
                }
                guard result==Z_OK,amount==Self.size else {throw LCDProblem.malformed}
                latest=pixels;frames+=1
            }
            pending.removeFirst(8+n)
        }
        return latest
    }
    static func image(_ pixels:Data) throws -> CGImage {
        guard pixels.count==size, let provider=CGDataProvider(data:pixels as CFData),
              let image=CGImage(width:320,height:240,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:1280,
                space:CGColorSpace(name:CGColorSpace.sRGB)!,
                bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little),
                provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else {throw LCDProblem.malformed}
        return image
    }
}

private enum LCDCommand {
    static func resources() throws -> (URL,String) {
        let tool=root.appendingPathComponent("lcd-reader")
        let script=try Data(contentsOf:root.appendingPathComponent("lcd.sh"))
        let executable=try Data(contentsOf:tool)
        func sha(_ bytes:Data)->String {SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()}
        guard sha(script)=="81b198e4ce419cfbbd1fdf8819b731d4090da9328d4c8386ae1b28a845a2b1aa",
              sha(executable)=="cc89426d7384f7bff826e885ae261a4286330d64a135a34c56f2b6929306889b" else {throw LCDProblem.package}
        return (tool,String(decoding:script,as:UTF8.self))
    }
    static func prepare(_ p:Process,output:Pipe,interactive:Bool,brief:Bool) throws {
        let (tool,script)=try resources()
        try USBLink.configureSSH(p,command:"duration="+(brief ? "3":"live")+"\n"+script,interactive:interactive)
        p.standardInput=try FileHandle(forReadingFrom:tool)
        p.standardOutput=output
        p.standardError=FileHandle.nullDevice
    }
}

final class DirectLCD:NSObject {
    static let shared=DirectLCD()
    private var process:Process?
    private var generation=UUID()
    private var deadline:Timer?
    private var received=false
    private var lastActivity=0.0
    private(set) var active=false
    private var lab:Bool {CommandLine.arguments.contains("--trial")}
    private func report(_ message:String){
        if lab {FileHandle.standardError.write(Data(("USB LCD • "+message+"\n").utf8))}
    }
    private func note(_ message:String?) {
        trial.pickerNote=message
        trial.refresh()
    }
    func start() {
        guard !active,trial.surface != nil else {return}
        active=true
        let id=UUID();generation=id
        note("Checking USB display…")
        DispatchQueue.global(qos:.userInitiated).async {
            let result=USBCheck.detect()
            DispatchQueue.main.async {
                guard self.generation==id else {return}
                guard result == .available else {self.stop(reason:result.rawValue);return}
                self.launch(id)
            }
        }
    }
    // Foundation's read(upToCount:) may wait for the requested byte count
    // on a pipe. Read a single available chunk, including tiny idle records.
    private static func readChunk(_ handle:FileHandle) throws -> Data? {
        var data=Data(count:65536)
        let n=data.withUnsafeMutableBytes { raw -> Int in
            var count=0
            repeat {count=Darwin.read(handle.fileDescriptor,raw.baseAddress,raw.count)} while count<0 && errno==EINTR
            return count
        }
        if n<0 {throw LCDProblem.disconnected}
        if n==0 {return nil}
        data.count=n
        return data
    }
    private func launch(_ id:UUID) {
        let p=Process(),output=Pipe()
        do {
            try LCDCommand.prepare(p,output:output,interactive:!lab,brief:false)
            try p.run()
        } catch {stop(reason:"USB display unavailable • check the Lights app");return}
        process=p
        lastActivity=ProcessInfo.processInfo.systemUptime
        note("Connecting USB LCD…")
        deadline=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in
            guard let self,self.generation==id else {return}
            let age=ProcessInfo.processInfo.systemUptime-self.lastActivity
            if age > (self.received ? 4:180) { self.stop(reason:"USB LCD timed out") }
        }
        // Apply backpressure on the private reader rather than queueing
        // historical screens while the main thread is busy.
        DispatchQueue.global(qos:.userInitiated).async {
            var decoder=LCDPackets()
            let fd=output.fileHandleForReading
            do {
                while let block=try Self.readChunk(fd) {
                    let previous=decoder.beats
                    let frame=try decoder.receive(block).map(LCDPackets.image)
                    if frame==nil && previous==decoder.beats {continue}
                    let count=decoder.frames
                    let keep=DispatchQueue.main.sync {
                        guard self.generation==id else {return false}
                        self.lastActivity=ProcessInfo.processInfo.systemUptime
                        if let frame {self.display(frame,count:count)}
                        return true
                    }
                    if !keep {return}
                }
            } catch { /* Reject invalid input and clear any last frame. */ }
            DispatchQueue.main.async {
                guard self.generation==id else {return}
                self.stop(reason:self.received ? "USB LCD ended" :
                    "Check stock sampler, USB and Developer Mode")
            }
        }
    }
    private func display(_ image:CGImage,count:Int) {
        let first = !received
        if first {
            received=true
            mpcView.choosing=false;mpcView.manual=false
            mpcView.lastAuto=nil;mpcView.candidate=nil
        }
        mpcView.screen=image;mpcView.crop=LCDPackets.rect
        mpcView.needsDisplay=true
        if first {
            note(nil)
            SetupAssistant.shared.lcdChanged()
        }
        if first || count<=5 || count%50==0 {report("320×240 frame \(count)")}
    }
    func stop(reason:String?=nil) {
        guard active else {return}
        active=false;generation=UUID()
        deadline?.invalidate();deadline=nil
        if let p=process,p.isRunning {p.terminate()}
        process=nil
        if received {
            mpcView.screen=nil;mpcView.crop=nil;mpcView.choosing=false
            mpcView.needsDisplay=true
        }
        received=false
        note(nil)
        if let reason {
            trial.stop()
            SetupAssistant.shared.connectionFailed(reason)
        }
        report("disconnected")
    }

    static func test(_ live:Bool) throws {
        _=try LCDCommand.resources()
        var pixels=Data(count:LCDPackets.size)
        // First two hardware pixels are B,G,R,X bytes. Test red then blue.
        pixels[2]=255;pixels[4]=255
        var length=compressBound(uLong(pixels.count))
        var compressed=Data(count:Int(length))
        let code=compressed.withUnsafeMutableBytes{ out in
            pixels.withUnsafeBytes{ src in
                compress2(out.bindMemory(to:UInt8.self).baseAddress,&length,src.bindMemory(to:UInt8.self).baseAddress,uLong(src.count),1)
            }
        }
        precondition(code==Z_OK)
        var pkt=Data("LCD1".utf8)
        withUnsafeBytes(of:UInt32(length).bigEndian){pkt.append(contentsOf:$0)}
        pkt.append(compressed.prefix(Int(length)))
        var packets=LCDPackets(),decoded:Data?
        for byte in pkt {
            if let x=try packets.receive(Data([byte])) {decoded=x}
        }
        let beat=Data([76,67,68,49,0,0,0,0])
        let out=try packets.receive(beat+pkt+beat)
        precondition(decoded==pixels && out==pixels && packets.beats==2 && packets.frames==2)
        let image=try LCDPackets.image(pixels)
        let bitmap=NSBitmapImageRep(cgImage:image)
        let red=bitmap.colorAt(x:0,y:0)!.usingColorSpace(.sRGB)!
        let blue=bitmap.colorAt(x:1,y:0)!.usingColorSpace(.sRGB)!
        precondition(red.redComponent>0.98 && red.blueComponent<0.02 && blue.blueComponent>0.98)
        for invalid in [Data(repeating:0,count:8),Data([76,67,68,49,255,255,255,255]),Data([76,67,68,49,0,0,0,1,0])] {
            var test=LCDPackets()
            do { _=try test.receive(invalid);preconditionFailure("Malformed record accepted") }
            catch LCDProblem.malformed {}
        }
        print("USB LCD frames, colors, fragmentation and invalid input OK")
        if !live {return}
        guard USBCheck.detect() == .available else {throw LCDProblem.disconnected}
        let task=Process(),pipe=Pipe()
        try LCDCommand.prepare(task,output:pipe,interactive:false,brief:true)
        try task.run()
        var stream=LCDPackets()
        while let block=try Self.readChunk(pipe.fileHandleForReading) {
            if let pixels=try stream.receive(block) {_=try LCDPackets.image(pixels)}
        }
        task.waitUntilExit()
        guard task.terminationStatus==0,stream.frames>0 else {throw LCDProblem.disconnected}
        print("USB LCD decoded 320x240 • frames \(stream.frames) • idle heartbeats \(stream.beats)")
    }
}
#endif
