import Foundation

/// A small EPUB for the demo servers' book downloads (`-downloadsDemoBooks`
/// in the app): the opening of Lewis Carroll's "Alice's Adventures in
/// Wonderland" (1865, public domain), two sections with a table of
/// contents. Built in code, stored ZIP, so nothing binary sits in the repo.
public enum SampleBookFile {
    /// `-downloadsDemoLongBook`: both chapters say their paragraphs 16
    /// times, so each has several pages, on a 13-inch iPad too.
    public static var isLong = false

    public static func epub(title: String) -> Data {
        let container = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="id">demo-alice</dc:identifier>
            <dc:title>\(escape(title))</dc:title>
            <dc:creator>Lewis Carroll</dc:creator>
            <dc:language>en</dc:language>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="s1" href="s1.xhtml" media-type="application/xhtml+xml"/>
            <item id="s2" href="s2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="s1"/><itemref idref="s2"/></spine>
        </package>
        """
        let nav = """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
        <nav epub:type="toc"><ol>
          <li><a href="s1.xhtml">Down the Rabbit-Hole</a></li>
          <li><a href="s2.xhtml">The Pool of Tears</a></li>
        </ol></nav></body></html>
        """
        let times = isLong ? 16 : 1
        let s1 = page("Chapter I. Down the Rabbit-Hole", [
            "Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it, “and what is the use of a book,” thought Alice “without pictures or conversations?”",
            "So she was considering in her own mind (as well as she could, for the hot day made her feel very sleepy and stupid), whether the pleasure of making a daisy-chain would be worth the trouble of getting up and picking the daisies, when suddenly a White Rabbit with pink eyes ran close by her.",
            "In another moment down went Alice after it, never once considering how in the world she was to get out again.",
        ], times: times)
        let s2 = page("Chapter II. The Pool of Tears", [
            "“Curiouser and curiouser!” cried Alice (she was so much surprised, that for the moment she quite forgot how to speak good English).",
            "Just then her head struck against the roof of the hall: in fact she was now more than nine feet high, and she at once took up the little golden key and hurried off to the garden door.",
        ], times: times)
        return StoredZip.make([
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(container.utf8)),
            ("OEBPS/content.opf", Data(opf.utf8)),
            ("OEBPS/nav.xhtml", Data(nav.utf8)),
            ("OEBPS/s1.xhtml", Data(s1.utf8)),
            ("OEBPS/s2.xhtml", Data(s2.utf8)),
        ])
    }

    private static func page(_ heading: String, _ paragraphs: [String], times: Int) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>\(escape(heading))</title></head><body>
        <h1>\(escape(heading))</h1>
        \(Array(repeating: paragraphs, count: times).joined().map { "<p>\(escape($0))</p>" }.joined(separator: "\n"))
        </body></html>
        """
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
