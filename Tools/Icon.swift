import SwiftUI
import AppKit

@main struct Icon {
    @MainActor static func main() throws {
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        for points in [16,32,128,256,512] {
            for scale in [1,2] {
                let size = CGFloat(points * scale)
                let drawing = ZStack {
                    RoundedRectangle(cornerRadius:186,style:.continuous)
                        .fill(LinearGradient(colors:[.jade,.ink],startPoint:.topLeading,endPoint:.bottomTrailing))
                        .frame(width:850,height:850)
                    AlbumArt().frame(width:724,height:486)
                }.frame(width:1024,height:1024)
                let renderer = ImageRenderer(content:drawing)
                renderer.scale = size / 1024
                guard let image = renderer.cgImage,
                      let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else { exit(1) }
                let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
                try data.write(to:out.appendingPathComponent(name))
            }
        }
    }
}
