import SwiftUI

private struct OscilloscopeGridLayer: View, Equatable {
    let showVerticalGrid: Bool

    var body: some View {
        Canvas { context, size in
            guard size.width > 4, size.height > 4 else { return }
            let gridColor = Color.primary.opacity(0.06)
            let style = StrokeStyle(lineWidth: 0.55)

            for row in 0...3 {
                let y = size.height * CGFloat(row) / 3.0
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(gridColor), style: style)
            }

            if showVerticalGrid {
                let cols = 6
                for col in 0...cols {
                    let x = size.width * CGFloat(col) / CGFloat(cols)
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(gridColor.opacity(0.7)), style: style)
                }
            }
        }
        .drawingGroup()
    }
}

/// Smooth curved oscilloscope-style telemetry spline with cached 2D grid, luminous aura, and glowing live beacon.
struct SparklineView: View {
    let values: [Double]
    var maxValue: Double? = nil
    var lineColor: Color = PulsePalette.cpuCyan
    var fillOpacity: Double = 0.26
    var lineWidth: CGFloat = 1.75
    var showGrid: Bool = true
    var showVerticalGrid: Bool = true
    var showBeacon: Bool = true

    var body: some View {
        ZStack {
            if showGrid {
                OscilloscopeGridLayer(showVerticalGrid: showVerticalGrid)
                    .equatable()
            }

            Canvas { context, size in
                guard size.width > 4, size.height > 4, values.count >= 2 else { return }

                let upperBound: Double
                if let explicitMax = maxValue, explicitMax > 0 {
                    upperBound = explicitMax
                } else {
                    upperBound = max(values.max() ?? 1.0, 1.0)
                }

                let points = computePoints(values: values, upperBound: upperBound, size: size, inset: lineWidth + 2.5)
                guard let first = points.first, let last = points.last else { return }

                let smoothLine = smoothPath(through: points)
                var areaPath = smoothLine
                areaPath.addLine(to: CGPoint(x: last.x, y: size.height))
                areaPath.addLine(to: CGPoint(x: first.x, y: size.height))
                areaPath.closeSubpath()

                let gradient = Gradient(colors: [
                    lineColor.opacity(fillOpacity),
                    lineColor.opacity(fillOpacity * 0.30),
                    lineColor.opacity(0.0)
                ])
                context.fill(
                    areaPath,
                    with: .linearGradient(
                        gradient,
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )

                context.stroke(
                    smoothLine,
                    with: .color(lineColor.opacity(0.28)),
                    style: StrokeStyle(lineWidth: lineWidth + 2.6, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    smoothLine,
                    with: .color(lineColor),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )

                if showBeacon {
                    let outerHalo = CGRect(x: last.x - 5.5, y: last.y - 5.5, width: 11, height: 11)
                    context.fill(Path(ellipseIn: outerHalo), with: .color(lineColor.opacity(0.26)))
                    let innerCore = CGRect(x: last.x - 2.3, y: last.y - 2.3, width: 4.6, height: 4.6)
                    context.fill(Path(ellipseIn: innerCore), with: .color(.white))
                    context.stroke(Path(ellipseIn: innerCore), with: .color(lineColor), lineWidth: 1.2)
                }
            }
        }
    }

    private func computePoints(values: [Double], upperBound: Double, size: CGSize, inset: CGFloat) -> [CGPoint] {
        let rightPad: CGFloat = showBeacon ? 4.5 : 0
        let drawWidth = max(size.width - rightPad, 1)
        let stepX = drawWidth / CGFloat(max(MetricHistory.maxSamples - 1, values.count - 1))
        let startX = drawWidth - CGFloat(values.count - 1) * stepX
        let usableHeight = max(size.height - inset * 2, 1)

        return values.enumerated().map { index, rawVal in
            let normalized = min(max(rawVal / upperBound, 0), 1)
            let x = startX + CGFloat(index) * stepX
            let y = size.height - inset - CGFloat(normalized) * usableHeight
            return CGPoint(x: x, y: y)
        }
    }

    private func smoothPath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)

        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }

        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            if i == 1 {
                path.addLine(to: mid)
            } else {
                path.addQuadCurve(to: mid, control: prev)
            }
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }
}

/// Dual-series glowing network spline matching Nano Banana 3 with top-left dynamic scale readout.
struct DualTelemetryChart: View {
    let downloadValues: [Double]
    let uploadValues: [Double]
    var speedUnit: NetworkSpeedUnit = .bytesPerSecond

    var body: some View {
        let rawPeak = max(downloadValues.max() ?? 0, uploadValues.max() ?? 0)
        let scalePeak = max(rawPeak * 1.18, 10_240.0)

        ZStack(alignment: .topLeading) {
            SparklineView(
                values: uploadValues,
                maxValue: scalePeak,
                lineColor: PulsePalette.upload,
                fillOpacity: 0.14,
                lineWidth: 1.4,
                showGrid: true,
                showVerticalGrid: true,
                showBeacon: false
            )
            SparklineView(
                values: downloadValues,
                maxValue: scalePeak,
                lineColor: PulsePalette.download,
                fillOpacity: 0.24,
                lineWidth: 1.8,
                showGrid: false,
                showVerticalGrid: false,
                showBeacon: true
            )

            Text(MetricFormatter.detailedSpeed(scalePeak, unit: speedUnit))
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary.opacity(0.85))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.top, 2)
                .padding(.leading, 3)
        }
    }
}
