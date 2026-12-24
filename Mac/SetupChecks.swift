#if PANEL_LIGHTS
import AppKit

func checkSetup(_ device:Bool) throws {
    let link=try USBLink()
    let task=Process()
    try link.configure(task,reader:"",interactive:false,inspect:true)
    precondition(task.arguments!.last!.hasPrefix("intent=inspect\n"))
    precondition(task.arguments!.contains("BatchMode=yes"))
    var reader=PanelMessages()
    precondition(reader.append(Data("SETUP_ST".utf8)).isEmpty)
    precondition(reader.append(Data("OCK\nSETUP_UNKNOWN\nSETUP_REUSE\nPANEL_READY\n".utf8)) == [.setup(.stock),.setup(.reuse),.started])
    if !device {
        SetupAssistant.shared.checkLayout()
        print("Setup package and framing OK")
        return
    }
    let detection=USBCheck.detect()
    print(detection.rawValue)
    guard detection == .available else {exit(2)}
    let output=Pipe()
    task.standardOutput=output
    try task.run()
    try link.input.fileHandleForWriting.close()
    let raw=output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    let state=reader.append(raw)
    guard task.terminationStatus==0,state == [.setup(.reuse)] || state == [.setup(.stock)] else {print("USB check failed"); exit(3)}
    print(state == [.setup(.reuse)] ? "Healthy existing session" : "Stock sampler ready for consent")
    link.close()
}
#endif
