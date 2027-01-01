import Foundation
import Security

// This executable uses only a fake store. No application, UI, network or mic.
private final class Fake:CredentialStore {
    var reads=0,checks=0,writes=0
    var values=[Provider:String]()
    var blocked=false
    func exists(_ p:Provider)throws->Bool {checks+=1;return true}
    func read(_ p:Provider)throws->String{
        reads+=1
        Thread.sleep(forTimeInterval:0.02)
        if blocked {throw Vault.Issue(errSecAuthFailed)}
        return values[p] ?? p.rawValue
    }
    func save(_ key:String,for p:Provider)throws->Bool {writes+=1;values[p]=key;return false}
    func remove(_ p:Provider)throws{writes+=1;values[p]=nil}
}

@main struct CredentialFlow {
    private static func suspendDuringSave(){
        let store=Fake(),c=Credentials(store:store),p=Provider.aliyun
        c.write(p,key:"fixture-late"){saved in
            precondition((try? saved.get())==false && c.state(p) == .configured)
            c.resumed()
            precondition(store.reads==0 && store.writes==1)
            store.blocked=true
            c.fetch(p){denied in
                precondition((try? denied.get())==nil && c.state(p) == .blocked && store.reads==1)
                store.blocked=false
                c.fetch(p,retry:true){retry in
                    precondition((try? retry.get())=="fixture-late" && store.reads==2 && store.writes==1)
                    print("PASS suspension during save preserves the new item but requires fresh access")
                    exit(0)
                }
            }
        }
        // The save completion cannot run until this main-queue turn ends.
        c.suspend()
    }
    static func main(){
        let store=Fake(), c=Credentials(store:store)
        DispatchQueue.main.asyncAfter(deadline:.now()+5){print("timeout");exit(1)}
        let a=Provider.aliyun,b=Provider.volcano
        precondition(store.reads==0 && store.checks==0)
        c.changed={p,state in
            guard p==a,state == .configured else{return}
            c.changed={_,_ in}
            precondition(store.reads==0 && store.checks==1)
            print("PASS no reads on launch or configuration display")
            var received=0
            for _ in 0..<3 {
                c.fetch(a){res in
                    precondition((try? res.get())==a.rawValue)
                    received+=1
                    if received==3 {
                        precondition(store.reads==1)
                        print("PASS merged concurrent cold starts")
                        c.write(b,key:"test-value"){res in
                            precondition((try? res.get())==false)
                            var delivered=0
                            for i in 0..<10 {
                                c.fetch(i%2==0 ? a:b){r in
                                    precondition((try? r.get())==(i%2==0 ? a.rawValue:"test-value"))
                                    delivered+=1
                                }
                            }
                            precondition(delivered==10 && store.reads==1 && store.writes==1)
                            print("PASS 10 switches without re-reading")
                            store.blocked=true
                            c.suspend()
                            c.fetch(a){r in
                                precondition((try? r.get())==nil && c.state(a) == .blocked)
                                c.fetch(a){r in
                                    precondition((try? r.get())==nil && store.reads==2)
                                    print("PASS failure does not loop")
                                    store.blocked=false
                                    c.fetch(a,retry:true){r in
                                        precondition((try? r.get())==a.rawValue && store.reads==3)
                                        print("PASS retry on explicit action")
                                        var superseded=false
                                        c.fetch(b){r in
                                            precondition((try? r.get())==nil)
                                            superseded=true
                                        }
                                        c.write(b,key:"replacement"){res in
                                            precondition((try? res.get())==false && superseded && c.state(b) == .saved)
                                            c.fetch(b){r in
                                                precondition((try? r.get())=="replacement" && store.writes==2)
                                                let newSession=Credentials(store:store)
                                                newSession.fetch(b){r in
                                                    precondition((try? r.get())=="replacement")
                                                    print("PASS replacement persists, stale callback discarded")
                                                    store.blocked=true
                                                    newSession.fetch(a){_ in
                                                        precondition(newSession.state(a) == .blocked)
                                                        let reads=store.reads
                                                        store.blocked=false
                                                        newSession.changed={p,state in
                                                            if p==a && state == .configured {
                                                                precondition(store.reads==reads)
                                                                newSession.fetch(a){r in
                                                                    precondition((try? r.get())==a.rawValue)
                                                                    print("PASS unlock rechecks metadata only, resumes on demand")
                                                                    suspendDuringSave()
                                                                }
                                                            }
                                                        }
                                                        newSession.resumed()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        for _ in 0..<5 {c.inspect(a)}
        dispatchMain()
    }
}
