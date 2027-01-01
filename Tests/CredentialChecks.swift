// Built only with CREDENTIAL_TEST. The production Vault implementation targets
// an explicit, disposable keychain and synthetic accounts in this build.
import Foundation
import Security

struct CheckError:Error {let step:String}
func expect(_ test:Bool,_ step:String)throws{
    if !test {throw CheckError(step:step)}
}
func ok(_ status:OSStatus,_ stage:String)throws{
    try expect(status==0,stage+" OSStatus \(status)")
}
func denied(_ f:()throws->Void)throws {
    do {try f();throw CheckError(step:"unexpected access")}
    catch let e as Vault.Issue {
        try expect([errSecAuthFailed,errSecInteractionNotAllowed,errSecInteractionRequired].contains(e.code),"denial \(e.code)")
    }
}
func invalidSelector(_ f:()throws->Void)throws {
    do {try f();throw CheckError(step:"invalid selector reached a legacy account")}
    catch let e as Vault.Issue {try expect(e.code==errSecDecode,"unexpected selector error")}
}
#if BUILD_B
let build="B"
#else
let build="A"
#endif
let fm=FileManager.default
let folder=URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent()
func child(_ path:String,_ suite:String,_ mode:String)throws{
    var ref:SecKeychain?
    try ok(SecKeychainOpen(path,&ref),"open")
    let prefs=UserDefaults(suiteName:suite)!
    let vault=Vault(prefs:prefs,chain:ref!)
    var before:DarwinBoolean=false
    try ok(SecKeychainGetUserInteractionAllowed(&before),"query interaction")
    try expect(before.boolValue,"parent suppression must not mask application errors")
    for p in Provider.allCases {
        let one="test-one-"+p.rawValue,two="test-two-"+p.rawValue,three="test-three-"+p.rawValue
        let selector="credential.slot."+p.rawValue
        switch mode {
        case "new":
            try expect(try !vault.exists(p),"empty")
            try expect(try !vault.save(one,for:p),"new")
            try expect(try vault.read(p)==one,"new read")
        case "change":
            try expect(try vault.read(p)==one,"read original")
            try expect(try !vault.save(two,for:p),"replace")
            try expect(try vault.read(p)==two,"read replacement")
        case "read":
            try expect(try vault.read(p)==two,"persistent")
        case "malformed":
            prefs.set("invalid",forKey:selector)
            try invalidSelector{_=try vault.exists(p)}
            try invalidSelector{_=try vault.read(p)}
            try invalidSelector{try vault.remove(p)}
            try expect(try vault.save(three,for:p),"repair with new account")
            try expect(try vault.read(p)==three,"repaired account")
            try vault.remove(p)
            prefs.removeObject(forKey:selector)
            try expect(try vault.read(p)==two,"legacy account still intact")
        case "locked":
            try denied{_=try vault.read(p)}
            try denied{_=try vault.save(three,for:p)}
            try denied{try vault.remove(p)}
        case "cancel","upgrade":
            try expect(try vault.exists(p),"old item")
            try denied{_=try vault.read(p)}
            try denied{try vault.remove(p)}
            try expect(prefs.object(forKey:selector)==nil,"no automatic remap")
            if mode=="cancel" {continue}
            try expect(try vault.save(three,for:p),"preserve old")
            try expect(try vault.read(p)==three,"read recovery")
        case "reopen":
            let saved=prefs.string(forKey:selector)
            try expect(saved != nil,"missing recovery selector")
            try expect(try vault.read(p)==three,"recover across process")
            try expect(try !vault.save(three,for:p),"repeat save is a no-op")
            try expect(prefs.string(forKey:selector)==saved,"duplicate recovery")
        case "remove":
            try vault.remove(p)
            try expect(try !vault.exists(p),"no resurrection")
        case "cleanup":
            try expect(try vault.read(p)==two,"original intact")
            try vault.remove(p)
        default:throw CheckError(step:"unknown mode")
        }
    }
    var after:DarwinBoolean=false
    try ok(SecKeychainGetUserInteractionAllowed(&after),"query restored")
    try expect(after.boolValue==before.boolValue,"restore interaction")
    let meta=prefs.persistentDomain(forName:suite) ?? [:]
    try expect(meta.allSatisfy{$0.key.hasPrefix("credential.slot.") && UUID(uuidString:($0.value as? String) ?? "") != nil},"no secrets in prefs")
    try expect(prefs.synchronize(),"persist test selector")
    print("PASS",build,mode,"all providers")
}
func run()throws {
    let id=UUID().uuidString
    let path=folder.appendingPathComponent("C01-"+id+".keychain").path
    let pw=UUID().uuidString
    var ref:SecKeychain?
    try ok(pw.withCString{SecKeychainCreate(path,UInt32(pw.utf8.count),$0,false,nil,&ref)},"create disposable")
    guard let created=ref else{throw CheckError(step:"create")}
    let suite="studio.xianyue.wingtype.credentialtest."+id
    let target=folder.appendingPathComponent("runner-"+id)
    defer {
        print("cleanup",SecKeychainDelete(created))
        try? fm.removeItem(at:target)
        UserDefaults.standard.removePersistentDomain(forName:suite)
    }
    func install(_ v:String)throws{
        if fm.fileExists(atPath:target.path) {try fm.removeItem(at:target)}
        try fm.copyItem(at:folder.appendingPathComponent("check"+v),to:target)
    }
    func launch(_ mode:String)throws{
        let p=Process()
        p.executableURL=target
        p.arguments=[path,suite,mode]
        try p.run()
        p.waitUntilExit()
        try expect(p.terminationStatus==0,"child "+mode)
    }
    try install("A")
    try launch("new")
    try launch("change")
    try launch("malformed")
    for _ in 0..<5 {try launch("read")}
    try ok(SecKeychainLock(created),"lock disposable")
    try launch("locked")
    try ok(pw.withCString{SecKeychainUnlock(created,UInt32(pw.utf8.count),$0,true)},"unlock disposable")
    try launch("read")
    try install("B")
    try launch("cancel")
    try install("A")
    try launch("read")
    try install("B")
    try launch("upgrade")
    try launch("reopen")
    let selectors=UserDefaults.standard.persistentDomain(forName:suite) ?? [:]
    try expect(selectors.count==Provider.allCases.count,"selector snapshot")
    UserDefaults.standard.removePersistentDomain(forName:suite)
    try expect(UserDefaults.standard.synchronize(),"restore original mapping")
    try install("A")
    try launch("read")
    UserDefaults.standard.setPersistentDomain(selectors,forName:suite)
    try expect(UserDefaults.standard.synchronize(),"restore new mapping")
    try install("B")
    try launch("reopen")
    try launch("remove")
    UserDefaults.standard.removePersistentDomain(forName:suite)
    _=UserDefaults.standard.synchronize()
    try install("A")
    try launch("cleanup")
}
@main struct Checks {
    static func main(){
        do {
            let args=CommandLine.arguments
            if args.count==1 {try run()}
            else if args.count==4 {try child(args[1],args[2],args[3])}
            else {exit(2)}
        } catch {print("FAILED",error);exit(1)}
    }
}
