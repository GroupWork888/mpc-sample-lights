import AppKit

// OpenSSH launches this small, independent AskPass process. Only accept the
// two known USB prompts. The parent app never receives the password.
enum Request: Equatable {
    case trust(String), password, reject
    static func parse(_ text: String) -> Request {
        if text.trimmingCharacters(in:.whitespacesAndNewlines) == "root@192.168.155.1's password:" {return .password}
        let lines = text.components(separatedBy:"\n")
        guard let first = lines.first, first.hasPrefix("The authenticity of host '192.168.155.1 "),
              first.contains("can't be established"), text.contains("continue connecting"),
              let item = lines.first(where:{$0.contains("key fingerprint is SHA256:") || $0.contains("key fingerprint is: SHA256:")}),
              let fingerprint = item.range(of:#"SHA256:[A-Za-z0-9+/]{43}(?=\.|\s|$)"#,options:.regularExpression)
        else {return .reject}
        return .trust(String(item[fingerprint]))
    }
}
if CommandLine.arguments == [CommandLine.arguments[0],"--check"] {
    let fp="SHA256:"+String(repeating:"A",count:43)
    let question="The authenticity of host '192.168.155.1 (192.168.155.1)' can't be established.\nED25519 key fingerprint is "+fp+".\nAre you sure you want to continue connecting (yes/no/[fingerprint])? "
    precondition(Request.parse(question) == .trust(fp))
    precondition(Request.parse(question.replacingOccurrences(of:"fingerprint is ",with:"fingerprint is: ")) == .trust(fp))
    precondition(Request.parse("root@192.168.155.1's password: ") == .password)
    for other in ["Password:","root@192.168.155.11's password:", "Enter passphrase for key", question.replacingOccurrences(of:"192.168.155.1",with:"other")] {
        precondition(Request.parse(other) == .reject)
    }
    print("USB prompt validation OK")
    exit(0)
}
guard CommandLine.arguments.count == 2,ProcessInfo.processInfo.environment["LIGHTS_USB_AUTH"]=="1" else {exit(1)}
let request=Request.parse(CommandLine.arguments[1])
guard request != .reject else {exit(1)}
let application=NSApplication.shared
application.setActivationPolicy(.accessory)
let alert=NSAlert()
let field=NSSecureTextField(frame:NSRect(x:0,y:0,width:328,height:26))
switch request {
case .trust(let fingerprint):
    alert.messageText="Trust this MPC Sample?"
    alert.informativeText="Only continue if you connected this MPC directly by USB and recognize it. Lights will remember this public host key on your Mac. Cancel if you’re unsure.\n\n192.168.155.1\n"+fingerprint
    alert.addButton(withTitle:"Cancel")
    alert.addButton(withTitle:"Trust MPC")
case .password:
    alert.messageText="Connect to MPC Sample"
    alert.informativeText="Type the password shown under Dev Enhancements → Remote Screen. Lights doesn’t save it.\n\nBefore clicking Connect, leave the password page on the MPC. Your entire MPC screen will be visible in the preview."
    field.placeholderString="MPC password"
    alert.accessoryView=field
    alert.addButton(withTitle:"Connect")
    alert.addButton(withTitle:"Cancel")
    alert.window.initialFirstResponder=field
case .reject: exit(1)
}
alert.window.title="MPC Sample Lights"
alert.window.level = .floating
alert.window.sharingType = .none
let parent=getppid()
let check=Timer(timeInterval:0.5,repeats:true){_ in
    if getppid() != parent || getppid()==1 {exit(1)}
}
RunLoop.main.add(check,forMode:.modalPanel)
application.activate(ignoringOtherApps:true)
let answer=alert.runModal()
guard getppid()==parent && getppid()>1 else {exit(1)}
switch request {
case .trust:
    guard answer == .alertSecondButtonReturn else {exit(1)}
    print("yes")
case .password:
    guard answer == .alertFirstButtonReturn, !field.stringValue.isEmpty else {exit(1)}
    FileHandle.standardOutput.write(Data((field.stringValue+"\n").utf8))
    field.stringValue=""
case .reject: exit(1)
}
