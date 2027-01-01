import SwiftUI

struct OutputMode:View {
    @ObservedObject var model:App
    var body:some View {
        HStack(spacing:12){
            VStack(alignment:.leading,spacing:5){
                Text(tr("当前模式","Current mode")).font(.system(size:16,weight:.semibold))
                if let text=model.textModel {
                    let provider=text.provider.title
                    Text(model.polishing
                         ? tr("\(text.title) · 文字发送至\(provider)，可能计费","\(text.title) · Text sent to \(provider). Fees may apply.")
                         : tr("开启 AI 润色会将文字发送至\(provider)，可能计费","AI Polish sends text to \(provider). Fees may apply."))
                        .caption().lineLimit(2).fixedSize(horizontal:false,vertical:true)
                } else {
                    Button(tr("配置 AI 润色模型 →","Set up AI Polish →")){model.page=3}
                        .buttonStyle(.plain).foregroundColor(lime)
                }
            }.lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength:0)
            HStack(spacing:4){
                option(tr("快速","Quick"),false)
                option(tr("AI 润色","AI Polish"),true)
            }.padding(4).background(ink,in:RoundedRectangle(cornerRadius:13))
        }.padding(.horizontal,18).padding(.vertical,13)
        .background(surface,in:RoundedRectangle(cornerRadius:17))
        .disabled(model.busy)
        .onAppear {
            if let text=model.textModel,model.keys[text.provider]==nil {
                model.controller.credentials.inspect(text.provider)
            }
        }
    }
    func select(_ polish:Bool){
        guard !model.busy,model.polishing != polish else{return}
        if polish {
            guard let text=model.textModel,model.keys[text.provider]?.usable == true else{model.page=3;return}
        }
        model.setPolishing(polish)
    }
    private func option(_ title:String,_ polish:Bool)->some View {
        let on=model.polishing==polish
        return Button{select(polish)}label:{
            Label(title,systemImage:polish ? "wand.and.stars":"bolt.fill").font(.system(size:14,weight:.semibold))
                .foregroundColor(on ? ink:subdued).frame(width:112,height:36)
                .background(on ? lime:.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
    }
}
