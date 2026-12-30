import SwiftUI

struct IconArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.07)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 135, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.33), Color(white: 0.21)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 135, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 5))
                .frame(width: 676, height: 664)
                .offset(y: -28)
            Mascot(state: .asking, frozenAt: 0.4)
                .frame(width: 560, height: 455)
                .offset(y: 8)
            Circle()
                .fill(RadialGradient(colors: [.white, Color(red: 0.35, green: 1, blue: 0.45)], center: .center, startRadius: 0, endRadius: 28))
                .frame(width: 50, height: 50)
                .shadow(color: .green, radius: 30).shadow(color: .green.opacity(0.8), radius: 60)
                .offset(x: -245, y: -268)
        }
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

@main struct MakeIcon {
    @MainActor static func main() throws {
        let set = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: IconArt())
                renderer.scale = CGFloat(points * scale) / 1024
                let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
                try png.write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
