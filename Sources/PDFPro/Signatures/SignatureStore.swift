import AppKit
import SwiftUI

/// A signature stored as vector strokes, normalized to a unit-height box so it can be
/// placed at any size and saved as a real (vector) ink annotation in the PDF.
struct Signature: Codable, Identifiable, Equatable {
    struct Point: Codable, Equatable { var x: CGFloat; var y: CGFloat }

    var id = UUID()
    var name: String
    /// Points are in 0...aspect (x) and 0...1 (y), y-up (PDF space).
    var strokes: [[Point]]
    var aspect: CGFloat
    var colorHex: String = "#1B2A6B"

    var nsColor: NSColor { NSColor(hex: colorHex) ?? .black }

    /// Builds a signature from strokes captured in a view with a top-left origin.
    static func from(strokes raw: [[CGPoint]], name: String, color: NSColor) -> Signature? {
        let all = raw.flatMap { $0 }
        guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(),
              let minY = all.map(\.y).min(), let maxY = all.map(\.y).max() else { return nil }
        let height = max(maxY - minY, 1)
        let width = max(maxX - minX, 1)
        let strokes = raw.map { stroke in
            stroke.map { Point(x: ($0.x - minX) / height, y: 1 - ($0.y - minY) / height) }
        }
        return Signature(name: name, strokes: strokes, aspect: width / height, colorHex: color.hexString)
    }

    /// Paths in a box of the given height with origin (0,0).
    func paths(height: CGFloat, lineWidth: CGFloat) -> [NSBezierPath] {
        strokes.compactMap { stroke in
            guard let first = stroke.first else { return nil }
            let path = NSBezierPath()
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: CGPoint(x: first.x * height, y: first.y * height))
            if stroke.count == 1 {
                path.line(to: CGPoint(x: first.x * height + 0.5, y: first.y * height))
            }
            for p in stroke.dropFirst() {
                path.line(to: CGPoint(x: p.x * height, y: p.y * height))
            }
            return path
        }
    }
}

@MainActor
final class SignatureStore: ObservableObject {
    static let shared = SignatureStore()
    @Published private(set) var signatures: [Signature] = []

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppConfig.appName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("signatures.json")
    }

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([Signature].self, from: data) {
            signatures = list
        }
    }

    func add(_ signature: Signature) {
        signatures.append(signature)
        persist()
    }

    func remove(_ signature: Signature) {
        signatures.removeAll { $0.id == signature.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(signatures) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
            green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255,
            alpha: 1
        )
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
