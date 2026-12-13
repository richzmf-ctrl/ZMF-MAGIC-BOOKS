import SwiftUI
import UIKit
import MagicBooksCore

/// ZMF DreamPrint: export chapters, books or whole collections. Files go only where you send them.
struct ExportView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) var dismiss
    let collectionID: UUID

    enum Format: String, CaseIterable, Identifiable { case pdf = "PDF", epub = "EPUB", docx = "DOCX", markdown = "Markdown", text = "Plain text", json = "JSON archive"; var id: String { rawValue } }

    @State private var format: Format = .pdf
    @State private var volume: Int = 0 // 0 = entire collection
    @State private var chapterID: UUID?
    @State private var edition: EditionKind = .originalPredictions
    @State private var includeHoroscope = true
    @State private var fileURL: URL?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                let vols = app.state.volumes.filter { $0.collectionID == collectionID }.sorted { $0.number < $1.number }
                Picker("Scope", selection: $volume) {
                    Text("Entire collection").tag(0)
                    ForEach(vols) { Text("Book \($0.number): \($0.title)").tag($0.number) }
                }
                Picker("Single chapter (optional)", selection: $chapterID) {
                    Text("All chapters in scope").tag(UUID?.none)
                    ForEach(app.state.chapters(in: collectionID)) { Text("Ch. \($0.number): \($0.title)").tag(Optional($0.id)) }
                }
                Picker("Edition", selection: $edition) {
                    ForEach([EditionKind.originalPredictions, .revised, .confirmedHistory], id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Format", selection: $format) { ForEach(Format.allCases) { Text($0.rawValue).tag($0) } }
                Toggle("Include natal chart appendix", isOn: $includeHoroscope)
                Button { export() } label: { HStack { Text("Create file"); if working { ProgressView() } } }
                if let u = fileURL {
                    ShareLink(item: u) { Label("Share / Save to Files", systemImage: "square.and.arrow.up") }
                    Text("Private books are never published anywhere unless you choose to share this file.").font(.caption2)
                }
                if let e = error { Text(e).foregroundStyle(.red) }
            }
            .navigationTitle("DreamPrint export")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    func export() {
        working = true
        defer { working = false }
        let s = app.state
        guard let col = s.collection(collectionID),
              let book = BookDocument.build(state: s, collectionID: collectionID, volumeNumber: volume == 0 ? nil : volume,
                                            chapterIDs: chapterID.map { [$0] }, edition: edition, includeHoroscope: includeHoroscope) else {
            error = "Nothing to export yet."; return
        }
        let vol = s.volumes.first { $0.collectionID == collectionID && $0.number == volume }
        let cover = app.coverPNG(for: col, volume: vol)
        let base = book.title.replacingOccurrences(of: "/", with: "-")
        let data: Data
        let ext: String
        switch format {
        case .pdf: data = PDFBookRenderer.render(book, cover: cover.flatMap(UIImage.init(data:))); ext = "pdf"
        case .epub: data = BookExporter.epub(book, coverPNG: cover); ext = "epub"
        case .docx: data = BookExporter.docx(book); ext = "docx"
        case .markdown: data = Data(BookExporter.markdown(book).utf8); ext = "md"
        case .text: data = Data(BookExporter.plainText(book).utf8); ext = "txt"
        case .json: data = (try? BookExporter.jsonArchive(s)) ?? Data(); ext = "json"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(base).\(ext)")
        do { try data.write(to: url, options: .atomic); fileURL = url } catch { self.error = error.localizedDescription }
    }
}
