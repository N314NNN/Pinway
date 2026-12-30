import SwiftUI
import CoreLocation

@MainActor
final class MacProbe:NSObject,ObservableObject,@preconcurrency CLLocationManagerDelegate {
    @Published var location:CLLocation?
    @Published var message="点击「读取 Mac」检查本机 Core Location。"
    @Published var reading=false
    private var manager:CLLocationManager?
    private var since=Date.distantPast
    private var timeout:Task<Void,Never>?
    var goal:Place?
    func read(_ desired:Place?){
        goal=desired
        finish();location=nil;reading=true;since=Date()
        message="正在等待新的定位读数…"
        let m=CLLocationManager()
        manager=m;m.delegate=self;m.desiredAccuracy=kCLLocationAccuracyBest
        timeout=Task { [weak self] in
            try? await Task.sleep(nanoseconds:25_000_000_000)
            guard !Task.isCancelled,let self else{return}
            self.message="未收到新读数。请检查系统定位权限和 Wi-Fi 后重试。";self.finish()
        }
        if m.authorizationStatus == .notDetermined {m.requestWhenInUseAuthorization()}
        else {locationManagerDidChangeAuthorization(m)}
    }
    func finish(){
        timeout?.cancel();timeout=nil
        manager?.stopUpdatingLocation();manager?.delegate=nil;manager=nil;reading=false
    }
    func locationManagerDidChangeAuthorization(_ m:CLLocationManager){
        guard m===manager else{return}
        switch m.authorizationStatus {
        case .notDetermined:return
        case .denied,.restricted:
            message="请在系统设置 → 隐私与安全性 → 定位服务中允许 Pinway。";finish()
        default:m.startUpdatingLocation()
        }
    }
    func locationManager(_ m:CLLocationManager,didUpdateLocations fixes:[CLLocation]){
        guard manager===m,let fix=fixes.last,fix.timestamp>=since.addingTimeInterval(-1),fix.horizontalAccuracy>=0 else{return}
        location=fix
        if let g=goal,fix.distance(from:CLLocation(latitude:g.lat,longitude:g.lon))>30 {return}
        message=fix.timestamp.formatted(date:.omitted,time:.standard)+String(format:"  ·  精度 ±%.0f m",fix.horizontalAccuracy)
        finish()
    }
    func locationManager(_ m:CLLocationManager,didFailWithError error:Error) {
        guard manager===m,(error as? CLError)?.code != .locationUnknown else{return}
        message=error.localizedDescription;finish()
    }
}

