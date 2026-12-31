import SwiftUI

extension Color {
    static let paper = Color(red:0.977,green:0.971,blue:0.948)
    static let ink = Color(red:0.098,green:0.185,blue:0.183)
    static let jade = Color(red:0.037,green:0.354,blue:0.31)
    static let muted = Color(red:0.33,green:0.395,blue:0.38)
    static let lightJade = Color(red:0.879,green:0.929,blue:0.891)
    static let rule = Color.ink.opacity(0.12)
}

struct ActionStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:14,weight:.semibold))
            .padding(.horizontal,18).frame(height:40)
            .foregroundStyle(prominent ? Color.white : Color.jade)
            .background(prominent ? Color.jade : Color.white.opacity(0.84), in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.jade.opacity(0.22),lineWidth:1))
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.4)
    }
}

// The same open album is used in the setup view and the application icon.
struct AlbumArt: View {
    var body: some View {
        Canvas { c,size in
            let s = min(size.width/360,size.height/236)
            c.translateBy(x:(size.width-360*s)/2,y:(size.height-236*s)/2)
            c.scaleBy(x:s,y:s)
            func curve(_ start: CGPoint,_ a: CGPoint,_ b: CGPoint,_ end: CGPoint,_ p: inout Path) {
                p.move(to:start); p.addCurve(to:end,control1:a,control2:b)
            }
            let leaf = Color(red:0.16,green:0.41,blue:0.37)
            let bone = Color(red:1,green:0.976,blue:0.879)
            var pages = Path()
            curve(.init(x:24,y:33),.init(x:78,y:21),.init(x:138,y:17),.init(x:180,y:43),&pages)
            pages.addCurve(to:CGPoint(x:336,y:33),control1:.init(x:222,y:17),control2:.init(x:282,y:21))
            pages.addLine(to:.init(x:345,y:202))
            pages.addCurve(to:.init(x:180,y:217),control1:.init(x:282,y:190),control2:.init(x:242,y:193))
            pages.addCurve(to:.init(x:15,y:202),control1:.init(x:118,y:193),control2:.init(x:78,y:190))
            pages.closeSubpath()
            c.drawLayer { layer in
                layer.addFilter(.shadow(color:.black.opacity(0.24),radius:10,y:12))
                layer.translateBy(x:-5,y:6)
                layer.scaleBy(x:1.028,y:1.015)
                layer.fill(pages,with:.color(Color(red:0.79,green:0.57,blue:0.31)))
            }
            c.fill(pages,with:.linearGradient(Gradient(stops:[
                .init(color:bone,location:0),.init(color:.white,location:0.35),
                .init(color:Color(red:0.81,green:0.79,blue:0.69),location:0.5),
                .init(color:bone,location:0.56),.init(color:.white,location:1)
            ]),startPoint:.init(x:16,y:20),endPoint:.init(x:344,y:20)))
            c.fill(Path(CGRect(x:41,y:53,width:115,height:115)),with:.color(Color(red:0.86,green:0.90,blue:0.81)))
            c.fill(Path(ellipseIn:CGRect(x:108,y:65,width:29,height:29)),with:.color(Color(red:0.86,green:0.38,blue:0.22)))
            for (i,color) in [leaf.opacity(0.4),leaf,Color.ink].enumerated() {
                var ridge = Path()
                let h = CGFloat(99+23*i)
                curve(.init(x:41,y:h),.init(x:84,y:h-34),.init(x:107,y:h+51),.init(x:156,y:h-6),&ridge)
                ridge.addLine(to:.init(x:156,y:168));ridge.addLine(to:.init(x:41,y:168));ridge.closeSubpath()
                c.fill(ridge,with:.color(color))
            }
            for (i,w) in [66,98,84,106,58,103,92,70].enumerated() {
                c.fill(Path(roundedRect:CGRect(x:206,y:61+i*14+(i>0 ? 9 : 0)+(i>4 ? 9 : 0),width:w,height:i==0 ? 7:3),cornerRadius:1.5),
                       with:.color(i==0 ? Color.ink : Color.muted.opacity(0.60)))
            }
            var ribbon = Path()
            ribbon.move(to:.init(x:266,y:24));ribbon.addLine(to:.init(x:284,y:25))
            ribbon.addLine(to:.init(x:284,y:53));ribbon.addLine(to:.init(x:275,y:47))
            ribbon.addLine(to:.init(x:266,y:53));ribbon.closeSubpath()
            c.fill(ribbon,with:.color(Color(red:0.79,green:0.31,blue:0.18)))
        }
        .aspectRatio(360/236,contentMode:.fit)
        .accessibilityHidden(true)
    }
}

struct CropOverlay: View {
    @Binding var region: CGRect
    let split: Bool
    @State private var start: CGRect?
    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let box = region.applying(CGAffineTransform(scaleX:size.width,y:size.height))
            ZStack(alignment:.topLeading) {
                Path { p in p.addRect(CGRect(origin:.zero,size:size));p.addRect(box) }
                    .fill(Color.black.opacity(0.48),style:FillStyle(eoFill:true))
                if split {
                    Path { p in p.move(to:.init(x:box.midX,y:box.minY));p.addLine(to:.init(x:box.midX,y:box.maxY)) }
                        .stroke(.white.opacity(0.76),style:StrokeStyle(lineWidth:1,dash:[5,5]))
                }
                Rectangle().stroke(.white,lineWidth:1.5).frame(width:box.width,height:box.height)
                    .contentShape(Rectangle()).position(x:box.midX,y:box.midY)
                    .gesture(DragGesture(coordinateSpace:.named("frame")).onChanged { value in
                        let saved = start ?? region; start = saved
                        region.origin.x = min(1-saved.width,max(0,saved.minX+value.translation.width/size.width))
                        region.origin.y = min(1-saved.height,max(0,saved.minY+value.translation.height/size.height))
                    }.onEnded { _ in start=nil })
                ForEach(0..<4,id:\.self) { i in
                    let left = i % 2 == 0, top = i < 2
                    Circle().fill(.white).frame(width:13,height:13).shadow(radius:2)
                        .frame(width:32,height:32).contentShape(Rectangle())
                        .position(x:left ? box.minX : box.maxX,y:top ? box.minY : box.maxY)
                        .gesture(DragGesture(coordinateSpace:.named("frame")).onChanged { value in
                            let saved = start ?? region; start = saved
                            let x = value.translation.width / size.width
                            let y = value.translation.height / size.height
                            let x0 = left ? min(saved.maxX-0.18,max(0,saved.minX+x)) : saved.minX
                            let y0 = top ? min(saved.maxY-0.18,max(0,saved.minY+y)) : saved.minY
                            let x1 = left ? saved.maxX : min(1,max(saved.minX+0.18,saved.maxX+x))
                            let y1 = top ? saved.maxY : min(1,max(saved.minY+0.18,saved.maxY+y))
                            region = CGRect(x:x0,y:y0,width:x1-x0,height:y1-y0)
                        }.onEnded { _ in start=nil })
                }
            }.coordinateSpace(name:"frame")
        }
    }
}
