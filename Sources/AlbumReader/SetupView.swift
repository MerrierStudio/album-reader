import SwiftUI

struct Root: View {
    @ObservedObject var reader: Reader
    var body: some View {
        Group {
            if reader.reading { ReadingView(reader:reader) }
            else { SetupView(reader:reader) }
        }
        .foregroundStyle(Color.ink)
        .tint(Color.jade)
        .background(Color.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .frame(minWidth:920,minHeight:610)
        .onExitCommand {
            if reader.mode != .setup { reader.end() }
        }
    }
}

struct SetupView: View {
    @ObservedObject var reader: Reader
    @State private var online = false
    @State private var consent = false
    @State private var zoom: CGFloat = 0
    @State private var aim = CGPoint(x:0.5,y:0.4)
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            HStack(spacing:11) {
                Image(systemName:"book.pages").font(.system(size:24,weight:.medium)).foregroundStyle(Color.jade)
                Text("图册译读").font(.system(size:23,weight:.semibold,design:.serif))
                Spacer()
                Circle().fill(reader.frame == nil ? Color.muted.opacity(0.5) : Color.jade).frame(width:7,height:7)
                Text(reader.frame == nil ? "相机未开启" : "仅在本机取景").font(.callout).foregroundStyle(Color.muted)
            }
            HStack(alignment:.top,spacing:26) {
                VStack(alignment:.leading,spacing:13) {
                    ZStack {
                        Color.ink
                        if let frame = reader.frame {
                            live(frame)
                        } else {
                            invitation
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                        .clipShape(RoundedRectangle(cornerRadius:18))
                    HStack {
                        if reader.frame != nil {
                            Button {
                                if zoom == 0 {
                                    aim = CGPoint(x:reader.area.frame.midX,y:reader.area.frame.midY)
                                    zoom = 2
                                } else { zoom = 0 }
                            } label: { Label(zoom > 0 ? "退出放大" : "检查小字",systemImage:zoom > 0 ? "minus.magnifyingglass" : "plus.magnifyingglass") }
                                .foregroundStyle(Color.jade)
                            if zoom > 0 {
                                Picker("原帧倍率",selection:$zoom) {
                                    Text("1×").tag(CGFloat(1))
                                    Text("2×").tag(CGFloat(2))
                                    Text("4×").tag(CGFloat(4))
                                }.pickerStyle(.segmented).labelsHidden().frame(width:122)
                            } else if reader.mode == .setup {
                                Divider().frame(height:14)
                                Button { reader.rotate() } label: { Label("旋转 180°",systemImage:"rotate.right") }
                                Button("重置范围") { reader.area.frame = BookArea().frame }
                            }
                            Spacer()
                            if let image = reader.frame { Text("\(image.width) × \(image.height)").monospacedDigit() }
                            Button("关闭相机") { reader.end() }
                        } else {
                            Image(systemName:"lock.fill")
                            Text("画面不上传，不保存阅读历史")
                        }
                    }.font(.callout).buttonStyle(.plain).foregroundStyle(Color.muted)
                        .frame(height:22)
                }
                if reader.mode == .preview { localPanel } else { settings }
            }
        }.padding(.horizontal,30).padding(.bottom,24).padding(.top,21)
        .onChange(of:reader.frame == nil) { _, closed in if closed { zoom = 0 } }
        .alert("允许本次使用 Codex 翻译？",isPresented:$consent) {
            Button("取消",role:.cancel) {}
            Button("本次允许文字翻译") { reader.begin(online:true) }
        } message:{
            Text("翻页后，识别框内的新文字、语言、类型和临时编号将发给 OpenAI。照片和视频留在 Mac。请求使用 ChatGPT 套餐额度，可能影响你使用 Codex。实际用量和服务端留存依账号设置而定。本次最多 30 批，已用额度达 95% 或无法确认费用时暂停。请确认你有权发送，且未启用额外付费。可随时停止联网。")
        }
    }

    var invitation: some View {
        ZStack {
            RadialGradient(colors:[Color(red:0.19,green:0.40,blue:0.36),Color(red:0.07,green:0.22,blue:0.21)],
                           center:.topLeading,startRadius:0,endRadius:710)
            VStack(spacing:15) {
                AlbumArt().frame(maxWidth:280,maxHeight:180).padding(.bottom,9)
                Text("把图册摊在电脑前").font(.system(size:25,weight:.medium,design:.serif)).foregroundStyle(.white)
                Text(reader.detail.isEmpty ? "让书脊居中，两侧图注都进入画面。" : reader.detail)
                    .font(.system(size:14)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.84))
                if reader.cameraStarting {
                    ProgressView().controlSize(.small).tint(.white).frame(height:46)
                } else {
                    Button { reader.open() } label: { Label("打开相机",systemImage:"camera") }
                        .buttonStyle(ActionStyle()).disabled(reader.selected == nil).padding(.top,8)
                }
            }.padding(22)
        }
    }

    func live(_ image: CGImage) -> some View {
        Image(decorative:image,scale:1).resizable().interpolation(.high).aspectRatio(contentMode:.fit)
            .overlay {
                if zoom > 0 {
                    DetailLoupe(image:image,point:$aim,zoom:zoom)
                } else if reader.mode == .setup {
                    CropOverlay(region:$reader.area.frame,split:reader.area.split)
                } else {
                    GeometryReader { geo in
                        let r = reader.area.frame.applying(CGAffineTransform(scaleX:geo.size.width,y:geo.size.height))
                        Path(r).stroke(Color.white,lineWidth:1)
                        ForEach(reader.page?.blocks ?? []) { block in
                            let box = block.box.applying(CGAffineTransform(scaleX:r.width,y:r.height))
                            Path(box.offsetBy(dx:r.minX,dy:r.minY))
                                .stroke(block.lang == "blur" ? .orange : Color.mint,lineWidth:2)
                        }
                    }
                }
            }
    }

    func heading(_ str: String) -> some View {
        Text(str).font(.system(size:13,weight:.semibold)).foregroundStyle(Color.muted)
    }
    var settings: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                heading("取景相机")
                Spacer()
                Button { reader.refresh() } label: { Image(systemName:"arrow.clockwise") }
                    .buttonStyle(.plain).help("重新检测相机").accessibilityLabel("重新检测相机")
            }
            Picker("相机",selection:Binding(get:{reader.deviceID},set:{ value in reader.end(); reader.deviceID=value })) {
                Text("请选择相机").tag("")
                ForEach(reader.choices) { c in Text(c.label).tag(c.id) }
            }.labelsHidden().controlSize(.large).frame(maxWidth:.infinity)
            HStack {
                heading("原文语言")
                Spacer()
                Picker("原文语言",selection:$reader.area.language) {
                    ForEach(SourceLanguage.allCases) { l in Text(l.rawValue).tag(l) }
                }.labelsHidden().frame(width:139)
            }
            Picker("版面",selection:$reader.area.split) {
                Text("单页").tag(false); Text("左右跨页").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if reader.frame != nil {
                Text(zoom > 0 ? "点击正文或拖动绿框，检查笔画。放大不改变识别范围。" : "白框只裁剪。小字模糊时，先放平单页，把正文移到画面中央。")
                    .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            Divider().padding(.vertical,3)
            heading("阅读方式")
            option(false,"本机预览","检查识别范围与原文，不联网。","viewfinder")
            option(true,"Codex 翻译","只发文字和分块信息。使用现有套餐，每次阅读最多发送 30 批。","character.bubble")
            Spacer(minLength:4)
            Button {
                if online { consent = true } else { reader.begin(online:false) }
            } label:{
                HStack { Text(online ? "开始阅读" : "检查文字识别"); Spacer(); Image(systemName:"arrow.right") }
            }.buttonStyle(ActionStyle(prominent:true)).disabled(reader.frame == nil)
            Button { reader.demo() } label: {
                Label("先看离线示例",systemImage:"book.closed").frame(maxWidth:.infinity)
            }.buttonStyle(.plain).foregroundStyle(Color.jade).font(.system(size:13,weight:.medium)).padding(.top,3)
        }.frame(width:278)
    }

    func option(_ value: Bool,_ name: String,_ detail: String,_ icon: String) -> some View {
        Button { online = value } label:{
            HStack(alignment:.top,spacing:10) {
                Image(systemName:icon).foregroundStyle(Color.jade).font(.system(size:16)).frame(width:22,height:22)
                VStack(alignment:.leading,spacing:5) {
                    Text(name).font(.system(size:15,weight:.semibold))
                    Text(detail).font(.system(size:12.5)).foregroundStyle(Color.muted).lineSpacing(2)
                        .fixedSize(horizontal:false,vertical:true)
                }.frame(maxWidth:.infinity,alignment:.leading)
                Image(systemName:online == value ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(online == value ? Color.jade : Color.muted.opacity(0.4)).font(.system(size:16))
            }.padding(13).background(online == value ? Color.lightJade : Color.white.opacity(0.72),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(online == value ? Color.jade.opacity(0.7) : Color.rule))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    var localPanel: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("本机识别").font(.title2.bold())
            if let quality = reader.quality, quality.referenceCount > 0 {
                VStack(alignment:.leading,spacing:6) {
                    Label(quality.message,systemImage:quality.tooWeak ? "exclamationmark.triangle" : "text.viewfinder")
                        .font(.headline)
                    if quality.tooWeak {
                        Text("可读文字太少。压平书页，调整屏幕角度或侧面补光，直到小字笔画分开。").fixedSize(horizontal:false,vertical:true)
                    } else {
                        Text("请对照纸书核实人名和数字。").font(.callout)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                    .background(quality.tooWeak ? Color.orange.opacity(0.13) : Color.lightJade,in:RoundedRectangle(cornerRadius:9))
            }
            if !reader.prompt.isEmpty {
                Text(reader.prompt).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:14) {
                    ForEach(reader.page?.blocks ?? []) { block in
                        VStack(alignment:.leading,spacing:4) {
                            Text((reader.area.split ? (block.side == 0 ? "左页" : "右页") : "单页")+" · "+block.lang)
                                .font(.caption).foregroundStyle(Color.jade)
                            Text(verbatim:block.text).font(.system(size:16)).fixedSize(horizontal:false,vertical:true)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
            Text(zoom > 0 ? "点击文字或拖动绿框检查原帧，不影响识别范围。" : "仅限本机。点击「检查小字」可查看放大的原帧。").foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            Button { reader.adjust() } label: { Text("返回准备页").frame(maxWidth:.infinity) }.buttonStyle(ActionStyle(prominent:true))
            Button("结束并关闭相机") { reader.end() }.buttonStyle(.plain).frame(maxWidth:.infinity)
        }.frame(width:278)
    }
}
