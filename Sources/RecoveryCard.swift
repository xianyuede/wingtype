import AppKit

// The first click must copy even when the editor in another app owns focus.
private final class CopyButton:NSButton {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override var acceptsFirstResponder:Bool {false}
}

final class RecoveryCard:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    private let heading=NSTextField(labelWithString:"")
    private let preview=NSTextField(wrappingLabelWithString:"")
    private let button=CopyButton()
    private let bar=NSView()
    private var copyAction:((String)->Bool)?
    private var timeout:DispatchWorkItem?
    private var generation=0
    private var fullText=""
    static let duration:TimeInterval=3

    init(){
        super.init(contentRect:NSRect(x:0,y:0,width:424,height:106),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque=false;backgroundColor = .clear;level = .statusBar;hidesOnDeactivate=false
        isReleasedWhenClosed=false;becomesKeyOnlyIfNeeded=true;animationBehavior = .none
        collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
        let root=contentView!
        paint(root,NSColor(srgbRed:0.10,green:0.11,blue:0.12,alpha:0.98),18)
        root.layer?.borderWidth=1
        root.layer?.borderColor=NSColor.white.withAlphaComponent(0.16).cgColor
        heading.font = .systemFont(ofSize:12,weight:.semibold);heading.textColor=pale
        preview.font = .systemFont(ofSize:15,weight:.medium);preview.textColor = .white
        preview.maximumNumberOfLines=3;preview.lineBreakMode = .byWordWrapping
        preview.cell?.truncatesLastVisibleLine=true
        preview.isSelectable=false
        button.isBordered=false;button.focusRingType = .none
        button.image=NSImage(systemSymbolName:"doc.on.doc",accessibilityDescription:nil)
        button.imagePosition = .imageLeading;button.imageHugsTitle=true
        button.contentTintColor = .black
        button.target=self;button.action=#selector(copySentence)
        paint(button,mint,11)
        paint(bar,mint.withAlphaComponent(0.68),1)
        for view in [heading,preview,button,bar] as [NSView] {root.addSubview(view)}
    }
    // Geometry matches the recording capsule's bottom edge, including on a
    // secondary display. Keep the full text separate from the bounded preview.
    func present(_ text:String,incomplete:Bool,screen:NSRect,copy:@escaping(String)->Bool){
        dismissCard()
        guard !text.isEmpty else{return}
        fullText=text;copyAction=copy
        heading.stringValue=incomplete ? tr("部分听写 · 未上屏","Partial transcript · Not inserted")
                                      : tr("未自动上屏","Not inserted")
        let title=tr("复制","Copy")
        button.attributedTitle=NSAttributedString(string:" "+title,attributes:[
            .font:NSFont.systemFont(ofSize:14,weight:.semibold),.foregroundColor:NSColor.black])
        button.setAccessibilityLabel(tr("复制完整听写","Copy full transcript"))
        preview.stringValue=String(text.prefix(320)).replacingOccurrences(of:"\n",with:" ")
        let width=min(424,screen.width-24),bodyWidth=width-132
        preview.preferredMaxLayoutWidth=bodyWidth
        let bodyHeight=min(64,max(21,ceil(preview.intrinsicContentSize.height)))
        let height=bodyHeight+60
        setFrame(NSRect(x:floor(screen.midX-width/2),y:screen.minY+45,width:width,height:height),display:false)
        heading.frame=NSRect(x:18,y:height-32,width:bodyWidth,height:18)
        preview.frame=NSRect(x:18,y:21,width:bodyWidth,height:bodyHeight)
        button.frame=NSRect(x:width-100,y:floor((height-36)/2),width:84,height:36)
        bar.frame=NSRect(x:20,y:8,width:width-40,height:2)
        #if !FIXTURE
        orderFrontRegardless()
        let countdown=CABasicAnimation(keyPath:"transform.scale.x")
        countdown.fromValue=1;countdown.toValue=0
        countdown.duration=Self.duration
        countdown.timingFunction=CAMediaTimingFunction(name:.linear)
        countdown.fillMode = .forwards;countdown.isRemovedOnCompletion=false
        bar.layer?.add(countdown,forKey:"countdown")
        #endif
        let token=generation
        let work=DispatchWorkItem { [weak self] in
            guard let self,self.generation==token else{return}
            self.dismissCard()
        }
        timeout=work
        DispatchQueue.main.asyncAfter(deadline:.now()+Self.duration,execute:work)
    }
    @objc private func copySentence(){
        guard let copyAction,!fullText.isEmpty else{return}
        if copyAction(fullText) {dismissCard()}
        else {heading.stringValue=tr("复制失败，请重试","Copy failed. Try again.")}
    }
    func dismissCard(){
        generation+=1;timeout?.cancel();timeout=nil
        if isVisible {orderOut(nil)}
        bar.layer?.removeAllAnimations()
        fullText="";copyAction=nil;preview.stringValue=""
    }
    #if FIXTURE
    var hasText:Bool {!fullText.isEmpty}
    func testCopy(){button.performClick(nil)}
    #endif
}
