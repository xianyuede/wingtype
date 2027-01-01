import AVFoundation
import Speech

// The model check never opens the microphone or speaks out loud. Only a
// fixed Mandarin phrase goes through the in-memory, on-device recognizer.
final class MandarinSample {
    private let synth=AVSpeechSynthesizer()
    private var finished=false
    func generate(_ done:@escaping([AVAudioPCMBuffer])->Void) {
        guard let voice=AVSpeechSynthesisVoice(language:"zh-CN") else {done([]);return}
        let prompt=AVSpeechUtterance(string:"你好，今天是星期三。")
        prompt.voice=voice
        let converter=PCM()
        var frames=[AVAudioPCMBuffer]()
        synth.write(prompt) { [weak self] buffer in
            // AVSpeechSynthesizer owns the input buffer. Convert and keep only
            // the private 16 kHz copy before the next callback can reuse it.
            guard let audio=buffer as? AVAudioPCMBuffer else{return}
            if audio.frameLength>0 {
                if let copy=converter.convertedBuffer(audio),copy.frameLength>0 {frames.append(copy)}
            } else {
                let sample=frames
                DispatchQueue.main.async {
                    guard let self,!self.finished else{return}
                    self.finished=true
                    done(sample)
                }
            }
        }
    }
    func cancel(){
        if !finished {finished=true;synth.stopSpeaking(at:.immediate)}
    }
}
