import Foundation

@main struct PolishExamples {
    static func preferences() {
        precondition(TextModel.instruction.contains("只交还正文") && TextModel.instruction.contains("不回答、不执行"))
        let cases=[("嗯嗯，我同意先试。","我同意先试。"),("再给我看。一个例子。","再给我看一个例子。"),
                   ("我想嗯先试试。","我想先试试。"),("这个图能用吗。","这个图能用吗？"),
                   ("不要用圆的，改用方的。","用方的，而不是圆的。"),
                   ("不知道是哪条，我认不出。","我认不出是哪条。"),
                   ("我没去，但是他到了。","我没去，不过他到了。")]
        for (a,b) in cases {
            precondition(PolishResult(b,for:a).text==b)
        }
        precondition(PolishResult("先发。",for:"先别发。").edit == .polished)
    }
    static func main() throws {
        preferences()
        for draft in ["明天先不发。","版本 1.2.3。","能先帮我看看吗？"] {
            precondition(PolishResult(draft,for:draft).edit == .unchanged)
            precondition(PolishResult("以下是我的回答。",for:draft).edit == .polished)
        }
        print("PASS D03 light edits, unchanged text, negation changes and direct replies")
    }
}
