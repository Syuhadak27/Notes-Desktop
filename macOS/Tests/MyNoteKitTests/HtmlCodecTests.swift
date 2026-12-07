import XCTest
@testable import MyNoteKit

final class HtmlCodecTests: XCTestCase {

    func testEmptyHtmlBecomesOneParagraph() {
        let blocks = HtmlCodec.parse("")
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].kind, .paragraph)
    }

    func testParagraphWithBoldMark() {
        let blocks = HtmlCodec.parse("<p>Halo <strong>dunia</strong></p>")
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].text, "Halo dunia")
        XCTAssertEqual(blocks[0].marks, [Mark(5, 10, .bold)])
    }

    func testEmptyParagraphSerializesWithBreak() {
        XCTAssertEqual(HtmlCodec.serialize([Block.paragraph()]), "<p><br></p>")
    }

    func testChecklistRoundTrip() {
        let html = "<ul class=\"checklist\"><li class=\"check-item is-done\"><input type=\"checkbox\" checked>Beli</li></ul>"
        let blocks = HtmlCodec.parse(html)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].items.first?.done, true)
        XCTAssertEqual(blocks[0].items.first?.text, "Beli")
        XCTAssertEqual(HtmlCodec.serialize(blocks), html)
    }

    func testTableRoundTrip() {
        let html = "<table class=\"note-table\"><tbody><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></tbody></table>"
        let blocks = HtmlCodec.parse(html)
        XCTAssertEqual(blocks[0].rows, [["A", "B"], ["1", "2"]])
        XCTAssertTrue(blocks[0].header)
        XCTAssertEqual(HtmlCodec.serialize(blocks), html)
    }

    func testImageWidthClampedAndAltDefaulted() {
        let blocks = HtmlCodec.parse("<img src=\"https://x/y.png\" style=\"width:10%\">")
        XCTAssertEqual(blocks[0].widthPct, 25)
        let html = HtmlCodec.serialize(blocks)
        XCTAssertTrue(html.contains("width:25%"))
        XCTAssertTrue(html.contains("alt=\"Gambar catatan\""))
    }

    func testHeadingLevelClampedToThree() {
        let blocks = HtmlCodec.parse("<h5>Judul</h5>")
        guard case .heading(let level) = blocks[0].kind else { return XCTFail("not heading") }
        XCTAssertEqual(level, 3)
    }

    func testAlignmentRoundTrip() {
        let blocks = HtmlCodec.parse("<p style=\"text-align:center\">Tengah</p>")
        XCTAssertEqual(blocks[0].align, 1)
        XCTAssertEqual(HtmlCodec.serialize(blocks), "<p style=\"text-align:center\">Tengah</p>")
    }

    func testQuoteAndCodeRoundTrip() {
        let quote = HtmlCodec.parse("<blockquote>Kutipan</blockquote>")
        XCTAssertEqual(quote[0].kind, .quote)
        XCTAssertEqual(HtmlCodec.serialize(quote), "<blockquote>Kutipan</blockquote>")

        let code = HtmlCodec.parse("<pre><code>a &lt; b</code></pre>")
        XCTAssertEqual(code[0].text, "a < b")
        XCTAssertEqual(HtmlCodec.serialize(code), "<pre><code>a &lt; b</code></pre>")
    }

    func testAudioRoundTrip() {
        let blocks = HtmlCodec.parse("<audio src=\"https://x/a.m4a\"></audio>")
        XCTAssertEqual(blocks[0].kind, .audio)
        XCTAssertEqual(HtmlCodec.serialize(blocks),
                       "<audio controls preload=\"metadata\" src=\"https://x/a.m4a\"></audio>")
    }

    func testDataUrlImageAccepted() {
        let blocks = HtmlCodec.parse("<img src=\"data:image/png;base64,AAAA\">")
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].kind, .image)
    }

    func testUnsafeImageSourceRejected() {
        let blocks = HtmlCodec.parse("<p>teks</p><img src=\"javascript:alert(1)\">")
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].text, "teks")
    }

    func testHtmlToText() {
        let text = HtmlCodec.htmlToText("<p>Halo</p><ul><li>Satu</li></ul><h2>Dua</h2>")
        XCTAssertEqual(text, "Halo\n\n• Satu\nDua")
    }

    func testBlocksToText() {
        let blocks: [Block] = [
            Block.paragraph(text: "Paragraf"),
            Block.checklist(items: [BlockItem(text: "Tugas", done: true), BlockItem(text: "Lain", done: false)]),
            Block.bulletList(items: [BlockItem(text: "Poin")]),
            Block.numberedList(items: [BlockItem(text: "Pertama")]),
            .divider,
            Block.image(src: "x", alt: "Foto"),
            Block.audio(src: "y"),
            Block.table(rows: [["A", "B"]])
        ]
        let text = HtmlCodec.blocksToText(blocks)
        XCTAssertTrue(text.contains("Paragraf"))
        XCTAssertTrue(text.contains("☑ Tugas"))
        XCTAssertTrue(text.contains("☐ Lain"))
        XCTAssertTrue(text.contains("• Poin"))
        XCTAssertTrue(text.contains("1. Pertama"))
        XCTAssertTrue(text.contains("---"))
        XCTAssertTrue(text.contains("Foto"))
        XCTAssertTrue(text.contains("[Rekaman audio]"))
        XCTAssertTrue(text.contains("A\tB"))
    }

    func testDetectors() {
        XCTAssertTrue(HtmlCodec.hasChecklist("<input type=\"checkbox\">"))
        XCTAssertTrue(HtmlCodec.hasImage("<img src=\"x\">"))
        XCTAssertTrue(HtmlCodec.hasAudio("<audio src=\"x\"></audio>"))
        XCTAssertTrue(HtmlCodec.hasLink("<a href=\"#\">x</a>"))
        XCTAssertTrue(HtmlCodec.hasTable("<table><tr><td>x</td></tr></table>"))
        XCTAssertFalse(HtmlCodec.hasImage("<p>kosong</p>"))
    }

    func testCountChecklist() {
        let html = "<ul class=\"checklist\"><li><input type=\"checkbox\" checked>a</li><li><input type=\"checkbox\">b</li></ul>"
        let result = HtmlCodec.countChecklist(html)
        XCTAssertEqual(result.0, 2)
        XCTAssertEqual(result.1, 1)
    }

    func testHashtagsAndNoteTags() {
        XCTAssertEqual(HtmlCodec.extractHashtags("Ide #Proyek dan #proyek lagi #lain"),
                       ["proyek", "lain"])
        let note = Note(id: "n", plainText: "Belanja #susu dan #Rutin", tags: ["#Rutin"])
        XCTAssertEqual(HtmlCodec.noteTags(note), ["rutin", "susu"])
    }

    func testNotePreviewCollapsesWhitespace() {
        let note = Note(id: "n", plainText: "Halo   dunia\n\nlagi")
        XCTAssertEqual(HtmlCodec.notePreview(note), "Halo dunia lagi")
    }

    func testCountWords() {
        XCTAssertEqual(HtmlCodec.countWords("Halo dunia\nlagi"), 3)
        XCTAssertEqual(HtmlCodec.countWords("   "), 0)
    }

    func testCleanRemovesScripts() {
        let cleaned = HtmlCodec.clean("<script>alert(1)</script><p onclick=\"x\">Hi</p>")
        XCTAssertFalse(cleaned.contains("<script"))
        XCTAssertFalse(cleaned.contains("onclick"))
        XCTAssertTrue(cleaned.contains("Hi"))
    }

    func testInlineNestedMarks() {
        let html = HtmlCodec.inline("abc", [Mark(0, 3, .bold), Mark(1, 2, .italic)])
        XCTAssertEqual(html, "<strong>a<em>b</em>c</strong>")
    }

    func testInlineEscapesSpecialCharacters() {
        XCTAssertEqual(HtmlCodec.inline("a < b & \"c\"", []),
                       "a &lt; b &amp; &quot;c&quot;")
        XCTAssertEqual(HtmlCodec.inline("baris\nbaru", []), "baris<br>baru")
    }

    func testStyleAttributeBoldAndColor() {
        let blocks = HtmlCodec.parse("<span style=\"font-weight: bold; color: #ff0000\">Merah</span>")
        XCTAssertEqual(blocks[0].text, "Merah")
        XCTAssertTrue(blocks[0].marks.contains { $0.type == .bold })
        XCTAssertTrue(blocks[0].marks.contains { $0.type == .color && $0.value == "#ff0000" })
    }

    func testLinkMarkPreservedForSafeHref() {
        let blocks = HtmlCodec.parse("<p><a href=\"https://example.com\">contoh</a></p>")
        XCTAssertTrue(blocks[0].marks.contains { $0.type == .link && $0.value == "https://example.com" })
    }

    func testLinkMarkDroppedForUnsafeHref() {
        let blocks = HtmlCodec.parse("<p><a href=\"javascript:alert(1)\">x</a></p>")
        XCTAssertFalse(blocks[0].marks.contains { $0.type == .link })
    }
}
