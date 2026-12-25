import SwiftUI
import QuartzCore

struct HUDClusterView: View {
    @EnvironmentObject private var obd: BluetoothOBDManager
    @EnvironmentObject private var gps: GPSLocationManager
    @Environment(\.dismiss) private var dismiss
    @State private var mirrored = false

    private let bg = Color(red: 0.04, green: 0.045, blue: 0.055)
    private let orange = Color(red: 1.0, green: 0.34, blue: 0.08)
    private let redline = Color(red: 0.95, green: 0.16, blue: 0.12)
    private let panelStroke = Color.white.opacity(0.08)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let isLandscape = w > h

            let gaugeSize: CGFloat = isLandscape
                ? min(h * 0.66, w * 0.30, 320)
                : min(w * 0.43, h * 0.32, 220)

            ZStack {
                bg.ignoresSafeArea()
                HUDTopographicBackground()
                    .opacity(0.22)
                    .ignoresSafeArea()

                VStack(spacing: isLandscape ? 6 : 14) {
                    topHeader
                        .padding(.horizontal, isLandscape ? 16 : 14)
                        .padding(.top, isLandscape ? 6 : 12)

                    Spacer(minLength: 0)

                    if isLandscape {
                        HStack(alignment: .center, spacing: max(8, w * 0.02)) {
                            speedGauge(size: gaugeSize)
                            centerCarTelemetry(compact: true, availableWidth: min(w * 0.28, 260), availableHeight: gaugeSize)
                                .frame(maxWidth: min(w * 0.29, 270))
                            rpmGauge(size: gaugeSize)
                        }
                        .padding(.horizontal, 12)
                    } else {
                        VStack(spacing: 16) {
                            HStack(spacing: 10) {
                                speedGauge(size: gaugeSize)
                                rpmGauge(size: gaugeSize)
                            }
                            centerCarTelemetry(compact: false, availableWidth: w - 28, availableHeight: h * 0.30)
                        }
                        .padding(.horizontal, 14)
                    }

                    Spacer(minLength: 0)

                    bottomStatusStrip
                        .padding(.horizontal, isLandscape ? 18 : 16)
                        .padding(.bottom, isLandscape ? 6 : 12)
                }
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .onAppear {
            gps.requestAndStart()
        }
    }

    private var topHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(obd.isConnected ? Color.green : (obd.isDemoMode ? orange : Color.gray))
                    .frame(width: 8, height: 8)
                Text(obd.isConnected ? "OBD LIVE" : (obd.isDemoMode ? "DEMO M73" : "OFFLINE"))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())

            if let iat = obd.intakeTempC {
                Text("\(Int(iat))°C")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(obd.isOverheating ? "ПЕРЕГРЕВ ОЖ" : (obd.isVoltageAlert ? "НАПРЯЖЕНИЕ!" : "ВАЗ 2114 · M73"))
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle((obd.isOverheating || obd.isVoltageAlert) ? redline : .white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer(minLength: 4)

            Button {
                obd.toggleDemoMode()
            } label: {
                Text("DEMO")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(obd.isDemoMode ? .black : .white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(obd.isDemoMode ? orange : Color.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(HUDPressScaleStyle())

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { mirrored.toggle() }
            } label: {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(mirrored ? orange : .white)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(mirrored ? 0.20 : 0.10), in: Circle())
            }
            .buttonStyle(HUDPressScaleStyle())

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(HUDPressScaleStyle())
        }
    }

    private func speedGauge(size: CGFloat) -> some View {
        let speed = max(0, min(obd.speedKmh ?? gps.speedKmh, 220))
        let progress = speed / 220.0
        let rangeText = obd.estimatedRangeKm.map { "\($0) км" } ?? "—"

        return ZStack {
            Circle()
                .trim(from: 0.0, to: 0.75)
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: size * 0.085, lineCap: .butt))
                .rotationEffect(.degrees(135))

            TemporalGaugeArcAndNeedle(
                progress: progress,
                size: size,
                color: orange,
                lineWidth: size * 0.085
            )

            GaugeTicksView(
                steps: 44,
                majorEvery: 4,
                labels: stride(from: 0, through: 220, by: 20).map { "\($0)" },
                size: size,
                redlineFrom: nil
            )

            VStack(spacing: 2) {
                Text("\(Int(speed.rounded()))")
                    .font(.system(size: size * 0.25, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text("км/ч")
                    .font(.system(size: size * 0.075, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                HStack(spacing: 4) {
                    Image(systemName: "fuelpump.fill")
                        .font(.system(size: size * 0.055))
                        .foregroundStyle(.white.opacity(0.65))
                    Text(rangeText)
                        .font(.system(size: size * 0.065, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.top, size * 0.06)
            }
        }
        .frame(width: size, height: size)
    }

    private func rpmGauge(size: CGFloat) -> some View {
        let rpmVal = max(0, min(obd.rpm ?? 0, 8000))
        let progress = rpmVal / 8000.0
        let coolantText = obd.coolant.map { "\(Int($0))°C" } ?? "—"

        return ZStack {
            Circle()
                .trim(from: 0.0, to: 0.75)
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: size * 0.085, lineCap: .butt))
                .rotationEffect(.degrees(135))

            TemporalGaugeArcAndNeedle(
                progress: progress,
                size: size,
                color: rpmVal >= 6000 ? redline : orange,
                lineWidth: size * 0.085
            )

            Circle()
                .trim(from: 0.75 * 0.75, to: 0.75)
                .stroke(redline.opacity(0.75), style: StrokeStyle(lineWidth: size * 0.02, lineCap: .butt))
                .rotationEffect(.degrees(135))

            GaugeTicksView(
                steps: 40,
                majorEvery: 5,
                labels: (0...8).map { "\($0)" },
                size: size,
                redlineFrom: 30
            )

            VStack(spacing: 2) {
                Text(obd.estimatedGear)
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(obd.activeProfile.rawValue)
                    .font(.system(size: size * 0.072, weight: .semibold, design: .rounded))
                    .foregroundStyle(orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: size * 0.055))
                        .foregroundStyle(obd.isOverheating ? redline : .white.opacity(0.65))
                    Text(coolantText)
                        .font(.system(size: size * 0.065, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(obd.isOverheating ? redline : .white.opacity(0.85))
                }
                .padding(.top, size * 0.06)
            }
        }
        .frame(width: size, height: size)
    }

    private func centerCarTelemetry(compact: Bool, availableWidth: CGFloat, availableHeight: CGFloat) -> some View {
        let voltText = (obd.voltage ?? obd.adapterVoltage).map { String(format: "%.1fV", $0) } ?? "—"
        let throttleText = obd.throttlePct.map { "\(Int($0))%" } ?? "—"
        let mapText = obd.mapKpa.map { "\(Int($0))" } ?? "—"
        let mafText = obd.mafGs.map { String(format: "%.1f", $0) } ?? "—"
        let carW = compact ? min(54, max(40, availableWidth * 0.24)) : 70
        let carH = compact ? min(108, max(82, availableHeight * 0.56)) : 134

        return HStack(spacing: compact ? 6 : 14) {
            VStack(spacing: compact ? 16 : 22) {
                sideMetric(value: voltText, unit: "бортсеть", alert: obd.isVoltageAlert, compact: compact)
                sideMetric(value: throttleText, unit: "дроссель", alert: false, compact: compact)
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: carW * 0.45, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.08), Color.white.opacity(0.20)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: carW, height: carH)
                        .overlay(
                            RoundedRectangle(cornerRadius: carW * 0.45, style: .continuous)
                                .stroke(Color.white.opacity(0.35), lineWidth: 1)
                        )
                    RoundedRectangle(cornerRadius: carW * 0.25, style: .continuous)
                        .fill(Color.black.opacity(0.65))
                        .frame(width: carW * 0.72, height: carH * 0.48)
                        .offset(y: -4)
                }
                Text("GPS \(Int(gps.speedKmh))")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }

            VStack(spacing: compact ? 16 : 22) {
                sideMetric(value: mapText, unit: "MAP кПа", alert: false, compact: compact)
                sideMetric(value: mafText, unit: "MAF г/с", alert: false, compact: compact)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, compact ? 4 : 12)
        .padding(.horizontal, compact ? 4 : 12)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(compact ? 0.0 : 0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(compact ? Color.clear : panelStroke, lineWidth: 1)
                )
        )
    }

    private func sideMetric(value: String, unit: String, alert: Bool, compact: Bool) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: compact ? 15 : 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(alert ? redline : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(unit)
                .font(.system(size: compact ? 9 : 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.50))
                .lineLimit(1)
        }
    }

    private var bottomStatusStrip: some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "headlight.low.beam.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.green)
                Text(obd.dtcCodes.isEmpty ? "Ошибок нет" : "Ошибок: \(obd.dtcCodes.count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(obd.dtcCodes.isEmpty ? .white.opacity(0.6) : orange)
                    .lineLimit(1)
            }

            Spacer()

            Text("\(obd.odometerKm) км")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)

            Spacer()

            Text(obd.instantFuelL100km.map { String(format: "%.1f л/100", $0) } ?? "— л/100")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
        }
    }
}

private struct HUDPressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.90 : 1.0)
            .opacity(configuration.isPressed ? 0.82 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

private struct TemporalGaugeArcAndNeedle: View {
    let progress: Double
    let size: CGFloat
    let color: Color
    let lineWidth: CGFloat

    @State private var displayedProgress: Double = 0
    @State private var trailProgress: [Double] = []
    @State private var velocity: Double = 0
    @State private var lastTimestamp: CFTimeInterval?

    private let trailCount = 5

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            let clamped = max(0, min(1, displayedProgress))
            let velIntensity = min(1.0, abs(velocity) * 2.4)
            let stretch = 1.0 + min(0.18, abs(velocity) * 0.35)

            ZStack {
                ForEach(Array(trailProgress.enumerated()), id: \.offset) { idx, past in
                    let p = max(0, min(1, past))
                    let factor = Double(idx + 1) / Double(trailCount + 1)
                    let angle = 135.0 + 270.0 * p

                    Circle()
                        .trim(from: max(0, 0.75 * p - 0.06 * velIntensity), to: 0.75 * p)
                        .stroke(
                            color.opacity(0.28 * factor * velIntensity),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                        )
                        .rotationEffect(.degrees(135))
                        .blur(radius: CGFloat(trailCount - idx) * 1.15)

                    Capsule()
                        .fill(color.opacity(0.32 * factor * velIntensity))
                        .frame(width: max(2.5, size * 0.016), height: size * 0.115)
                        .offset(y: -size * 0.49)
                        .rotationEffect(.degrees(angle + 90))
                        .blur(radius: CGFloat(trailCount - idx) * 0.9)
                }

                Circle()
                    .trim(from: 0.0, to: 0.75 * clamped)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(135))

                let mainAngle = 135.0 + 270.0 * clamped
                Capsule()
                    .fill(Color.white)
                    .frame(width: max(2.5, size * 0.016), height: size * 0.115)
                    .scaleEffect(x: stretch, y: 1.0)
                    .shadow(color: color.opacity(0.75), radius: 4 + CGFloat(velIntensity * 6))
                    .offset(y: -size * 0.49)
                    .rotationEffect(.degrees(mainAngle + 90))
            }
            .onChange(of: context.date) { _, _ in
                advance(now: now)
            }
        }
        .onAppear {
            let p = max(0, min(1, progress))
            displayedProgress = p
            trailProgress = Array(repeating: p, count: trailCount)
        }
    }

    private func advance(now: CFTimeInterval) {
        let dt: Double
        if let prev = lastTimestamp {
            dt = min(0.05, max(1.0 / 120.0, now - prev))
        } else {
            dt = 1.0 / 60.0
        }
        lastTimestamp = now

        let target = max(0, min(1, progress))
        let delta = target - displayedProgress
        let followAlpha = 1.0 - exp(-dt * 18.0)
        let step = delta * followAlpha

        let instantVel = dt > 0 ? (step / dt) : 0
        let velAlpha = 1.0 - exp(-dt * 10.0)
        velocity += (instantVel - velocity) * velAlpha

        displayedProgress += step
        trailProgress.append(displayedProgress)
        if trailProgress.count > trailCount {
            trailProgress.removeFirst()
        }
    }
}

private struct GaugeTicksView: View {
    let steps: Int
    let majorEvery: Int
    let labels: [String]
    let size: CGFloat
    let redlineFrom: Int?

    var body: some View {
        ZStack {
            ForEach(0...steps, id: \.self) { i in
                let isMajor = i % majorEvery == 0
                let angle = 135.0 + (270.0 * Double(i) / Double(steps))
                let isRed = redlineFrom.map { i >= $0 } ?? false

                Rectangle()
                    .fill(isRed ? Color(red: 0.95, green: 0.16, blue: 0.12) : Color.white.opacity(isMajor ? 0.9 : 0.4))
                    .frame(width: isMajor ? 2 : 1, height: isMajor ? size * 0.055 : size * 0.028)
                    .offset(y: -size * 0.46)
                    .rotationEffect(.degrees(angle + 90))
            }

            ForEach(Array(labels.enumerated()), id: \.offset) { idx, text in
                let frac = Double(idx) / Double(max(labels.count - 1, 1))
                let angleDeg = 135.0 + 270.0 * frac
                let rad = angleDeg * .pi / 180.0
                let r = size * 0.355
                let isRed = (redlineFrom != nil) && (idx >= 6)

                Text(text)
                    .font(.system(size: size * 0.058, weight: .semibold, design: .rounded))
                    .foregroundStyle(isRed ? Color(red: 0.95, green: 0.16, blue: 0.12) : .white.opacity(0.85))
                    .position(
                        x: size / 2 + CGFloat(cos(rad)) * r,
                        y: size / 2 + CGFloat(sin(rad)) * r
                    )
            }
        }
        .frame(width: size, height: size)
    }
}

private struct HUDTopographicBackground: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<10 {
                var path = Path()
                let baseY = size.height * (0.12 + CGFloat(i) * 0.09)
                path.move(to: CGPoint(x: 0, y: baseY))
                path.addCurve(
                    to: CGPoint(x: size.width, y: baseY - 22),
                    control1: CGPoint(x: size.width * 0.32, y: baseY + 34),
                    control2: CGPoint(x: size.width * 0.68, y: baseY - 46)
                )
                context.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 1)
            }
        }
    }
}
