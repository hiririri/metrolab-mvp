import SwiftUI
import CoreLocation
import CoreMotion
import UIKit

struct RecordingSettingsView: View {
    @ObservedObject var model: Recorder
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var statusInfo: (title: String, icon: String, color: Color) {
        switch model.captureState {
        case .active:
            ("正在自动记录", "record.circle.fill", AtlasStyle.accent)
        case .waiting:
            ("等待权限授权", "hourglass", Color(red: 112/255, green: 186/255, blue: 248/255))
        case .blocked:
            ("需要检查权限", "exclamationmark.triangle.fill", AtlasStyle.warning)
        case .stopped:
            ("自动记录已停止", "record.circle", AtlasStyle.muted)
        }
    }

    private var hasPermissionGap: Bool {
        model.locationAuthorizationStatus != .authorizedAlways
            || !model.isFullLocationAccuracy
            || !model.isMotionAvailable
            || model.motionAuthorizationStatus != .authorized
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                statusHeroCard
                permissionsSection
                if model.wantsRecording {
                    diagnosticsSection
                }
                #if DEBUG || METRO_FIELD_TEST
                fieldTestSection
                #endif
                attributionSection
            }
            .padding(18)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(AtlasStyle.background.ignoresSafeArea())
        .navigationTitle("记录设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
    }

    private var statusHeroCard: some View {
        let info = statusInfo
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: info.icon)
                    .font(.title2)
                    .foregroundStyle(info.color)
                    .frame(width: 36, height: 36)
                    .background(info.color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(model.message)
                        .font(.subheadline)
                        .foregroundStyle(AtlasStyle.muted)
                }
                Spacer(minLength: 0)
            }

            if let error = model.storageError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.warning)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AtlasStyle.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }

            Button {
                model.toggle()
            } label: {
                Text(model.wantsRecording ? "停止记录" : "开启自动记录")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(model.wantsRecording ? .white : AtlasStyle.canvas)
                    .background(
                        model.wantsRecording ? Color.white.opacity(0.12) : AtlasStyle.accent,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)

            Text("锁屏采集需要始终定位、精确位置与运动与健身权限。所有行程仅保存在此设备本地。")
                .font(.caption)
                .foregroundStyle(AtlasStyle.muted)
        }
        .padding(18)
        .atlasGlass(radius: 24)
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("权限检查")
            VStack(spacing: 0) {
                permissionRow(
                    title: "后台定位",
                    detail: locationStatusText,
                    ready: model.locationAuthorizationStatus == .authorizedAlways
                )
                Divider().overlay(AtlasStyle.border)
                permissionRow(
                    title: "精确位置",
                    detail: model.isFullLocationAccuracy ? "已开启" : "当前为模糊位置",
                    ready: model.isFullLocationAccuracy
                )
                Divider().overlay(AtlasStyle.border)
                permissionRow(
                    title: "运动与健身",
                    detail: motionStatusText,
                    ready: model.isMotionAvailable && model.motionAuthorizationStatus == .authorized
                )
            }
            .atlasCard(radius: 18)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("打开系统设置", systemImage: "gear")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(model.wantsRecording && hasPermissionGap ? AtlasStyle.canvas : .white)
                    .background(
                        model.wantsRecording && hasPermissionGap ? AtlasStyle.warning : AtlasStyle.surface.opacity(0.86),
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                    .overlay {
                        if !(model.wantsRecording && hasPermissionGap) {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(AtlasStyle.border, lineWidth: 1)
                        }
                    }
            }
            .buttonStyle(.plain)
        }
    }

    private var diagnosticsSection: some View {
        let diagnostics = model.captureDiagnostics
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("本次采集状态")
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    diagnosticMetric(value: diagnostics.received.formatted(), label: "定位已接收")
                    diagnosticMetric(value: diagnostics.accepted.formatted(), label: "定位已采用")
                    diagnosticMetric(value: diagnostics.suggestions.formatted(), label: "已生成行程")
                }
                if let lastFix = diagnostics.lastFix {
                    Divider().overlay(AtlasStyle.border)
                    HStack {
                        Text("最近一次有效定位")
                            .font(.caption)
                            .foregroundStyle(AtlasStyle.muted)
                        Spacer()
                        Text(lastFix.formatted(Date.FormatStyle().hour().minute().second().paris))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(AtlasStyle.accent)
                    }
                }
            }
            .padding(16)
            .atlasCard(radius: 18)
        }
    }

    #if DEBUG || METRO_FIELD_TEST
    private var fieldTestSection: some View {
        let unresolved = MetroMapGeometry.bundled.unresolvedCount
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("技术测试")
            VStack(alignment: .leading, spacing: 12) {
                if unresolved > 0 {
                    Label("未能唯一匹配轨迹的有向区间：\(unresolved)", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(AtlasStyle.muted)
                }

                Button {
                    model.simulate()
                } label: {
                    Label("回放 Bastille → Châtelet（不计入地图）", systemImage: "play.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(AtlasStyle.accent)
                        .background(AtlasStyle.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)

                if let route = model.preview?.candidates.first {
                    Text(route.stops.map { id in model.demo.stations.first { $0.id == id }?.name ?? id }.joined(separator: " → "))
                        .font(.footnote.monospaced())
                        .foregroundStyle(.white)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }

                ForEach(model.diagnosticURLs, id: \.self) { url in
                    ShareLink(item: url) {
                        HStack {
                            Label(url.lastPathComponent, systemImage: "square.and.arrow.up")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(AtlasStyle.muted)
                        }
                        .frame(minHeight: 40)
                    }
                }
            }
            .padding(16)
            .atlasCard(radius: 18)
        }
    }
    #endif

    private var attributionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("地图与时刻表数据")
            VStack(alignment: .leading, spacing: 8) {
                Text("Île-de-France Mobilités")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text("轨迹：Licence Ouverte 2.0 · GTFS：Licence Mobilité")
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
                Link(destination: URL(string: "https://data.iledefrance-mobilites.fr/explore/dataset/traces-du-reseau-ferre-idf/")!) {
                    Label("查看轨迹数据来源", systemImage: "arrow.up.right.square")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AtlasStyle.accent)
                }
                .padding(.top, 2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .atlasCard(radius: 18)
        }
    }

    private func permissionRow(title: String, detail: String, ready: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ready ? AtlasStyle.accent : AtlasStyle.warning)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
            Spacer()
            Text(detail)
                .font(.caption)
                .foregroundStyle(ready ? AtlasStyle.muted : AtlasStyle.warning)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }

    private func diagnosticMetric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
            Text(label)
                .font(.caption)
                .foregroundStyle(AtlasStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1)
            .foregroundStyle(AtlasStyle.muted)
            .accessibilityAddTraits(.isHeader)
    }

    private var locationStatusText: String {
        switch model.locationAuthorizationStatus {
        case .authorizedAlways: "已允许「始终」"
        case .authorizedWhenInUse: "仅「使用期间」"
        case .notDetermined: "尚未请求"
        case .denied: "已拒绝"
        case .restricted: "受系统限制"
        @unknown default: "未知状态"
        }
    }

    private var motionStatusText: String {
        guard model.isMotionAvailable else { return "此设备不支持" }
        switch model.motionAuthorizationStatus {
        case .authorized: return "已允许"
        case .notDetermined: return "尚未请求"
        case .denied: return "已拒绝"
        case .restricted: return "受系统限制"
        @unknown default: return "未知状态"
        }
    }
}
