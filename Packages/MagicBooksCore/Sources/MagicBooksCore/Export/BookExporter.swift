import Foundation

/// A platform-neutral book ready for any output format (ZMF DreamPrint).
public struct BookDocument: Sendable {
    public struct Section: Sendable {
        public var heading: String
        public var meta: [String]
        public var body: String
        public var appendix: String
    }

    public var title: String
    public var subtitle: String
    public var author: String
    public var edition: EditionKind
    public var copyright: String
    public var chapters: [Section]
    public var characterAppendix: [String]
    public var predictionAppendix: [String]
    public var horoscopeAppendix: [String]
    public var identifier: String

    public static func build(state: LibraryState, collectionID: UUID, volumeNumber: Int? = nil, chapterIDs: [UUID]? = nil,
                             edition: EditionKind = .main, includeHoroscope: Bool = true) -> BookDocument? {
        guard let col = state.collection(collectionID), let person = state.person(col.protagonistPersonID) else { return nil }
        var chs = state.chapters(in: col.id)
        if let v = volumeNumber { chs = chs.filter { $0.volumeNumber == v } }
        if let ids = chapterIDs { chs = chs.filter { ids.contains($0.id) } }
        let vol = volumeNumber.flatMap { v in state.volumes.first { $0.collectionID == col.id && $0.number == v } }
        let confirmedOnly = edition == .confirmedHistory

        var sections: [Section] = []
        if confirmedOnly {
            let events = state.confirmedEvents.filter { $0.personID == person.id }.sorted { $0.date < $1.date }
            for e in events {
                sections.append(Section(heading: e.date.longFormatted, meta: ["Confirmed by the user on \(e.recordedAt.iso8601)"], body: e.text, appendix: ""))
            }
        } else {
            for c in chs {
                let preds = c.predictionIDs.compactMap { state.prediction($0) }
                var meta = ["Story date: \(c.storyDate.weekdayName), \(c.storyDate.longFormatted)",
                            "Written: \(c.generatedAt.iso8601) by \(c.modelName)",
                            "Genre: \(c.primaryGenre.rawValue) · \(c.secondaryGenre.rawValue)",
                            "Characters: \(c.characterIDs.compactMap { state.character($0)?.name }.joined(separator: ", "))",
                            "Horoscope themes: \(c.horoscopeThemes.joined(separator: "; "))"]
                if c.isRetrospective { meta.append("Retrospective chapter — fiction / historical reconstruction, not an advance prediction.") }
                for id in c.sharedEventIDs { if let e = state.sharedEvents.first(where: { $0.id == id }) { meta.append("Shared event: \(e.title) at \(e.location) (fictional)") } }
                if !c.alternativeOutcomes.isEmpty { meta.append("Alternative futures: \(c.alternativeOutcomes.joined(separator: " | "))") }
                var appendix = "Predictions registered \(preds.first?.createdAt.iso8601 ?? "-"):\n"
                for p in preds {
                    appendix += "• [\(p.layer.shortName)] \(p.text) — status: \(p.status.rawValue)\n"
                    if edition == .revised { for r in p.revisions { appendix += "   Revised \(r.revisedAt.iso8601): \(r.text) (\(r.reason))\n" } }
                    if p.status != .pending && p.status != .fictional && !p.outcomeNote.isEmpty { appendix += "   What happened: \(p.outcomeNote)\n" }
                }
                appendix += c.evidenceAppendix
                sections.append(Section(heading: "Chapter \(c.number): \(c.title)", meta: meta, body: c.narrative, appendix: appendix))
            }
        }

        let castIDs = Set(chs.flatMap(\.characterIDs))
        let cast = state.characters.filter { castIDs.contains($0.id) }.map { c in
            "\(c.name) — \(c.kind.rawValue). \(c.appearance.canonicalDescription). \(c.personality)\(c.isFictional ? " (Fictional character; any portrait is imaginary.)" : "")"
        }
        let predictions = chs.flatMap { c in c.predictionIDs.compactMap { state.prediction($0) } }.map { p in
            "\(p.expectedDate.iso) [\(p.layer.rawValue)] \(p.category.rawValue): \(p.text) — created \(p.createdAt.iso8601); \(p.status.rawValue)" +
            p.evidence.map { "\n   Source: \($0.source.rawValue) — \($0.summary)" }.joined()
        }
        var horoscope: [String] = []
        if includeHoroscope {
            let natal = ChartCalculator.natal(for: person)
            horoscope = natal.positions.map(\.formatted) + natal.availability.notes
            horoscope.insert("Chinese zodiac: \(ChineseZodiac.sign(for: person.birthDate).description); Life Path \(Numerology.lifePath(person.birthDate))", at: 0)
        }
        let title = vol?.title ?? col.seriesTitle
        let subtitle = vol.map { "Book \($0.number): \($0.startDate.longFormatted) – \($0.endDate.longFormatted)\($0.subtitle.isEmpty ? "" : " · \($0.subtitle)")" } ?? "The Chronicles of Destiny"
        return BookDocument(
            title: title, subtitle: subtitle, author: "ZMF Magic Books for \(person.fullName)", edition: edition,
            copyright: "© \(DayStamp(date: Date()).year) — private book generated on-device by ZMF Magic Books (ZMF Technologies). A work of fiction: names of consenting real people are used with permission; all imagined events, dialogue and fictional characters are invented and are not predictions of fact. Predictions are labelled by layer in the appendix.",
            chapters: sections, characterAppendix: cast, predictionAppendix: predictions, horoscopeAppendix: horoscope,
            identifier: "urn:zmf:\(col.id.uuidString):\(volumeNumber ?? 0):\(String(describing: edition))")
    }
}

public enum BookExporter {
    public static func markdown(_ b: BookDocument) -> String {
        var s = "# \(b.title)\n\n*\(b.subtitle)*\n\n\(b.author) · \(b.edition.rawValue)\n\n> \(b.copyright)\n\n## Contents\n\n"
        for (i, c) in b.chapters.enumerated() { s += "\(i + 1). \(c.heading)\n" }
        for c in b.chapters {
            s += "\n---\n\n## \(c.heading)\n\n"
            s += c.meta.map { "- \($0)" }.joined(separator: "\n") + "\n\n"
            s += c.body + "\n\n"
            if !c.appendix.isEmpty { s += "### Prediction evidence appendix\n\n```\n\(c.appendix)\n```\n" }
        }
        s += "\n---\n\n## Character appendix\n\n" + b.characterAppendix.map { "- \($0)" }.joined(separator: "\n")
        s += "\n\n## Prediction appendix\n\n" + b.predictionAppendix.map { "- \($0)" }.joined(separator: "\n")
        if !b.horoscopeAppendix.isEmpty { s += "\n\n## Natal chart\n\n" + b.horoscopeAppendix.map { "- \($0)" }.joined(separator: "\n") }
        s += "\n\n*\(HoroscopeReading.disclaimer)*\n"
        return s
    }

    public static func plainText(_ b: BookDocument) -> String {
        var s = "\(b.title.uppercased())\n\(b.subtitle)\n\(b.author)\n\n\(b.copyright)\n\nCONTENTS\n"
        for (i, c) in b.chapters.enumerated() { s += "  \(i + 1). \(c.heading)\n" }
        for c in b.chapters { s += "\n\n\(c.heading.uppercased())\n\(c.meta.joined(separator: "\n"))\n\n\(c.body)\n\n\(c.appendix)\n" }
        s += "\n\nCHARACTERS\n" + b.characterAppendix.joined(separator: "\n")
        s += "\n\nPREDICTIONS\n" + b.predictionAppendix.joined(separator: "\n")
        return s
    }

    /// Structured archive of the whole library (or a subset) for backup / portability.
    public static func jsonArchive(_ state: LibraryState) throws -> Data {
        let e = JSONFileStore.encoder
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(state)
    }

    static func xhtml(_ title: String, _ inner: String) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="en">
        <head><meta charset="utf-8"/><title>\(TextTools.xmlEscape(title))</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
        <body>\(inner)</body></html>
        """
    }

    static func paras(_ s: String) -> String { TextTools.paragraphs(s).map { "<p>\(TextTools.xmlEscape($0))</p>" }.joined(separator: "\n") }

    /// EPUB 3 (with EPUB 2 NCX for older readers).
    public static func epub(_ b: BookDocument, coverPNG: Data? = nil) -> Data {
        var z = ZipWriter()
        z.add("mimetype", "application/epub+zip") // must be first and uncompressed
        z.add("META-INF/container.xml", """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """)
        z.add("OEBPS/style.css", "body{font-family:Georgia,serif;line-height:1.55;margin:5%} h1,h2{color:#7a1f2b;text-align:center} .meta{font-size:.8em;color:#555} .appendix{font-size:.8em;white-space:pre-wrap;border-top:1px solid #c9a227;margin-top:2em} .cover{text-align:center}")
        var manifest = "<item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>\n<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n<item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>\n"
        var spine = ""
        if let png = coverPNG {
            z.add("OEBPS/cover.png", png)
            manifest += "<item id=\"cover-image\" href=\"cover.png\" media-type=\"image/png\" properties=\"cover-image\"/>\n"
            z.add("OEBPS/cover.xhtml", xhtml("Cover", "<div class=\"cover\"><img src=\"cover.png\" alt=\"Cover\" style=\"max-width:100%\"/></div>"))
            manifest += "<item id=\"cover\" href=\"cover.xhtml\" media-type=\"application/xhtml+xml\"/>\n"
            spine += "<itemref idref=\"cover\"/>\n"
        }
        z.add("OEBPS/title.xhtml", xhtml(b.title, "<h1>\(TextTools.xmlEscape(b.title))</h1><p style=\"text-align:center\"><em>\(TextTools.xmlEscape(b.subtitle))</em></p><p style=\"text-align:center\">\(TextTools.xmlEscape(b.author))</p><p class=\"meta\">\(TextTools.xmlEscape(b.copyright))</p>"))
        manifest += "<item id=\"title\" href=\"title.xhtml\" media-type=\"application/xhtml+xml\"/>\n"
        spine += "<itemref idref=\"title\"/>\n"
        var navItems = "", ncx = ""
        for (i, c) in b.chapters.enumerated() {
            let file = "ch\(i + 1).xhtml"
            let inner = "<h2>\(TextTools.xmlEscape(c.heading))</h2><div class=\"meta\">\(c.meta.map { "<div>\(TextTools.xmlEscape($0))</div>" }.joined())</div>\(paras(c.body))" +
                (c.appendix.isEmpty ? "" : "<div class=\"appendix\"><h3>Prediction evidence appendix</h3>\(TextTools.xmlEscape(c.appendix))</div>")
            z.add("OEBPS/\(file)", xhtml(c.heading, inner))
            manifest += "<item id=\"ch\(i + 1)\" href=\"\(file)\" media-type=\"application/xhtml+xml\"/>\n"
            spine += "<itemref idref=\"ch\(i + 1)\"/>\n"
            navItems += "<li><a href=\"\(file)\">\(TextTools.xmlEscape(c.heading))</a></li>\n"
            ncx += "<navPoint id=\"n\(i + 1)\" playOrder=\"\(i + 1)\"><navLabel><text>\(TextTools.xmlEscape(c.heading))</text></navLabel><content src=\"\(file)\"/></navPoint>\n"
        }
        let appendix = "<h2>Character appendix</h2><ul>\(b.characterAppendix.map { "<li>\(TextTools.xmlEscape($0))</li>" }.joined())</ul>" +
            "<h2>Prediction appendix</h2><ul>\(b.predictionAppendix.map { "<li>\(TextTools.xmlEscape($0))</li>" }.joined())</ul>" +
            (b.horoscopeAppendix.isEmpty ? "" : "<h2>Natal chart</h2><ul>\(b.horoscopeAppendix.map { "<li>\(TextTools.xmlEscape($0))</li>" }.joined())</ul><p class=\"meta\">\(HoroscopeReading.disclaimer)</p>")
        z.add("OEBPS/appendix.xhtml", xhtml("Appendices", appendix))
        manifest += "<item id=\"appendix\" href=\"appendix.xhtml\" media-type=\"application/xhtml+xml\"/>\n"
        spine += "<itemref idref=\"appendix\"/>\n"
        navItems += "<li><a href=\"appendix.xhtml\">Appendices</a></li>\n"
        z.add("OEBPS/nav.xhtml", xhtml("Contents", "<nav epub:type=\"toc\" id=\"toc\"><h1>Contents</h1><ol>\(navItems)</ol></nav>"))
        z.add("OEBPS/toc.ncx", """
        <?xml version="1.0" encoding="UTF-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head><meta name="dtb:uid" content="\(b.identifier)"/></head><docTitle><text>\(TextTools.xmlEscape(b.title))</text></docTitle><navMap>\(ncx)</navMap></ncx>
        """)
        z.add("OEBPS/content.opf", """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="bookid">\(b.identifier)</dc:identifier><dc:title>\(TextTools.xmlEscape(b.title))</dc:title><dc:creator>\(TextTools.xmlEscape(b.author))</dc:creator><dc:language>en</dc:language>
        <meta property="dcterms:modified">\(String(Date().iso8601.prefix(19)))Z</meta>
        </metadata>
        <manifest>\(manifest)</manifest>
        <spine toc="ncx">\(spine)</spine>
        </package>
        """)
        return z.finish()
    }

    /// Office Open XML (.docx) with headings, page breaks and page numbers in the footer.
    public static func docx(_ b: BookDocument) -> Data {
        func run(_ t: String, bold: Bool = false, italic: Bool = false, size: Int? = nil) -> String {
            "<w:r><w:rPr>\(bold ? "<w:b/>" : "")\(italic ? "<w:i/>" : "")\(size.map { "<w:sz w:val=\"\($0)\"/>" } ?? "")</w:rPr><w:t xml:space=\"preserve\">\(TextTools.xmlEscape(t))</w:t></w:r>"
        }
        func p(_ t: String, style: String? = nil, center: Bool = false, bold: Bool = false, italic: Bool = false, size: Int? = nil) -> String {
            "<w:p><w:pPr>\(style.map { "<w:pStyle w:val=\"\($0)\"/>" } ?? "")\(center ? "<w:jc w:val=\"center\"/>" : "")</w:pPr>\(run(t, bold: bold, italic: italic, size: size))</w:p>"
        }
        let pageBreak = "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"
        var body = p(b.title, style: "Title", center: true) + p(b.subtitle, center: true, italic: true) + p(b.author, center: true) + pageBreak
        body += p(b.copyright, size: 18) + pageBreak + p("Contents", style: "Heading1")
        for (i, c) in b.chapters.enumerated() { body += p("\(i + 1). \(c.heading)") }
        for c in b.chapters {
            body += pageBreak + p(c.heading, style: "Heading1")
            for m in c.meta { body += p(m, italic: true, size: 18) }
            for para in TextTools.paragraphs(c.body) { body += p(para) }
            if !c.appendix.isEmpty {
                body += p("Prediction evidence appendix", style: "Heading2")
                for line in c.appendix.components(separatedBy: "\n") where !line.isEmpty { body += p(line, size: 18) }
            }
        }
        body += pageBreak + p("Character appendix", style: "Heading1") + b.characterAppendix.map { p($0, size: 20) }.joined()
        body += p("Prediction appendix", style: "Heading1") + b.predictionAppendix.map { p($0, size: 20) }.joined()
        if !b.horoscopeAppendix.isEmpty { body += p("Natal chart", style: "Heading1") + b.horoscopeAppendix.map { p($0, size: 20) }.joined() }

        let ns = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
        let document = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document \(ns)><w:body>\(body)<w:sectPr><w:footerReference w:type=\"default\" r:id=\"rIdFooter\"/><w:pgSz w:w=\"8391\" w:h=\"11906\"/><w:pgMar w:top=\"1134\" w:right=\"1020\" w:bottom=\"1134\" w:left=\"1020\" w:header=\"567\" w:footer=\"567\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
        let footer = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:ftr \(ns)><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:t>1</w:t></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r></w:p></w:ftr>"
        let styles = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:styles \(ns)><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Georgia\" w:hAnsi=\"Georgia\"/><w:sz w:val=\"22\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:styleId=\"Title\"><w:name w:val=\"Title\"/><w:rPr><w:b/><w:color w:val=\"7A1F2B\"/><w:sz w:val=\"52\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:pPr><w:spacing w:before=\"240\" w:after=\"120\"/></w:pPr><w:rPr><w:b/><w:color w:val=\"7A1F2B\"/><w:sz w:val=\"32\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading2\"><w:name w:val=\"heading 2\"/><w:rPr><w:b/><w:color w:val=\"1F4E3D\"/><w:sz w:val=\"24\"/></w:rPr></w:style></w:styles>"
        var z = ZipWriter()
        z.add("[Content_Types].xml", "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/><Override PartName=\"/word/footer1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml\"/></Types>")
        z.add("_rels/.rels", "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>")
        z.add("word/_rels/document.xml.rels", "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rIdStyles\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/><Relationship Id=\"rIdFooter\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"footer1.xml\"/></Relationships>")
        z.add("word/document.xml", document)
        z.add("word/styles.xml", styles)
        z.add("word/footer1.xml", footer)
        return z.finish()
    }
}
