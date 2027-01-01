import AppKit
import SwiftUI

// Only export the file URL of this running application. Permission state
// always comes from AXIsProcessTrusted, never the outcome of a drag.
final class ApplicationDragView:NSView,NSDraggingSource {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
    override var mouseDownCanMoveWindow:Bool { false }
    override func resetCursorRects(){addCursorRect(bounds,cursor:.openHand)}
    static var file:NSURL {Bundle.main.bundleURL as NSURL}
    override func mouseDown(with event:NSEvent){
        guard Bundle.main.bundleURL.pathExtension=="app" else{return}
        let item=NSDraggingItem(pasteboardWriter:Self.file)
        let p=convert(event.locationInWindow,from:nil)
        item.setDraggingFrame(NSRect(x:p.x-24,y:p.y-24,width:48,height:48),contents:NSApp.applicationIconImage)
        beginDraggingSession(with:[item],event:event,source:self)
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation {
        context == .outsideApplication ? [.copy,.generic]:[]
    }
}
private struct DragSurface:NSViewRepresentable {
    func makeNSView(context:Context)->ApplicationDragView {ApplicationDragView()}
    func updateNSView(_ view:ApplicationDragView,context:Context){}
}
struct DragCard:View {
    let close:()->Void
    let reveal:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack(alignment:.top,spacing:10){
                Image(systemName:"arrow.up").foregroundColor(lime).font(.system(size:17,weight:.bold))
                Text(tr("将下方应用拖入辅助功能列表，再打开开关。","Drag \(App.displayName) into Accessibility, then turn on its switch."))
                    .font(.system(size:13,weight:.medium)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:2)
                Button(action:close){Image(systemName:"xmark")}.buttonStyle(.plain).accessibilityLabel(tr("关闭","Close"))
            }
            HStack(spacing:11){
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:36,height:36)
                Text(App.displayName).font(.system(size:15,weight:.semibold))
                Spacer()
                Image(systemName:"hand.draw").font(.system(size:18)).foregroundColor(subdued)
            }.padding(10).background(Color.white.opacity(0.075),in:RoundedRectangle(cornerRadius:10))
                .overlay(DragSurface().frame(maxWidth:.infinity,maxHeight:.infinity))
            Button(tr("无法拖入？在 Finder 中定位应用 ↗","Can't drag? Show in Finder ↗"),action:reveal)
                .buttonStyle(.plain).font(.system(size:12)).foregroundColor(lime)
        }.padding(17).frame(width:365).foregroundColor(.white)
            .background(surface,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.white.opacity(0.14)))
    }
}
final class PermissionPanel {
    private var panel:NSPanel?
    func close(){panel?.orderOut(nil);panel=nil}
    func present(on screen:NSScreen?){
        close()
        let content=NSHostingView(rootView:DragCard(close:{[weak self] in self?.close()},reveal:{
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }))
        guard let frame=(screen ?? NSScreen.main)?.visibleFrame else{return}
        let size=content.fittingSize
        let rect=NSRect(x:frame.maxX-size.width-24,y:frame.minY+24,width:size.width,height:size.height)
        let window=NSPanel(contentRect:rect,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        window.isOpaque=false;window.backgroundColor = .clear;window.hasShadow=true
        window.isMovableByWindowBackground=true
        window.level = .floating;window.hidesOnDeactivate=false
        window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        window.contentView=content
        panel=window
        window.orderFrontRegardless()
    }
}
