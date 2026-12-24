#if PANEL_LIGHTS
import AppKit
import IOKit
import CryptoKit

enum USBCheck: String, Error {
    case absent = "Connect one powered MPC Sample directly with a USB data cable. Allow the accessory if macOS asks."
    case network = "Waiting for the MPC USB network. Check Developer Mode and reconnect the USB cable if needed."
    case invalid = "The setup files are missing or have changed. Reopen a fresh copy of Lights."
    case available = "MPC Sample found on USB"
    case login = "Check Developer Mode and the password on the MPC, then try again. The screen password can change after a restart."
    case trust = "The MPC host key could not be verified. Check which unit is connected. Lights won’t replace a saved key."
    case noAccess = "USB login did not finish. Enable Developer Mode, verify the cable and try again."
    case busy = "Lights couldn’t confirm that the Akai sampler is ready. Wait a minute and try again. Save your work before turning off the MPC."
    case unsupported = "This build supports the verified stock MPC Sample 1.4.0.8 setup only. Check the firmware and make sure the stock sampler is running."
    case recovery = "Setup was interrupted. Keep the MPC powered on for one minute so its recovery timer can run. Check the sampler before reconnecting."
    case restored = "Lights couldn’t connect to the controls. The Akai sampler app is running again. Check your MPC before retrying."
    case expired = "Setup timed out. You can reconnect when ready."

    // Match the actual network interface to its physical USB parent. A route
    // to the same private address over Wi-Fi is not a device match.
    static func detect() -> USBCheck {
        var iterator:io_iterator_t=0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOUSBHostDevice"),&iterator)==KERN_SUCCESS else {return .absent}
        defer {IOObjectRelease(iterator)}
        var found=0, names=[String]()
        func property(_ item:io_registry_entry_t,_ key:String)->Any? {
            IORegistryEntryCreateCFProperty(item,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
        }
        while true {
            let device=IOIteratorNext(iterator)
            if device==0 {break}
            defer {IOObjectRelease(device)}
            guard property(device,"idVendor") as? Int==0x09e8,property(device,"idProduct") as? Int==0x205c else {continue}
            found+=1
            var children:io_iterator_t=0
            if IORegistryEntryCreateIterator(device,kIOServicePlane,IOOptionBits(kIORegistryIterateRecursively),&children) != KERN_SUCCESS {continue}
            defer {IOObjectRelease(children)}
            while true {
                let child=IOIteratorNext(children)
                if child==0 {break}
                defer {IOObjectRelease(child)}
                if IOObjectConformsTo(child,"IOEthernetInterface") != 0,let name=property(child,"BSD Name") as? String {names.append(name)}
            }
        }
        guard found==1 else {return .absent}
        guard names.count==1, let name=names.first, name.range(of:"^en[0-9]+$",options:.regularExpression) != nil else {return .network}
        func query(_ executable:String,_ args:[String])->String {
            let task=Process(), pipe=Pipe()
            task.executableURL=URL(fileURLWithPath:executable)
            task.arguments=args; task.standardOutput=pipe; task.standardError=FileHandle.nullDevice
            do {try task.run()} catch {return ""}
            let data=pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            return task.terminationStatus==0 ? String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines):""
        }
        let route=query("/sbin/route",["-n","get","192.168.155.1"])
        guard route.components(separatedBy:"\n").contains(where:{$0.trimmingCharacters(in:.whitespaces)=="interface: "+name}),
              query("/usr/sbin/ipconfig",["getifaddr",name])=="192.168.155.2" else {return .network}
        return .available
    }
}

enum SetupSignal: String {
    case stock="SETUP_STOCK", reuse="SETUP_REUSE", starting="SETUP_STARTING", busy="SETUP_BUSY",
         unsupported="SETUP_UNSUPPORTED", recovery="SETUP_RECOVERY", restored="SETUP_RESTORED"
}

final class USBLink {
    let input=Pipe()
    private let errors=Pipe()
    private let payload:Data
    let body:String
    private(set) var waiting=false
    private(set) var sent=false
    private var issue:USBCheck?
    private var timer:DispatchWorkItem?

    init(resources:URL=root) throws {
        func load(_ name:String,_ digest:String) throws -> Data {
            let data=try Data(contentsOf:resources.appendingPathComponent(name))
            guard SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==digest else {throw USBCheck.invalid}
            return data
        }
        payload=try load("Lights.tar","aa8fd31ae5a0de8421e694433dcb9aecf279dc31ffb16d30650e1dcf4f5d2b70")
        let program=try load("Session.sh","d19fe0b2f4758f731538ca8e7c103327d1e7d8263062bd43b370939fab931b1c")
        body=String(decoding:program,as:UTF8.self)
    }
    // The normal OpenSSH trust database is checked as well. New public host
    // keys are written only to this app’s private directory after approval.
    static func configureSSH(_ task:Process, command:String, interactive:Bool) throws {
        let helper=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/USBPrompt")
        let fm=FileManager.default
        guard fm.isExecutableFile(atPath:helper.path) else {throw USBCheck.invalid}
        var options=["-T","-F","/dev/null","-o","ConnectTimeout=6","-o","IdentitiesOnly=yes","-o","ServerAliveInterval=4",
                     "-o","ServerAliveCountMax=2","-o","ClearAllForwardings=yes","-o","ForwardAgent=no",
                     "-o","UpdateHostKeys=no","-o","NumberOfPasswordPrompts=1","-o","PreferredAuthentications=publickey,password",
                     "-b","192.168.155.2"]
        if interactive {
            let support=try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                .appendingPathComponent("MPC Sample Lights",isDirectory:true)
            try fm.createDirectory(at:support,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let hosts=support.appendingPathComponent("known_hosts").path
            options+=["-o","StrictHostKeyChecking=ask","-o","UserKnownHostsFile=\""+hosts+"\" ~/.ssh/known_hosts ~/.ssh/known_hosts2"]
            task.environment=["PATH":"/usr/bin:/bin","LC_ALL":"C","SSH_ASKPASS":helper.path,
                              "SSH_ASKPASS_REQUIRE":"force","DISPLAY":"lights","LIGHTS_USB_AUTH":"1"]
        } else {
            options+=["-o","StrictHostKeyChecking=yes","-o","BatchMode=yes"]
        }
        task.executableURL=URL(fileURLWithPath:"/usr/bin/ssh")
        task.arguments=options+["root@192.168.155.1",command]
    }
    func configure(_ task:Process, reader:String, interactive:Bool=true, inspect:Bool=false) throws {
        let intent=inspect ? "inspect" : "connect"
        try Self.configureSSH(task,command:"intent="+intent+"\n"+body+"\n"+reader,interactive:interactive)
        task.standardInput=input
        task.standardError=errors
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let block=handle.availableData
            if block.isEmpty {handle.readabilityHandler=nil;return}
            // Do not store or display device/SSH output.
            let text=String(decoding:block,as:UTF8.self)
            let reason:USBCheck?
            if text.contains("HOST IDENTIFICATION HAS CHANGED") || text.contains("Host key verification failed") {reason = .trust}
            else if text.contains("Permission denied") {reason = .login}
            else {reason=nil}
            if let reason {DispatchQueue.main.async {self?.issue=reason}}
        }
    }
    func arm(_ seconds:Double) {
        timer?.cancel()
        let item=DispatchWorkItem { [weak self] in
            guard let self, trial.link===self else {return}
            let reason:USBCheck=self.sent ? .recovery : .expired
            trial.stop()
            SetupAssistant.shared.fail(reason)
        }
        timer=item
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:item)
    }
    func receive(_ message:SetupSignal) {
        switch message {
        case .stock where !sent && !waiting:
            waiting=true; arm(600); SetupAssistant.shared.confirm()
        case .reuse:
            try? input.fileHandleForWriting.close()
            arm(15)
        case .busy: issue = .busy
        case .unsupported: issue = .unsupported
        case .recovery: issue = .recovery
        case .restored: issue = .restored
        default: break
        }
    }
    func sendAfterConfirmation() {
        guard trial.link===self,waiting,!sent,trial.surface==nil else {return}
        waiting=false; sent=true; arm(85)
        let output=input.fileHandleForWriting
        let bytes=Data("SAVED-AND-STOPPED\n".utf8)+payload
        // Transfer off the main queue. EOF, a partial archive or a second
        // click can never authorize another sampler restart.
        _=fcntl(output.fileDescriptor,F_SETNOSIGPIPE,1)
        DispatchQueue.global(qos:.userInitiated).async {
            defer {try? output.close()}
            try? output.write(contentsOf:bytes)
        }
    }
    var failure:USBCheck {issue ?? (sent ? .recovery:.noAccess)}
    func connected() {
        timer?.cancel();waiting=false
        SetupAssistant.shared.connected()
    }
    func close() {
        timer?.cancel()
        if !sent {try? input.fileHandleForWriting.close()}
        errors.fileHandleForReading.readabilityHandler=nil
    }
}
#endif
