import AppKit
import PDFKit

func makeDoc(pages: Int) -> PDFDocument {
    let data = NSMutableData()
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    let ctx = CGContext(consumer: consumer, mediaBox: nil, nil)!
    for i in 0..<pages {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        ctx.beginPage(mediaBox: &box)
        PDFRenderer.drawText("Hello page \(i+1) secret ACCOUNT-1234", font: .systemFont(ofSize: 24), color: .black, at: CGPoint(x: 72, y: 700), in: ctx)
        ctx.endPage()
    }
    ctx.closePDF()
    return PDFDocument(data: data as Data)!
}
func check(_ c: Bool, _ m: String) { print(c ? "PASS" : "FAIL", m); if !c { exit(1) } }

let doc = makeDoc(pages: 5)
check(doc.pageCount == 5 && (doc.page(at: 0)?.string ?? "").contains("Hello page 1"), "generate")

// ranges / split / move
check(PageOperations.parseRanges("1-2, 4, 5-", pageCount: 5) == [0...1, 3...3, 4...4], "parseRanges")
check(PageOperations.parseRanges("0-2", pageCount: 5) == nil, "parseRanges invalid")
let parts = PageOperations.split(doc, mode: .everyNPages(2))
check(parts.map(\.pageCount) == [2,2,1], "split every 2")
let m = makeDoc(pages: 4)
PageOperations.move(m, from: IndexSet([0]), to: 3)
check(m.page(at: 2)?.string?.contains("page 1") == true && m.page(at: 0)?.string?.contains("page 2") == true, "move page")
PageOperations.insertBlank(m, at: 1); check(m.pageCount == 5, "insert blank")
PageOperations.delete(m, indices: [1]); check(m.pageCount == 4, "delete")

// rotation + page numbers keep orientation
let r = makeDoc(pages: 2)
r.page(at: 1)!.rotation = 90
let numbered = PDFDocument(data: try StampService.pageNumbers(r, settings: PageNumberSettings()))!
let b = numbered.page(at: 1)!.bounds(for: .cropBox)
check(b.width == 792 && b.height == 612, "rotated page becomes landscape: \(b)")
check(numbered.page(at: 0)!.string!.contains("Hello page 1") && numbered.page(at: 1)!.string!.contains("2"), "page number text + original text kept")

// watermark keeps vector text
let wm = PDFDocument(data: try StampService.watermark(makeDoc(pages: 2), settings: WatermarkSettings()))!
check(wm.page(at: 0)!.string!.contains("CONFIDENTIAL") && wm.page(at: 0)!.string!.contains("Hello"), "watermark")

// redaction destroys text
let red = makeDoc(pages: 2)
let ann = PDFAnnotation(bounds: CGRect(x: 60, y: 690, width: 500, height: 40), forType: .square, withProperties: nil)
ann.setValue("1", forAnnotationKey: RedactionService.markerKey)
red.page(at: 0)!.addAnnotation(ann)
check(RedactionService.apply(to: red) == 1, "redaction applied count")
check((red.page(at: 0)!.string ?? "").isEmpty && red.page(at: 1)!.string!.contains("Hello"), "redacted text removed, other page intact")

// encryption
let enc = makeDoc(pages: 1)
let url = URL(fileURLWithPath: NSTemporaryDirectory() + "enc-test.pdf")
let prot = ProtectionSettings(userPassword: "pw123", ownerPassword: "owner", allowPrinting: true, allowCopying: false)
check(enc.write(to: url, withOptions: prot.writeOptions), "write encrypted")
let reopened = PDFDocument(url: url)!
check(reopened.isLocked && !reopened.unlock(withPassword: "nope") && reopened.unlock(withPassword: "pw123"), "password required & works")

// merge
let u1 = URL(fileURLWithPath: NSTemporaryDirectory() + "m1.pdf"), u2 = URL(fileURLWithPath: NSTemporaryDirectory() + "m2.pdf")
makeDoc(pages: 2).write(to: u1); makeDoc(pages: 3).write(to: u2)
check(try PageOperations.merge([u1, u2]).pageCount == 5, "merge")

// flatten + compress + OCR (async)
let sem = DispatchSemaphore(value: 0)
Task {
    do {
        let a = makeDoc(pages: 1)
        let ink = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 50, height: 50), forType: .square, withProperties: nil)
        a.page(at: 0)!.addAnnotation(ink)
        let flat = PDFDocument(data: try await DocumentJobs.flatten(a.dataRepresentation()!))!
        check(flat.page(at: 0)!.annotations.isEmpty, "flatten removes annotation objects")
        let c = try await DocumentJobs.compress(makeDoc(pages: 3).dataRepresentation()!, level: .balanced)
        check(PDFDocument(data: c.data)?.pageCount == 3, "compress balanced (\(c.originalSize) -> \(c.newSize))")
        // OCR: build an image-only page then make searchable
        let img = PDFRenderer.image(of: makeDoc(pages: 1).page(at: 0)!, dpi: 150)
        let scanned = PDFDocument(); scanned.insert(PDFPage(image: img)!, at: 0)
        check((scanned.page(at: 0)!.string ?? "").isEmpty, "scan has no text")
        let txt = try OCRService.recognizeText(in: img)
        check(txt.contains("Hello page 1"), "Vision OCR: \(txt.prefix(40))")
        let searchable = PDFDocument(data: try await DocumentJobs.makeSearchable(scanned.dataRepresentation()!))!
        let layer = searchable.page(at: 0)!.string ?? ""
        check(layer.contains("Hello page 1"), "OCR text layer searchable: \(layer.prefix(40))")
        check(!searchable.findString("ACCOUNT", withOptions: .caseInsensitive).isEmpty, "findString hits OCR layer")
        // invisible: rendering must look the same as the scan
        let before = PDFRenderer.image(of: scanned.page(at: 0)!, dpi: 50).tiffRepresentation!
        let after = PDFRenderer.image(of: searchable.page(at: 0)!, dpi: 50).tiffRepresentation!
        let ra = NSBitmapImageRep(data: before)!, z = NSBitmapImageRep(data: after)!
        var diff = 0
        for x in stride(from: 0, to: ra.pixelsWide, by: 3) { for y in stride(from: 0, to: ra.pixelsHigh, by: 3) {
            if abs((ra.colorAt(x: x, y: y)?.brightnessComponent ?? 0) - (z.colorAt(x: x, y: y)?.brightnessComponent ?? 0)) > 0.25 { diff += 1 } } }
        check(diff < 20, "OCR layer is invisible (diff px \(diff))")
        let strong = try await DocumentJobs.compress(makeDoc(pages: 2).dataRepresentation()!, level: .strong)
        check(PDFDocument(data: strong.data)!.page(at: 1)!.string!.contains("page 2"), "strong compression keeps searchable text")
    } catch { print("FAIL", error); exit(1) }
    sem.signal()
}
sem.wait()
print("ALL DONE")
