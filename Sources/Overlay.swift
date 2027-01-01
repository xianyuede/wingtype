import AppKit
import Speech
import AVFoundation

let mint=NSColor(srgbRed:0.77,green:0.96,blue:0.36,alpha:1)
let pale=NSColor(srgbRed:0.68,green:0.72,blue:0.76,alpha:1)
func paint(_ view:NSView,_ color:NSColor,_ radius:CGFloat=0){
    view.wantsLayer=true;view.layer?.backgroundColor=color.cgColor;view.layer?.cornerRadius=radius
}
@discardableResult func label(_ root:NSView,_ str:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ size:CGFloat=14,_ color:NSColor = .white,_ bold:Bool=false)->NSTextField{
    let l=NSTextField(labelWithString:str);l.font = .systemFont(ofSize:size,weight:bold ? .semibold:.regular)
    l.frame=NSRect(x:x,y:y,width:w,height:size+8);l.textColor=color;l.lineBreakMode = .byTruncatingTail
    root.addSubview(l);return l
}
final class Wave:NSView {
    var amp:Float=0.1
    var tick:Double=0
    override func draw(_ rect:NSRect){
        mint.setFill()
        for i in 0..<7 {
            let h=CGFloat(4+Double(amp)*(13+9*sin(Double(i)*1.22+tick)))
            NSBezierPath(roundedRect:NSRect(x:CGFloat(i*5),y:(bounds.height-h)/2,width:3,height:h),xRadius:1.5,yRadius:1.5).fill()
        }
    }
}
final class HUD {
    let recovery=RecoveryCard()
    let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:328,height:48),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let wave=Wave(frame:NSRect(x:17,y:7,width:36,height:34))
    var line:NSTextField!
    var pending:DispatchWorkItem?
    private var currentScreen:NSScreen? {
        NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main
    }
    func recover(_ text:String,incomplete:Bool,copy:@escaping(String)->Bool){
        let screen=panel.isVisible ? panel.screen ?? currentScreen:currentScreen
        pending?.cancel();pending=nil
        panel.orderOut(nil)
        line.stringValue=""
        guard let screen else{return}
        recovery.present(text,incomplete:incomplete,screen:screen.visibleFrame,copy:copy)
    }
    init(){
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.level = .statusBar;panel.hidesOnDeactivate=false;panel.ignoresMouseEvents=true
        panel.animationBehavior = .none
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        let c=panel.contentView!
        paint(c,NSColor(srgbRed:0.10,green:0.11,blue:0.12,alpha:0.97),24)
        c.layer?.borderWidth=1;c.layer?.borderColor=mint.withAlphaComponent(0.32).cgColor
        c.addSubview(wave);line=label(c,"",66,13,249,13)
    }
    func show(_ text:String,_ amp:Float,_ ongoing:Bool){
        if !ongoing || !panel.isVisible {recovery.dismissCard()}
        pending?.cancel()
        wave.amp=amp;wave.tick+=0.64;wave.needsDisplay=true;line.stringValue=text
        if !panel.isVisible {
            if let f=currentScreen?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x:f.midX-164,y:f.minY+45))
            }
            panel.orderFrontRegardless()
        }
        if !ongoing {
            let work=DispatchWorkItem{[weak self] in self?.panel.orderOut(nil)}
            pending=work;DispatchQueue.main.asyncAfter(deadline:.now()+1.65,execute:work)
        }
    }
}

