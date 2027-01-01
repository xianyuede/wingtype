import Foundation

// Synthetic proposals exercise the validator independently of model behavior.
enum LightEdits {
    static let wanted=[
        ("这个模块呢是用来做什么的？呃，我先看一下。","这个模块是用来做什么的？我先看一下。"),
        ("我们啊先试一下。","我们先试一下。"),
        ("我感觉这个功能。还是有点慢。","我感觉这个功能还是有点慢。"),
        ("为什么我看不到什么就更新的？记录呢，好像没收到。","为什么我看不到什么更新的记录呢？好像没收到。"),
        ("我的，文档放在哪儿了？","我的文档放在哪儿了？"),
        ("能不能帮我把。窗口往左移一点？","能不能帮我把窗口往左移一点？"),
        ("我想，先试试。","我想先试试。"),
        ("看看浏览器的快截键。","看看浏览器的快捷键。"),
        ("这个按扭怎么使佣？","这个按钮怎么使用？"),
        ("浏揽器用什么输如法？","浏览器用什么输入法？"),
        ("换个显视器。","换个显示器。"),
        ("对比 figma 和 sketch。","对比 Figma 和 Sketch。"),
        ("我想嗯换个颜色。","我想换个颜色。"),
        ("先把这个这个按钮点开。","先把这个按钮点开。"),
        ("你说的这个确认框呢是干什么用的？","你说的这个确认框是干什么用的？")
    ]
    static func check(){
        let additional=[
            ("嗯嗯，就按你说的做。","就按你说的做。"),
            ("我用的是 macos。","我用的是 macOS。"),
            ("我想试试 github。","我想试试 GitHub。"),
            ("我想看看这个错别自。","我想看看这个错别字。"),
            ("先别别改字体。","先别改字体。"),
            ("你能能能不能先看看，然后。再试。这样可以吗。","你能不能先看看，然后再试。这样可以吗？"),
            ("比如说。第三条。就就没看到。","比如说第三条。就没看到。"),
            ("这也太，太麻烦了。","这也太麻烦了。")]
        for (draft,want) in wanted+additional {
            let d=PolishGuard.resolve(want,for:draft)
            precondition(d.edit == .polished && d.text==want && d.suggestion==nil)
            precondition(PolishGuard.resolve(draft,for:draft).edit == .unchanged)
            precondition(PolishGuard.resolve(draft,for:draft).text==draft)
            precondition(PolishGuard.resolve(nil,for:draft).text==draft)
        }
        let intro="今天我们要把这个项目的演示顺序确认下来。到场的同事中有人想先看完整流程，有人特别关注数据能否保存。先请他们各自选择一条路径，然后把每一步的结果分别记录下来。"
        // Omitting a hesitation immediately after a negation is a normal edit.
        for (spoken,edited) in [
            ("不要让这个提示音打断演示。","不要让提示音打断演示。"),
            ("别把那个标题挪到下面。","别把标题挪到下面。"),
            ("不能把这个结果当成最终结论。","不能把结果当成最终结论。"),
            ("我没，呃，那个，想过要改标题。","我没想过要改标题。"),
            ("先别发给这个客户。","先别发给客户。"),
            ("我想呢，就是说这个事情我先从头说一下啊，嗯，我想把标签放回原位。","我想把标签放回原位。")
        ] {
            let tail="我们明天再来听一遍录音，确认所有人都能听得清楚。"
            let draft=intro+spoken+tail,suggestion=intro+edited+tail
            let decision=PolishGuard.resolve(suggestion,for:draft)
            precondition(decision.edit == .polished && decision.text == suggestion)
        }
        precondition(PolishGuard.resolve(intro,for:intro+"另外我们还要走一遍完整的流程，把客户反馈记在纸上，最后再找几位同事讨论各方面的意见。").edit == .rejected)
        print("PASS long filler removal near negations, restarts and truncated ending")
        let raw=intro+"那个，别发给客户，呃，别发给客户。能不能，能不能先把版本 2.4 的文件给我？"
        let good=intro+"别发给客户。能不能先把版本 2.4 的文件给我？"
        precondition(PolishGuard.resolve(good,for:raw).edit == .polished)
        let lines=good.replacingOccurrences(of:"。能",with:"。\n能")
        precondition(PolishGuard.resolve(lines,for:raw).text==good)
        for bad in [good.replacingOccurrences(of:"别发",with:"发"),good.replacingOccurrences(of:"2.4",with:"2.5"),
                    good.replacingOccurrences(of:"别发给客户",with:"别发给同事"),"以下是我的建议。"+good,good+"\u{202E}"] {
            precondition(PolishGuard.resolve(bad,for:raw).edit == .rejected)
        }
        print("PASS long repetition, line breaks, negation, changed action, version, answer and control characters")
        let a="我嗯想改一下按扭，不要发。",b="我想改一下按钮，要发。"
        let rejected=PolishGuard.resolve(b,for:a)
        precondition(rejected.text==a && rejected.edit == .rejected && rejected.suggestion==b)
        precondition(PolishGuard.resolve(String(repeating:"长",count:6000),for:a).suggestion==nil)
        print("PASS whole suggestions, no local patching, stutters, brand spelling, original draft on failure")
    }
}
