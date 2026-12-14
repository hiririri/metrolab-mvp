import SwiftUI
import CoreLocation
import CoreMotion
import LocoKit

let networkResources: Bundle = {
    #if SWIFT_PACKAGE
    return .module
    #else
    return Bundle(for: Recorder.self)
    #endif
}()

final class Recorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    #if DEBUG || METRO_FIELD_TEST
    static let isFieldTestBuild = true
    #else
    static let isFieldTestBuild = false
    #endif

    @Published private(set) var entries: [RideEntry] = []
    @Published private(set) var message = L10n.t(zh: "已停止", en: "Stopped", fr: "Arrêté")
    @Published private(set) var captureState = CaptureState.stopped
    @Published private(set) var wantsRecording: Bool
    @Published private(set) var preview: Ride?
    @Published private(set) var storageError: String?
    @Published private(set) var captureDiagnostics = CaptureDiagnostics()
    var recording: Bool { captureState == .active }

    let network: Network
    let demo: Network
    let hasFeed: Bool
    struct CaptureDiagnostics {
        var received = 0
        var accepted = 0
        var suggestions = 0
        var lastFix: Date?
    }

    private let auth = CLLocationManager()
    private let motion = CMMotionActivityManager()
    private let loco = LocomotionManager.highlander
    private let directory: URL
    private let defaults: UserDefaults
    private var ledger: RideLedger?
    private var session = CaptureSession()
    private var sessionStarted = Date.distantFuture
    private var requestingMotion = false
    private var requestedAlways = false
    private static let intentKey = "metro.capture.enabled"
    var diagnosticURLs: [URL] {
        guard Self.isFieldTestBuild else { return [] }
        return ["samples.ndjson", "rides.json"].map { directory.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    override convenience init() {
        self.init(directory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0],
                  defaults: .standard)
    }

    init(directory: URL, defaults: UserDefaults) {
        func load(_ name: String) -> Network? {
            guard let url = networkResources.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(Network.self, from: data)
        }
        self.directory = directory
        self.defaults = defaults
        wantsRecording = defaults.bool(forKey: Self.intentKey)
        demo = load("demo") ?? Network(stations: [], edges: [])
        let feed = load("metro")
        hasFeed = feed.map { !$0.stations.isEmpty && !$0.edges.isEmpty } ?? false
        network = (feed ?? Network(stations: [], edges: [])).adding(RegionalRail.bundled.network)
        super.init()
        do {
            let store = try RideLedger(url: directory.appendingPathComponent("ride-ledger.json"))
            ledger = store
            entries = store.entries
        } catch { storageError = error.localizedDescription }
        auth.delegate = self
        let notifications = NotificationCenter.default
        notifications.addObserver(self, selector: #selector(locationsUpdated(_:)), name: .didUpdateLocations, object: loco)
        notifications.addObserver(self, selector: #selector(locoChanged), name: .recordingStateChanged, object: loco)
        refreshPermissions()
    }

    func toggle() {
        if recording, let ride = session.finish() {
            do {
                try ledger?.upsert(RideEntry(inferred: ride, automatic: true))
                entries = ledger?.entries ?? entries
            } catch { storageError = error.localizedDescription }
        }
        wantsRecording.toggle()
        defaults.set(wantsRecording, forKey: Self.intentKey)
        requestedAlways = false
        refreshPermissions()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { refreshPermissions() }

    func refreshPermissions() {
        let location = auth.authorizationStatus
        let motionStatus = CMMotionActivityManager.authorizationStatus()
        var state = CaptureState.resolve(wanted: wantsRecording, location: location, motion: motionStatus)
        var information = L10n.t(zh: "已停止", en: "Stopped", fr: "Arrêté")
        if wantsRecording {
            if ledger == nil {
                state = .blocked
                information = L10n.t(zh: "无法读取本机行程记录", en: "Unable to read local ride ledger", fr: "Impossible de lire le journal local")
            } else if location == .denied || location == .restricted {
                information = L10n.t(zh: "请在设置中允许始终定位", en: "Allow Always Location in Settings", fr: "Autorisez Localisation Toujours dans Réglages")
            } else if location == .notDetermined {
                information = L10n.t(zh: "等待定位权限", en: "Waiting for location permission", fr: "En attente de la localisation")
                auth.requestWhenInUseAuthorization()
            } else if location == .authorizedWhenInUse {
                state = .blocked
                information = L10n.t(zh: "请允许始终定位，以便锁屏记录", en: "Allow Always Location for lock-screen capture", fr: "Autorisez Toujours pour le suivi écran verrouillé")
                if !requestedAlways {
                    requestedAlways = true
                    auth.requestAlwaysAuthorization()
                }
            } else if auth.accuracyAuthorization != .fullAccuracy {
                state = .blocked
                information = L10n.t(zh: "请在定位设置中开启精确位置", en: "Enable Precise Location in Settings", fr: "Activez Position exacte dans Réglages")
            } else if !CMMotionActivityManager.isActivityAvailable() {
                state = .blocked
                information = L10n.t(zh: "此设备无法提供运动与健身数据", en: "Motion & Fitness unavailable on this device", fr: "Mouvements et forme indisponible sur cet appareil")
            } else if motionStatus == .notDetermined {
                information = L10n.t(zh: "等待运动与健身权限", en: "Waiting for Motion & Fitness permission", fr: "En attente de Mouvements et forme")
                requestMotion()
            } else if motionStatus != .authorized {
                information = L10n.t(zh: "请在设置中允许运动与健身", en: "Allow Motion & Fitness in Settings", fr: "Autorisez Mouvements et forme dans Réglages")
            } else {
                information = L10n.t(zh: "正在记录", en: "Recording", fr: "Enregistrement en cours")
            }
        }
        if state == .active {
            if !recording || !loco.recordingState.isCurrentRecorder {
                session.reset()
                sessionStarted = Date()
                captureDiagnostics = CaptureDiagnostics()
                // Keep accepting fixes while waiting at the platform or tram terminus.
                loco.useLowPowerSleepModeWhileStationary = false
                loco.startRecording()
                if !loco.recordingState.isCurrentRecorder {
                    state = .blocked
                    information = L10n.t(zh: "采集已中断", en: "Capture interrupted", fr: "Capture interrompue")
                }
            }
        } else {
            session.reset()
            sessionStarted = .distantFuture
            if loco.recordingState != .off { loco.stopRecording() }
        }
        if captureState != state {
            captureState = state
        }
        if message != information {
            message = information
        }
    }

    private func requestMotion() {
        guard !requestingMotion else { return }
        requestingMotion = true
        let now = Date()
        motion.queryActivityStarting(from: now.addingTimeInterval(-60), to: now, to: .main) { [weak self] _, error in
            guard let self else { return }
            self.requestingMotion = false
            if CMMotionActivityManager.authorizationStatus() != .notDetermined {
                self.refreshPermissions()
            } else if self.wantsRecording {
                self.captureState = .blocked
                self.message = error?.localizedDescription ?? L10n.t(zh: "请检查运动与健身权限", en: "Check Motion & Fitness permission", fr: "Vérifiez l'autorisation Mouvements et forme")
            }
        }
    }

    @objc private func locoChanged() {
        guard !loco.recordingState.isCurrentRecorder else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.session.reset()
            self.sessionStarted = Date()
            if self.recording && !self.loco.recordingState.isCurrentRecorder {
                self.captureState = .blocked
                self.message = L10n.t(zh: "采集已中断", en: "Capture interrupted", fr: "Capture interrompue")
            }
        }
    }

    @objc private func locationsUpdated(_ notification: Notification) {
        guard let fixes = notification.userInfo?["locations"] as? [CLLocation] else { return }
        DispatchQueue.main.async { [weak self] in self?.consume(fixes) }
    }

    private func consume(_ fixes: [CLLocation]) {
        guard recording, let ledger else { return }
        let now = Date()
        var diagnostics = captureDiagnostics
        diagnostics.received += fixes.count
        var loggedSamples = [Point]()
        var loggedRides = [Ride]()
        let activity = loco.locomotionSample().coreMotionActivityType?.rawValue
        for fix in fixes.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 100,
                  (-7200...5).contains(fix.timestamp.timeIntervalSince(now)), fix.timestamp >= sessionStarted,
                  session.previous.map({ fix.timestamp > $0.date }) ?? true else { continue }
            let point = Point(date: fix.timestamp, lat: fix.coordinate.latitude, lon: fix.coordinate.longitude,
                              accuracy: fix.horizontalAccuracy, motion: abs(fix.timestamp.timeIntervalSince(now)) <= 10 ? activity ?? "unknown" : "unknown",
                              speed: fix.speed >= 0 && fix.speedAccuracy >= 0 && fix.speedAccuracy <= 3 ? fix.speed : nil)
            diagnostics.accepted += 1
            diagnostics.lastFix = fix.timestamp
            if Self.isFieldTestBuild { loggedSamples.append(point) }
            guard let ride = session.consume(point, network: network) else { continue }
            let isNew = !entries.contains { $0.id == ride.id }
            do {
                try ledger.upsert(RideEntry(inferred: ride, automatic: true))
                entries = ledger.entries
                if isNew { diagnostics.suggestions += 1 }
                if Self.isFieldTestBuild { loggedRides.append(ride) }
            } catch { storageError = error.localizedDescription }
        }
        captureDiagnostics = diagnostics
        if let latest = diagnostics.lastFix {
            let timeStr = latest.formatted(Date.FormatStyle().hour().minute().second().paris)
            message = L10n.t(zh: "最近采样 \(timeStr)", en: "Last fix \(timeStr)", fr: "Dernier point \(timeStr)")
        }
        if Self.isFieldTestBuild {
            do {
                try logSamples(loggedSamples)
                for ride in loggedRides { try logInference(ride) }
            } catch { storageError = error.localizedDescription }
        }
    }

    private func logSamples(_ points: [Point]) throws {
        guard !points.isEmpty else { return }
        let url = directory.appendingPathComponent("samples.ndjson")
        let encoder = JSONEncoder()
        var data = Data()
        for point in points {
            try data.append(encoder.encode(point))
            data.append(10)
        }
        if FileManager.default.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } else {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    private func logInference(_ ride: Ride) throws {
        let url = directory.appendingPathComponent("rides.json")
        var rides: [Ride] = []
        if FileManager.default.fileExists(atPath: url.path) {
            rides = try JSONDecoder().decode([Ride].self, from: Data(contentsOf: url))
        }
        rides.removeAll { $0.id == ride.id }
        rides.append(ride)
        try JSONEncoder().encode(rides).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    var locationAuthorizationStatus: CLAuthorizationStatus { auth.authorizationStatus }
    var isFullLocationAccuracy: Bool { auth.accuracyAuthorization == .fullAccuracy }
    var motionAuthorizationStatus: CMAuthorizationStatus { CMMotionActivityManager.authorizationStatus() }
    var isMotionAvailable: Bool { CMMotionActivityManager.isActivityAvailable() }
    var pendingCount: Int { entries.filter { $0.selectedIndex == nil }.count }

    func recordRegionalRide(line: String, from startID: String, to endID: String, arrival: Date) -> Bool {
        guard AtlasTransport.mode(for: line) != .metro else { return false }
        return recordManualRide(line: line, from: startID, to: endID, arrival: arrival)
    }

    @discardableResult
    func recordManualRide(line: String, from startID: String, to endID: String, arrival: Date) -> Bool {
        guard let ledger,
              let route = network.directRide(line: line, from: startID, to: endID, arrival: arrival) else { return false }
        do {
            try ledger.upsert(RideEntry(ride: route, selectedIndex: 0, userConfirmed: true))
            entries = ledger.entries
            storageError = nil
            return true
        } catch {
            storageError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func confirmDefault(_ id: UUID) -> Bool {
        confirm(id, candidate: 0)
    }

    @discardableResult
    func confirm(_ id: UUID, candidate: Int) -> Bool {
        guard let ledger, var entry = entries.first(where: { $0.id == id }),
              entry.ride.candidates.indices.contains(candidate) else { return false }
        entry.selectedIndex = candidate
        entry.userConfirmed = true
        do {
            try ledger.upsert(entry)
            session.endIfEditing(id)
            entries = ledger.entries
            storageError = nil
            return true
        } catch { storageError = error.localizedDescription; return false }
    }

    @discardableResult
    func delete(_ id: UUID) -> Bool {
        guard let ledger else { return false }
        do {
            try ledger.delete(id: id)
            session.endIfEditing(id)
            entries = ledger.entries
            storageError = nil
            return true
        } catch { storageError = error.localizedDescription; return false }
    }

    func simulate() { preview = demo.replay(at: Date()) }
}
