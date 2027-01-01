// A01. Opt-in diagnostic only. No login items, production IDs, real keys or UI.
// Two different ad-hoc executables run from the same path, testing a disposable
// file keychain owned by the parent process. Legacy APIs only for test isolation.
import Foundation
import Security

#if BUILD_B
let version = "B"
#else
let version = "A"
#endif

struct Failure: Error { let stage: String; let code: OSStatus }
func check(_ stage: String, _ code: OSStatus) throws {
    if code != errSecSuccess { throw Failure(stage: stage, code: code) }
}
let fm = FileManager.default
let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let names = ["ali", "vol"]
func child(_ path: String, _ group: String, _ mode: String) throws {
    var ref: SecKeychain?
    try check("open", SecKeychainOpen(path, &ref))
    guard let ref else { throw Failure(stage:"no-ref",code:-1) }
    for name in names {
        let base: [String: Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"test.wingtype.a01." + group, kSecAttrAccount as String:name]
        var query = base
        query[kSecMatchSearchList as String] = [ref]
        let replacing = group == "dual-edit" && mode != "save" && mode != "initial"
        let value = Data(((replacing ? "changed-" : "dummy-") + group + "-" + name).utf8)
        let attr = [kSecValueData as String:value]
        var events: [String] = []
        let configured = group.hasPrefix("dual") || group == name
        if configured && (mode == "save" || mode == "replace") {
            let code = SecItemUpdate(query as CFDictionary,attr as CFDictionary)
            events.append("update=\(code)")
            if code == errSecItemNotFound && mode == "save" {
                var add = base
                add[kSecUseKeychain as String] = ref
                add[kSecValueData as String] = value
                let status = SecItemAdd(add as CFDictionary,nil)
                events.append("add=\(status)")
            }
        }
        if mode != "readOnly" {
            let status = SecItemCopyMatching(query as CFDictionary,nil)
            events.append("state=\(status)")
        }
        if mode != "stateOnly" && configured {
            query[kSecReturnData as String] = true
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary,&item)
            events.append("read=\(status)")
            if status == 0 && item as? Data != value {throw Failure(stage:"value mismatch",code:-1)}
        }
        print(version,group,mode,name,events.joined(separator:" "))
    }
}
func run() throws {
    let id = UUID().uuidString
    let path = folder.appendingPathComponent("A01-"+id+".keychain").path
    let password = UUID().uuidString
    var ref: SecKeychain?
    let code = password.withCString { SecKeychainCreate(path,UInt32(password.utf8.count),$0,false,nil,&ref) }
    try check("create",code)
    guard let created = ref else { throw Failure(stage:"no-ref",code:-1) }
    defer { print("temporary-keychain-cleanup=\(SecKeychainDelete(created))") }
    let target = folder.appendingPathComponent("runner-"+id)
    func install(_ version: String) throws {
        let source = folder.appendingPathComponent("Probe"+version)
        try fm.copyItem(at:source, to:target)
    }
    func launch(_ group: String, _ mode: String) throws {
        let task = Process()
        task.executableURL = target
        task.arguments = [path,group,mode]
        try task.run()
        task.waitUntilExit()
        try check("child", task.terminationStatus)
    }
    try install("A")
    defer {try? fm.removeItem(at:target)}
    for group in ["none","ali","vol","dual","dual-edit"] {
        try launch(group,"save")
        try launch(group,group == "dual-edit" ? "initial" : "startup")
    }
    try launch("dual","replace")
    for _ in 1...5 {try launch("dual","startup")}
    try fm.removeItem(at:target)
    try install("B")
    try launch("dual-fresh","save")
    try launch("dual-fresh","startup")
    try launch("dual","stateOnly")
    try launch("dual","readOnly")
    try launch("dual","startup")
    try launch("dual-edit","replace")
    try launch("dual-edit","startup")
    try fm.removeItem(at:target)
    try install("A")
    try launch("dual-edit","checkChangedValue")
    try launch("dual","startup")
    try check("lock disposable", SecKeychainLock(created))
    try launch("dual","locked")
    try check("unlock disposable",password.withCString { SecKeychainUnlock(created,UInt32(password.utf8.count),$0,true) })
    try launch("dual","restored")
}
do {
    try check("suppress UI in diagnostic process", SecKeychainSetUserInteractionAllowed(false))
    let args = CommandLine.arguments
    if args.count == 1 { try run() }
    else if args.count == 4 { try child(args[1],args[2],args[3]) }
    else { exit(2) }
} catch { print("probe failed",error); exit(1) }
