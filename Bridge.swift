import Foundation
import CoreLocation

struct Place: Codable, Identifiable, Hashable, Sendable {
    var name: String
    let lat: Double
    let lon: Double
    var id:String { String(format:"%.6f, %.6f", locale:Locale(identifier:"en_US_POSIX"),lat,lon) }
    var point:CLLocationCoordinate2D { .init(latitude:lat,longitude:lon) }
    var valid:Bool { lat.isFinite && lon.isFinite && CLLocationCoordinate2DIsValid(point) }
    static func parse(_ raw:String)->Place? {
        let parts = raw.split { $0.isWhitespace || ",，".contains($0) }
        guard parts.count == 2,let a=Double(parts[0]),let b=Double(parts[1]) else { return nil }
        let p=Place(name:"自定坐标",lat:a,lon:b)
        return p.valid ? p : nil
    }
}

struct Phone: Identifiable,Hashable,Sendable {
    let id:String
    let name:String
    var label:String { name+" · "+id.suffix(4) }
}
struct Problem:LocalizedError {
    var errorDescription:String?
    init(_ s:String){errorDescription=s}
}
enum Bridge {
    typealias Dict=[String:Any]
    static let tool="/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl"
    static func parse(_ data:Data)throws->[Phone] {
        guard let root=try JSONSerialization.jsonObject(with:data) as? Dict,
              let result=root["result"] as? Dict,let list=result["devices"] as? [Dict] else {
            throw Problem("Xcode 未返回设备列表。请打开 Xcode 检查组件。")
        }
        return list.compactMap { item -> Phone? in
            let h=item["hardwareProperties"] as? Dict ?? [:]
            let d=item["deviceProperties"] as? Dict ?? [:]
            let p=item["properties"] as? Dict ?? [:]
            let all=h.merging(p){a,_ in a}
            let kind=["deviceType","productType","platform","modelName","marketingName"].compactMap{ all[$0] as? String }.joined(separator:" ").lowercased()
            guard let id=item["identifier"] as? String, !id.isEmpty,
                kind.contains("iphone") || kind.contains("ipad") || kind.contains("ios"),
                !kind.contains("simulator"), (h["reality"] as? String) != "simulator" else {return nil}
            let name=(d["name"] ?? p["name"]) as? String ?? (h["marketingName"] as? String ?? "iPhone / iPad")
            return Phone(id:id,name:name)
        }
    }
    static func args(_ id:String, _ dest:Place?)throws->[String] {
        guard !id.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {throw Problem("请选择设备。")}
        var a=["device","simulate","location"]
        if let dest {
            guard dest.valid else {throw Problem("坐标超出范围。")}
            a += ["coordinate","--device",id,"--latitude="+String(dest.lat),"--longitude="+String(dest.lon)]
        } else {a += ["clear","--device",id]}
        return a
    }
    static func execute(_ args:[String], route:Data?=nil) async throws ->Data {
        try await Task.detached {
            let fm=FileManager.default
            guard fm.isExecutableFile(atPath:tool) else {throw Problem("未找到 Xcode。请安装包含位置模拟命令的 Xcode 27。")}
            let folder=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            defer {try? fm.removeItem(at:folder)}
            let file=folder.appendingPathComponent("result.json")
            let command=Process()
            let logfile=folder.appendingPathComponent("log")
            fm.createFile(atPath:logfile.path,contents:Data())
            let writer=try FileHandle(forWritingTo:logfile)
            defer { try? writer.close() }
            command.executableURL=URL(fileURLWithPath:tool)
            var commandArgs=args
            if let route {
                let url=folder.appendingPathComponent("route.json")
                try route.write(to:url,options:.atomic)
                commandArgs += ["--route-file",url.path]
            }
            command.arguments=commandArgs+["--timeout",args.first=="list" ? "15":"60","--json-output",file.path]
            command.standardOutput=writer
            command.standardError=writer
            try command.run()
            let deadline=Date().addingTimeInterval(args.first=="list" ? 19:67)
            while command.isRunning && Date() < deadline { try await Task.sleep(nanoseconds:150_000_000) }
            if command.isRunning {
                command.terminate()
                throw Problem("Xcode 连接超时。请先在 Xcode 中完成组件安装和设备配对，再刷新。")
            }
            let log=String(decoding:(try? Data(contentsOf:logfile)) ?? Data(),as:UTF8.self)
            let data=(try? Data(contentsOf:file)) ?? Data()
            let root=(try? JSONSerialization.jsonObject(with:data)) as? Dict
            let info=root?["info"] as? Dict
            guard command.terminationStatus==0,info?["outcome"] as? String == "success" else {
                let line=log.components(separatedBy:.newlines).first(where:{$0.contains("ERROR") || $0.contains("Error:")})
                let why=line ?? info?["details"] as? String ?? String(log.suffix(300))
                throw Problem("请解锁设备并在 Xcode 中确认配对及开发者模式。\n"+String(why.prefix(330)))
            }
            return data
        }.value
    }
}
