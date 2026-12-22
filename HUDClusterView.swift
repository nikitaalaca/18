import SwiftUI

/// Полноценный цифровой HUD / щиток приборов VAZ DRIVE v7 в стиле спортивной приборной панели:
/// - Левая шкала: скорость 0–220 км/ч (OBD 010D) с делениями, оранжевым прогрессом и запасом хода.
/// - Центр: силуэт авто вид сверху с реальными показателями ЭБУ (ОЖ, бортсеть, дроссель, MAP) и GPS-скоростью.
/// - Правая шкала: тахометр 0–8 ×1000 RPM с красной зоной 6–8, крупной передачей, активным профилем и температурой ОЖ.
/// - Поддержка зеркального режима для проекции на лобовое стекло и переключения DEMO прямо с экрана HUD.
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
            let isLandscape = geo.size.width > geo.size.height
            ZStack {
                bg.ignoresSafeArea()
                HUDTopographicBackground()
                    .opacity(0.22)
                    .ignoresSafeArea()

                VStack(spacing: isLandscape ? 8 : 14) {
                    topHeader
                        .padding(.horizontal, 18)
                        .padding(.top, isLandscape ? 8 : 12)

                    if isLandscape {
                        HStack(alignment: .center, spacing: 14) {
                            speedGauge(size: min(geo.size.height * 0.72, geo.size.width * 0.31))
                            centerCarTelemetry(compact: true)
                                .frame(maxWidth: geo.size.width * 0.28)
                            rpmGauge(size: min(geo.size.height * 0.72, geo.size.width * 0.31))
                        }
                        .padding(.horizontal, 16)
                    } else {
                        VStack(spacing: 14) {
                            HStack(spacing: 12) {
                                speedGauge(size: min(geo.size.width * 0.44, 190))
                                rpmGauge(size: min(geo.size.width * 0.44, 190))
                            }
                            centerCarTelemetry(compact: false)
                        }
                        .padding(.horizontal, 14)
                    }

                    bottomStatusStrip
                        .padding(.horizontal, 18)
                        .padding(.bottom, isLandscape ? 8 : 14)
                }
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            gps.requestAndStart()
        }
    }

    // MARK: - Top Header

    private var topHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(obd.isConnected ? Color.green : (obd.isDemoMode ? orange : Color.gray))
                    .frame(width: 8, height: 8)
                Text(obd.isConnected ? "OBD LIVE" : (obd.isDemoMode ? "DEMO M73" : "OFFLINE"))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())

            if let iat = obd.intakeTempC {
                Text("\(Int(iat))°C")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
            }

            Spacer()

            Text(obd.isOverheating ? "ПЕРЕГРЕВ ОЖ" : (obd.isVoltageAlert ? "НАПРЯЖЕНИЕ!" : "ВАЗ 2114 · M73"))
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle((obd.isOverheating || obd.isVoltageAlert) ? redline : .white.opacity(0.7))

            Spacer()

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
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { mirrored.toggle() }
            } label: {
                Image(systemName: "rectangle.portrait.and.arrow.right.and.arrow.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(mirrored ? orange : .white)
                    .padding(8)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Left Gauge: Speed 0-220

    private func speedGauge(size: CGFloat) -> some View {
        let speed = max(0, min(obd.speedKmh ?? gps.speedKmh, 220))
        let progress = speed / 220.0
        let rangeText = obd.estimatedRangeKm.map { "\($0) км" } ?? "—"

        return ZStack {
            // Track
            Circle()
                .trim(from: 0.0, to: 0.75)
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: size * 0.085, lineCap: .butt))
                .rotationEffect(.degrees(135))

            // Active orange arc
            Circle()
                .trim(from: 0.0, to: 0.75 * progress)
                .stroke(orange, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .butt))
                .rotationEffect(.degrees(135))
                .animation(.easeOut(duration: 0.18), value: progress)

            // Ticks 0...220
            GaugeTicksView(steps: 44, majorEvery: 4, labels: stride(from: 0, through: 220, by: 20).map { "\($0)" }, size: size, redlineFrom: nil)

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
                .padding(.top, size * 0.07)
            }
        }
        .frame(width: size, height: size)
    }

    // MARK: - Right Gauge: Tachometer 0-8 x1000 RPM

    private func rpmGauge(size: CGFloat) -> some View {
        let rpmVal = max(0, min(obd.rpm ?? 0, 8000))
        let progress = rpmVal / 8000.0
        let coolantText = obd.coolant.map { "\(Int($0))°C" } ?? "—"

        return ZStack {
            // Track
            Circle()
                .trim(from: 0.0, to: 0.75)
                .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: size * 0.085, lineCap: .butt))
                .rotationEffect(.degrees(135))

            // Active orange/red arc
            Circle()
                .trim(from: 0.0, to: 0.75 * progress)
                .stroke(rpmVal >= 6000 ? redline : orange, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .butt))
                .rotationEffect(.degrees(135))
                .animation(.easeOut(duration: 0.16), value: progress)

            // Redline accent band (6..8)
            Circle()
                .trim(from: 0.75 * 0.75, to: 0.75)
                .stroke(redline.opacity(0.75), style: StrokeStyle(lineWidth: size * 0.02, lineCap: .butt))
                .rotationEffect(.degrees(135))

            // Ticks 0...8
            GaugeTicksView(steps: 40, majorEvery: 5, labels: (0...8).map { "\($0)" }, size: size, redlineFrom: 30)

            VStack(spacing: 2) {
                Text(obd.estimatedGear)
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(obd.activeProfile.rawValue)
                    .font(.system(size: size * 0.072, weight: .semibold, design: .rounded))
                    .foregroundStyle(orange)
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: size * 0.055))
                        .foregroundStyle(obd.isOverheating ? redline : .white.opacity(0.65))
                    Text(coolantText)
                        .font(.system(size: size * 0.065, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(obd.isOverheating ? redline : .white.opacity(0.85))
                }
                .padding(.top, size * 0.07)
            }
        }
        .frame(width: size, height: size)
    }

    // MARK: - Center Car Silhouette + Real OBD Telemetry

    private func centerCarTelemetry(compact: Bool) -> some View {
        let voltText = (obd.voltage ?? obd.adapterVoltage).map { String(format: "%.1fV", $0) } ?? "—"
        let throttleText = obd.throttlePct.map { "\(Int($0))%" } ?? "—"
        let mapText = obd.mapKpa.map { "\(Int($0))" } ?? "—"
        let mafText = obd.mafGs.map { String(format: "%.1f", $0) } ?? "—"

        return HStack(spacing: compact ? 8 : 14) {
            VStack(spacing: compact ? 18 : 22) {
                sideMetric(value: voltText, unit: "бортсеть", alert: obd.isVoltageAlert)
                sideMetric(value: throttleText, unit: "дроссель", alert: false)
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.08), Color.white.opacity(0.20)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: compact ? 58 : 74, height: compact ? 112 : 140)
                        .overlay(
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .stroke(Color.white.opacity(0.35), lineWidth: 1)
                        )
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.65))
                        .frame(width: compact ? 42 : 54, height: compact ? 54 : 68)
                        .offset(y: -4)
                    Image(systemName: "car.top.door.front.left.and.front.right.and.rear.left.and.rear.right.open")
                        .opacity(0)
                }
                Text("GPS \(Int(gps.speedKmh))")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
            }

            VStack(spacing: compact ? 18 : 22) {
                sideMetric(value: mapText, unit: "MAP кПа", alert: false)
                sideMetric(value: mafText, unit: "MAF г/с", alert: false)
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

    private func sideMetric(value: String, unit: String, alert: Bool) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(alert ? redline : .white)
            Text(unit)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.50))
        }
    }

    // MARK: - Bottom Status Strip

    private var bottomStatusStrip: some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "headlight.low.beam.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.green)
                Text(obd.dtcCodes.isEmpty ? "Ошибок нет" : "Ошибок: \(obd.dtcCodes.count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(obd.dtcCodes.isEmpty ? .white.opacity(0.6) : orange)
            }

            Spacer()

            Text("\(obd.odometerKm) км")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))

            Spacer()

            Text(obd.instantFuelL100km.map { String(format: "%.1f л/100", $0) } ?? "— л/100")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
        }
    }
}

// MARK: - Gauge Ticks & Labels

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

// MARK: - Subtle Topographic Background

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
