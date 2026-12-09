import SwiftUI
import UIKit

struct RecordingSettingsView: View {
    @ObservedObject var model: Recorder
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Text(model.message)
                if let error = model.storageError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
                Button(model.wantsRecording ? "停止记录" : "开启记录") { model.toggle() }
                if model.wantsRecording {
                    let diagnostics = model.captureDiagnostics
                    LabeledContent("定位已接收", value: diagnostics.received.formatted())
                    LabeledContent("定位已采用", value: diagnostics.accepted.formatted())
                    LabeledContent("已生成行程", value: diagnostics.suggestions.formatted())
                }
            } header: { Text("自动记录") } footer: {
                Text("锁屏采集需要精确位置、始终定位和运动权限。行程保存在此设备上。")
            }
            Section {
                Button("打开系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            #if DEBUG || METRO_FIELD_TEST
            Section("技术测试") {
                let unresolved = MetroMapGeometry.bundled.unresolvedCount
                if unresolved > 0 { Text("未能匹配轨迹的有向区间：\(unresolved)") }
                Button("回放 Bastille → Châtelet") { model.simulate() }
                if let route = model.preview?.candidates.first {
                    Text(route.stops.map { id in model.demo.stations.first { $0.id == id }?.name ?? id }.joined(separator: " → "))
                }
                ForEach(model.diagnosticURLs, id: \.self) { url in
                    ShareLink(item: url) { Label(url.lastPathComponent, systemImage: "square.and.arrow.up") }
                }
            }
            #endif
            Section("地图数据") {
                Text("Île-de-France Mobilités")
                Text("轨迹：Licence Ouverte 2.0 · GTFS：Licence Mobilité")
                Link("查看轨迹数据来源", destination: URL(string: "https://data.iledefrance-mobilites.fr/explore/dataset/traces-du-reseau-ferre-idf/")!)
            }
        }
        .navigationTitle("记录设置")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
    }
}
