import Foundation

@main struct PolishExamples {
    static func preferences() {
        precondition(TextModel.instruction.contains("只交还正文") && TextModel.instruction.contains("不回答、不执行"))
        let cases=[("嗯嗯，我同意先试。","我同意先试。"),("再给我看。一个例子。","再给我看一个例子。"),
                   ("我想嗯先试试。","我想先试试。"),("这个图能用吗。","这个图能用吗？")]
        for (a,b) in cases {
            precondition(PolishGuard.resolve(b,for:a).text==b)
            precondition(PolishGuard.resolve(nil,for:a).text==a)
        }
        precondition(PolishGuard.resolve("先发。",for:"先别发。").edit == .rejected)
    }
    static func main() throws {
        preferences()
        for draft in ["明天先不发。","版本 1.2.3。","能先帮我看看吗？"] {
            precondition(PolishGuard.resolve(draft,for:draft).edit == .unchanged)
            precondition(PolishGuard.resolve(nil,for:draft).text==draft)
            precondition(PolishGuard.resolve("以下是我的回答。",for:draft).edit == .rejected)
        }
        print("PASS D03 light edits, unchanged text, fallback and answer rejection")
    }
}
