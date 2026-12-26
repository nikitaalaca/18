import SwiftUI
import MapKit
import Charts
import UIKit
import AVFoundation

private struct CarPlayPressStyle: ButtonStyle {
    var haptic: UIImpactFeedbackGenerator.FeedbackStyle = .light
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .brightness(configuration.isPressed ? 0.06 : 0.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.62), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed {
                    UIImpactFeedbackGenerator(style: haptic).impactOccurred()
                }
            }
    }
}

private struct CarPlayMessage: Identifiable {
    let id = UUID()
    let sender: String
    let time: String
    let text: String
    var unread: Bool
}

@MainActor
private final class CarPlaySpeechManager: ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    @Published var isSpeaking = false

    func speak(_ text: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "ru-RU")
        utterance.rate = 0.50
        utterance.pitchMultiplier = 1.0
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }
}

struct DashboardView: View {
    @EnvironmentObject private var obd: BluetoothOBDManager
    @EnvironmentObject private var media: MediaPlayerManager
    @EnvironmentObject private var gps: GPSLocationManager
    @StateObject private var speech = CarPlaySpeechManager()

    @AppStorage("vazdrive.nightMode") private var nightMode = true
    @AppStorage("vazdrive.accentColor") private var accentRaw = CarPlayAccent.blue.rawValue

    @State private var selectedTab = 0
    @State private var showSafety = false
    @State private var showHUD = false
    @State private var showConsole = false
    @State private var showDevicePicker = false
    @State private var showVoiceOverlay = false
    @State private var voiceStatusText = "Слушаю команду…"
    @State private var customCommand = "ATRV"
    @Namespace private var dockNamespace

    @State private var dialNumber = ""
    @State private var messages: [CarPlayMessage] = [
        CarPlayMessage(sender: "Александр (СТО)", time: "14:20", text: "Привет! Фильтра и масло на 2114 уже пришли, заезжай в любое время.", unread: true),
        CarPlayMessage(sender: "Дом", time: "13:05", text: "Не забудь заехать в магазин по дороге.", unread: true),
        CarPlayMessage(sender: "Сервис VAZ", time: "Вчера", text: "Плановое ТО через 3 800 км.", unread: false)
    ]

    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var selectedPlace: MKMapItem?
    @State private var activeRoute: MKRoute?
    @State private var isSearchingMap = false
    @State private var mapErrorText: String?
    @State private var mapRecenterTrigger = 0

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 53.1959, longitude: 45.0183),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
    )

    private var accent: Color {
        (CarPlayAccent(rawValue: accentRaw) ?? .blue).color
    }
    private let carPlayOrange = Color(red: 1.0, green: 0.34, blue: 0.08)

    // Список профилей для ForEach по индексам (DriveProfile не обязан быть Hashable)
    private var driveProfileList: [DriveProfile] {
        Array(DriveProfile.allCases)
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                Group {
                    if isLandscape {
                        carPlayLandscapeRoot(size: geo.size)
                            .preferredColorScheme(nightMode ? .dark : .light)
                            .environment(\.colorScheme, nightMode ? .dark : .light)
                    } else {
                        portraitTabRoot
                            .preferredColorScheme(nightMode ? .dark : .light)
                            .environment(\.colorScheme, nightMode ? .dark : .light)
                    }
                }

                if showVoiceOverlay {
                    voiceAssistantOverlay
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(50)
                }
            }
        }
        .tint(accent)
        .onAppear { gps.requestAndStart() }
        .fullScreenCover(isPresented: $showHUD) {
            HUDClusterView().environmentObject(obd).environmentObject(gps)
        }
        .sheet(isPresented: $showConsole) { consoleSheet }
        .sheet(isPresented: $showDevicePicker) {
            NavigationStack {
                List {
                    if obd.devices.isEmpty {
                        HStack(spacing: 10) {
                            if obd.isScanning { ProgressView() }
                            Text(obd.isScanning ? "Поиск ELM327 BLE..." : "Адаптеры не найдены. Убедитесь, что это BLE (4.0), а не Bluetooth Classic.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(obd.devices, id: \.identifier) { device in
                            Button {
                                obd.connect(peripheral: device)
                                showDevicePicker = false
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name ?? "Неизвестное устройство")
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(device.identifier.uuidString)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Выбор ELM327")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Обновить") { obd.startScan() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Закрыть") { showDevicePicker = false }
                    }
                }
            }
        }
        .alert("Безопасность", isPresented: $showSafety) {
            Button("Понятно", role: .cancel) { }
        } message: {
            Text("Используйте приложение только на стоянке. Не отвлекайтесь от дороги во время движения.")
        }
    }

    private var ambientBackground: some View {
        LinearGradient(colors: nightMode
            ? [Color(red: 0.06, green: 0.09, blue: 0.16), Color(red: 0.12, green: 0.11, blue: 0.29), Color(red: 0.04, green: 0.04, blue: 0.05)]
            : [Color(red: 0.88, green: 0.91, blue: 1.0), Color(red: 0.95, green: 0.96, blue: 0.98), Color(red: 0.86, green: 0.92, blue: 1.0)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }

    private var portraitTabRoot: some View {
        TabView(selection: $selectedTab) {
            VStack(spacing: 0) {
                topBar
                home
            }
            .background(ambientBackground)
            .tabItem { Label("Главная", systemImage: "house.fill") }
            .tag(0)

            VStack(spacing: 0) {
                topBar
                maps
            }
            .background(ambientBackground)
            .tabItem { Label("Карты", systemImage: "map.fill") }
            .tag(1)

            VStack(spacing: 0) {
                topBar
                mediaView(isLandscape: false)
            }
            .background(ambientBackground)
            .tabItem { Label("Музыка", systemImage: "music.note") }
            .tag(2)

            VStack(spacing: 0) {
                topBar
                phoneView(isLandscape: false)
            }
            .background(ambientBackground)
            .tabItem { Label("Телефон", systemImage: "phone.fill") }
            .tag(6)

            VStack(spacing: 0) {
                topBar
                diagnostics
            }
            .background(ambientBackground)
            .tabItem { Label("Авто", systemImage: "waveform.path.ecg") }
            .tag(3)

            VStack(spacing: 0) {
                topBar
                settings
            }
            .background(ambientBackground)
            .tabItem { Label("Ещё", systemImage: "slider.horizontal.3") }
            .tag(4)
        }
    }

    private func carPlayLandscapeRoot(size: CGSize) -> some View {
        ZStack {
            ambientBackground
            HStack(spacing: 0) {
                htmlDock
                    .frame(width: 76)
                    .background(Color.black.opacity(nightMode ? 0.35 : 0.04))
                Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1)
                Group {
                    switch selectedTab {
                    case 0: htmlHome
                    case 5: htmlDrawer
                    case 1: maps
                    case 2: htmlMusic
                    case 6: phoneView(isLandscape: true)
                    case 7: messagesView(isLandscape: true)
                    case 3: diagnostics
                    default: settings
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(selectedTab)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                .padding(.vertical, 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 1))
            .padding(8)
        }
    }

    private var htmlDock: some View {
        VStack(spacing: 7) {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                VStack(spacing: 3) {
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(batteryText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            dockIcon("location", tab: 1, colors: [.blue, .green])
            dockIcon("music.note", tab: 2, colors: [.pink, .red])
            dockIcon("phone", tab: 6, colors: [.green, .mint])
            Spacer(minLength: 0)
            Button { triggerVoiceAssistant() } label: {
                Image(systemName: "mic")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.primary.opacity(0.1)))
            }
            Button { switchTab(selectedTab == 5 ? 0 : 5) } label: {
                Image(systemName: selectedTab == 5 ? "rectangle.split.2x1" : "square.grid.2x2")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 48, height: 38)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color.primary.opacity(0.15)))
            }
        }
        .buttonStyle(CarPlayPressStyle(haptic: .light, scale: 0.9))
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
    }

    private var batteryText: String {
        let level = UIDevice.current.batteryLevel
        let link = obd.isConnected ? "OBD" : (obd.isDemoMode ? "DEMO" : "OFF")
        return level < 0 ? link : "\(link) · \(Int(level * 100))%"
    }

    private func appSquare(_ icon: String, colors: [Color], size: CGFloat) -> some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }

    private func dockIcon(_ icon: String, tab: Int, colors: [Color]) -> some View {
        Button { switchTab(tab) } label: {
            appSquare(icon, colors: colors, size: 46)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(selectedTab == tab ? 0.85 : 0), lineWidth: 2))
        }
    }

    private func switchTab(_ tab: Int) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            selectedTab = tab
        }
    }

    private func carPlayDockButton(icon: String, tint: Color, size: CGFloat, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if !isActive {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(tint.opacity(0.78))
                }
                Image(systemName: icon)
                    .font(.system(size: size * 0.40, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .liquidGlassActiveTab(isActive: isActive, in: dockNamespace, accent: tint)
        }
        .buttonStyle(CarPlayPressStyle(haptic: .light, scale: 0.86))
    }

    private var htmlDrawer: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Приложения").font(.system(size: 26, weight: .bold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 16) {
                drawerApp("Карты", "map", [.blue, .green]) { switchTab(1) }
                drawerApp("Музыка", "music.note", [.pink, .red]) { switchTab(2) }
                drawerApp("Телефон", "phone", [.green, .mint]) { switchTab(6) }
                drawerApp("Сообщения", "message", [.mint, .green]) { switchTab(7) }
                drawerApp("HUD", "speedometer", [.purple, .indigo]) { showHUD = true }
                drawerApp("Диагностика", "waveform.path.ecg", [.orange, .red]) { switchTab(3) }
                drawerApp("Голос", "mic", [.red, .pink]) { triggerVoiceAssistant() }
                drawerApp("Настройки", "gearshape", [.gray, Color(white: 0.3)]) { switchTab(4) }
                drawerApp("Автомобиль", "car", [.cyan, .blue]) { switchTab(0) }
            }
        }
        .padding(.horizontal, 22)
        .frame(maxHeight: .infinity)
    }

    private func drawerApp(_ title: String, _ icon: String, _ colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                appSquare(icon, colors: colors, size: 72)
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
            }
        }
        .buttonStyle(CarPlayPressStyle(haptic: .light))
    }

    private var htmlHome: some View {
        GeometryReader { geo in
            HStack(spacing: 10) {
                htmlMapCard.frame(width: (geo.size.width - 10) * 0.56)
                VStack(spacing: 10) {
                    htmlPlayerCard
                    HStack(spacing: 10) {
                        smallCard("СЕРВИС", value: obd.maintenanceItems.first.map { "\(max(0, $0.intervalKm - (obd.odometerKm - $0.lastDoneKm))) км" } ?? "—",
                                  detail: obd.maintenanceItems.first?.title ?? "Нет записей", color: .pink) { switchTab(4) }
                        smallCard("МОТОР", value: obd.coolant.map { "\(Int($0))°" } ?? "—",
                                  detail: (obd.voltage ?? obd.adapterVoltage).map { String(format: "Бортсеть %.1f В", $0) } ?? "Нет данных OBD", color: .cyan) { switchTab(3) }
                    }
                    .frame(height: 104)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private var htmlMapCard: some View {
        ZStack {
            Map(initialPosition: .userLocation(fallback: .automatic)) { UserAnnotation() }
            VStack {
                HStack {
                    Spacer()
                    VStack(spacing: 0) {
                        Text("\(Int((obd.speedKmh ?? gps.speedKmh).rounded()))").font(.system(size: 20, weight: .heavy))
                        Text("КМ/Ч").font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(.white))
                    .overlay(Circle().stroke(.red, lineWidth: 4))
                }
                Spacer()
                HStack {
                    Spacer()
                    Button { switchTab(1) } label: {
                        Label("Карта", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.primary.opacity(0.12)))
    }

    private var albumArt: some View {
        ZStack {
            LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image = media.artwork {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "opticaldisc").resizable().scaledToFit().padding(14).foregroundStyle(.white.opacity(0.9))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var trackInfo: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("СЕЙЧАС ИГРАЕТ").font(.system(size: 10, weight: .bold)).foregroundStyle(accent)
            Text(media.title).font(.system(size: 20, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
            Text(media.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var playerButtons: some View {
        HStack(spacing: 28) {
            Button { media.previousTrack() } label: { Image(systemName: "backward.end.fill").font(.system(size: 22)) }
            Button { media.togglePlayPause() } label: {
                Image(systemName: media.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(accent))
            }
            Button { media.nextTrack() } label: { Image(systemName: "forward.end.fill").font(.system(size: 22)) }
        }
        .foregroundStyle(.primary)
        .buttonStyle(CarPlayPressStyle(haptic: .light))
    }

    private var htmlPlayerCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                albumArt.frame(width: 70, height: 70)
                trackInfo
            }
            Spacer(minLength: 0)
            playerButtons
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .flatCard(cornerRadius: 24)
    }

    private var htmlMusic: some View {
        HStack(spacing: 24) {
            albumArt
            VStack(spacing: 22) {
                trackInfo
                playerButtons
                Button("Открыть YouTube Music") { media.openYouTubeMusic() }
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .padding(22)
        .flatCard(cornerRadius: 28)
        .padding(.horizontal, 16)
    }

    private func smallCard(_ title: String, value: String, detail: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                Text(value).font(.system(size: 22, weight: .heavy)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.6)
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .flatCard(cornerRadius: 22)
        }
        .buttonStyle(CarPlayPressStyle(haptic: .light))
    }

    private func carPlayTile(title: String, subtitle: String, icon: String, color: Color, iconBox: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: iconBox * 0.32, style: .continuous)
                        .fill(color.opacity(0.20))
                        .frame(width: iconBox, height: iconBox)
                    Image(systemName: icon)
                        .font(.system(size: iconBox * 0.44, weight: .semibold))
                        .foregroundStyle(color)
                }
                VStack(spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(8)
            .flatCard(cornerRadius: 20)
        }
        .buttonStyle(CarPlayPressStyle(haptic: .medium, scale: 0.93))
    }

    private var carPlaySplitDashboard: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    if let route = activeRoute {
                        MapPolyline(route.polyline)
                            .stroke(accent, lineWidth: 5)
                    }
                }
                .mapControls { MapUserLocationButton() }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )

                Button { switchTab(1) } label: {
                    Label("Открыть карту", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.72), in: Capsule())
                }
                .buttonStyle(CarPlayPressStyle())
                .padding(10)
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 10) {
                Button { showHUD = true } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Int((obd.speedKmh ?? gps.speedKmh).rounded()))")
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("км/ч · \(obd.estimatedGear)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 6) {
                            Text("ОЖ \(obd.coolant.map { "\(Int($0))°C" } ?? "—")")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(obd.isOverheating ? .red : .primary)
                            Text(obd.rpm.map { "\(Int($0)) RPM" } ?? "— RPM")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                            Text((obd.voltage ?? obd.adapterVoltage).map { String(format: "%.1fV", $0) } ?? "— V")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(obd.isVoltageAlert ? .red : .green)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .flatCard(cornerRadius: 22)
                }
                .buttonStyle(CarPlayPressStyle(haptic: .medium))

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        if let art = media.artwork {
                            Image(uiImage: art)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            Image(systemName: "music.note")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(accent.opacity(0.8), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.title)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .lineLimit(1)
                            Text(media.artist)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }

                    HStack(spacing: 24) {
                        Button { media.previousTrack() } label: { Image(systemName: "backward.fill").font(.system(size: 18)) }
                            .buttonStyle(CarPlayPressStyle())
                        Button { media.togglePlayPause() } label: {
                            Image(systemName: media.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(accent)
                        }
                        .buttonStyle(CarPlayPressStyle(haptic: .medium))
                        Button { media.nextTrack() } label: { Image(systemName: "forward.fill").font(.system(size: 18)) }
                            .buttonStyle(CarPlayPressStyle())
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .flatCard(cornerRadius: 22)
            }
            .frame(width: 260)
        }
    }

    private func phoneView(isLandscape: Bool) -> some View {
        let keys: [[String]] = [["1","2","3"],["4","5","6"],["7","8","9"],["*","0","#"]]
        return Group {
            if isLandscape {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        pageHeading("Телефон", subtitle: "Быстрые вызовы")
                        phoneContactRow("Экстренные службы", number: "112", icon: "staroflife.fill", color: .red)
                        phoneContactRow("Александр (СТО)", number: "+79001234567", icon: "wrench.and.screwdriver.fill", color: accent)
                        phoneContactRow("Эвакуатор Пенза", number: "+79007654321", icon: "car.fill", color: carPlayOrange)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 10) {
                        HStack {
                            Text(dialNumber.isEmpty ? "Введите номер" : dialNumber)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(dialNumber.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                            Spacer()
                            if !dialNumber.isEmpty {
                                Button { dialNumber.removeLast() } label: {
                                    Image(systemName: "delete.left.fill").font(.system(size: 18)).foregroundStyle(.secondary)
                                }.buttonStyle(CarPlayPressStyle())
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10).flatCard(cornerRadius: 16)

                        ForEach(keys, id: \.self) { row in
                            HStack(spacing: 10) {
                                ForEach(row, id: \.self) { digit in
                                    Button { dialNumber.append(digit) } label: {
                                        Text(digit).font(.system(size: 20, weight: .semibold, design: .rounded))
                                            .frame(maxWidth: .infinity, minHeight: 44).flatCard(cornerRadius: 14)
                                    }.buttonStyle(CarPlayPressStyle())
                                }
                            }
                        }
                        Button { placeCall(dialNumber) } label: {
                            Label("Позвонить", systemImage: "phone.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color(red: 0.14, green: 0.75, blue: 0.42), in: Capsule())
                        }.buttonStyle(CarPlayPressStyle(haptic: .medium)).disabled(dialNumber.isEmpty)
                    }
                    .frame(width: 280)
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        pageHeading("Телефон", subtitle: "Набор номера и быстрые контакты")
                        phoneContactRow("Экстренные службы", number: "112", icon: "staroflife.fill", color: .red)
                        phoneContactRow("Александр (СТО)", number: "+79001234567", icon: "wrench.and.screwdriver.fill", color: accent)
                        phoneContactRow("Эвакуатор Пенза", number: "+79007654321", icon: "car.fill", color: carPlayOrange)
                        HStack {
                            Text(dialNumber.isEmpty ? "Введите номер" : dialNumber)
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundStyle(dialNumber.isEmpty ? .secondary : .primary)
                            Spacer()
                            if !dialNumber.isEmpty {
                                Button { dialNumber.removeLast() } label: { Image(systemName: "delete.left.fill").foregroundStyle(.secondary) }
                            }
                        }.padding(.horizontal, 14).padding(.vertical, 12).flatCard(cornerRadius: 16)
                        ForEach(keys, id: \.self) { row in
                            HStack(spacing: 10) {
                                ForEach(row, id: \.self) { digit in
                                    Button { dialNumber.append(digit) } label: {
                                        Text(digit).font(.system(size: 22, weight: .semibold, design: .rounded))
                                            .frame(maxWidth: .infinity, minHeight: 54).flatCard(cornerRadius: 16)
                                    }.buttonStyle(CarPlayPressStyle())
                                }
                            }
                        }
                        Button { placeCall(dialNumber) } label: {
                            Label("Позвонить", systemImage: "phone.fill")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Color(red: 0.14, green: 0.75, blue: 0.42), in: Capsule())
                        }.buttonStyle(CarPlayPressStyle(haptic: .medium)).disabled(dialNumber.isEmpty)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
        }
    }

    private func phoneContactRow(_ name: String, number: String, icon: String, color: Color) -> some View {
        Button { placeCall(number) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 14, weight: .bold, design: .rounded))
                    Text(number).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "phone.fill").font(.system(size: 14)).foregroundStyle(Color(red: 0.14, green: 0.75, blue: 0.42))
            }.padding(12).flatCard(cornerRadius: 18)
        }.buttonStyle(CarPlayPressStyle())
    }

    private func placeCall(_ raw: String) {
        let cleaned = raw.filter { $0.isNumber || $0 == "+" }
        guard !cleaned.isEmpty, let url = URL(string: "tel://\(cleaned)") else { return }
        UIApplication.shared.open(url)
    }

    private func messagesView(isLandscape: Bool) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                pageHeading("Сообщения", subtitle: "Нажмите на сообщение для озвучки вслух")
                ForEach(messages.indices, id: \.self) { idx in
                    let msg = messages[idx]
                    Button {
                        messages[idx].unread = false
                        speech.speak("Сообщение от \(msg.sender): \(msg.text)")
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "message.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 40, height: 40).background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                if msg.unread {
                                    Circle().fill(Color.red).frame(width: 10, height: 10).offset(x: 3, y: -3)
                                }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(msg.sender).font(.system(size: 14, weight: .bold, design: .rounded))
                                    Spacer()
                                    Text(msg.time).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Text(msg.text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                            }
                            Image(systemName: "speaker.wave.2.fill").font(.system(size: 14)).foregroundStyle(accent)
                        }.padding(14).flatCard(cornerRadius: 18)
                    }.buttonStyle(CarPlayPressStyle())
                }
            }.padding(.horizontal, isLandscape ? 12 : 16).padding(.bottom, 16)
        }
    }

    private var voiceAssistantOverlay: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
                .onTapGesture { speech.stop(); withAnimation { showVoiceOverlay = false } }
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [accent, Color.purple.opacity(0.85), Color.clear], center: .center, startRadius: 10, endRadius: 56)).frame(width: 112, height: 112)
                    Image(systemName: "waveform").font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                }
                Text(voiceStatusText).font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 24)
                HStack(spacing: 12) {
                    Button { openGoogleAssistant() } label: {
                        Label("Открыть Ассистента", systemImage: "sparkles").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 10).background(accent, in: Capsule())
                    }.buttonStyle(CarPlayPressStyle())
                    Button { speech.stop(); withAnimation { showVoiceOverlay = false } } label: {
                        Text("Закрыть").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 10).background(Color.white.opacity(0.18), in: Capsule())
                    }.buttonStyle(CarPlayPressStyle())
                }
            }.padding(28).liquidGlassDock(cornerRadius: 30, accent: accent).padding(24)
        }
    }

    private func triggerVoiceAssistant() {
        let speed = Int((obd.speedKmh ?? gps.speedKmh).rounded())
        let coolant = obd.coolant.map { "\(Int($0)) градусов" } ?? "нет данных"
        let dtcText = obd.dtcCodes.isEmpty ? "ошибок нет" : "найдено ошибок: \(obd.dtcCodes.count)"
        let report = "Скорость \(speed) километров в час. Температура охлаждающей жидкости \(coolant). По диагностике \(dtcText)."
        voiceStatusText = report
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { showVoiceOverlay = true }
        speech.speak(report)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("VAZ DRIVE · 2114 · M73").font(.system(size: 13, weight: .bold, design: .rounded))
                Text(obd.isDemoMode ? "DEMO ON" : (obd.isConnected ? "OBD LIVE" : "OFFLINE"))
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(obd.isDemoMode || obd.isConnected ? accent : .secondary)
            }
            Spacer()
            Button { triggerVoiceAssistant() } label: {
                Image(systemName: "waveform.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(accent).padding(8).flatCard(cornerRadius: 999)
            }.buttonStyle(.plain)
            Button { withAnimation(.easeInOut(duration: 0.25)) { nightMode.toggle() } } label: {
                Image(systemName: nightMode ? "sun.max.fill" : "moon.fill").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(nightMode ? .yellow : accent).padding(9).flatCard(cornerRadius: 999)
            }.buttonStyle(.plain)
            Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { obd.toggleDemoMode() } } label: {
                HStack(spacing: 5) {
                    Circle().fill(obd.isDemoMode ? accent : .secondary.opacity(0.4)).frame(width: 7, height: 7)
                    Text("DEMO").font(.system(size: 10, weight: .bold, design: .rounded))
                }.padding(.horizontal, 11).padding(.vertical, 8).flatCard(cornerRadius: 999)
            }.buttonStyle(.plain)
        }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
    }

    private var home: some View {
        let profiles = driveProfileList
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        Text(Date.now.formatted(date: .omitted, time: .shortened)).font(.system(size: 40, weight: .regular, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    Image(systemName: "car.side.fill").font(.system(size: 54)).foregroundStyle(.primary.opacity(0.75))
                }.padding(16).flatCard(cornerRadius: 22)

                HStack(spacing: 10) {
                    shortcut("Карты", icon: "map.fill") { selectedTab = 1 }
                    shortcut("Музыка", icon: "waveform") { selectedTab = 2 }
                    shortcut("Авто", icon: "waveform.path.ecg") { selectedTab = 3 }
                    shortcut("HUD", icon: "speedometer") { showHUD = true }
                }

                HStack(spacing: 6) {
                    // ИСПРАВЛЕНО: Range-литерал 0..<count
                    ForEach(0..<profiles.count, id: \.self) { idx in
                        let profile = profiles[idx]
                        let active = obd.activeProfile == profile
                        Button { withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { obd.setProfile(profile) } } label: {
                            Text(profile.rawValue).font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(Capsule().fill(active ? accent : Color.clear)).foregroundStyle(active ? .white : .primary.opacity(0.72))
                        }.buttonStyle(.plain)
                    }
                }.padding(4).flatCard(cornerRadius: 999)

                vehicleCard

                HStack(spacing: 10) {
                    infoCard("GPS скорость", value: "\(Int(gps.speedKmh)) км/ч", detail: gps.statusText, icon: "location.north.circle.fill")
                    infoCard("Расход / Запас", value: obd.instantFuelL100km.map { String(format: "%.1f л", $0) } ?? "—", detail: obd.estimatedRangeKm.map { "~\($0) км" } ?? "Бак 43 л", icon: "fuelpump.fill")
                }

                HStack(spacing: 10) {
                    Button { obd.toggleZeroToHundred() } label: {
                        infoCard("Разгон 0–100", value: obd.zeroToHundredResult.map { String(format: "%.2f с", $0) } ?? (obd.zeroToHundredRunning ? "Замер…" : "Старт"), detail: "Нажмите для замера", icon: "timer")
                    }.buttonStyle(.plain)
                    infoCard("Смесь STFT+LTFT", value: obd.stftPct != nil ? "OK" : "—", detail: obd.fuelTrimSummary, icon: "gauge.with.dots.needle.33percent")
                }

                Button { showSafety = true } label: {
                    Label("Безопасность за рулём", systemImage: "checkmark.shield").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 8).flatCard(cornerRadius: 999)
                }.buttonStyle(.plain).frame(maxWidth: .infinity)
            }.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 24)
        }
    }

    private var vehicleCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("СОСТОЯНИЕ АВТОМОБИЛЯ").font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
                    Text(obd.isOverheating ? "Внимание: перегрев ОЖ!" : (obd.isConnected ? "Данные в реальном времени" : (obd.isDemoMode ? "Симуляция датчиков активна" : "Ожидание подключения OBD")))
                        .font(.system(size: 12)).foregroundStyle(obd.isOverheating ? .red : .secondary)
                }
                Spacer()
                Text(obd.isConnected ? "LIVE" : (obd.isDemoMode ? "LIVE DEMO" : "IDLE"))
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(obd.isConnected || obd.isDemoMode ? accent : .secondary)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(Color.primary.opacity(0.06), in: Capsule())
            }
            HStack(spacing: 8) {
                ringMetric("ОЖ", value: obd.coolant.map { "\(Int($0))°C" } ?? "—", progress: ((obd.coolant ?? 0) - 40) / 80.0, icon: "thermometer.medium")
                ringMetric("Обороты", value: obd.rpm.map { "\(Int($0))" } ?? "—", progress: (obd.rpm ?? 0) / 7000.0, icon: "gauge.with.needle")
                ringMetric("Скорость", value: obd.speedKmh.map { "\(Int($0)) км/ч" } ?? "—", progress: (obd.speedKmh ?? 0) / 200.0, icon: "speedometer")
                ringMetric("Бортсеть", value: (obd.voltage ?? obd.adapterVoltage).map { String(format: "%.1fV", $0) } ?? "—", progress: ((obd.voltage ?? obd.adapterVoltage ?? 12) - 10) / 6.0, icon: "bolt.fill")
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
                Text(obd.statusText).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button {
                    if obd.isConnected { obd.disconnect() } else { obd.startScan(); showDevicePicker = true }
                } label: {
                    Text(obd.isConnected ? "ОТКЛ." : (obd.isScanning ? "ПОИСК…" : "НАЙТИ ELM"))
                        .font(.system(size: 10, weight: .bold)).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(accent, in: Capsule()).foregroundStyle(.white)
                }.disabled(obd.isScanning)
            }
        }.padding(16).flatCard(cornerRadius: 24)
    }

    private func ringMetric(_ title: String, value: String, progress: Double, icon: String) -> some View {
        let clamped = min(max(progress, 0.08), 1.0)
        return VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 5)
                Circle().trim(from: 0.14, to: 0.14 + 0.72 * clamped)
                    .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(90))
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
            }.frame(width: 50, height: 50)
            Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
    }

    private var maps: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Поиск места или адреса…", text: $searchQuery).textInputAutocapitalization(.never).submitLabel(.search).onSubmit { performMapSearch(query: searchQuery) }
                    if !searchQuery.isEmpty {
                        Button { searchQuery = ""; searchResults = [] } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 12).padding(.vertical, 8).flatCard(cornerRadius: 14)
                Button { performMapSearch(query: searchQuery) } label: {
                    if isSearchingMap { ProgressView().frame(width: 40, height: 34) }
                    else { Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 34).background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                }.buttonStyle(CarPlayPressStyle()).disabled(searchQuery.trimmingCharacters(in: .whitespaces).isEmpty || isSearchingMap)
            }
            HStack(spacing: 8) {
                mapQuickButton("АЗС", icon: "fuelpump.fill", query: "АЗС")
                mapQuickButton("Мойка", icon: "drop.fill", query: "Автомойка")
                mapQuickButton("СТО", icon: "wrench.and.screwdriver.fill", query: "Автосервис")
                Button { openGoogleMaps(destination: selectedPlace) } label: {
                    Label("Я.Карты", systemImage: "location.fill").font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8).background(Color(red: 0.96, green: 0.25, blue: 0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }.buttonStyle(CarPlayPressStyle())
                if activeRoute != nil || !searchResults.isEmpty {
                    Button { activeRoute = nil; selectedPlace = nil; searchResults = []; mapErrorText = nil } label: {
                        Label("Сброс", systemImage: "xmark").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 8).flatCard(cornerRadius: 14)
                    }.buttonStyle(CarPlayPressStyle())
                }
            }
            if let err = mapErrorText {
                Text(err).font(.system(size: 11, weight: .medium)).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            }
            ZStack(alignment: .bottom) {
                GoogleMapView(userCoordinate: gps.coordinate, centerOnUserTrigger: mapRecenterTrigger, searchQuery: searchQuery)
                    .overlay(alignment: .topTrailing) {
                        Button { mapRecenterTrigger += 1 } label: {
                            Image(systemName: "location.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 38, height: 38).background(Color.black.opacity(0.65), in: Circle())
                        }.padding(12)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                if let place = selectedPlace {
                    inAppRouteCard(for: place).padding(10)
                } else if let route = activeRoute {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").font(.system(size: 20)).foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Маршрут построен").font(.system(size: 12, weight: .bold))
                            Text(String(format: "%.1f км · ~%d мин", route.distance / 1000.0, max(1, Int(route.expectedTravelTime / 60.0)))).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Закрыть") { activeRoute = nil }.font(.system(size: 11, weight: .semibold)).foregroundStyle(carPlayOrange)
                    }.padding(12).flatCard(cornerRadius: 16).padding(10)
                }
            }.padding(.bottom, 6)
        }.padding(.horizontal, 10)
    }

    private func inAppRouteCard(for place: MKMapItem) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name ?? "Выбранное место").font(.system(size: 13, weight: .bold)).lineLimit(1)
                if let subtitle = place.placemark.title { Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Button { buildRoute(to: place) } label: {
                Label("Маршрут", systemImage: "car.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(accent, in: Capsule())
            }.buttonStyle(CarPlayPressStyle())
        }.padding(12).flatCard(cornerRadius: 16)
    }

    private func mapQuickButton(_ title: String, icon: String, query: String) -> some View {
        Button { searchQuery = query; performMapSearch(query: query) } label: {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 8).flatCard(cornerRadius: 14)
        }.buttonStyle(CarPlayPressStyle())
    }

    private func openGoogleAssistant() {
        if let url = URL(string: "google://"), UIApplication.shared.canOpenURL(url) { UIApplication.shared.open(url); return }
        if let webURL = URL(string: "https://ya.ru/") { UIApplication.shared.open(webURL) }
    }

    private func openGoogleMaps(destination: MKMapItem?) {
        var app = "comgooglemaps://"
        var web = "https://www.google.com/maps"
        if let c = destination?.placemark.coordinate {
            app += "?daddr=\(c.latitude),\(c.longitude)&directionsmode=driving"
            web += "/dir/?api=1&destination=\(c.latitude),\(c.longitude)&travelmode=driving"
        }
        if let url = URL(string: app), UIApplication.shared.canOpenURL(url) { UIApplication.shared.open(url); return }
        if let url = URL(string: web) { UIApplication.shared.open(url) }
    }

    private func performMapSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearchingMap = true; mapErrorText = nil; activeRoute = nil
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        let center = gps.coordinate ?? CLLocationCoordinate2D(latitude: 53.1959, longitude: 45.0183)
        request.region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12))
        MKLocalSearch(request: request).start { response, error in
            DispatchQueue.main.async {
                self.isSearchingMap = false
                if let error { self.mapErrorText = "Не удалось найти: \(error.localizedDescription)"; return }
                let items = response?.mapItems ?? []
                self.searchResults = items
                if let first = items.first {
                    self.selectedPlace = first
                    self.cameraPosition = .region(MKCoordinateRegion(center: first.placemark.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)))
                } else { self.mapErrorText = "Ничего не найдено по запросу «\(trimmed)»" }
            }
        }
    }

    private func buildRoute(to destination: MKMapItem) {
        let request = MKDirections.Request()
        let startCoord = gps.coordinate ?? CLLocationCoordinate2D(latitude: 53.1959, longitude: 45.0183)
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: startCoord))
        request.destination = destination
        request.transportType = .automobile
        mapErrorText = nil
        MKDirections(request: request).calculate { response, error in
            DispatchQueue.main.async {
                if let error { self.mapErrorText = "Ошибка маршрута: \(error.localizedDescription)"; return }
                guard let route = response?.routes.first else { self.mapErrorText = "Маршрут не найден"; return }
                self.activeRoute = route
                let rect = route.polyline.boundingMapRect
                self.cameraPosition = .rect(rect.insetBy(dx: -rect.size.width * 0.2, dy: -rect.size.height * 0.2))
            }
        }
    }

    private func mediaView(isLandscape: Bool) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: isLandscape ? 10 : 14) {
                if isLandscape {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Медиасистема").font(.system(size: 20, weight: .bold, design: .rounded))
                            Text(media.authStatusText).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("Источник", selection: $media.provider) {
                            ForEach(MediaPlayerManager.SourceProvider.allCases) { p in Text(p.rawValue).tag(p) }
                        }.pickerStyle(.segmented).frame(maxWidth: 280).onChange(of: media.provider) { _, _ in media.syncNowPlaying() }
                    }
                    HStack(spacing: 24) {
                        if let art = media.artwork {
                            Image(uiImage: art).resizable().aspectRatio(contentMode: .fill).frame(width: 118, height: 118).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        } else {
                            Image(systemName: media.provider == .youtubeMusic ? "waveform.circle.fill" : "music.note").font(.system(size: 56)).foregroundStyle(accent)
                                .frame(width: 118, height: 118).background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(media.title).font(.system(size: 19, weight: .bold, design: .rounded)).lineLimit(1)
                                Text(media.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if media.provider == .youtubeMusic {
                                HStack(spacing: 10) {
                                    Button { media.openYouTubeMusic() } label: {
                                        Label("Подборки", systemImage: "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 10).background(accent, in: Capsule())
                                    }.buttonStyle(CarPlayPressStyle(haptic: .medium))
                                    Button { media.openYouTubeMusic(path: "charts") } label: {
                                        Text("Чарты").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 18).padding(.vertical, 10).flatCard(cornerRadius: 999)
                                    }.buttonStyle(CarPlayPressStyle())
                                }
                            } else {
                                HStack(spacing: 28) {
                                    Button { media.previousTrack() } label: { Image(systemName: "backward.fill").font(.system(size: 22)) }.buttonStyle(CarPlayPressStyle())
                                    Button { media.togglePlayPause() } label: { Image(systemName: media.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 52)).foregroundStyle(accent) }.buttonStyle(CarPlayPressStyle(haptic: .medium))
                                    Button { media.nextTrack() } label: { Image(systemName: "forward.fill").font(.system(size: 22)) }.buttonStyle(CarPlayPressStyle())
                                }
                            }
                        }
                        Spacer()
                    }.padding(22).flatCard(cornerRadius: 24)
                } else {
                    pageHeading("Медиасистема", subtitle: media.authStatusText)
                    Picker("Источник", selection: $media.provider) {
                        ForEach(MediaPlayerManager.SourceProvider.allCases) { p in Text(p.rawValue).tag(p) }
                    }.pickerStyle(.segmented).onChange(of: media.provider) { _, _ in media.syncNowPlaying() }
                    VStack(spacing: 16) {
                        if let art = media.artwork {
                            Image(uiImage: art).resizable().aspectRatio(contentMode: .fill).frame(width: 112, height: 112).clipShape(RoundedRectangle(cornerRadius: 20))
                        } else {
                            Image(systemName: media.provider == .youtubeMusic ? "waveform.circle.fill" : "music.note").font(.system(size: 62)).foregroundStyle(accent)
                        }
                        VStack(spacing: 4) {
                            Text(media.title).font(.system(size: 17, weight: .bold))
                            Text(media.artist).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        if media.provider == .youtubeMusic {
                            HStack(spacing: 10) {
                                Button { media.openYouTubeMusic() } label: {
                                    Label("Подборки", systemImage: "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 11).background(accent, in: Capsule())
                                }
                                Button { media.openYouTubeMusic(path: "charts") } label: {
                                    Text("Чарты").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 11).flatCard(cornerRadius: 999)
                                }
                            }
                        } else {
                            HStack(spacing: 24) {
                                Button { media.previousTrack() } label: { Image(systemName: "backward.fill").font(.system(size: 20)) }
                                Button { media.togglePlayPause() } label: { Image(systemName: media.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 52)).foregroundStyle(accent) }
                                Button { media.nextTrack() } label: { Image(systemName: "forward.fill").font(.system(size: 20)) }
                            }.buttonStyle(.plain)
                        }
                    }.frame(maxWidth: .infinity).padding(24).flatCard(cornerRadius: 24)
                }
            }.padding(.horizontal, isLandscape ? 12 : 16).padding(.bottom, isLandscape ? 10 : 24)
        }
    }

    private var diagnostics: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    pageHeading("Диагностика", subtitle: "OBD-II · 15+ датчиков · Тест АКБ")
                    Button { showConsole = true } label: { Image(systemName: "terminal").padding(10).flatCard(cornerRadius: 12) }.buttonStyle(CarPlayPressStyle())
                }
                vehicleCard
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ТЕСТ ГЕНЕРАТОРА И АКБ").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        Spacer()
                        Button("Запустить тест") { obd.sendRawCommand("ATRV") }
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                    }
                    Text(obd.batteryTestResult).font(.system(size: 12, weight: .medium))
                }.padding(16).flatCard(cornerRadius: 22)
                if !obd.history.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("ГРАФИКИ ОЖ И ОБОРОТОВ").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        Chart(obd.history) { s in LineMark(x: .value("t", s.time), y: .value("ОЖ", s.coolant)).foregroundStyle(.orange).interpolationMethod(.catmullRom) }.frame(height: 95)
                        Chart(obd.history) { s in
                            AreaMark(x: .value("t", s.time), y: .value("RPM", s.rpm)).foregroundStyle(accent.opacity(0.18))
                            LineMark(x: .value("t", s.time), y: .value("RPM", s.rpm)).foregroundStyle(accent).interpolationMethod(.catmullRom)
                        }.frame(height: 95)
                    }.padding(16).flatCard(cornerRadius: 22)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("ДАТЧИКИ ЭБУ").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    diagnosticRow("Температура ОЖ (0105)", obd.coolant.map { "\(Int($0)) °C" } ?? "—")
                    diagnosticRow("Обороты (010C)", obd.rpm.map { "\(Int($0)) об/мин" } ?? "—")
                    diagnosticRow("Скорость OBD (010D)", obd.speedKmh.map { "\(Int($0)) км/ч" } ?? "—")
                    diagnosticRow("Нагрузка двигателя (0104)", obd.engineLoadPct.map { String(format: "%.1f %%", $0) } ?? "—")
                    diagnosticRow("Дроссель TPS (0111)", obd.throttlePct.map { String(format: "%.1f %%", $0) } ?? "—")
                    diagnosticRow("Воздух IAT (010F)", obd.intakeTempC.map { "\(Int($0)) °C" } ?? "—")
                    diagnosticRow("Давление MAP (010B)", obd.mapKpa.map { "\(Int($0)) кПа" } ?? "—")
                    diagnosticRow("УОЗ (010E)", obd.timingAdvanceDeg.map { String(format: "%.1f°", $0) } ?? "—")
                    diagnosticRow("MAF (0110)", obd.mafGs.map { String(format: "%.2f г/с", $0) } ?? "—")
                    diagnosticRow("STFT (0106)", obd.stftPct.map { String(format: "%.1f %%", $0) } ?? "—")
                    diagnosticRow("LTFT (0107)", obd.ltftPct.map { String(format: "%.1f %%", $0) } ?? "—")
                    diagnosticRow("Топливо (012F)", obd.fuelLevelPct.map { "\(Int($0)) %" } ?? "—")
                    diagnosticRow("Время работы (011F)", obd.runTimeSec.map { "\($0 / 60)м \($0 % 60)с" } ?? "—")
                    diagnosticRow("Напряжение ЭБУ (0142)", obd.voltage.map { String(format: "%.2f V", $0) } ?? "—")
                    diagnosticRow("Напряжение адаптера (ATRV)", obd.adapterVoltage.map { String(format: "%.2f V", $0) } ?? "—")
                }.padding(16).flatCard(cornerRadius: 22)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ПОЕЗДКА И СТАТИСТИКА").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        Spacer()
                        Button("Сбросить") { obd.resetTripStats() }.font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                    }
                    diagnosticRow("Пробег за поездку", String(format: "%.2f км", obd.tripDistanceKm))
                    diagnosticRow("Макс. скорость", "\(Int(obd.tripMaxSpeed)) км/ч")
                    diagnosticRow("Макс. обороты", "\(Int(obd.tripMaxRpm)) RPM")
                    diagnosticRow("Макс. ОЖ", "\(Int(obd.tripMaxCoolant)) °C")
                    diagnosticRow("Мин. напряжение", obd.tripMinVoltage < 90 ? String(format: "%.2f V", obd.tripMinVoltage) : "—")
                }.padding(16).flatCard(cornerRadius: 22)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("КОДЫ ОШИБОК (DTC)").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        Spacer()
                        Button("Считать") { obd.readDTCs() }.font(.system(size: 11, weight: .semibold))
                        Button("Сбросить") { obd.clearDTCs() }.font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                    }
                    if obd.dtcCodes.isEmpty {
                        Text("Ошибок не обнаружено").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        ForEach(obd.dtcCodes, id: \.self) { code in
                            HStack(alignment: .top) {
                                Text(code).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(.orange)
                                Text(dtcDescription(code)).font(.system(size: 12))
                            }
                        }
                    }
                }.padding(16).flatCard(cornerRadius: 22)
            }.padding(.horizontal, 14).padding(.bottom, 24)
        }
    }

    private func dtcDescription(_ code: String) -> String {
        let known = [
            "P0102": "Низкий сигнал датчика расхода воздуха",
            "P0103": "Высокий сигнал датчика расхода воздуха",
            "P0117": "Низкий сигнал датчика температуры ОЖ",
            "P0118": "Высокий сигнал датчика температуры ОЖ",
            "P0122": "Низкий сигнал датчика дросселя",
            "P0123": "Высокий сигнал датчика дросселя",
            "P0130": "Неисправность датчика кислорода",
            "P0171": "Бедная смесь",
            "P0172": "Богатая смесь",
            "P0300": "Случайные пропуски зажигания",
            "P0335": "Неисправность датчика коленвала",
            "P0420": "Низкая эффективность катализатора",
            "P0562": "Низкое напряжение бортсети",
            "P0563": "Высокое напряжение бортсети"
        ]
        return known[code] ?? "Смотрите расшифровку по коду"
    }

    private var settings: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                pageHeading("Настройки и ТО", subtitle: "VAZ DRIVE · CarPlay Edition")
                VStack(alignment: .leading, spacing: 10) {
                    Text("АКЦЕНТНЫЙ ЦВЕТ CARPLAY").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(CarPlayAccent.allCases) { item in
                            let selected = accentRaw == item.rawValue
                            Button { withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { accentRaw = item.rawValue } } label: {
                                ZStack {
                                    Circle().fill(item.color).frame(width: 34, height: 34)
                                    if selected { Circle().stroke(Color.primary, lineWidth: 2.5).frame(width: 42, height: 42) }
                                }
                            }.buttonStyle(CarPlayPressStyle())
                        }
                        Spacer()
                    }
                }.padding(16).flatCard(cornerRadius: 22)
                VStack(spacing: 0) {
                    settingRow("Демо-режим", detail: obd.isDemoMode ? "Включён (эмуляция M73)" : "Выключен", icon: "sparkles") { obd.toggleDemoMode() }
                    Divider()
                    settingRow("Ночной антиблик", detail: nightMode ? "Тёмная тема включена" : "Светлая тема Apple", icon: nightMode ? "moon.fill" : "sun.max.fill") { nightMode.toggle() }
                    Divider()
                    settingRow("Консоль ELM327", detail: "Лог и ручные AT-команды", icon: "terminal") { showConsole = true }
                    Divider()
                    settingRow("Экспорт CSV лога", detail: "Скопировать телеметрию в буфер", icon: "doc.on.doc") { UIPasteboard.general.string = "status,rpm,coolant,speed\n\(obd.statusText),\(obd.rpm ?? 0),\(obd.coolant ?? 0),\(obd.speedKmh ?? 0)" }
                }.padding(.horizontal, 15).flatCard(cornerRadius: 22)
                VStack(alignment: .leading, spacing: 10) {
                    Text("ПОРОГИ ТРЕВОГ").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    HStack { Text("Перегрев ОЖ"); Spacer(); Text("\(Int(obd.overheatThreshold)) °C").monospacedDigit() }.font(.system(size: 12))
                    Slider(value: $obd.overheatThreshold, in: 90...108, step: 1).tint(accent)
                    Toggle("Автопереподключение BLE", isOn: $obd.autoReconnect).font(.system(size: 12)).tint(accent)
                }.padding(16).flatCard(cornerRadius: 22)
                VStack(alignment: .leading, spacing: 10) {
                    Text("ТРЕКЕР ТО (ОДОМЕТР \(obd.odometerKm) КМ)").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    ForEach(obd.maintenanceItems) { item in
                        let left = max(0, item.intervalKm - (obd.odometerKm - item.lastDoneKm))
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.system(size: 13, weight: .semibold))
                                Text("Осталось ~\(left) км").font(.system(size: 11)).foregroundStyle(left < 1000 ? .orange : .secondary)
                            }
                            Spacer()
                            Button("Готово") { obd.markMaintenanceDone(item) }.font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                        }
                    }
                }.padding(16).flatCard(cornerRadius: 22)
            }.padding(.horizontal, 14).padding(.bottom, 24)
        }
    }

    private var consoleSheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack {
                    TextField("Команда (например ATRV)", text: $customCommand).textFieldStyle(.roundedBorder)
                    Button("Отправить") { obd.sendRawCommand(customCommand) }.buttonStyle(.borderedProminent).tint(accent)
                }.padding(.horizontal)
                List(obd.consoleLogs.reversed(), id: \.self) { line in Text(line).font(.system(size: 11, design: .monospaced)) }
            }
            .navigationTitle("Консоль ELM327")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { showConsole = false } } }
        }
    }

    private func shortcut(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(accent)
                Text(title).font(.system(size: 11, weight: .semibold))
            }.frame(maxWidth: .infinity, minHeight: 74).flatCard(cornerRadius: 18)
        }.buttonStyle(.plain)
    }

    private func infoCard(_ title: String, value: String, detail: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 14, weight: .bold))
                Text(detail).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }.padding(13).flatCard(cornerRadius: 20)
    }

    private func pageHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 26, weight: .bold, design: .rounded))
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func diagnosticRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
        }
    }

    private func settingRow(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(accent).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary)
            }.padding(.vertical, 13)
        }.buttonStyle(.plain)
    }
}
