import SwiftUI
import MapKit
typealias ViewState<T> = SwiftUI.State<T>

@main struct Pinway:App {
    var body: some Scene {
        Window("Pinway 1.3.2",id:"main") {
            Panel().frame(minWidth:890,minHeight:750)
        }.defaultSize(width:1090,height:790)
        .commands {
            CommandGroup(replacing:.newItem){}
        }
    }
}
let ocean=Color(red:0.04,green:0.40,blue:0.72)
struct Panel:View {
    @StateObject var probe=MacProbe()
    @AppStorage("macRestorePending") var macPending=false
    @ViewState var routing=false
    @ViewState var draft=Draft()
    @ViewState var trip=Track(nodes:[])
    @ViewState var speed=5.0
    @ViewState var factor=10.0
    @ViewState var tick=Date()
    @ViewState var playing=false
    @ViewState var showDot=false
    @ViewState var meters=0.0
    @ViewState var camera=Viewport(center:.init(latitude:36.39,longitude:139.065),meters:12000)
    @ViewState private var query=""
    @ViewState var selected:Place?
    @ViewState private var hits=[Place]()
    @ViewState private var hint=""
    @ViewState private var searching=false
    @ViewState private var phones=[Phone]()
    @ViewState private var device=""
    @ViewState private var custom=""
    @ViewState private var manual=false
    @ViewState var working=false
    @ViewState private var notice=""
    @ViewState private var failure=false
    @ViewState private var confirm=false
    @ViewState private var help=false
    @ViewState private var rename=""
    @ViewState private var saving=false
    @AppStorage("savedPlaces") private var stored=Data()
    @AppStorage("lastAppliedDevice") private var last=""
    var favorites:[Place] {
        get {(try? JSONDecoder().decode([Place].self,from:stored)) ?? []}
        nonmutating set { stored=(try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    var target:String { manual ? custom.trimmingCharacters(in:.whitespacesAndNewlines) : device }
    var targetLabel:String {phones.first{$0.id==target}?.label ?? target}
    func choose(_ p:Place,zoom:Bool=true) {
        guard p.valid else {return}
        hits=[];hint="";query=""
        if routing {addNode(MP(p.point));if draft.lines.count>0 {fit();return}} else {selected=p}
        if zoom {withAnimation {camera = Viewport(center:p.point,meters:2200)}}
    }
    func search() async {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else {return}
        hits=[];hint=""
        if let p=Place.parse(q){choose(p);return}
        if q.allSatisfy({$0.isNumber || " +-.,，".contains($0)}) && q.contains(where:{",，".contains($0)}) {hint="请输入有效的纬度、经度。";return}
        searching=true;defer {searching=false}
        let request=MKLocalSearch.Request();request.naturalLanguageQuery=q
        do {
            let reply=try await MKLocalSearch(request:request).start()
            guard query.trimmingCharacters(in:.whitespacesAndNewlines)==q else {return}
            hits=reply.mapItems.prefix(6).map{ item in
                let c=item.location.coordinate
                return Place(name:item.name ?? q,lat:c.latitude,lon:c.longitude)
            }
            if hits.isEmpty {hint="未找到地点，请换个关键词。"}
        } catch {hint="搜索失败，请检查网络或直接输入经纬度。"}
    }
    func refresh() async {
        guard !working else{return}
        working=true;failure=false;notice="正在读取 Xcode 设备列表…"
        defer{working=false}
        do {
            phones=try Bridge.parse(await Bridge.execute(["list","devices"]))
            if !phones.contains(where:{$0.id==device}) {
                device=phones.first(where:{$0.id==last})?.id ?? (phones.count==1 ? phones[0].id : "")
            }
            notice=phones.isEmpty ? "未发现 iPhone 或 iPad。请用数据线连接，解锁并信任这台 Mac。":""
        } catch {notice=error.localizedDescription;failure=true}
    }
    func send(_ point:Place?,macOnly:Bool=false) async {
        guard !working else{return}
        let id=target
        let changePhone = !macOnly && (point != nil || (!id.isEmpty && (last.isEmpty || last==id)))
        if let point, (!macOnly && id.isEmpty) || !point.valid {return}
        working=true;failure=false
        defer {working=false}
        var phoneOK=false
        if changePhone {
            notice=point == nil ? "正在恢复手机…":"正在修改手机定位…"
            do {
                _=try await Bridge.execute(Bridge.args(id,point))
                last=point == nil ? "" : id
                phoneOK=true
            } catch {
                failure=true;notice=error.localizedDescription
                if point != nil || !macPending {return}
            }
        }
        if point == nil && !macPending {
            notice="已发送恢复指令。"
            return
        }
        let hadBackup=macPending
        if point != nil {macPending=true}
        notice=point == nil ? "正在恢复 Mac…":"正在同步 Mac…"
        do {
            let status=try await MacControl.run(point)
            macPending=point != nil
            if point != nil {
                notice="正在核对 Mac 定位…"
                probe.read(point)
                while probe.reading {try await Task.sleep(nanoseconds:200_000_000)}
                if let fix=probe.location,let goal=point {
                    let distance=fix.distance(from:CLLocation(latitude:goal.lat,longitude:goal.lon))
                    failure=distance>30
                    let result=failure ? "Mac 定位仍有偏差" : "Mac 已同步"
                    notice=result+String(format:" · %.0f m\n%.6f, %.6f",distance,fix.coordinate.latitude,fix.coordinate.longitude)
                } else {
                    failure=true;notice="配置已写入。"+probe.message
                }
                if failure && status.hasPrefix("DONE ") {notice+=" · "+String(status.dropFirst(5))}
            } else if phoneOK {
                notice="已发送双端恢复指令。"
            } else {
                notice=last.isEmpty && !failure ? "已恢复 Mac。":"Mac 已恢复，请连接原手机恢复。"
            }
        } catch {
            failure=true
            if error.localizedDescription.contains("已取消") {macPending=hadBackup}
            let prefix=phoneOK ? "手机指令已发送，":""
            notice=prefix+(point == nil ? "Mac 恢复未完成。":"Mac 未同步。")+" "+error.localizedDescription
        }
    }
    func sendRoute() async {
        guard !working,trip.ready,!target.isEmpty else{return}
        let id=target, label=targetLabel, plan=trip, rate=speed
        working=true;failure=false;notice="正在发送路线…"
        defer{working=false}
        do {
            _=try await Bridge.execute(["device","simulate","location","route","--device",id],route:plan.payload(speed:rate))
            last=id
            notice=label+" 已接受路线 · "+plan.distanceText+String(format:" · %.1f km/h",rate)+"。请在手机核对。"
        } catch {failure=true;notice=error.localizedDescription}
    }
    var body:some View {
        HStack(spacing:0) {
            sidebar.frame(width:310).background(.regularMaterial)
            Divider()
            map
        }.tint(ocean)
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("仅重试 Mac 同步") {if let p=selected {Task{await send(p,macOnly:true)}}}.disabled(selected==nil || routing || working)
                    Button("仅读取 Mac 定位"){
                        Task {
                            working=true;notice="正在读取 Mac…";failure=false
                            probe.read(nil)
                            while probe.reading {try? await Task.sleep(nanoseconds:200_000_000)}
                            if let f=probe.location {notice=String(format:"Mac · %.6f, %.6f",f.coordinate.latitude,f.coordinate.longitude)}
                            else {notice=probe.message}
                            working=false
                        }
                    }.disabled(working)
                    Button("仅恢复 Mac"){Task{await send(nil,macOnly:true)}}.disabled(working || !macPending)
                } label:{Label("更多",systemImage:"ellipsis.circle")}
            }
            ToolbarItem {Button {NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/FindMy.app"))} label:{Label("打开查找",systemImage:"dot.radiowaves.left.and.right")}.help("打开查找，核对「我」的位置来源")}
            ToolbarItem {Button {help=true} label:{Label("连接指南",systemImage:"questionmark.circle")}.help("连接与验证")}
        }
        .task {await refresh()}
        .task(id:playing) {
            while playing && !Task.isCancelled {
                do {try await Task.sleep(nanoseconds:40_000_000)}catch{return}
                advance(Date())
            }
        }
        .onChange(of:routing){_,_ in stopPreview();hits=[];hint=""}
        .sheet(isPresented:$help){guide}
        .alert("发送路线到 "+targetLabel+"？",isPresented:$confirm) {
            Button("取消",role:.cancel){}
            Button("发送"){Task{await sendRoute()}}
        } message:{Text(trip.distanceText+String(format:" · %.1f km/h · 仅手机",speed))}
        .alert("收藏地点",isPresented:$saving) {
            TextField("名称",text:$rename)
            Button("取消",role:.cancel){}
            Button("保存"){if var p=selected {if !rename.isEmpty {p.name=rename};favorites=[p]+favorites.filter{$0.id != p.id}}}
        }
    }
    var sidebar:some View {
        VStack(alignment:.leading,spacing:12){
            HStack {
                Image(systemName:"location.north.circle.fill").font(.system(size:32)).foregroundStyle(ocean)
                Text("Pinway").font(.system(size:25,weight:.bold,design:.rounded))
                Spacer()
                Button("连接指南"){help=true}.buttonStyle(.link)
            }
            Picker("模式",selection:$routing){Text("单点定位").tag(false);Text("路线移动").tag(true)}.pickerStyle(.segmented).labelsHidden().disabled(working)
            HStack{
                Label("目标设备",systemImage:"iphone").font(.headline)
                Spacer()
                if working {ProgressView().controlSize(.small)}
                Button {Task{await refresh()}} label:{Image(systemName:"arrow.clockwise")}.disabled(working).help("刷新设备列表")
            }
            Group {
                if manual {TextField("设备名或 UDID",text:$custom).textFieldStyle(.roundedBorder)}
                else {
                    Picker("设备",selection:$device){
                        Text(phones.isEmpty ? "等待连接":"选择设备").tag("")
                        ForEach(phones){Text($0.label).tag($0.id)}
                    }.labelsHidden().frame(maxWidth:.infinity)
                }
                Button(manual ? "返回设备列表":"手动输入设备名或标识符"){manual.toggle()}.buttonStyle(.link).font(.caption)
            }.disabled(working)
            if !notice.isEmpty {
            ScrollView {
                Text(notice).font(.callout).foregroundStyle(failure ? Color.orange:Color.secondary).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(maxHeight:failure ? 60:32)
            }
            Divider()
            if routing {
                ScrollView {routeTools.padding(.horizontal,3)}
            } else {
            HStack{
                Label("我的收藏",systemImage:"star").font(.headline)
                Spacer();Text(String(favorites.count)).foregroundStyle(.secondary)
            }
            ScrollView {
                if favorites.isEmpty {
                    Text("在地图上选点，点按星标保存到本机。").font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                }
                ForEach(favorites) { p in
                    HStack{
                        row(p)
                        Button{favorites=favorites.filter{$0.id != p.id}}label:{Image(systemName:"trash")}.buttonStyle(.borderless).help("移除收藏")
                    }.padding(.vertical,4)
                }
            }
            }
            Divider()
            Button {
                if routing {confirm=true}
                else if let p=selected {Task{await send(p)}}
            }label:{
                Label(routing ? "发送路线到手机":"修改定位 · 手机与 Mac",systemImage:routing ? "paperplane.fill":"location.fill").frame(maxWidth:.infinity)
            }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(working || target.isEmpty || (routing ? !trip.ready : selected==nil) || (!last.isEmpty && target != last))
            Button { Task{await send(nil)} }label:{Label("恢复定位",systemImage:"arrow.uturn.backward").frame(maxWidth:.infinity)}
                .controlSize(.large).disabled(working || (!macPending && (target.isEmpty || (!last.isEmpty && target != last))))
        }.padding(20)
    }
    func row(_ p:Place)->some View {
        Button {choose(p)}label:{
            VStack(alignment:.leading,spacing:3){
                Text(p.name).font(.headline).lineLimit(1)
                Text(p.id).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var map:some View {
        ZStack {
            Board(camera:camera,draft:draft,routing:routing,single:selected,preview:showDot ? trip.at(meters):nil,commit:{ d in
                stopPreview();draft=d;trip=d.track
            },select:{p in choose(p,zoom:false)},halt:stopPreview)
            .clipped()
            .overlay(alignment:.topLeading) {
                VStack(alignment:.leading,spacing:10){
                    HStack{
                        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索地点或输入纬度, 经度",text:$query).textFieldStyle(.plain)
                            .onSubmit {if !searching {Task{await search()}}}
                        if searching {ProgressView().controlSize(.small)}
                        if !query.isEmpty {Button{query="";hits=[];hint=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)}
                        Button{Task{await search()}}label:{Image(systemName:"arrow.right.circle.fill").font(.title2)}.buttonStyle(.borderless).disabled(searching || query.isEmpty)
                    }
                    if !hint.isEmpty {Text(hint).font(.caption)}
                    ForEach(hits.indices,id:\.self){i in Divider();row(hits[i])}
                }.padding(14).frame(width:355).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)).shadow(color:.black.opacity(0.13),radius:9,y:3).padding(20)
            }
            .overlay(alignment:.bottom) {
                if routing {routeTip} else {
                HStack(spacing:14) {
                    Image(systemName:"mappin.and.ellipse").font(.title2).foregroundStyle(ocean)
                    if let p=selected {
                        VStack(alignment:.leading,spacing:4){
                            Text(p.name).font(.headline).lineLimit(1)
                            Text(p.id).monospacedDigit().textSelection(.enabled)
                        }
                        Spacer()
                        Button{rename=p.name;saving=true}label:{Image(systemName:favorites.contains(where:{$0.id==p.id}) ? "star.fill":"star").font(.title3)}.help("收藏或重命名")
                    } else {Text("点按地图选择位置").font(.headline)}
                }.padding(16).frame(maxWidth:380).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)).shadow(color:.black.opacity(0.12),radius:8,y:3).padding(.bottom,38)
                }
            }
        }
    }
    var guide:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("连接与验证").font(.title.bold())
            Text("1   用数据线连接 iPhone 或 iPad，解锁并信任 Mac。打开 Xcode，完成首次组件安装，在 Window → Devices and Simulators 中确认设备可用。")
            Text("2   如 Xcode 要求，请在设备「设置 → 隐私与安全性 → 开发者模式」中开启并按提示重启。开发者模式会降低设备的安全防护。")
            Text("3   选好设备和地点，点击「修改定位」。手机接收指令后，按系统提示授权 Mac 同步。")
            Text("路线移动   依次点地图添加锚点，拖橙色手柄调整曲线。点蓝绿线条切换线段，滚轮上下缩放，按住鼠标中键拖动平移地图。预览不影响手机，只有确认发送后才会调用设备。")
            Text("4   单点同步会重载 Mac 定位服务，路线移动只发送到手机。")
            Text("5   使用后点「恢复定位」。退出软件不会恢复。")
            HStack {Button("打开 Xcode"){NSWorkspace.shared.open(URL(fileURLWithPath:"/Applications/Xcode.app"))};Spacer();Button("完成"){help=false}.keyboardShortcut(.defaultAction)}
        }.lineSpacing(4).padding(28).frame(width:485)
    }
}
