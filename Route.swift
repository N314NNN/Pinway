import MapKit
import Foundation

typealias MP = MKMapPoint
extension MKMapPoint {
    func mix(_ b:MP,_ t:Double)->MP {MP(x:x+(b.x-x)*t,y:y+(b.y-y)*t)}
    func translated(from a:MP,to b:MP)->MP {MP(x:x+b.x-a.x,y:y+b.y-a.y)}
}
struct Curve {
    var a:MP
    var b:MP
    var c:MP
    var d:MP
    init(_ start:MP,_ end:MP){
        a=start;d=end;b=start.mix(end,1/3);c=start.mix(end,2/3)
    }
    func point(_ t:Double)->MP {
        let ab=a.mix(b,t),bc=b.mix(c,t),cd=c.mix(d,t)
        return ab.mix(bc,t).mix(bc.mix(cd,t),t)
    }
    var samples:[MP] {
        var result=[a]
        func flatten(_ start:MP,_ h1:MP,_ h2:MP,_ end:MP,_ depth:Int) {
            let err=max(start.mix(end,1/3).distance(to:h1),start.mix(end,2/3).distance(to:h2))
            if depth>=8 || err<0.6 {result.append(end);return}
            let l=start.mix(h1,0.5), m=h1.mix(h2,0.5), r=h2.mix(end,0.5)
            let u=l.mix(m,0.5),v=m.mix(r,0.5),q=u.mix(v,0.5)
            flatten(start,l,u,q,depth+1);flatten(q,v,r,end,depth+1)
        }
        flatten(a,b,c,d,0)
        return result
    }
}
struct Draft {
    var start:MP?
    var lines=[Curve]()
    var focus=0
    var nodes:[MP] {guard let start else{return []};return [start]+lines.map{$0.d}}
    var active:Curve? { lines.indices.contains(focus) ? lines[focus] : nil }
    mutating func add(_ p:MP) {
        guard let prev=lines.last?.d ?? start else {start=p;return}
        guard p.distance(to:prev)>0.5 else{return}
        lines.append(Curve(prev,p));focus=lines.count-1
    }
    mutating func move(_ index:Int,_ p:MP) {
        guard index>=0 && index<=lines.count else{return}
        if index==0 {start=p}
        if index>0 {
            let prev=lines[index-1]
            lines[index-1].c=prev.c.translated(from:prev.d,to:p);lines[index-1].d=p
        }
        if index<lines.count {
            let next=lines[index]
            lines[index].b=next.b.translated(from:next.a,to:p);lines[index].a=p
        }
    }
    mutating func undo(){
        if lines.isEmpty {start=nil} else {lines.removeLast();focus=max(0,lines.count-1)}
    }
    var track:Track { Track(nodes: (start.map{[$0]} ?? []) + lines.flatMap{Array($0.samples.dropFirst())}) }
}
struct Track {
    let points:[MP]
    let marks:[Double]
    var length:Double {marks.last ?? 0}
    var ready:Bool {points.count>=2 && length.isFinite && length>=1}
    init(nodes:[MP]){
        var pts=[MP](),dist=[Double]()
        for p in nodes {
            let step=pts.last?.distance(to:p) ?? 0
            if !pts.isEmpty && step<0.001 {continue}
            pts.append(p);dist.append((dist.last ?? 0)+step)
        }
        points=pts;marks=dist
    }
    func at(_ meters:Double)->MP? {
        guard ready else{return nil}
        let x=min(max(0,meters),length)
        var lo=0,hi=points.count-1
        while hi-lo>1 {let mid=(lo+hi)/2;if marks[mid]<x {lo=mid}else{hi=mid}}
        return points[lo].mix(points[hi],(x-marks[lo])/(marks[hi]-marks[lo]))
    }
    func payload(speed:Double)throws->Data {
        guard ready,speed.isFinite,speed>0 else {throw Problem("请设置有效路线及速度。")}
        var list=[[String:Double]]()
        for p in points {
            let c=p.coordinate
            guard CLLocationCoordinate2DIsValid(c) else {throw Problem("请调整路线至地图范围内。")}
            list.append(["latitude":c.latitude,"longitude":c.longitude])
        }
        return try JSONSerialization.data(withJSONObject:["mode":"interval","interval":1.0,"speed":speed/3.6,"waypoints":list] as [String:Any])
    }
    var distanceText:String {length<1000 ? String(format:"%.0f m",length):String(format:"%.2f km",length/1000)}
    func timeText(_ speed:Double)->String {
        let s=Int(ceil(length*3.6/speed))
        return s>=3600 ? String(format:"%d:%02d:%02d",s/3600,s/60%60,s%60):String(format:"%02d:%02d",s/60,s%60)
    }
}
