import Foundation
import MapKit
@main struct Test {
    static func main() throws {
        let json = #"{"result":{"devices":[{"identifier":"a","deviceProperties":{"name":"test"},"hardwareProperties":{"deviceType":"iPhone"}},{"identifier":"b","hardwareProperties":{"deviceType":"Mac"}},{"identifier":"c","hardwareProperties":{"deviceType":"iPad"}}]}}"#
        let phones=try Bridge.parse(Data(json.utf8))
        precondition(phones.map{$0.id}==["a","c"] && phones.first?.name=="test")
        let p=Place.parse(" -33.24， -71.1 ")!
        precondition(Place.parse("-91,0")==nil && Place.parse("0 181")==nil && Place.parse("nan 40")==nil)
        precondition(Place.parse("90,180") != nil)
        let set=try Bridge.args("a b",p), clear=try Bridge.args("a b",nil)
        precondition(set==["device","simulate","location","coordinate","--device","a b","--latitude=-33.24","--longitude=-71.1"])
        precondition(clear==["device","simulate","location","clear","--device","a b"])
        let copy=try JSONDecoder().decode(Place.self,from:JSONEncoder().encode(p))
        precondition(copy==p)
        let a=MP(CLLocationCoordinate2D(latitude:36.39,longitude:139.06))
        let b=MP(x:a.x+1000,y:a.y)
        var draft=Draft()
        draft.add(a);draft.add(b)
        precondition(draft.track.points.count==2)
        let straight=draft.track.length
        draft.lines[0].b.y+=500;draft.lines[0].c.y-=500
        let path=draft.track
        precondition(path.length>straight && path.points.count>4)
        precondition(path.at(0)!.distance(to:a)<0.01 && path.at(path.length)!.distance(to:b)<0.01)
        let data=try path.payload(speed:18)
        let cfg=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        precondition(cfg["speed"] as? Double==5 && (cfg["waypoints"] as! [Any]).count==path.points.count)
        draft.add(MP(x:b.x+500,y:b.y+500))
        draft.move(1,MP(x:b.x,y:b.y+100))
        precondition(draft.lines[0].d.distance(to:draft.lines[1].a)==0)
        draft.undo();draft.undo();draft.undo()
        precondition(draft.start==nil && !draft.track.ready)
        print("PASS curve, sampling, distance, route JSON, joint, undo")
        print("PASS device list, coordinate parsing, bounds, simulation, clearing, favorite storage")
    }
}
