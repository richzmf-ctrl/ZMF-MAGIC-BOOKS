import SwiftUI
import UIKit
import MagicBooksCore

/// ZMF Cover — procedural, offline hardcover artwork (Core Graphics via SwiftUI Canvas).
struct BookCoverView: View {
    let title: String
    let subtitle: String
    let author: String
    let seed: UInt64
    let zodiac: ZodiacSign?
    let genre: Genre?
    let accentHex: String

    struct Palette { let leather: Color; let deep: Color; let foil: Color }

    var palette: Palette {
        var rng = SeededRandom(seed: seed)
        let options: [Palette] = [
            Palette(leather: Theme.burgundy, deep: Color(red: 0.25, green: 0.05, blue: 0.08), foil: Theme.gold),
            Palette(leather: Theme.midnight, deep: Theme.midnightDeep, foil: Theme.gold),
            Palette(leather: Theme.emerald, deep: Color(red: 0.04, green: 0.18, blue: 0.13), foil: Theme.goldLight),
            Palette(leather: Color(red: 0.32, green: 0.18, blue: 0.40), deep: Color(red: 0.13, green: 0.06, blue: 0.18), foil: Theme.gold),
        ]
        var idx = Int(rng.next() % UInt64(options.count))
        if let g = genre, g.family == .romance { idx = rng.unit() < 0.6 ? 0 : idx }
        return options[idx]
    }

    var body: some View {
        let p = palette
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(colors: [p.leather, p.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { ctx, size in
                    var rng = SeededRandom(seed: seed)
                    // Leather grain.
                    for _ in 0..<Int(size.width * size.height / 60) {
                        let x = rng.unit() * size.width, y = rng.unit() * size.height
                        ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.black.opacity(0.12 * rng.unit())))
                    }
                    // Stars.
                    for _ in 0..<40 {
                        let x = rng.unit() * size.width, y = rng.unit() * size.height * 0.55
                        let r = 0.6 + rng.unit() * 1.6
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(Color(hex: "FBE7A1").opacity(0.4 + 0.5 * rng.unit())))
                    }
                    // Gold double frame.
                    let inset = size.width * 0.06
                    let frame = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
                    ctx.stroke(Path(roundedRect: frame, cornerRadius: 4), with: .color(p.foil), lineWidth: 2)
                    ctx.stroke(Path(roundedRect: frame.insetBy(dx: 5, dy: 5), cornerRadius: 3), with: .color(p.foil.opacity(0.7)), lineWidth: 0.8)
                    // Floral corner flourishes.
                    for (cx, cy, sx, sy) in [(frame.minX, frame.minY, 1.0, 1.0), (frame.maxX, frame.minY, -1.0, 1.0), (frame.minX, frame.maxY, 1.0, -1.0), (frame.maxX, frame.maxY, -1.0, -1.0)] {
                        var path = Path()
                        let s = size.width * 0.14
                        path.move(to: CGPoint(x: cx, y: cy + sy * s))
                        path.addCurve(to: CGPoint(x: cx + sx * s, y: cy), control1: CGPoint(x: cx + sx * s * 0.2, y: cy + sy * s * 0.2), control2: CGPoint(x: cx + sx * s * 0.5, y: cy + sy * s * 0.6))
                        for k in 0..<3 {
                            let t = CGFloat(k + 1) / 4
                            let petal = CGRect(x: cx + sx * s * t * 0.8 - 3, y: cy + sy * s * (1 - t) * 0.8 - 3, width: 6, height: 6)
                            path.addEllipse(in: petal)
                        }
                        ctx.stroke(path, with: .color(p.foil), lineWidth: 1.2)
                    }
                    // Central celestial medallion.
                    let c = CGPoint(x: size.width / 2, y: size.height * 0.6)
                    let R = size.width * 0.2
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)), with: .color(p.foil), lineWidth: 1.5)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.82, y: c.y - R * 0.82, width: R * 1.64, height: R * 1.64)), with: .color(p.foil.opacity(0.6)), lineWidth: 0.7)
                    for i in 0..<12 {
                        let a = Double(i) / 12 * 2 * .pi
                        var ray = Path()
                        ray.move(to: CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R))
                        ray.addLine(to: CGPoint(x: c.x + cos(a) * R * 1.18, y: c.y + sin(a) * R * 1.18))
                        ctx.stroke(ray, with: .color(p.foil), lineWidth: 1)
                    }
                }
                VStack(spacing: h * 0.02) {
                    Spacer().frame(height: h * 0.13)
                    Text(title)
                        .font(.system(size: w * 0.105, weight: .bold, design: .serif))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(LinearGradient(colors: [Theme.goldLight, p.foil, Color(red: 0.6, green: 0.45, blue: 0.15)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.6), radius: 0.5, x: 0.8, y: 1.2)
                        .shadow(color: .white.opacity(0.15), radius: 0, x: -0.5, y: -0.5)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, w * 0.12)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: w * 0.045, weight: .regular, design: .serif).italic())
                            .foregroundStyle(p.foil.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, w * 0.14)
                            .lineLimit(2)
                    }
                    Spacer()
                    Text(zodiac?.glyph ?? "☾")
                        .font(.system(size: w * 0.16))
                        .foregroundStyle(p.foil)
                        .offset(y: -h * 0.04)
                    Spacer()
                    Text(author.uppercased())
                        .font(.system(size: w * 0.038, weight: .semibold, design: .serif))
                        .tracking(2)
                        .foregroundStyle(p.foil)
                        .padding(.bottom, h * 0.09)
                        .padding(.horizontal, w * 0.1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                // Spine shading for an embossed hardcover feel.
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.45), .white.opacity(0.08), .clear], startPoint: .leading, endPoint: .trailing).frame(width: w * 0.08)
                    Spacer()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: w * 0.03))
            .shadow(color: .black.opacity(0.5), radius: 6, x: 3, y: 5)
        }
        .aspectRatio(2 / 3, contentMode: .fit)
    }

    @MainActor
    func pngData(width: CGFloat = 600) -> Data? {
        let r = ImageRenderer(content: self.frame(width: width, height: width * 1.5))
        r.scale = 2
        return r.uiImage?.pngData()
    }
}

/// Procedural portrait. For fictional characters it is explicitly imaginary — never a real person's face.
struct PortraitView: View {
    let seed: UInt64
    let hair: String
    let eyes: String
    var isFictional: Bool = true
    var photo: UIImage? = nil

    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Canvas { ctx, size in
                    var rng = SeededRandom(seed: seed)
                    let skinTones: [Color] = [Color(red: 0.98, green: 0.86, blue: 0.75), Color(red: 0.89, green: 0.72, blue: 0.58),
                                              Color(red: 0.76, green: 0.57, blue: 0.42), Color(red: 0.55, green: 0.38, blue: 0.27), Color(red: 0.38, green: 0.26, blue: 0.18)]
                    let skin = skinTones[Int(rng.next() % UInt64(skinTones.count))]
                    let hairC = Color.fromDescription(hair, fallback: Color(red: 0.3, green: 0.2, blue: 0.12))
                    let eyeC = Color.fromDescription(eyes, fallback: Color(red: 0.35, green: 0.25, blue: 0.15))
                    let w = size.width, h = size.height
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [Theme.midnight, Theme.burgundy.opacity(0.8)]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
                    // shoulders
                    ctx.fill(Path(ellipseIn: CGRect(x: w * 0.12, y: h * 0.72, width: w * 0.76, height: h * 0.6)), with: .color(Theme.emerald.opacity(0.9)))
                    // hair back
                    let long = rng.unit() > 0.5
                    ctx.fill(Path(roundedRect: CGRect(x: w * 0.26, y: h * 0.18, width: w * 0.48, height: h * (long ? 0.62 : 0.4)), cornerRadius: w * 0.22), with: .color(hairC))
                    // face
                    ctx.fill(Path(ellipseIn: CGRect(x: w * 0.32, y: h * 0.25, width: w * 0.36, height: h * 0.44)), with: .color(skin))
                    // fringe
                    var fringe = Path()
                    fringe.move(to: CGPoint(x: w * 0.3, y: h * 0.38))
                    fringe.addQuadCurve(to: CGPoint(x: w * 0.7, y: h * 0.36), control: CGPoint(x: w * (0.4 + 0.2 * rng.unit()), y: h * 0.16))
                    fringe.addLine(to: CGPoint(x: w * 0.7, y: h * 0.26))
                    fringe.addQuadCurve(to: CGPoint(x: w * 0.3, y: h * 0.28), control: CGPoint(x: w * 0.5, y: h * 0.12))
                    ctx.fill(fringe, with: .color(hairC))
                    // eyes
                    for ex in [0.43, 0.57] {
                        ctx.fill(Path(ellipseIn: CGRect(x: w * ex - w * 0.03, y: h * 0.44, width: w * 0.06, height: h * 0.035)), with: .color(.white))
                        ctx.fill(Path(ellipseIn: CGRect(x: w * ex - w * 0.015, y: h * 0.445, width: w * 0.03, height: h * 0.03)), with: .color(eyeC))
                    }
                    // smile
                    var m = Path()
                    m.move(to: CGPoint(x: w * 0.45, y: h * 0.57))
                    m.addQuadCurve(to: CGPoint(x: w * 0.55, y: h * 0.57), control: CGPoint(x: w * 0.5, y: h * (0.59 + 0.02 * rng.unit())))
                    ctx.stroke(m, with: .color(Theme.burgundy), lineWidth: 1.5)
                }
            }
            if isFictional && photo == nil {
                VStack { Spacer(); Text("Imaginary portrait").font(.system(size: 8, weight: .semibold)).padding(2).background(.black.opacity(0.4)).foregroundStyle(.white) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.gold.opacity(0.6), lineWidth: 1))
        .accessibilityLabel(isFictional ? "Imaginary portrait of a fictional character" : "Portrait")
    }
}

enum PhotoStore {
    static var directory: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func save(_ data: Data) -> String? {
        let name = UUID().uuidString + ".jpg"
        let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
        do { try jpeg.write(to: directory.appendingPathComponent(name), options: [.atomic, .completeFileProtection]); return name } catch { return nil }
    }
    static func image(_ name: String) -> UIImage? { UIImage(contentsOfFile: directory.appendingPathComponent(name).path) }
    static func delete(_ name: String) { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
}

/// Printable PDF (A5-like trim) with cover, title page, contents, page numbers and appendices.
enum PDFBookRenderer {
    static func render(_ b: BookDocument, cover: UIImage?) -> Data {
        let page = CGRect(x: 0, y: 0, width: 420, height: 595)
        let margin: CGFloat = 42
        let textRect = page.insetBy(dx: margin, dy: margin + 6)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let bodyFont = UIFont(name: "Georgia", size: 11) ?? .systemFont(ofSize: 11)
        let para = NSMutableParagraphStyle(); para.lineSpacing = 3; para.paragraphSpacing = 6; para.alignment = .justified
        let bodyAttrs: [NSAttributedString.Key: Any] = [.font: bodyFont, .paragraphStyle: para, .foregroundColor: UIColor.black]
        let center = NSMutableParagraphStyle(); center.alignment = .center
        let gold = UIColor(red: 0.6, green: 0.45, blue: 0.12, alpha: 1)
        var pageNo = 0

        return renderer.pdfData { ctx in
            func newPage(numbered: Bool = true) {
                ctx.beginPage()
                pageNo += 1
                if numbered {
                    let s = NSAttributedString(string: "\(pageNo)", attributes: [.font: UIFont(name: "Georgia", size: 9) ?? .systemFont(ofSize: 9), .paragraphStyle: center, .foregroundColor: UIColor.darkGray])
                    s.draw(in: CGRect(x: 0, y: page.height - 30, width: page.width, height: 14))
                }
            }
            func flow(_ text: NSAttributedString) {
                let storage = NSTextStorage(attributedString: text)
                let lm = NSLayoutManager()
                storage.addLayoutManager(lm)
                var done = false
                while !done {
                    let tc = NSTextContainer(size: textRect.size)
                    lm.addTextContainer(tc)
                    let range = lm.glyphRange(for: tc)
                    newPage()
                    lm.drawBackground(forGlyphRange: range, at: textRect.origin)
                    lm.drawGlyphs(forGlyphRange: range, at: textRect.origin)
                    done = NSMaxRange(range) >= lm.numberOfGlyphs || range.length == 0
                }
            }
            // Cover
            newPage(numbered: false)
            if let c = cover { c.draw(in: page) }
            // Title page
            newPage(numbered: false)
            NSAttributedString(string: b.title, attributes: [.font: UIFont(name: "Georgia-Bold", size: 26) ?? .boldSystemFont(ofSize: 26), .paragraphStyle: center, .foregroundColor: gold])
                .draw(in: CGRect(x: margin, y: 180, width: page.width - margin * 2, height: 90))
            NSAttributedString(string: b.subtitle + "\n\n" + b.author, attributes: [.font: UIFont(name: "Georgia-Italic", size: 12) ?? .italicSystemFont(ofSize: 12), .paragraphStyle: center])
                .draw(in: CGRect(x: margin, y: 280, width: page.width - margin * 2, height: 120))
            // Copyright
            newPage(numbered: false)
            NSAttributedString(string: b.copyright + "\n\nEdition: \(b.edition.rawValue)", attributes: [.font: UIFont(name: "Georgia", size: 9) ?? .systemFont(ofSize: 9)])
                .draw(in: CGRect(x: margin, y: page.height - 220, width: page.width - margin * 2, height: 180))
            // Contents
            let toc = NSMutableAttributedString(string: "Contents\n\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: 16) ?? .boldSystemFont(ofSize: 16), .foregroundColor: gold])
            for (i, c) in b.chapters.enumerated() { toc.append(NSAttributedString(string: "\(i + 1). \(c.heading)\n", attributes: bodyAttrs)) }
            flow(toc)
            // Chapters
            for c in b.chapters {
                let s = NSMutableAttributedString(string: c.heading + "\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: 17) ?? .boldSystemFont(ofSize: 17), .foregroundColor: gold, .paragraphStyle: center])
                s.append(NSAttributedString(string: c.meta.joined(separator: "\n") + "\n\n", attributes: [.font: UIFont(name: "Georgia-Italic", size: 8.5) ?? .italicSystemFont(ofSize: 8.5), .foregroundColor: UIColor.darkGray]))
                s.append(NSAttributedString(string: TextTools.paragraphs(c.body).joined(separator: "\n"), attributes: bodyAttrs))
                if !c.appendix.isEmpty {
                    s.append(NSAttributedString(string: "\n\nPrediction evidence appendix\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: 10) ?? .boldSystemFont(ofSize: 10)]))
                    s.append(NSAttributedString(string: c.appendix, attributes: [.font: UIFont(name: "Georgia", size: 8.5) ?? .systemFont(ofSize: 8.5)]))
                }
                flow(s)
            }
            let app = NSMutableAttributedString(string: "Characters\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: 15) ?? .boldSystemFont(ofSize: 15), .foregroundColor: gold])
            app.append(NSAttributedString(string: b.characterAppendix.joined(separator: "\n") + "\n\n", attributes: bodyAttrs))
            app.append(NSAttributedString(string: "Predictions\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: 15) ?? .boldSystemFont(ofSize: 15), .foregroundColor: gold]))
            app.append(NSAttributedString(string: b.predictionAppendix.joined(separator: "\n") + "\n\n", attributes: [.font: UIFont(name: "Georgia", size: 8.5) ?? .systemFont(ofSize: 8.5)]))
            if !b.horoscopeAppendix.isEmpty {
                app.append(NSAttributedString(string: "Natal chart\n", attributes: [.font: UIFont(name: "Georgia-Bold", size: 15) ?? .boldSystemFont(ofSize: 15), .foregroundColor: gold]))
                app.append(NSAttributedString(string: b.horoscopeAppendix.joined(separator: "\n") + "\n\n" + HoroscopeReading.disclaimer, attributes: bodyAttrs))
            }
            flow(app)
        }
    }
}
