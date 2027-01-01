import Foundation
import AVFoundation

enum CaptureError:Error {case device}

// Bind the session to one capture device. Changing an already-created
// AVAudioEngine input unit can leave its tap connected to a stale stream.
final class Mic:NSObject,AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session=AVCaptureSession()
    private let output=AVCaptureAudioDataOutput()
    private let queue=DispatchQueue(label:"studio.wingtype.capture",qos:.userInitiated)
    private var deliver:((AVAudioPCMBuffer)->Void)?
    func start(device:String,_ feed:@escaping (AVAudioPCMBuffer)->Void) throws {
        let chosen=device.isEmpty ? AVCaptureDevice.default(for:.audio) : AVCaptureDevice(uniqueID:device)
        guard let chosen=chosen,chosen.hasMediaType(.audio),chosen.isConnected else {throw CaptureError.device}
        let input=try AVCaptureDeviceInput(device:chosen)
        session.beginConfiguration()
        guard session.canAddInput(input) else {session.commitConfiguration();throw CaptureError.device}
        session.addInput(input)
        guard session.canAddOutput(output) else {session.commitConfiguration();throw CaptureError.device}
        session.addOutput(output)
        output.audioSettings=[AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMIsFloatKey:true,
                              AVLinearPCMBitDepthKey:32,AVLinearPCMIsBigEndianKey:false,
                              AVLinearPCMIsNonInterleaved:false,AVNumberOfChannelsKey:1,
                              AVSampleRateKey:16000]
        deliver=feed
        output.setSampleBufferDelegate(self,queue:queue)
        session.commitConfiguration()
        session.startRunning()
        guard session.isRunning else {stop();throw CaptureError.device}
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection) {
        let length=CMSampleBufferGetNumSamples(sampleBuffer)
        guard length>0,let desc=CMSampleBufferGetFormatDescription(sampleBuffer) else{return}
        let format=AVAudioFormat(cmAudioFormatDescription:desc)
        guard let pcm=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(length)) else{return}
        pcm.frameLength=AVAudioFrameCount(length)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer,at:0,frameCount:Int32(length),into:pcm.mutableAudioBufferList)==noErr else{return}
        DispatchQueue.main.async{[weak self] in self?.deliver?(pcm)}
    }
    func stop(){
        deliver=nil
        output.setSampleBufferDelegate(nil,queue:nil)
        if session.isRunning {session.stopRunning()}
    }
}
final class PCM {
    let target=AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:16000,channels:1,interleaved:false)!
    var converter:AVAudioConverter?
    func convert(_ b:AVAudioPCMBuffer) -> [Float]? {
        guard let out=convertedBuffer(b),let ptr=out.floatChannelData?[0] else{return nil}
        return Array(UnsafeBufferPointer(start:ptr,count:Int(out.frameLength)))
    }
    func convertedBuffer(_ b:AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter == nil {converter=AVAudioConverter(from:b.format,to:target)}
        guard let c=converter,c.inputFormat==b.format,
            let out=AVAudioPCMBuffer(pcmFormat:target,frameCapacity:AVAudioFrameCount(ceil(Double(b.frameLength)*16000/b.format.sampleRate))+128) else {return nil}
        var sent=false,err:NSError?
        let status=c.convert(to:out,error:&err){_,flag in
            if sent {flag.pointee = .noDataNow;return nil}
            sent=true;flag.pointee = .haveData;return b
        }
        return status == .error ? nil:out
    }
}
