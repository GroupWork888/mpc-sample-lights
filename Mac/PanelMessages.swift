import Foundation

// The only device events accepted by the experimental UI.
enum SurfaceChange: Equatable {
#if PANEL_LIGHTS
    case setup(SetupSignal)
#endif
    case started, clean, heartbeat
    case position(Int, Int)
    case button(Int, Bool)
    case wheel(Int)
    case hit(Int, Int)
    case pressure(Int, Int)
    case light(Int, Int)
    case padRGB(Int, Int, Int, Int)
}

struct PanelMessages {
    // Panel note numbers in physical order, bottom left first.
    static let notes = [37,36,42,82,40,38,46,44,48,47,45,43,49,55,51,53]
    private var rx = [Int]()
    private var tx = [Int]()
    private var line = [UInt8]()
    private var discard = false
    private static let expression = try! NSRegularExpression(pattern:
        #"^(?:\[pid\s+\d+\]\s+)?(read\(36|write\(37), "((?:\\x[0-9a-f]{2})+)", \d+\)\s+= (\d+)$"#)
    mutating func append(_ chunk: Data) -> [SurfaceChange] {
        var result = [SurfaceChange]()
        for ch in chunk {
            if ch == 10 {
                if !discard && !line.isEmpty { result += parse(String(decoding:line, as:UTF8.self)) }
                discard = false
                line.removeAll(keepingCapacity: true)
            } else if line.count < 17000 { line.append(ch) }
            else { discard = true }
        }
        return result
    }
    private mutating func parse(_ s: String) -> [SurfaceChange] {
#if PANEL_LIGHTS
        if let code=SetupSignal(rawValue:s) { return [.setup(code)] }
#endif
        if s == "PANEL_IDLE" { return [.heartbeat] }
        if s == "PANEL_READY" { return [.started] }
        if s == "PANEL_CLEAN" { return [.clean] }
        // This per-launch monitor already emits plain MIDI, without ALSA timestamps.
        if s.hasPrefix("LED ") || s.hasPrefix("KEY ") {
            let bytes = s.utf8.dropFirst(4)
            let isKey=s.hasPrefix("KEY ")
            guard !bytes.isEmpty, bytes.count <= 2048, bytes.count.isMultiple(of:2) else {
                if isKey { rx.removeAll() } else { tx.removeAll() }
                return []
            }
            var block=[Int](),hi:Int?
            block.reserveCapacity(bytes.count/2)
            for b in bytes {
                let n:Int
                switch b {
                case 48...57: n=Int(b)-48
                case 97...102: n=Int(b)-87
                default:
                    if isKey { rx.removeAll() } else { tx.removeAll() }
                    return []
                }
                if let h=hi { block.append((h<<4)|n);hi=nil } else {hi=n}
            }
            if isKey {return Self.messages(block,buffer:&rx,input:true)}
            return Self.messages(block,buffer:&tx,input:false)
        }
        let str = s as NSString
        guard let match = Self.expression.firstMatch(in:s, range:NSRange(location:0, length:str.length)),
              let len = Int(str.substring(with: match.range(at:3))), len <= 4096, len > 0 else { return [] }
        let isRead = str.substring(with:match.range(at:1)) == "read(36"
        let parts = str.substring(with:match.range(at:2)).components(separatedBy:"\\x").dropFirst()
        let data = parts.prefix(len).compactMap { Int($0, radix:16) }
        guard data.count == len else { return [] }
        if !isRead { return Self.messages(data, buffer:&tx, input:false) }
        // Linux snd_rawmidi_framing_tstamp, 16-byte header and up to 16 MIDI bytes.
        guard len % 32 == 0 else { return [] }
        var out = [SurfaceChange]()
        for offset in stride(from:0, to:len, by:32) {
            let n = data[offset+1]
            guard data[offset] == 0, n <= 16 else { rx.removeAll(); continue }
            out += Self.messages(Array(data[(offset+16)..<(offset+16+n)]),buffer:&rx,input:true)
        }
        return out
    }
    private static func messages(_ data:[Int], buffer b:inout [Int], input:Bool) -> [SurfaceChange] {
        var out = [SurfaceChange]()
        for x in data {
            if x >= 248 { continue }
            if x == 247 {
                if !input && b.count == 11 && b.prefix(7).elementsEqual([240,71,127,92,101,0,4]) && b[7]<16 {
                    out.append(.padRGB(b[7],b[8],b[9],b[10]))
                }
                b.removeAll(keepingCapacity:true)
                continue
            }
            if x >= 128 { b = [x]; continue }
            guard let code = b.first else { continue }
            if code == 240 {
                if b.count <= 11 { b.append(x) }
                continue
            }
            b.append(x)
            guard b.count == 3 else { continue }
            let k=b[1], v=b[2]
            b.removeAll(keepingCapacity:true)
            if !input {
                if code==176 { out.append(.light(k,v)) }
                continue
            }
            switch code {
            case 176 where (16...20).contains(k): out.append(.position(k,v))
            case 176 where k==100 && (v==1 || v==127): out.append(.wheel(v==1 ? 1 : -1))
            case 128,144: out.append(.button(k,code==144 && v>0))
            case 137,153,169:
                guard let i = notes.firstIndex(of:k) else { continue }
                if code == 169 { out.append(.pressure(i,v)) }
                else { out.append(.hit(i,code==137 ? 0 : v)) }
            default: break
            }
        }
        return out
    }
}
