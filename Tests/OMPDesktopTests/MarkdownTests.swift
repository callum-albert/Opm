import Testing
@testable import OMPDesktop

struct MarkdownTests {
    @Test func parsesHeadingsTablesListsCodeAndMath() {
        let source = """
        ## 标题

        | 名称 | 值 |
        |---|---|
        | a | 1 |

        - 项目一
        - 项目二

        ```swift
        let x = 1
        ```

        $$
        E = mc^2
        $$
        """
        let blocks = MDBlock.parse(source)
        #expect(blocks.count == 5)
        if case .heading(let level, let text) = blocks[0] {
            #expect(level == 2)
            #expect(text == "标题")
        } else { Issue.record("expected heading") }
        if case .table(let rows) = blocks[1] {
            #expect(rows == [["名称", "值"], ["a", "1"]])
        } else { Issue.record("expected table") }
        if case .list(let items) = blocks[2] {
            #expect(items.count == 2)
            #expect(items[0].text == "项目一")
        } else { Issue.record("expected list") }
        if case .code(let language, let code) = blocks[3] {
            #expect(language == "swift")
            #expect(code == "let x = 1")
        } else { Issue.record("expected code block") }
        if case .math(let latex) = blocks[4] {
            #expect(latex == "E = mc^2")
        } else { Issue.record("expected math block") }
    }
}
