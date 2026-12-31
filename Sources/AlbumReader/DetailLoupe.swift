import SwiftUI

// Work in the same top-left normalized coordinates as BookArea, independent of Retina scaling.
enum DetailArea {
    static func crop(point: CGPoint, image: CGSize, window: CGSize, scale: CGFloat, zoom: CGFloat) -> CGRect {
        let width = min(image.width, max(1, (window.width * scale / zoom).rounded()))
        let height = min(image.height, max(1, (window.height * scale / zoom).rounded()))
        let x = min(image.width-width, max(0, (point.x * image.width - width/2).rounded()))
        let y = min(image.height-height, max(0, (point.y * image.height - height/2).rounded()))
        return CGRect(x:x,y:y,width:width,height:height)
    }
}

struct DetailLoupe: View {
    let image: CGImage
    @Binding var point: CGPoint
    let zoom: CGFloat
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let window = CGSize(width:min(312,size.width * 0.62),height:min(134,size.height * 0.31))
            let pixels = CGSize(width:image.width,height:image.height)
            let rect = DetailArea.crop(point:point,image:pixels,window:window,scale:scale,zoom:zoom)
            let mapped = rect.applying(CGAffineTransform(scaleX:size.width / pixels.width,y:size.height / pixels.height))
            ZStack(alignment:.topLeading) {
                Rectangle().fill(Color.clear)
                Path(mapped).stroke(Color.black.opacity(0.72),lineWidth:4)
                Path(mapped).stroke(Color.mint,lineWidth:2)
                if let detail = image.cropping(to:rect) {
                    Image(decorative:detail,scale:1).resizable().interpolation(.none)
                        .frame(width:window.width,height:window.height)
                        .overlay(alignment:.bottomTrailing) {
                            Text("原帧 \(Int(zoom))×")
                                .font(.caption.bold()).padding(5).foregroundStyle(Color.white)
                                .background(Color.ink.opacity(0.85))
                        }.clipShape(RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(.white,lineWidth:2))
                        .shadow(color:.black.opacity(0.4),radius:8,y:3)
                        .position(x:size.width/2,y:point.y < 0.5 ? size.height-window.height/2-14 : window.height/2+14)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { drag in
                point = CGPoint(x:min(1,max(0,drag.location.x/size.width)),y:min(1,max(0,drag.location.y/size.height)))
            })
            .accessibilityLabel("点击或拖动查看相机原帧上的小字")
        }
    }
}
