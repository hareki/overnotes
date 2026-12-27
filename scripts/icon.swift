// Draws Resources/AppIcon.icns, since the asset catalog compiler ships only with Xcode.
// Usage: swift scripts/icon.swift
import AppKit
import SwiftUI

/// The icon on Apple's 1024 pt grid, with the origin at the top left.
struct Icon: View {
    private let ink = Color(red: 0.20, green: 0.17, blue: 0.13)

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [.white, Color(red: 0.96, green: 0.94, blue: 0.90)], startPoint: .top, endPoint: .bottom)
            LinearGradient(
                colors: [Color(red: 1.00, green: 0.84, blue: 0.30), Color(red: 0.98, green: 0.71, blue: 0.04)],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: 212)
            .shadow(color: ink.opacity(0.25), radius: 10, y: 6)
            Hash()
                .stroke(ink, style: StrokeStyle(lineWidth: 70, lineCap: .round))
                .frame(width: 340, height: 340)
                .padding(.top, 212 + (612 - 340) / 2)
        }
        .frame(width: 824, height: 824)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.35), lineWidth: 4) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 14, y: 10)
        .padding(100)
    }

    /// Measured from the icons of macOS 27, which puts any other shape on a plate.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 214, style: .continuous) }
}

/// A `#` whose uprights lean a little, like a handwritten one.
struct Hash: Shape {
    func path(in rect: CGRect) -> Path {
        let lean = rect.width * 0.07
        return Path { path in
            for x in [0.30, 0.70] {
                path.move(to: CGPoint(x: rect.minX + rect.width * x + lean, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * x - lean, y: rect.maxY))
            }
            for y in [0.31, 0.69] {
                path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * y))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * y))
            }
        }
    }
}

@MainActor
func writeIcon(pixels: Int, to url: URL) throws {
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = CGFloat(pixels) / 1024
    try NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!.write(to: url)
}

let icns = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Resources/AppIcon.icns")
let iconset = URL.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

try MainActor.assumeIsolated {
    for points in [16, 32, 128, 256, 512] {
        try writeIcon(pixels: points * 2, to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
        // At 16 and 32 pixels macOS does not recognize the shape as an app icon and
        // puts it on a plate. Without these two it scales down the ones above.
        guard points > 32 else { continue }
        try writeIcon(pixels: points, to: iconset.appending(path: "icon_\(points)x\(points).png"))
    }
}
try Process.run(
    URL(filePath: "/usr/bin/iconutil"),
    arguments: ["--convert", "icns", "--output", icns.standardized.path(), iconset.path()]
).waitUntilExit()
