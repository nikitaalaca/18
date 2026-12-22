import SwiftUI
import MapKit
import Charts

struct DashboardView: View {
    @EnvironmentObject private var obd: BluetoothOBDManager
    @EnvironmentObject private var media: MediaPlayerManager
    @EnvironmentObject private var gps: GPSLocationManager
    @AppStorage("vazdrive.nightMode") private var nightMode = false

    @State private var selectedTab = 0
    @State private var showSafety = false
    @State private var showHUD = false
    @State private var showConsole = false
    @State private var customCommand = "ATRV"
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 53.1959, longitude: 45.0183),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
    )

    private let accent = Color(red: 0.0, green: 0.48, blue: 1.0)
    var body: some View {
        let pageBg = nightMode ? Color(red: 0.04, green: 0.05, blue: 0.07) : Color(red: 0.955, green: 0.96, blue: 0.975)
        TabView(selection: $selectedTab) {
            VStack(spacing: 0) {
                topBar
                home
            }
            .background(pageBg.ignoresSafeArea())
            .tabItem { Label("Главная", systemImage: "house.fill") }
            .tag(0)

            VStack(spacing: 0) {
                topBar
                maps
            }
            .background(pageBg.ignoresSafeArea())
            .tabItem { Label("Карты", systemImage: "map.fill") }
            .tag(1)

            VStack(spacing: 0) {
                topBar
                mediaView
            }
            .background(pageBg.ignoresSafeArea())
            .tabItem { Label("Музыка", systemImage: "music.note") }
            .tag(2)

            VStack(spacing: 0) {
                topBar
                diagnostics
            }
            .background(pageBg.ignoresSafeArea())
            .tabItem { Label("Авто", systemImage: "waveform.path.ecg") }
            .tag(3)

            VStack(spacing: 0) {
                topBar
                settings
            }
            .background(pageBg.ignoresSafeArea())
            .tabItem { Label("Ещё", systemImage: "slider.horizontal.3") }
            .tag(4)
        }
        .tint(accent)
        .onAppear { gps.requestAndStart() }
        .fullScreenCover(isPresented: $showHUD) {
            HUDClusterView().environmentObject(obd).environmentObject(gps)
        }
        .sheet(isPresented: $showConsole) { consoleSheet }
        .alert("Безопасность", isPresented: $showSafety) {
            Button("Понятно", role: .cancel) { }
        } message: {
            Text("Используйте приложение только на стоянке. Не отвлекайтесь от дороги во время движения.")
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("VAZ DRIVE · 2114 · M73")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text(obd.isDemoMode ? "DEMO ON" : (obd.isConnected ? "OBD LIVE" : "OFFLINE"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(obd.isDemoMode || obd.isConnected ? accent : .secondary)
            }
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { nightMode.toggle() }
            } label: {
                Image(systemName: nightMode ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(nightMode ? .yellow : accent)
                    .padding(9).flatCard(cornerRadius: 999)
            }.buttonStyle(.plain)

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { obd.toggleDemoMode() }
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(obd.isDemoMode ? accent : .secondary.opacity(0.4)).frame(width: 7, height: 7)
                    Text("DEMO").font(.system(size: 10, weight: .bold, design: .rounded))
                }
                .padding(.horizontal, 11).padding(.vertical, 8).flatCard(cornerRadius: 999)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
    }

    private var home: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        Text(Date.now.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 40, weight: .regular, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    Image(systemName: "car.side.fill").font(.system(size: 54)).foregroundStyle(.primary.opacity(0.75))
                }
                .padding(16).flatCard(cornerRadius: 22)

                HStack(spacing: 10) {
                    shortcut("Карты", icon: "map.fill") { selectedTab = 1 }
                    shortcut("Музыка", icon: "waveform") { selectedTab = 2 }
                    shortcut("Авто", icon: "waveform.path.ecg") { selectedTab = 3 }
                    shortcut("HUD", icon: "speedometer") { showHUD = true }
                }

                HStack(spacing: 6) {
                    ForEach(DriveProfile.allCases) { profile in
                        let active = obd.activeProfile == profile
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { obd.setProfile(profile) }
                        } label: {
                            Text(profile.rawValue)
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(Capsule().fill(active ? accent : Color.clear))
                                .foregroundStyle(active ? .white : .primary.opacity(0.72))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(4).flatCard(cornerRadius: 999)

                vehicleCard

                // Сверка скорости GPS vs OBD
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
                    Label("Безопасность за рулём", systemImage: "checkmark.shield")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 8).flatCard(cornerRadius: 999)
                }
                .buttonStyle(.plain).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 24)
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
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(obd.isConnected || obd.isDemoMode ? accent : .secondary)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: Capsule())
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
                    obd.isConnected ? obd.disconnect() : obd.startScan()
                } label: {
                    Text(obd.isConnected ? "ОТКЛ." : (obd.isScanning ? "ПОИСК…" : "НАЙТИ ELM"))
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(accent, in: Capsule()).foregroundStyle(.white)
                }.disabled(obd.isScanning)
            }
        }
        .padding(16).flatCard(cornerRadius: 24)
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
        VStack(spacing: 12) {
            pageHeading("Карты", subtitle: "Навигация и быстрый поиск")
            HStack(spacing: 8) {
                mapQuickButton("АЗС", icon: "fuelpump.fill", query: "АЗС")
                mapQuickButton("Мойка", icon: "drop.fill", query: "Автомойка")
                mapQuickButton("СТО", icon: "wrench.and.screwdriver.fill", query: "Автосервис")
            }
            HStack(spacing: 8) {
                openNavApp("Apple Maps", scheme: "maps://")
                openNavApp("Яндекс Нави", scheme: "yandexnavi://")
                openNavApp("2ГИС", scheme: "dgis://")
            }
            Map(position: $cameraPosition) { UserAnnotation() }
                .mapControls { MapUserLocationButton(); MapCompass() }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                .padding(.bottom, 16)
        }.padding(.horizontal, 16)
    }

    private func mapQuickButton(_ title: String, icon: String, query: String) -> some View {
        Button {
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
            if let url = URL(string: "http://maps.apple.com/?q=\(encoded)") { UIApplication.shared.open(url) }
        } label: {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 10).flatCard(cornerRadius: 14)
        }.buttonStyle(.plain)
    }

    private func openNavApp(_ title: String, scheme: String) -> some View {
        Button {
            if let url = URL(string: scheme) { UIApplication.shared.open(url) }
        } label: {
            Text(title).font(.system(size: 10, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 8).flatCard(cornerRadius: 12)
        }.buttonStyle(.plain)
    }

    private var mediaView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                pageHeading("Медиасистема", subtitle: media.authStatusText)
                Picker("Источник", selection: $media.provider) {
                    ForEach(MediaPlayerManager.SourceProvider.allCases) { p in Text(p.rawValue).tag(p) }
                }
                .pickerStyle(.segmented)
                .onChange(of: media.provider) { _ in media.syncNowPlaying() }

                VStack(spacing: 16) {
                    if let art = media.artwork {
                        Image(uiImage: art).resizable().aspectRatio(contentMode: .fill).frame(width: 112, height: 112).clipShape(RoundedRectangle(cornerRadius: 20))
                    } else {
                        Image(systemName: media.provider == .yandexMusic ? "waveform.circle.fill" : "music.note").font(.system(size: 62)).foregroundStyle(accent)
                    }
                    VStack(spacing: 4) {
                        Text(media.title).font(.system(size: 17, weight: .bold))
                        Text(media.artist).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if media.provider == .yandexMusic {
                        HStack(spacing: 10) {
                            Button { media.openYandexMusic() } label: {
                                Label("Моя волна", systemImage: "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 16).padding(.vertical, 11).background(accent, in: Capsule())
                            }
                            Button { media.openYandexMusic(path: "chart") } label: {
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
                }
                .frame(maxWidth: .infinity).padding(24).flatCard(cornerRadius: 24)
            }.padding(.horizontal, 16).padding(.bottom, 24)
        }
    }

    private var diagnostics: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    pageHeading("Диагностика", subtitle: "OBD-II · 15+ датчиков · Тест АКБ")
                    Button { showConsole = true } label: { Image(systemName: "terminal").padding(10).flatCard(cornerRadius: 12) }.buttonStyle(.plain)
                }

                vehicleCard

                // Тест генератора и АКБ
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ТЕСТ ГЕНЕРАТОРА И АКБ").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        Spacer()
                        Button(obd.batteryTestRunning ? "Идёт замер…" : "Запустить тест") { obd.startBatteryTest() }
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent).disabled(obd.batteryTestRunning)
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
                        ForEach(obd.dtcCodes) { item in
                            HStack(alignment: .top) {
                                Text(item.code).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(.orange)
                                Text(item.description).font(.system(size: 12))
                            }
                        }
                    }
                }.padding(16).flatCard(cornerRadius: 22)
            }.padding(.horizontal, 16).padding(.bottom, 24)
        }
    }

    private var settings: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                pageHeading("Настройки и ТО", subtitle: "VAZ DRIVE · v1.6")
                VStack(spacing: 0) {
                    settingRow("Демо-режим", detail: obd.isDemoMode ? "Включён (эмуляция M73)" : "Выключен", icon: "sparkles") { obd.toggleDemoMode() }
                    Divider()
                    settingRow("Ночной антиблик", detail: nightMode ? "Тёмная тема включена" : "Светлая тема Apple", icon: nightMode ? "moon.fill" : "sun.max.fill") { nightMode.toggle() }
                    Divider()
                    settingRow("Консоль ELM327", detail: "Лог и ручные AT-команды", icon: "terminal") { showConsole = true }
                    Divider()
                    settingRow("Экспорт CSV лога", detail: "Скопировать телеметрию в буфер", icon: "doc.on.doc") { UIPasteboard.general.string = obd.exportCSV() }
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
            }.padding(.horizontal, 16).padding(.bottom, 24)
        }
    }

    private var consoleSheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack {
                    TextField("Команда (например ATRV)", text: $customCommand).textFieldStyle(.roundedBorder)
                    Button("Отправить") { obd.sendCustomCommand(customCommand) }.buttonStyle(.borderedProminent).tint(accent)
                }.padding(.horizontal)
                List(obd.consoleLog.reversed(), id: \.self) { line in Text(line).font(.system(size: 11, design: .monospaced)) }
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
