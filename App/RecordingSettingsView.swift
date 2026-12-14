import SwiftUI
import CoreLocation
import CoreMotion
import UIKit

struct RecordingSettingsView: View {
    @ObservedObject var model: Recorder
    @AppStorage(L10n.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var selectedLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguageRaw) ?? .system
    }

    private var statusInfo: (title: String, icon: String, color: Color) {
        switch model.captureState {
        case .active:
            return (L10n.t(zh: "正在自动记录", en: "Auto-Recording Active", fr: "Suivi auto actif"), "record.circle.fill", AtlasStyle.accent)
        case .waiting:
            return (L10n.t(zh: "等待权限授权", en: "Waiting for Permissions", fr: "En attente d'autorisation"), "hourglass", Color(red: 112/255, green: 186/255, blue: 248/255))
        case .blocked:
            return (L10n.t(zh: "需要检查权限", en: "Permissions Required", fr: "Autorisations requises"), "exclamationmark.triangle.fill", AtlasStyle.warning)
        case .stopped:
            return (L10n.t(zh: "自动记录已停止", en: "Auto-Recording Off", fr: "Suivi auto désactivé"), "record.circle", AtlasStyle.muted)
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
                languageSection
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
        .navigationTitle(L10n.t(zh: "记录与设置", en: "Recording & Settings", fr: "Suivi et réglages"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.t(zh: "完成", en: "Done", fr: "Terminer")) { dismiss() }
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
                Text(model.wantsRecording
                    ? L10n.t(zh: "停止记录", en: "Stop Recording", fr: "Arrêter le suivi")
                    : L10n.t(zh: "开启自动记录", en: "Enable Auto-Recording", fr: "Activer le suivi auto"))
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(model.wantsRecording ? .white : AtlasStyle.canvas)
                    .background(
                        model.wantsRecording ? Color.white.opacity(0.12) : AtlasStyle.accent,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)

            Text(L10n.t(
                zh: "锁屏采集需要始终定位、精确位置与运动与健身权限。所有行程仅保存在此设备本地。",
                en: "Background capture requires Always Location, Precise Location, and Motion & Fitness permissions. All rides stay locally on this device.",
                fr: "Le suivi en arrière-plan nécessite Localisation Toujours, Position exacte et Mouvements et forme. Toutes vos données restent locales sur cet appareil."
            ))
            .font(.caption)
            .foregroundStyle(AtlasStyle.muted)
        }
        .padding(18)
        .atlasGlass(radius: 24)
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.t(zh: "应用语言", en: "APP LANGUAGE", fr: "LANGUE DE L'APP"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(AppLanguage.allCases) { option in
                    let isSelected = selectedLanguage == option
                    Button {
                        appLanguageRaw = option.rawValue
                    } label: {
                        HStack(spacing: 8) {
                            Text(option.displayName)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? AtlasStyle.canvas : .white)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AtlasStyle.canvas)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 42)
                        .background(
                            isSelected ? AtlasStyle.accent : AtlasStyle.surface.opacity(0.86),
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .overlay {
                            if !isSelected {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(AtlasStyle.border, lineWidth: 1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L10n.t(zh: "权限检查", en: "PERMISSIONS", fr: "AUTORISATIONS"))
            VStack(spacing: 0) {
                permissionRow(
                    title: L10n.t(zh: "后台定位", en: "Background Location", fr: "Localisation en arrière-plan"),
                    detail: locationStatusText,
                    ready: model.locationAuthorizationStatus == .authorizedAlways
                )
                Divider().overlay(AtlasStyle.border)
                permissionRow(
                    title: L10n.t(zh: "精确位置", en: "Precise Location", fr: "Position exacte"),
                    detail: model.isFullLocationAccuracy
                        ? L10n.t(zh: "已开启", en: "On", fr: "Activée")
                        : L10n.t(zh: "当前为模糊位置", en: "Approximate", fr: "Approximative"),
                    ready: model.isFullLocationAccuracy
                )
                Divider().overlay(AtlasStyle.border)
                permissionRow(
                    title: L10n.t(zh: "运动与健身", en: "Motion & Fitness", fr: "Mouvements et forme"),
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
                Label(L10n.t(zh: "打开系统设置", en: "Open iOS Settings", fr: "Ouvrir Réglages iOS"), systemImage: "gear")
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
            sectionTitle(L10n.t(zh: "本次采集状态", en: "SESSION DIAGNOSTICS", fr: "DIAGNOSTIC DE SESSION"))
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    diagnosticMetric(value: diagnostics.received.formatted(), label: L10n.t(zh: "定位已接收", en: "Fixes Seen", fr: "Points reçus"))
                    diagnosticMetric(value: diagnostics.accepted.formatted(), label: L10n.t(zh: "定位已采用", en: "Accepted", fr: "Retenus"))
                    diagnosticMetric(value: diagnostics.suggestions.formatted(), label: L10n.t(zh: "已生成行程", en: "Rides Found", fr: "Trajets créés"))
                }
                if let lastFix = diagnostics.lastFix {
                    Divider().overlay(AtlasStyle.border)
                    HStack {
                        Text(L10n.t(zh: "最近一次有效定位", en: "Last Valid Fix", fr: "Dernière position valide"))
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
            sectionTitle(L10n.t(zh: "技术测试", en: "FIELD TEST", fr: "TEST TECHNIQUE"))
            VStack(alignment: .leading, spacing: 12) {
                if unresolved > 0 {
                    Label(
                        L10n.t(
                            zh: "未能唯一匹配轨迹的有向区间：\(unresolved)",
                            en: "Directed edges without unique track match: \(unresolved)",
                            fr: "Tronçons orientés sans tracé unique : \(unresolved)"
                        ),
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(AtlasStyle.muted)
                }

                Button {
                    model.simulate()
                } label: {
                    Label(
                        L10n.t(
                            zh: "回放 Bastille → Châtelet（不计入地图）",
                            en: "Replay Bastille → Châtelet (preview only)",
                            fr: "Rejouer Bastille → Châtelet (aperçu seul)"
                        ),
                        systemImage: "play.circle"
                    )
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
            sectionTitle(L10n.t(zh: "地图与时刻表数据", en: "MAP & TIMETABLE DATA", fr: "DONNÉES DU RÉSEAU"))
            VStack(alignment: .leading, spacing: 8) {
                Text("Île-de-France Mobilités")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(L10n.t(
                    zh: "轨迹：Licence Ouverte 2.0 · GTFS：Licence Mobilité",
                    en: "Tracks: Licence Ouverte 2.0 · GTFS: Licence Mobilité",
                    fr: "Tracés : Licence Ouverte 2.0 · GTFS : Licence Mobilité"
                ))
                .font(.caption)
                .foregroundStyle(AtlasStyle.muted)
                Link(destination: URL(string: "https://data.iledefrance-mobilites.fr/explore/dataset/traces-du-reseau-ferre-idf/")!) {
                    Label(
                        L10n.t(zh: "查看轨迹数据来源", en: "View Track Data Source", fr: "Voir la source des tracés"),
                        systemImage: "arrow.up.right.square"
                    )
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
        case .authorizedAlways: return L10n.t(zh: "已允许「始终」", en: "Always", fr: "Toujours")
        case .authorizedWhenInUse: return L10n.t(zh: "仅「使用期间」", en: "While Using", fr: "Lorsque active")
        case .notDetermined: return L10n.t(zh: "尚未请求", en: "Not Asked", fr: "Non demandée")
        case .denied: return L10n.t(zh: "已拒绝", en: "Denied", fr: "Refusée")
        case .restricted: return L10n.t(zh: "受系统限制", en: "Restricted", fr: "Restreinte")
        @unknown default: return L10n.t(zh: "未知状态", en: "Unknown", fr: "Inconnu")
        }
    }

    private var motionStatusText: String {
        guard model.isMotionAvailable else {
            return L10n.t(zh: "此设备不支持", en: "Unavailable", fr: "Indisponible")
        }
        switch model.motionAuthorizationStatus {
        case .authorized: return L10n.t(zh: "已允许", en: "Allowed", fr: "Autorisé")
        case .notDetermined: return L10n.t(zh: "尚未请求", en: "Not Asked", fr: "Non demandée")
        case .denied: return L10n.t(zh: "已拒绝", en: "Denied", fr: "Refusée")
        case .restricted: return L10n.t(zh: "受系统限制", en: "Restricted", fr: "Restreinte")
        @unknown default: return L10n.t(zh: "未知状态", en: "Unknown", fr: "Inconnu")
        }
    }
}
