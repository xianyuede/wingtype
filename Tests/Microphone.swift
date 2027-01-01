import AVFoundation
import Foundation

// Opt-in hardware regression. No files, recognizer, network, or device changes.
@main
struct MicrophoneCheck {
    static func main() throws {
        guard CommandLine.arguments.dropFirst().first == "--test-current-mic" else {
            print("Pass --test-current-mic to check the default microphone twice for 1.1 s.")
            exit(2)
        }
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized,
              let uid=AVCaptureDevice.default(for:.audio)?.uniqueID else {
            print("Requires an authorized microphone and a default input.")
            exit(3)
        }
        for (label,device) in [("explicit",uid),("default","")] {
            guard AVCaptureDevice.default(for:.audio)?.uniqueID == uid else {exit(4)}
            let mic=Mic(),pcm=PCM()
            var frames=0,first=0.0
            let start=ProcessInfo.processInfo.systemUptime
            try mic.start(device:device){ buffer in
                guard let samples=pcm.convert(buffer),!samples.isEmpty else{return}
                if frames==0 {first=ProcessInfo.processInfo.systemUptime-start}
                frames+=samples.count
            }
            RunLoop.main.run(until:Date().addingTimeInterval(1.1))
            mic.stop()
            print(label,"frames",frames,"first ms",Int(1000*first))
            guard frames>0 else{exit(5)}
            RunLoop.main.run(until:Date().addingTimeInterval(0.18))
        }
    }
}
