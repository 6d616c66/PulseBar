import SwiftUI

struct SensorsTabView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var settings: AppSettings

    @State private var showRawSensors = false

    private var lang: ResolvedLanguage { settings.resolvedLanguage }

    var body: some View {
        let temp = monitor.snapshot.temperature
        let sys = monitor.snapshot.system
        let bat = monitor.snapshot.battery

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                hardwareStatusCard(temp: temp, sys: sys)

                if bat.isPresent {
                    batteryCard(bat)
                }

                thermalSpectrumCard(temp: temp)

                if !temp.sensors.isEmpty {
                    rawSensorsCard(temp: temp)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
    }

    private func hardwareStatusCard(temp: TemperatureMetrics, sys: SystemInfoMetrics) -> some View {
        let sensorBadge = lang == .en
            ? "\(temp.source) · \(temp.sensors.count) sensors"
            : "\(temp.source) · \(temp.sensors.count) 路传感器"

        return GlassCard(padding: 12, accentTint: PulsePalette.cpuBlue) {
            HStack {
                Text(L10n.t("硬件与运行状态", "Hardware & Runtime", lang: lang))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                StatusPill(text: sensorBadge, color: PulsePalette.cool, showDot: true)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                infoTile(
                    label: L10n.t("已持续运行", "Uptime", lang: lang),
                    value: MetricFormatter.uptimeString(sys.uptime, lang: lang)
                )
                infoTile(
                    label: L10n.t("平均负载 (1/5/15m)", "Load Avg (1/5/15m)", lang: lang),
                    value: String(format: "%.2f / %.2f / %.2f", sys.loadAverage1m, sys.loadAverage5m, sys.loadAverage15m)
                )
                infoTile(
                    label: L10n.t("物理内存 / Swap", "RAM / Swap", lang: lang),
                    value: "\(String(format: "%.0f GB", Double(monitor.snapshot.memory.totalBytes) / 1_073_741_824.0)) · \(MetricFormatter.binaryBytes(monitor.snapshot.memory.swapUsedBytes))"
                )
                infoTile(
                    label: L10n.t("活跃网卡", "Active Interfaces", lang: lang),
                    value: monitor.snapshot.network.activeInterfaces.prefix(4).joined(separator: ", ")
                )
            }
        }
    }

    private func batteryCard(_ bat: BatteryMetrics) -> some View {
        let accent: Color = {
            if bat.chargePercent <= 20 { return PulsePalette.critical }
            if bat.isCharging { return PulsePalette.download }
            if bat.externalConnected { return PulsePalette.cpuCyan }
            return PulsePalette.cool
        }()

        let statusText: String = {
            if bat.isCharging {
                return L10n.t("正在充电", "Charging", lang: lang)
            } else if bat.externalConnected {
                return L10n.t("电源供电", "AC Power", lang: lang)
            } else {
                return L10n.t("电池供电", "On Battery", lang: lang)
            }
        }()

        let powerStr: String = {
            let absW = abs(bat.powerWatts)
            if absW < 0.2 { return "0.0 W" }
            let sign = bat.powerWatts >= 0 ? "+" : "-"
            return String(format: "%@%.1f W", sign, absW)
        }()

        let healthStr: String = bat.healthPercent.map { String(format: "%.1f%%", $0) } ?? "—"
        let adapterStr: String = {
            if let w = bat.adapterWatts, w > 0 { return "\(w) W" }
            return bat.externalConnected ? L10n.t("已连接", "Connected", lang: lang) : L10n.t("未接电源", "Unplugged", lang: lang)
        }()

        let timeStr: String = {
            if let mins = bat.timeRemainingMinutes {
                return MetricFormatter.batteryTimeString(mins, lang: lang)
            }
            return bat.externalConnected ? L10n.t("已充满 / 稳态", "Full / Steady", lang: lang) : "—"
        }()

        return GlassCard(padding: 12, accentTint: accent) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: bat.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(L10n.t("电池健康与实时功耗", "Battery & Live Power", lang: lang))
                        .font(.system(size: 12, weight: .semibold))
                }
                Spacer()
                StatusPill(text: "\(statusText) · \(bat.chargePercent)%", color: accent, showDot: true)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                infoTile(label: L10n.t("电池健康度", "Health", lang: lang), value: healthStr)
                infoTile(label: L10n.t("循环次数", "Cycle Count", lang: lang), value: "\(bat.cycleCount)")
                infoTile(label: L10n.t("实时充放功率", "Live Power", lang: lang), value: powerStr)
                infoTile(label: L10n.t("适配器功率", "Adapter", lang: lang), value: adapterStr)
                infoTile(
                    label: bat.isCharging ? L10n.t("预计充满", "Time to Full", lang: lang) : L10n.t("预计续航", "Time Left", lang: lang),
                    value: timeStr
                )
                infoTile(
                    label: L10n.t("电池温度", "Battery Temp", lang: lang),
                    value: MetricFormatter.temperature(bat.temperatureCelsius, unit: settings.temperatureUnit)
                )
            }
        }
    }

    private func thermalSpectrumCard(temp: TemperatureMetrics) -> some View {
        GlassCard(padding: 12, accentTint: PulsePalette.thermalColor(temp.cpuCelsius)) {
            HStack {
                Text(L10n.t("硬件温区光谱", "Thermal Spectrum", lang: lang))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                FrostedMetaBadge(text: "20°C — 95°C")
            }

            if temp.groups.isEmpty {
                Text(L10n.t("暂未读取到硬件温度传感器", "No hardware temperature sensors detected", lang: lang))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 10) {
                    ForEach(temp.groups) { group in
                        ThermalSpectrumBar(
                            averageCelsius: group.averageCelsius,
                            maxCelsius: group.maxCelsius,
                            label: group.category.localized(lang),
                            sensorCount: group.sensorCount,
                            unit: settings.temperatureUnit,
                            lang: lang
                        )
                    }
                }
            }
        }
    }

    private func rawSensorsCard(temp: TemperatureMetrics) -> some View {
        GlassCard(padding: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showRawSensors.toggle()
                }
            } label: {
                HStack {
                    Text(L10n.t("原始传感器明细（温度降序）", "Raw Sensor Readings (Sorted)", lang: lang))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Image(systemName: showRawSensors ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showRawSensors {
                Divider().opacity(0.24)
                VStack(spacing: 4.5) {
                    ForEach(temp.sensors.sorted { $0.celsius > $1.celsius }) { sensor in
                        HStack {
                            Text(sensor.name)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Text(MetricFormatter.temperature(sensor.celsius, unit: settings.temperatureUnit))
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(PulsePalette.thermalColor(sensor.celsius))
                        }
                        .padding(.vertical, 1)
                    }
                }
            }
        }
    }

    private func infoTile(label: String, value: String) -> some View {
        RecessedGlassWell(cornerRadius: 9) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(label)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Text(value.isEmpty ? "—" : value)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
