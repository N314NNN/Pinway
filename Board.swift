import AppKit
import SwiftUI
import MapKit

struct Viewport {
    var id=UUID()
    var rect:MKMapRect
    init(center:CLLocationCoordinate2D,meters:Double) {
        let p=MP(center), r=meters*MKMapPointsPerMeterAtLatitude(center.latitude)/2
        rect=MKMapRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2)
    }
    init(_ r:MKMapRect){rect=r}
}

struct Board:NSViewRepresentable {
    let camera:Viewport
    let draft:Draft
    let routing:Bool
    let single:Place?
    let preview:MP?
    let commit:(Draft)->Void
    let select:(Place)->Void
    let halt:()->Void
    func makeNSView(context:Context)->Surface {Surface(frame:NSRect(x:0,y:0,width:780,height:750))}
    func updateNSView(_ surface:Surface,context:Context) {
        surface.layerView.model=self
        if !surface.layerView.editing {surface.layerView.route=draft}
        if surface.token != camera.id {
            surface.token=camera.id
            surface.map.setVisibleMapRect(camera.rect,animated:false)
        }
        surface.layerView.needsDisplay=true
    }
}

final class Surface:NSView,MKMapViewDelegate {
    let map=MKMapView()
    let layerView=Drawing()
    var token:UUID?
    override init(frame:NSRect) {
        super.init(frame:frame)
        map.frame=bounds;layerView.frame=bounds
        map.autoresizingMask=[.width,.height];layerView.autoresizingMask=[.width,.height]
        map.isPitchEnabled=false;map.isRotateEnabled=false;map.showsCompass=false
        map.showsScale=true;map.showsZoomControls=false
        map.preferredConfiguration=MKStandardMapConfiguration(elevationStyle:.flat)
        addSubview(map);addSubview(layerView);layerView.map=map
        map.delegate=self
        let zoom = MKZoomControl(mapView: map)
        zoom.translatesAutoresizingMaskIntoConstraints=false;addSubview(zoom)
        NSLayoutConstraint.activate([zoom.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-16),zoom.topAnchor.constraint(equalTo:topAnchor,constant:30)])
    }
    required init?(coder:NSCoder){fatalError()}
    func mapViewDidChangeVisibleRegion(_ mapView:MKMapView){layerView.needsDisplay=true}
    func mapView(_ mapView:MKMapView,regionDidChangeAnimated animated:Bool){layerView.needsDisplay=true}
    override func layout(){super.layout();layerView.needsDisplay=true}
}
final class Drawing:NSView {
    weak var map:MKMapView!
    var model:Board?
    var route=Draft()
    var editing=false
    enum Grab {case node(Int), first, second,pan}
    var grab:Grab = .pan
    var origin=CGPoint.zero,base=MKMapRect.null
    var moved=false
    override var isFlipped:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {
        let local=convert(point,from:superview)
        // Leave native scroll, pinch, and momentum events on MKMapView.
        // The drawing overlay only handles editing and mouse-button drags.
        guard local.y <= bounds.maxY-24 else {return nil}
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp,
             .otherMouseDown, .otherMouseDragged, .otherMouseUp:
            return super.hitTest(point)
        default:
            return nil
        }
    }
    func screen(_ p:MP)->CGPoint {map.convert(p.coordinate,toPointTo:self)}
    func world(_ p:CGPoint)->MP {MP(map.convert(p,toCoordinateFrom:self))}
    func mouse(_ e:NSEvent)->CGPoint {convert(e.locationInWindow,from:nil)}
    func curve(_ l:Curve)->CGPath {
        let path=CGMutablePath()
        path.move(to:screen(l.a));path.addCurve(to:screen(l.d),control1:screen(l.b),control2:screen(l.c))
        return path
    }
    func circle(_ p:CGPoint,_ r:Double,_ color:NSColor,_ title:String="") {
        let disk=NSBezierPath(ovalIn:NSRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
        color.setFill();disk.fill();NSColor.white.setStroke();disk.lineWidth=2;disk.stroke()
        if !title.isEmpty {
            let attr:[NSAttributedString.Key:Any]=[.font:NSFont.boldSystemFont(ofSize:11),.foregroundColor:NSColor.white]
            let s=title.size(withAttributes:attr)
            title.draw(at:NSPoint(x:p.x-s.width/2,y:p.y-s.height/2),withAttributes:attr)
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let model,let ctx=NSGraphicsContext.current?.cgContext else{return}
        guard model.routing else {
            if let p=model.single {circle(screen(MP(p.point)),10,.systemBlue,"●")}
            return
        }
        ctx.setLineCap(.round)
        for (i,l) in route.lines.enumerated(){
            let path=curve(l)
            ctx.addPath(path);ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor);ctx.setLineWidth(7);ctx.strokePath()
            ctx.addPath(path);ctx.setStrokeColor((i==route.focus ? NSColor.systemBlue:NSColor.systemTeal).cgColor);ctx.setLineWidth(4);ctx.strokePath()
        }
        if let l=route.active {
            ctx.saveGState();ctx.setLineDash(phase:0,lengths:[5,4]);ctx.setLineWidth(2);ctx.setStrokeColor(NSColor.systemOrange.cgColor)
            for (a,b) in [(l.a,l.b),(l.d,l.c)] {ctx.move(to:screen(a));ctx.addLine(to:screen(b));ctx.strokePath()}
            ctx.restoreGState()
        }
        for (i,p) in route.nodes.enumerated(){
            circle(screen(p),12,i==0 ? .systemTeal:.systemBlue,i==0 ? "起":i==route.lines.count ? "终":String(i))
        }
        if let l=route.active {
            circle(screen(l.b),7.5,.systemOrange);circle(screen(l.c),7.5,.systemOrange)
        }
        if let p=model.preview {circle(screen(p),8,.systemPink)}
    }
    func locate(_ p:CGPoint)->Grab {
        func near(_ v:MP,_ r:Double)->Bool {let q=screen(v);return hypot(q.x-p.x,q.y-p.y)<r}
        if model?.routing==true {
            if let l=route.active {
                if near(l.b,12){return .first}
                if near(l.c,12){return .second}
            }
            for (i,node) in route.nodes.enumerated() where near(node,14) {return .node(i)}
        }
        return .pan
    }
    func begin(_ event:NSEvent,middle:Bool) {
        origin=mouse(event);base=map.visibleMapRect;moved=false
        grab=middle ? .pan:locate(origin)
        if case .pan=grab {NSCursor.closedHand.set()} else {editing=true;model?.halt()}
    }
    func drag(_ event:NSEvent) {
        let p=mouse(event),dx=p.x-origin.x,dy=p.y-origin.y
        guard moved || hypot(dx,dy)>1.5 else{return}
        moved=true
        switch grab {
        case .pan:
            let r=base.offsetBy(dx:-dx*base.width/bounds.width,dy:-dy*base.height/bounds.height)
            map.setVisibleMapRect(r,animated:false)
        case .node(let i):route.move(i,world(p))
        case .first:if route.active != nil {route.lines[route.focus].b=world(p)}
        case .second:if route.active != nil {route.lines[route.focus].c=world(p)}
        }
        needsDisplay=true
    }
    func end(_ e:NSEvent,middle:Bool) {
        NSCursor.arrow.set();defer {editing=false;needsDisplay=true}
        guard !middle, let model else{return}
        if editing {model.commit(route);return}
        guard !moved else {return}
        let p=mouse(e),v=world(p),c=v.coordinate
        guard CLLocationCoordinate2DIsValid(c) else{return}
        if model.routing {
            for i in route.lines.indices.reversed() {
                if curve(route.lines[i]).copy(strokingWithWidth:18,lineCap:.round,lineJoin:.round,miterLimit:2).contains(p) {
                    route.focus=i;model.commit(route);return
                }
            }
            route.add(v);model.commit(route)
        } else {model.select(Place(name:"地图选点",lat:c.latitude,lon:c.longitude))}
    }
    override func mouseDown(with e:NSEvent){begin(e,middle:false)}
    override func mouseDragged(with e:NSEvent){drag(e)}
    override func mouseUp(with e:NSEvent){end(e,middle:false)}
    override func otherMouseDown(with e:NSEvent){if e.buttonNumber==2 {begin(e,middle:true)}}
    override func otherMouseDragged(with e:NSEvent){if e.buttonNumber==2 {drag(e)}}
    override func otherMouseUp(with e:NSEvent){if e.buttonNumber==2 {end(e,middle:true)}}
}
