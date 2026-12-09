import SwiftUI

struct RegionalRideEntryView: View {
    @ObservedObject var model: Recorder
    @Environment(\.dismiss) private var dismiss
    @State private var line: String?
    @State private var departure: String?
    @State private var destination: String?
    @State private var arrival = Date.now
    @State private var saveFailed = false

    var body: some View {
        let edges = model.network.edges.filter { $0.line == line }
        let stations = RegionalRail.bundled.line(for: line ?? "")?.stations ?? []
        let available = stations.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let validDeparture = Set(edges.map(\.a))
        let validDestination = Set(edges.map(\.b))
        let route = line.flatMap { line in
            departure.flatMap { start in
                destination.flatMap { model.network.directRide(line: line, from: start, to: $0, arrival: arrival) }
            }
        }
        NavigationStack {
            Form {
                Section("路线") {
                    Picker("线路", selection: $line) {
                        Text("选择线路").tag(nil as String?)
                        ForEach(RegionalRail.bundled.lines) { rail in
                            Text(rail.id).tag(Optional(rail.id))
                        }
                    }
                    Picker("出发站", selection: $departure) {
                        Text("选择出发站").tag(nil as String?)
                        ForEach(available.filter { validDeparture.contains($0.id) }) { station in
                            Text(station.name).tag(Optional(station.id))
                        }
                    }
                    .disabled(line == nil)
                    Picker("到达站", selection: $destination) {
                        Text("选择到达站").tag(nil as String?)
                        ForEach(available.filter { validDestination.contains($0.id) && $0.id != departure }) { station in
                            Text(station.name).tag(Optional(station.id))
                        }
                    }
                    .disabled(departure == nil)
                    if departure != nil, destination != nil, route == nil {
                        Text("这两站之间没有可用的直达区间。").font(.footnote)
                    }
                }
                Section {
                    DatePicker("到达时间", selection: $arrival, in: ...Date.now)
                        .environment(\.timeZone, TimeZone(identifier: "Europe/Paris") ?? .current)
                } footer: {
                    Text("出发时间根据时刻表估算。保存后，沿途区间会点亮。")
                }
            }
            .navigationTitle("补记 RER 或 Tramway")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let line, let departure, let destination else { return }
                        if model.recordRegionalRide(line: line, from: departure, to: destination, arrival: arrival) {
                            dismiss()
                        } else {
                            saveFailed = true
                        }
                    }
                    .disabled(route == nil)
                }
            }
            .onChange(of: line) { _, _ in
                departure = nil
                destination = nil
            }
            .onChange(of: departure) { _, _ in destination = nil }
            .alert("未能保存行程", isPresented: $saveFailed) {
                Button("好", role: .cancel) {}
            } message: {
                Text(model.storageError ?? "请检查选中的线路和站点。")
            }
        }
    }
}
