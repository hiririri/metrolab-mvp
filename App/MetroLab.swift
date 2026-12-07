import SwiftUI
import CoreLocation
import LocoKit

final class Recorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var rides: [Ride] = []
    @Published var message = "等待开始"
    @Published var recording = false
    @Published var preview: Ride?
    let network: Network
    let demo: Network
    let hasFeed: Bool
    private let auth = CLLocationManager()
    private let loco = LocomotionManager.highlander
    private var last: Point?
    private let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    override init() {
        func load(_ name: String) -> Network? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(Network.self, from: data)
        }
        demo = load("demo") ?? Network(stations: [], edges: [])
        let feed = load("metro")
        hasFeed = feed != nil
        network = feed ?? Network(stations: [], edges: [])
        super.init()
        do {
            let url = directory.appendingPathComponent("rides.json")
            if FileManager.default.fileExists(atPath: url.path) { rides = try JSONDecoder().decode([Ride].self, from: Data(contentsOf: url)) }
        } catch { message = error.localizedDescription }
        auth.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(updated), name: .locomotionSampleUpdated, object: loco)
    }
    private var requested = false
    func toggle() {
        if recording {
            loco.stopRecording(); recording = false; last = nil; requested = false; message = "已停止"
        } else {
            requested = true
            if auth.authorizationStatus == .notDetermined { auth.requestWhenInUseAuthorization() }
            else { activate() }
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { activate() }
    private func activate() {
        guard requested, !recording else { return }
        switch auth.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            recording = true
            if auth.authorizationStatus == .authorizedWhenInUse { auth.requestAlwaysAuthorization() }
            loco.startRecording(); message = "采集中"
        case .denied, .restricted: requested = false; message = "请在设置中允许定位"
        default: break
        }
    }
    @objc private func updated() {
        DispatchQueue.main.async { [weak self] in self?.sample() }
    }
    private func sample() {
        guard recording, let fix = loco.rawLocation, fix.horizontalAccuracy >= 0,
              fix.horizontalAccuracy <= 100, abs(fix.timestamp.timeIntervalSinceNow) < 60,
              last.map({ fix.timestamp > $0.date }) ?? true else { return }
        let p = Point(date: fix.timestamp, lat: fix.coordinate.latitude, lon: fix.coordinate.longitude,
                      accuracy: fix.horizontalAccuracy, motion: String(describing: loco.movingState))
        do {
            let url = directory.appendingPathComponent("samples.ndjson")
            var line = try JSONEncoder().encode(p); line.append(10)
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd(); try handle.write(contentsOf: line)
            } else { try line.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
            if let old = last, (120...7200).contains(p.date.timeIntervalSince(old.date)), old.location.distance(from: p.location) > 500 {
                let next = rides + [network.infer(old, p)]
                try JSONEncoder().encode(next).write(to: directory.appendingPathComponent("rides.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                rides = next
            }
            last = p; message = "最近采样 " + p.date.formatted(date: .omitted, time: .standard)
        } catch { message = error.localizedDescription }
    }
    func simulate() {
        guard let a = demo.stations.first, let b = demo.stations.last else { return }
        let now = Date()
        func point(_ s: Station, _ date: Date) -> Point { Point(date: date, lat: s.lat, lon: s.lon, accuracy: 10, motion: "demo") }
        preview = demo.infer(point(a, now.addingTimeInterval(-480)), point(b, now))
    }
}
@main struct MetroLabApp: App {
    @StateObject private var model = Recorder()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    Section("锁屏采集") {
                        Text(model.message)
                        Button(model.recording ? "停止记录" : "开始记录") { model.toggle() }
                        if !model.hasFeed { Text("尚未导入 IDFM，实测行程将保留为待推断。") }
                    }
                    Section("演示") {
                        Button("回放 Bastille → Châtelet") { model.simulate() }
                        if let ride = model.preview { row(ride, model.demo) }
                    }
                    Section("实测行程") {
                        ForEach(model.rides.reversed()) { row($0, model.network) }
                    }
                    Section("线路亮度") {
                        let lit = Set(model.rides.filter(\.confirmed).flatMap { $0.candidates.first?.lines ?? [] })
                        Canvas { context, size in
                            let net = model.network
                            let lookup = Dictionary(uniqueKeysWithValues: net.stations.map { ($0.id, $0) })
                            guard let west = net.stations.map(\.lon).min(), let east = net.stations.map(\.lon).max(),
                                  let north = net.stations.map(\.lat).max(), let south = net.stations.map(\.lat).min() else { return }
                            func xy(_ s: Station) -> CGPoint { CGPoint(x: (s.lon-west)/max(east-west,0.001)*size.width, y: (north-s.lat)/max(north-south,0.001)*size.height) }
                            for edge in net.edges {
                                guard let a = lookup[edge.a], let b = lookup[edge.b] else { continue }
                                var path = Path(); path.move(to: xy(a)); path.addLine(to: xy(b))
                                context.stroke(path, with: .color(lit.contains(edge.line) ? .orange : .gray.opacity(0.35)), lineWidth: 2)
                            }
                        }.frame(height: 200)
                    }
                }.navigationTitle("巴黎地铁验证")
            }
        }
    }
    func row(_ ride: Ride, _ network: Network) -> some View {
        VStack(alignment: .leading) {
            Text(ride.confirmed ? "已自动确认" : "待推断").bold()
            ForEach(Array(ride.candidates.enumerated()), id: \.offset) { _, c in
                Text(c.stops.map { id in network.stations.first { $0.id == id }?.name ?? id }.joined(separator: " → "))
                Text("线路 " + c.lines.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.joined(separator: " → ")).font(.caption)
            }
        }
    }
}
