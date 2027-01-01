import AppKit

// App-local capture only. Nothing is committed until the same physical key goes up.
struct KeyCapture {
    enum Outcome:Equatable {case waiting, invalid, cancelled, saved(Int)}
    var candidate:Int?
    var invalid=false
    mutating func handle(_ event:NSEvent)->Outcome {
        if event.type == .keyDown && event.keyCode==53 {return .cancelled}
        guard let i=Shortcut.keys.firstIndex(where:{$0.1==event.keyCode}) else {
            if event.type == .keyUp {return .waiting}
            candidate=nil;invalid=true;return .invalid
        }
        let key=Shortcut.keys[i],flags=event.modifierFlags.rawValue
        let isFunction=key.2==0
        guard (event.type == .flagsChanged) != isFunction else{return .waiting}
        let pressed=isFunction ? event.type == .keyDown : flags & key.2 != 0
        if !pressed {
            guard candidate==i else{return .waiting}
            candidate=nil
            return .saved(i)
        }
        if isFunction && event.isARepeat {return .waiting}
        guard (candidate==nil || candidate==i),Shortcut.solo(index:i,flags:flags) else {
            invalid=true;candidate=nil;return .invalid
        }
        candidate=i;invalid=false
        return .waiting
    }
}

struct ModifierGate {
    enum Action { case pass, press, release, cancel, consume }
    private var owned:UInt16?
    mutating func route(code:UInt16, flags:UInt, index:Int)->Action {
        let key=Shortcut.keys[index]
        guard key.2 != 0 else{return .pass}
        if let held=owned {
            if code != held {owned=nil;return .cancel}
            guard flags & key.2 == 0 else {return .consume}
            owned=nil
            return .release
        }
        guard code==key.1,Shortcut.solo(index:index,flags:flags) else {return .pass}
        owned=code
        return .press
    }
    mutating func function(code:UInt16,pressed:Bool,repeatKey:Bool,flags:UInt,index:Int)->Action {
        let key=Shortcut.keys[index]
        guard key.2==0,key.1==code else{return .pass}
        if owned==code {
            if pressed {return .consume}
            owned=nil
            return .release
        }
        guard pressed,!repeatKey,Shortcut.solo(index:index,flags:flags) else{return .pass}
        owned=code
        return .press
    }
}

// Subscribe only to modifier changes unless the user chose a function key.
final class ModifierTap {
    private let lock=NSLock()
    private var selection:Int
    private var gate=ModifierGate()
    private var port:CFMachPort?
    private var source:CFRunLoopSource?
    private let action:(ModifierGate.Action)->Void
    init(_ index:Int,action:@escaping (ModifierGate.Action)->Void) {
        self.selection=index;self.action=action
    }
    func select(_ index:Int){
        lock.lock();defer{lock.unlock()}
        if selection != index {gate=ModifierGate();selection=index}
    }
    var enabled:Bool {
        guard let port=port else{return false}
        return CGEvent.tapIsEnabled(tap:port)
    }
    func start()->Bool {
        let mask:CGEventMask
        if Shortcut.keys[selection].2==0 {
            mask=(1<<CGEventType.keyDown.rawValue) | (1<<CGEventType.keyUp.rawValue)
        } else {mask=1<<CGEventType.flagsChanged.rawValue}
        guard let tap=CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,
            options:.defaultTap,eventsOfInterest:mask,callback:{ _,type,event,info in
                guard let info=info else{return Unmanaged.passUnretained(event)}
                let handler=Unmanaged<ModifierTap>.fromOpaque(info).takeUnretainedValue()
                return handler.filter(type,event) ? nil : Unmanaged.passUnretained(event)
            },userInfo:Unmanaged.passUnretained(self).toOpaque()),
            let src=CFMachPortCreateRunLoopSource(nil,tap,0) else{return false}
        port=tap;source=src
        let thread=Thread { [self] in
            let loop=CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop,src,.commonModes)
            while CFMachPortIsValid(tap) {
                autoreleasepool { _=CFRunLoopRunInMode(.defaultMode,1,true) }
            }
            CFRunLoopRemoveSource(loop,src,.commonModes)
            withExtendedLifetime(self){}
        }
        thread.name="WingType modifier"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }
    private func filter(_ type:CGEventType,_ e:CGEvent)->Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock();gate=ModifierGate();lock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let s=self,let port=s.port,CFMachPortIsValid(port) else{return}
                s.action(.cancel)
                if type == .tapDisabledByTimeout {CGEvent.tapEnable(tap:port,enable:true)}
            }
            return false
        }
        guard type == .flagsChanged || type == .keyDown || type == .keyUp else{return false}
        let key=UInt16(truncatingIfNeeded:e.getIntegerValueField(.keyboardEventKeycode))
        lock.lock()
        let result:ModifierGate.Action
        if type == .flagsChanged {
            result=gate.route(code:key,flags:UInt(e.flags.rawValue),index:selection)
        } else {
            result=gate.function(code:key,pressed:type == .keyDown,
                repeatKey:e.getIntegerValueField(.keyboardEventAutorepeat) != 0,flags:UInt(e.flags.rawValue),index:selection)
        }
        lock.unlock()
        if result != .pass && result != .consume {
            DispatchQueue.main.async { [weak self] in
                guard let s=self,let p=s.port,CFMachPortIsValid(p) else{return}
                s.action(result)
            }
        }
        return result == .press || result == .release || result == .consume
    }
    func stop(){
        if let port=port {CFMachPortInvalidate(port)}
        if let source=source {CFRunLoopSourceInvalidate(source)}
        port=nil;source=nil
    }
}

// Trust and a usable event tap are separate facts. Retry transient tap setup
// failures only while idle. Do not retry a missing system authorization.
struct ShortcutRecovery {
    private var attempts=0
    private var nextRetry=0.0
    mutating func needsInstall(trusted:Bool,changed:Bool,live:Bool,occupied:Bool,
                               force:Bool,now:Double)->Bool {
        if changed || force || !trusted || live {
            attempts=0
            nextRetry=0
        }
        guard trusted else{return changed}
        guard !occupied else{return false}
        if live && !force {return false}
        guard attempts<3,now>=nextRetry else{return false}
        nextRetry=now+[1.0,3.0,8.0][attempts]
        attempts+=1
        return true
    }
}
