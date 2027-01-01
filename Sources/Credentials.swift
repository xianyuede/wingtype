import Foundation
import Security

// Only the non-secret account selector lives in preferences. The original
// provider-only account remains the default for existing 0.7 installations.
protocol CredentialStore {
    func exists(_ provider:Provider) throws -> Bool
    func read(_ provider:Provider) throws -> String
    func save(_ key:String, for provider:Provider) throws -> Bool
    func remove(_ provider:Provider) throws
}

struct Vault:CredentialStore {
    enum State:Equatable {
        case checking, missing, configured, saved, blocked
        var usable:Bool { self == .saved || self == .configured }
        var description:String {
            switch self {
            case .checking:return tr("正在检查配置…","Checking…")
            case .missing:return tr("尚未配置 API Key","No API key")
            case .configured:return tr("已配置","Configured")
            case .saved:return tr("钥匙串已保存","Saved in Keychain")
            case .blocked:return tr("暂时无法读取","Key unavailable")
            }
        }
    }
    struct Issue:LocalizedError {
        let code:OSStatus
        init(_ code:OSStatus){self.code=code}
        var errorDescription:String? {
            switch code {
            case errSecItemNotFound:return tr("未找到密钥，请在模型配置中添加 API Key","Add an API key in Models.")
            case errSecAuthFailed,errSecInteractionNotAllowed,errSecUserCanceled,errSecInteractionRequired:
                return tr("请打开「模型配置」重试读取或重新输入 API Key","Retry or replace the key in Models.")
            default:return tr("钥匙串操作未完成（\(code)），请稍后重试。","Keychain error (\(code)). Try again later.")
            }
        }
    }
    static func validate(_ key:String)throws{
        guard !key.isEmpty,!key.contains(where:{$0.isWhitespace || $0.isNewline}) else{throw Problem(tr("请检查密钥中的空格或换行","Check your key for spaces or line breaks."))}
    }

    let prefs:UserDefaults
    #if CREDENTIAL_TEST
    let chain:SecKeychain
    private let service="test.wingtype.c01"
    #elseif FIXTURE
    private let service="studio.xianyue.wingtype.fixture.credentials"
    #elseif PUBLIC_RELEASE
    private let service="studio.xianyue.wingtype.credentials"
    #else
    private let service="studio.xianyue.wingtype.dev.credentials"
    #endif
    private func slot(_ p:Provider)->String {"credential.slot."+p.rawValue}
    private func account(_ p:Provider)throws->String {
        // Only an absent selector means the original provider-only account.
        guard let raw=prefs.object(forKey:slot(p)) else{return p.rawValue}
        guard let s=raw as? String,let id=UUID(uuidString:s) else{throw Issue(errSecDecode)}
        return p.rawValue+"."+id.uuidString
    }
    private func query(_ account:String,add:Bool=false)->[String:Any] {
        var q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account]
        #if CREDENTIAL_TEST
        if add {q[kSecUseKeychain as String]=chain}
        else {q[kSecMatchSearchList as String]=[chain]}
        #endif
        return q
    }
    private func check(_ status:OSStatus)throws{
        if status != errSecSuccess {throw Issue(status)}
    }
    // Ad-hoc builds use macOS's file-based keychain. Its legacy interaction
    // switch must be scoped and restored. Never continue if suppression fails.
    private static let lock=NSLock()
    private func silent<T>(_ work:()throws->T)throws->T {
        #if FIXTURE
        throw Issue(errSecNotAvailable)
        #else
        Self.lock.lock()
        defer { Self.lock.unlock() }
        var before:DarwinBoolean=true
        try check(SecKeychainGetUserInteractionAllowed(&before))
        try check(SecKeychainSetUserInteractionAllowed(false))
        defer { _=SecKeychainSetUserInteractionAllowed(before.boolValue) }
        return try work()
        #endif
    }
    func exists(_ provider:Provider)throws->Bool {
        #if FIXTURE
        return provider == .aliyun
        #else
        return try silent {
            let code=SecItemCopyMatching(query(try account(provider)) as CFDictionary,nil)
            if code==errSecItemNotFound {return false}
            try check(code)
            return true
        }
        #endif
    }
    private func load(_ name:String)throws->String {
        var q=query(name)
        q[kSecReturnData as String]=true
        var item:CFTypeRef?
        try check(SecItemCopyMatching(q as CFDictionary,&item))
        guard let bytes=item as? Data,let key=String(data:bytes,encoding:.utf8),!key.isEmpty else{throw Issue(errSecDecode)}
        return key
    }
    func read(_ provider:Provider)throws->String {
        try silent {try load(account(provider))}
    }
    // Returns true when an inaccessible older item was preserved. Never
    // overwrite an item unless this build can actually read it.
    func save(_ key:String,for p:Provider)throws->Bool {
        try Self.validate(key)
        return try silent {
            let name:String
            var previous:String?
            var recovery:UUID?
            do {
                let current=try account(p)
                do {previous=try load(current)}
                catch let issue as Issue where issue.code == errSecItemNotFound {}
                name=current
            } catch let issue as Issue {
                switch issue.code {
                case errSecAuthFailed,errSecInteractionNotAllowed,errSecInteractionRequired,errSecDecode:
                    // Explicit replacement only. Never update or delete an ambiguous account.
                    let id=UUID()
                    recovery=id
                    name=p.rawValue+"."+id.uuidString
                default:throw issue
                }
            }
            if previous == key {return false}
            let data=[kSecValueData as String:Data(key.utf8)]
            if previous != nil {
                try check(SecItemUpdate(query(name) as CFDictionary,data as CFDictionary))
            } else {
                let add=query(name,add:true).merging(data){_,new in new}
                try check(SecItemAdd(add as CFDictionary,nil))
            }
            do {
                guard try load(name)==key else{throw Issue(errSecDecode)}
            } catch {
                // Roll back only our own change, never touch an inaccessible legacy item.
                if let old=previous {
                    _=SecItemUpdate(query(name) as CFDictionary,[kSecValueData as String:Data(old.utf8)] as CFDictionary)
                } else {
                    _=SecItemDelete(query(name) as CFDictionary)
                }
                throw error
            }
            if let recovery {prefs.set(recovery.uuidString,forKey:slot(p))}
            return recovery != nil
        }
    }
    func remove(_ p:Provider)throws{
        try silent {
            let name=try account(p)
            do {_=try load(name)}
            catch let e as Issue where e.code == errSecItemNotFound {return}
            try check(SecItemDelete(query(name) as CFDictionary))
            // Keep the account selector so an older key cannot silently resurface.
        }
    }
}

// All mutable session state is main-queue confined. Only the serial worker
// touches Security.framework. No Keychain access in init or on model changes.
final class Credentials {
    typealias Completion=(Result<String,Error>)->Void
    private let store:CredentialStore
    private let queue=DispatchQueue(label:"wingtype.credentials",qos:.userInitiated)
    private var cached:[Provider:String]=[:]
    private var states:[Provider:Vault.State]=[:]
    private var pending:[Provider:[Completion]]=[:]
    private var generation:[Provider:Int]=[:]
    private var writing=Set<Provider>()
    var changed:(Provider,Vault.State)->Void={_,_ in}
    init(store:CredentialStore){ self.store=store }
    func state(_ p:Provider)->Vault.State {states[p] ?? .checking}
    private func set(_ p:Provider,_ state:Vault.State){
        states[p]=state
        changed(p,state)
    }
    private func invalidate(_ p:Provider){
        generation[p,default:0]+=1
        cached[p]=nil
        let callbacks=pending.removeValue(forKey:p) ?? []
        for f in callbacks {f(.failure(Problem(tr("凭据已变更，请重试","Credentials changed. Retry."))))}
    }
    func inspect(_ p:Provider){
        guard states[p]==nil,pending[p]==nil,!writing.contains(p) else{return}
        let token=generation[p,default:0]
        set(p,.checking)
        queue.async { [self] in
            let result=Result{try store.exists(p)}
            DispatchQueue.main.async { [self] in
                guard token==generation[p,default:0],state(p) == .checking else{return}
                switch result {
                case .success(let present):set(p,present ? .configured:.missing)
                case .failure:set(p,.blocked)
                }
            }
        }
    }
    func fetch(_ p:Provider,retry:Bool=false,done:@escaping Completion){
        if writing.contains(p) {done(.failure(Problem(tr("正在保存配置","Saving settings"))));return}
        if let key=cached[p] {done(.success(key));return}
        if !retry && state(p) == .blocked {done(.failure(Vault.Issue(errSecInteractionNotAllowed)));return}
        if !retry && state(p) == .missing {done(.failure(Vault.Issue(errSecItemNotFound)));return}
        pending[p,default:[]].append(done)
        guard pending[p]?.count==1 else{return}
        generation[p,default:0]+=1
        let token=generation[p,default:0]
        queue.async { [self] in
            let result=Result{try store.read(p)}
            DispatchQueue.main.async { [self] in
                guard token==generation[p,default:0] else{return}
                let callbacks=pending.removeValue(forKey:p) ?? []
                switch result {
                case .success(let value):cached[p]=value;set(p,.saved)
                case .failure(let error):set(p,(error as? Vault.Issue)?.code==errSecItemNotFound ? .missing:.blocked)
                }
                callbacks.forEach{$0(result)}
            }
        }
    }
    func write(_ p:Provider,key:String?,done:@escaping(Result<Bool,Error>)->Void){
        guard !writing.contains(p) else{done(.failure(Problem(tr("请等待上一次操作结束","Wait for the current operation."))));return}
        if let key {
            do{try Vault.validate(key)}catch{done(.failure(error));return}
        }
        let old=state(p)
        writing.insert(p)
        invalidate(p)
        let token=generation[p,default:0]
        queue.async { [self] in
            let result=Result { ()throws->Bool in
                if let key {return try store.save(key,for:p)}
                try store.remove(p)
                return false
            }
            DispatchQueue.main.async { [self] in
                writing.remove(p)
                switch result {
                case .success:
                    // Honor a completed save, but never refill a pre-sleep cache.
                    let current=token==generation[p,default:0]
                    cached[p]=current ? key:nil
                    set(p,key==nil ? .missing:(current ? .saved:.configured))
                case .failure:
                    if old == .missing {set(p,.missing)}
                    else {set(p,.blocked)}
                }
                done(result)
            }
        }
    }
    // Recheck availability without reading secrets or prompting at wake/unlock.
    func resumed(){
        for p in Provider.allCases where state(p) == .blocked && !writing.contains(p) && pending[p] == nil {
            states[p]=nil
            inspect(p)
        }
    }
    func suspend(){
        for p in Provider.allCases {
            invalidate(p)
            if writing.contains(p) {continue}
            if state(p) == .saved || state(p) == .blocked {set(p,.configured)}
            else if states[p] == .checking {states[p]=nil;inspect(p)}
        }
    }
}
