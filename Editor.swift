import SwiftUI
import MapKit

extension Panel {
    func stopPreview(){playing=false;meters=0;showDot=false}
    func togglePreview(){
        if playing {playing=false;return}
        if meters>=trip.length {meters=0}
        tick=Date();playing=true;showDot=true
    }
    func advance(_ now:Date) {
        guard playing else {return}
        meters=min(trip.length,meters+max(0,now.timeIntervalSince(tick))*speed/3.6*factor)
        tick=now
        if meters>=trip.length {playing=false}
    }
    func addNode(_ p:MP) {
        stopPreview();draft.add(p);trip=draft.track
    }
    func fit() {
        guard let a=draft.start else{return}
        var rect=MKMapRect(x:a.x,y:a.y,width:1,height:1)
        for l in draft.lines {
            for p in [l.b,l.c,l.d] {rect=rect.union(MKMapRect(x:p.x,y:p.y,width:1,height:1))}
        }
        let pad=max(rect.width,rect.height)*0.28+MKMapPointsPerMeterAtLatitude(a.coordinate.latitude)*15
        camera = Viewport(rect.insetBy(dx:-pad,dy:-pad))
    }
    var routeTools:some View {
        VStack(alignment:.leading,spacing:10){
            HStack {
                Label("路线",systemImage:"point.topleft.down.to.point.bottomright.curvepath").font(.headline)
                Spacer()
                Button{fit()}label:{Image(systemName:"viewfinder")}.help("显示整条路线")
                Button{stopPreview();draft.undo();trip=draft.track}label:{Image(systemName:"arrow.uturn.backward")}.help("撤回最后一个点")
                Button{stopPreview();draft=Draft();trip=draft.track}label:{Image(systemName:"trash")}.help("清空路线")
            }.disabled(draft.start==nil)
            HStack{
                Text(trip.distanceText).font(.title2.bold())
                Spacer();Image(systemName:"clock");Text(trip.timeText(speed))
            }.monospacedDigit()
            HStack{
                Text("移动速度").font(.headline)
                Spacer()
                Text(String(format:"%.1f km/h",speed)).monospacedDigit()
                Stepper("调速",value:$speed,in:0.5...180,step:0.5).labelsHidden()
            }
            Slider(value:$speed,in:0.5...180,step:0.5)
            HStack {
                ForEach([5,10,20,60],id:\.self){v in
                    Button{speed=Double(v)}label:{Text([5:"步行",10:"跑步",20:"骑行",60:"驾车"][v]!).frame(maxWidth:.infinity)}
                        .tint(speed==Double(v) ? Color.blue : Color.secondary)
                }
            }
            Divider()
            HStack {
                Button{togglePreview()}label:{Label(playing ? "暂停预览":"本机预览",systemImage:playing ? "pause.fill":"play.fill")}
                Button{stopPreview()}label:{Image(systemName:"stop.fill")}.help("停止本机预览")
                Spacer()
                Picker("预览倍速",selection:$factor){
                    ForEach([1,10,50,200],id:\.self){n in Text("\(n)×").tag(Double(n))}
                }.labelsHidden().frame(width:81).help("只加快本机预览")
            }.disabled(!trip.ready)
            Slider(value:Binding(get:{min(1,meters/max(1,trip.length))},set:{v in playing=false;showDot=true;meters=trip.length*v}),in:0...1).disabled(!trip.ready)
            Text("倍速仅用于预览。真机调速需重新发送，路线将从起点开始。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
    var routeTip:some View {
        HStack(spacing:12) {
            Image(systemName:"pencil.tip.crop.circle").font(.title2).foregroundStyle(.orange)
            if draft.lines.isEmpty {
                Text(draft.start==nil ? "点两次绘制路线 · 按住鼠标中键平移":"继续点击地图添加终点").font(.headline)
            } else {
                VStack(alignment:.leading,spacing:3){
                    Text("第 \(draft.focus+1) / \(draft.lines.count) 段   ·   拖橙色手柄调整曲线").font(.headline)
                    Text("点线段切换 · 点空白处延长 · 按住中键平移").font(.caption).foregroundStyle(.secondary)
                }
                Button("拉直"){if let l=draft.active {stopPreview();draft.lines[draft.focus]=Curve(l.a,l.d);trip=draft.track}}
            }
        }.padding(14).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)).shadow(color:.black.opacity(0.16),radius:7,y:2).padding(.bottom,36)
    }
}
