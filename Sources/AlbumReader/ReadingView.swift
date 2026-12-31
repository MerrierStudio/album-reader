import Combine
import SwiftUI

struct Fragment: Identifiable {
    let id: String
    let kind: Block.Kind
    let text: String
    let waiting: Bool
}

enum Pagination {
    static func measure(_ text: String, kind: Block.Kind, width: CGFloat, size: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize:kind == .title ? size*1.24 : size,weight:kind == .title ? .semibold : .regular)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 8
        let rect = (text as NSString).boundingRect(with:NSSize(width:max(10,width-12),height:CGFloat.greatestFiniteMagnitude),
            options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font,.paragraphStyle:para])
        return ceil(rect.height)+28
    }
    static func pages(_ page: PageRecord?, side: Int, width: CGFloat, height: CGFloat, size: CGFloat) -> [[Fragment]] {
        guard let page else { return [] }
        var output = [[Fragment]](), sheet = [Fragment]()
        var used: CGFloat = 0
        for block in page.blocks where block.side == side {
            let ready = page.translations[block.key]
            var remaining = ready ?? "…"
            var part = 0
            while !remaining.isEmpty {
                var piece = remaining
                if measure(piece,kind:block.kind,width:width,size:size) > height {
                    var l = 1, r = piece.count
                    while l < r {
                        let m = (l+r+1)/2
                        if measure(String(piece.prefix(m)),kind:block.kind,width:width,size:size) <= height { l = m }
                        else { r = m-1 }
                    }
                    piece = String(piece.prefix(l))
                    if let k = piece.lastIndex(where:{"。！？；\n".contains($0)}),piece.distance(from:piece.startIndex,to:k) > l/2 {
                        piece = String(piece[...k])
                    }
                }
                let cost = measure(piece,kind:block.kind,width:width,size:size)
                if used+cost > height && !sheet.isEmpty {
                    output.append(sheet); sheet = []; used = 0
                }
                sheet.append(Fragment(id:block.id+"-\(part)",kind:block.kind,text:piece,waiting:ready == nil))
                used += cost
                remaining.removeFirst(piece.count)
                part += 1
            }
        }
        if !sheet.isEmpty { output.append(sheet) }
        return output
    }
}

struct ReadingView: View {
    @ObservedObject var reader: Reader
    @State private var hovering = false
    @State private var visibleSince = Date()
    @State private var lastChange = Date()
    @State private var now = Date()
    @State private var confirmRetry = false
    private let clock = Timer.publish(every:0.5,on:.main,in:.common).autoconnect()
    var showToolbar: Bool {
        reader.mode == .demo || hovering || now.timeIntervalSince(visibleSince) < 3 || reader.error != nil
    }
    var body: some View {
        GeometryReader { geo in
            let split = reader.mode == .demo || reader.area.split
            let width = (geo.size.width - (split ? 153 : 104)) / (split ? 2 : 1)
            let height = max(100,geo.size.height-200)
            let left = Pagination.pages(reader.page,side:0,width:width,height:height,size:reader.fontSize)
            let right = Pagination.pages(reader.page,side:1,width:width,height:height,size:reader.fontSize)
            let total = max(1,left.count,right.count)
            let index = min(reader.page?.sheet ?? 0,total-1)
            VStack(spacing:0) {
                bar.frame(height:60).opacity(showToolbar ? 1:0).allowsHitTesting(showToolbar)
                    .onHover { hovering = $0 }
                if reader.page == nil || reader.page?.blocks.isEmpty == true {
                    Spacer()
                    if reader.busy { ProgressView().controlSize(.small) }
                    Text(reader.prompt).font(.title2).foregroundStyle(Color.muted).padding()
                    Spacer()
                } else {
                    HStack(alignment:.top,spacing:24) {
                        column(left,index,split ? "左页" : "本页")
                        if split { Divider(); column(right,index,"右页") }
                    }.padding(.horizontal,52).padding(.top,16)
                }
                HStack(spacing:16) {
                    if let issue = reader.error {
                        Text(issue.rawValue).foregroundStyle(Color(red:0.65,green:0.22,blue:0.10))
                        if issue != .unsafe && issue != .limit && reader.page != nil {
                            Button("重新检查并翻译本页") { confirmRetry = true }
                        }
                    } else if reader.page?.blocks.isEmpty == false {
                        if reader.busy { ProgressView().controlSize(.small) }
                        Text(reader.prompt)
                    }
                    Spacer()
                    if total > 1 {
                        Button { setIndex(index-1) } label:{ Image(systemName:"chevron.left") }.disabled(index==0)
                        Text("\(index+1) / \(total)").monospacedDigit()
                        Button { setIndex(index+1) } label:{ Image(systemName:"chevron.right") }.disabled(index>=total-1)
                        Button(reader.autoAdvance ? "暂停换屏" : "继续换屏") {
                            reader.autoAdvance.toggle(); lastChange = Date()
                        }
                    }
                }.font(.callout).foregroundStyle(Color.muted).frame(height:58).padding(.horizontal,45)
            }
            .frame(width:geo.size.width,height:geo.size.height)
            .onReceive(clock) { time in
                now = time
                let letters = [left,right].reduce(0) { n,cols in
                    n + (cols.indices.contains(index) ? cols[index].reduce(0) { $0 + $1.text.count } : 0)
                }
                if !reader.busy && reader.error == nil && reader.autoAdvance && index+1 < total &&
                    time.timeIntervalSince(lastChange) > max(16,Double(letters)/4.5) { setIndex(index+1) }
            }
            .onChange(of:reader.page?.keys) { _,_ in lastChange = Date() }
            .onChange(of:reader.busy) { _,_ in lastChange = Date() }
            .onChange(of:reader.fontSize) { _,_ in setIndex(0) }
            .onContinuousHover { phase in
                if case .active = phase { visibleSince = Date() }
            }
            .alert("重新提交本页未完成的文字？",isPresented:$confirmRetry) {
                Button("取消",role:.cancel) {}
                Button("重试") { reader.retry() }
            } message:{ Text("此前的请求可能已使用套餐额度。应用会重新核对余量后再发送。") }
        }
    }
    private func setIndex(_ index: Int) {
        reader.page?.sheet = index
        lastChange = Date()
    }
    var bar: some View {
        HStack(spacing:17) {
            if reader.mode == .demo {
                Label("离线示例",systemImage:"book.closed").foregroundStyle(Color.jade)
                Picker("样页",selection:Binding(get:{reader.demoIndex},set:{reader.demo($0)})) {
                    Text("图注").tag(0); Text("长文").tag(1); Text("纯画页").tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width:218)
            } else {
                Button { reader.adjust() } label: { Label("调整取景",systemImage:"viewfinder") }
                Text("已发 \(reader.count) 批").font(.caption).foregroundStyle(Color.muted).help(reader.diagnostics)
            }
            Spacer()
            Button { reader.fontSize = max(18,reader.fontSize-2) } label: { Image(systemName:"textformat.size.smaller") }
                .accessibilityLabel("减小字号")
            Text("\(Int(reader.fontSize))").monospacedDigit()
            Button { reader.fontSize = min(42,reader.fontSize+2) } label: { Image(systemName:"textformat.size.larger") }
                .accessibilityLabel("放大字号")
            Divider().frame(height:16)
            if reader.mode == .online {
                Button { reader.adjust() } label: { Label("停止联网",systemImage:"network.slash") }
            }
            Button(reader.mode == .demo ? "返回准备页" : "结束阅读") { reader.end() }
                .buttonStyle(ActionStyle(prominent:true))
        }.padding(.horizontal,32).buttonStyle(.plain)
    }
    func column(_ pages: [[Fragment]],_ index: Int,_ title: String) -> some View {
        VStack(alignment:.leading,spacing:16) {
            Text(title).font(.system(size:13,weight:.semibold)).foregroundStyle(Color.jade)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    if !pages.isEmpty {
                        ForEach(pages[min(index,pages.count-1)]) { part in
                            Text(verbatim:part.text)
                                .font(.system(size:reader.fontSize * (part.kind == .title ? 1.24 : 1),
                                              weight:part.kind == .title ? .semibold : .regular))
                                .foregroundStyle(part.waiting ? Color.muted : Color.ink)
                                .lineSpacing(8).fixedSize(horizontal:false,vertical:true)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.topLeading)
            }.id(index)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
