import CoreAudio
import AudioToolbox
import AVFoundation

struct InputDevice:Identifiable {
    let id:String
    let name:String
    let number:AudioDeviceID
    static func list()->[InputDevice] {
        var addr=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDevices,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        let system=AudioObjectID(kAudioObjectSystemObject)
        var size:UInt32=0
        guard AudioObjectGetPropertyDataSize(system,&addr,0,nil,&size)==noErr,size>0 else{return []}
        var ids=[AudioDeviceID](repeating:0,count:Int(size)/4)
        guard AudioObjectGetPropertyData(system,&addr,0,nil,&size,&ids)==noErr else{return []}
        return ids.compactMap { device in
            addr.mScope=kAudioDevicePropertyScopeInput
            addr.mSelector=kAudioDevicePropertyStreams
            guard AudioObjectGetPropertyDataSize(device,&addr,0,nil,&size)==noErr,size>0 else{return nil}
            func field(_ selector:AudioObjectPropertySelector)->String? {
                addr.mScope=kAudioObjectPropertyScopeGlobal
                addr.mSelector=selector
                var value:Unmanaged<CFString>?
                var n=UInt32(MemoryLayout.size(ofValue:value))
                guard AudioObjectGetPropertyData(device,&addr,0,nil,&n,&value)==noErr else{return nil}
                return value?.takeRetainedValue() as String?
            }
            guard let uid=field(kAudioDevicePropertyDeviceUID),let name=field(kAudioObjectPropertyName) else{return nil}
            return InputDevice(id:uid,name:name,number:device)
        }.sorted{$0.name<$1.name}
    }
}
