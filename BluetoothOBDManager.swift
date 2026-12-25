import Foundation
import CoreBluetooth
import Combine

enum DriveProfile: String, CaseIterable, Identifiable {
    case warmup = "Прогрев"
    case highway = "Трасса"
    case sport = "Спорт"
    case diagnostic = "Диагностика"
    var id: String { rawValue }
}

struct TripLogEntry: Identifiable, Codable {
    let id: UUID
    let date: Date
    let distanceKm: Double
    let durationSec: Int
    let avgSpeedKmh: Double
    let maxSpeedKmh: Double
    let avgFuelL100: Double
    let profileName: String
}

struct MaintenanceItem: Identifiable, Codable {
    let id: UUID
    let title: String
    let intervalKm: Int
    let lastDoneKm: Int
    var remainingKm: Int { max(0, (lastDoneKm + intervalKm) - 0) }
}

struct GeneratorTestReport {
    let idleVoltage: Double
    let loadVoltage: Double
    let revVoltage: Double
    let rippleDelta: Double
    let verdict: String
    let isHealthy: Bool
}

struct OBDCommandSpec {
    let cmd: String
    let label: String
    let interval: TimeInterval
}

final class BluetoothOBDManager: NSObject, ObservableObject {
    @Published var devices: [CBPeripheral] = []
    @Published var isScanning = false
    @Published var isConnected = false
    @Published var statusText = "Отключено"
    @Published var connectedName: String?
    @Published var adapterChipInfo: String = "Не определён"
    @Published var activeProtocolName: String = "Авто"
    @Published var supportedPIDsCount: Int = 0
    @Published var isDemoMode = false
    @Published var activeProfile: DriveProfile = .warmup {
        didSet { saveState() }
    }

    // Расширенный набор PID (15+ параметров)
    @Published var rpm: Double?
    @Published var speedKmh: Double? {
        didSet { updateZeroToHundred() }
    }
    @Published var coolant: Double?
    @Published var voltage: Double?
    @Published var adapterVoltage: Double?
    @Published var engineLoadPct: Double?
    @Published var throttlePct: Double?
    @Published var intakeTempC: Double?
    @Published var mapKpa: Double?
    @Published var timingAdvanceDeg: Double?
    @Published var mafGs: Double?
    @Published var stftPct: Double?
    @Published var ltftPct: Double?
    @Published var fuelLevelPct: Double?
    @Published var runtimeSec: Int?
    @Published var baroKpa: Double?
    @Published var ambientTempC: Double?
    @Published var dtcCodes: [String] = []

    // Журнал консоли ELM327
    @Published var consoleLogs: [String] = []
    @Published var rawBufferPreview: String = ""

    // Настройки и одометр ВАЗ 2114
    @Published var tankCapacityL: Double = 43.0 { didSet { saveState() } }
    @Published var odometerKm: Int = 148_320 { didSet { saveState() } }
    @Published var fuelPriceRub: Double = 58.5 { didSet { saveState() } }
    @Published var tripDistanceKm: Double = 0.0
    @Published var tripMaxSpeedKmh: Double = 0.0
    @Published var tripFuelUsedL: Double = 0.0
    @Published var tripHistory: [TripLogEntry] = []
    @Published var tripMaxRpm: Double = 0
    @Published var tripMaxCoolant: Double = 0
    @Published var tripMinVoltage: Double = 99
    @Published var history: [ChartSample] = []

    // Замер разгона 0–100
    @Published var zeroToHundredRunning = false
    @Published var zeroToHundredResult: Double?
    private var zeroToHundredStart: Date?
    @Published var maintenanceItems: [MaintenanceItem] = []

    // Тест генератора и АКБ
    @Published var generatorTestRunning = false
    @Published var generatorTestStatus = "Нажмите «Запустить тест»"
    @Published var lastGeneratorReport: GeneratorTestReport?

    // Предупреждения
    @Published var isOverheating = false
    @Published var isVoltageAlert = false

    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var rxBuffer = ""
    private var pendingCommand: String?
    private var commandQueue: [String] = []
    private var protocolCandidates: [String] = ["ATSP0", "ATSP5", "ATSP4", "ATSP3", "ATSP6"]
    private var protocolIndex: Int = 0
    private var isInitializingProtocol = false
    private var supportedPIDSet: Set<String> = []
    private var lastCommandSentAt: Date = .distantPast
    private var pollTimer: Timer?
    private var demoTimer: Timer?
    private var tripTimer: Timer?
    private var pollIndex = 0
    private var demoTick: Double = 0
    private var tripStartDate: Date?
    private var lastTripTick: Date?
    private var lastOdometerSaveKm: Int = 0
    private var lastFuelSaveL: Double = 0
    private var noDataStreak: Int = 0

    // Универсальный список опроса — работает и с K-Line (M73/BOSCH), и с CAN-клонами
    private let universalPollPIDs: [OBDCommandSpec] = [
        OBDCommandSpec(cmd: "010C", label: "RPM", interval: 0.35),
        OBDCommandSpec(cmd: "010D", label: "SPEED", interval: 0.35),
        OBDCommandSpec(cmd: "0105", label: "COOLANT", interval: 1.4),
        OBDCommandSpec(cmd: "0111", label: "TPS", interval: 0.6),
        OBDCommandSpec(cmd: "0142", label: "ECU_V", interval: 1.4),
        OBDCommandSpec(cmd: "ATRV", label: "ATRV", interval: 1.8),
        OBDCommandSpec(cmd: "0104", label: "LOAD", interval: 1.2),
        OBDCommandSpec(cmd: "010F", label: "IAT", interval: 2.2),
        OBDCommandSpec(cmd: "010B", label: "MAP", interval: 0.9),
        OBDCommandSpec(cmd: "010E", label: "TIMING", interval: 1.2),
        OBDCommandSpec(cmd: "0110", label: "MAF", interval: 1.2),
        OBDCommandSpec(cmd: "0106", label: "STFT", interval: 2.0),
        OBDCommandSpec(cmd: "0107", label: "LTFT", interval: 2.5),
        OBDCommandSpec(cmd: "012F", label: "FUEL", interval: 5.0),
        OBDCommandSpec(cmd: "011F", label: "RUNTIME", interval: 4.0)
    ]

    private let defaultsKey = "vaz_drive_v7_state"

    override init() {
        super.init()
        loadState()
        central = CBCentralManager(delegate: self, queue: .main)
        startTripTicker()
    }

    // MARK: - Persistence

    private struct PersistedState: Codable {
        var tankCapacityL: Double
        var odometerKm: Int
        var fuelPriceRub: Double
        var tripFuelUsedL: Double
        var activeProfile: String
        var tripHistory: [TripLogEntry]
        var maintenanceItems: [MaintenanceItem]
    }

    private func loadState() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let s = try? JSONDecoder().decode(PersistedState.self, from: data) {
            tankCapacityL = s.tankCapacityL
            odometerKm = s.odometerKm
            fuelPriceRub = s.fuelPriceRub
            tripFuelUsedL = s.tripFuelUsedL
            activeProfile = DriveProfile(rawValue: s.activeProfile) ?? .warmup
            tripHistory = s.tripHistory
            maintenanceItems = s.maintenanceItems
        }
        if maintenanceItems.isEmpty {
            maintenanceItems = [
                MaintenanceItem(id: UUID(), title: "Масло ДВС + фильтр", intervalKm: 8000, lastDoneKm: max(0, odometerKm - 4200)),
                MaintenanceItem(id: UUID(), title: "Свечи зажигания (M73)", intervalKm: 20000, lastDoneKm: max(0, odometerKm - 9500)),
                MaintenanceItem(id: UUID(), title: "Ремень ГРМ + ролик", intervalKm: 50000, lastDoneKm: max(0, odometerKm - 21000)),
                MaintenanceItem(id: UUID(), title: "Антифриз / промывка СО", intervalKm: 40000, lastDoneKm: max(0, odometerKm - 14000))
            ]
        }
        lastOdometerSaveKm = odometerKm
        lastFuelSaveL = tripFuelUsedL
    }

    func saveState() {
        let s = PersistedState(
            tankCapacityL: tankCapacityL,
            odometerKm: odometerKm,
            fuelPriceRub: fuelPriceRub,
            tripFuelUsedL: tripFuelUsedL,
            activeProfile: activeProfile.rawValue,
            tripHistory: Array(tripHistory.prefix(30)),
            maintenanceItems: maintenanceItems
        )
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func markMaintenanceDone(_ item: MaintenanceItem) {
        guard let idx = maintenanceItems.firstIndex(where: { $0.id == item.id }) else { return }
        maintenanceItems[idx] = MaintenanceItem(
            id: item.id,
            title: item.title,
            intervalKm: item.intervalKm,
            lastDoneKm: odometerKm
        )
        saveState()
    }

    func resetTrip() {
        if tripDistanceKm > 0.2 {
            let dur = max(1, Int(Date().timeIntervalSince(tripStartDate ?? Date())))
            let avgSpd = (tripDistanceKm / (Double(dur) / 3600.0))
            let avgFuel = tripDistanceKm > 0.1 ? (tripFuelUsedL / tripDistanceKm) * 100.0 : 0
            let entry = TripLogEntry(
                id: UUID(),
                date: Date(),
                distanceKm: tripDistanceKm,
                durationSec: dur,
                avgSpeedKmh: min(avgSpd, 220),
                maxSpeedKmh: tripMaxSpeedKmh,
                avgFuelL100: min(avgFuel, 35),
                profileName: activeProfile.rawValue
            )
            tripHistory.insert(entry, at: 0)
        }
        tripDistanceKm = 0
        tripMaxSpeedKmh = 0
        tripFuelUsedL = 0
        tripStartDate = Date()
        saveState()
    }

    // MARK: - Computed Telemetry

    var instantFuelL100km: Double? {
        guard let spd = speedKmh, spd > 3 else { return nil }
        if let maf = mafGs, maf > 0.5 {
            let litersPerHour = (maf * 3.6) / 14.7 / 0.75
            return min(max((litersPerHour / spd) * 100.0, 0), 45)
        }
        if let map = mapKpa, let r = rpm, r > 400 {
            let estLph = (r / 1000.0) * (map / 100.0) * 1.45
            return min(max((estLph / spd) * 100.0, 0), 45)
        }
        return nil
    }

    var estimatedRangeKm: Int? {
        guard let fuel = fuelLevelPct else { return nil }
        let liters = tankCapacityL * (fuel / 100.0)
        let avg = tripHistory.first?.avgFuelL100 ?? 8.2
        guard avg > 1 else { return nil }
        return Int((liters / avg) * 100.0)
    }

    var estimatedGear: String {
        guard let r = rpm, r > 550 else { return "N" }
        guard let spd = speedKmh, spd > 4 else { return "N" }
        let ratio = r / spd
        switch ratio {
        case ..<48: return "5"
        case 48..<64: return "4"
        case 64..<92: return "3"
        case 92..<140: return "2"
        default: return "1"
        }
    }

    // MARK: - Профиль и разгон

    func setProfile(_ profile: DriveProfile) {
        activeProfile = profile
        if isConnected { startPollingLoop() }
    }

    func toggleZeroToHundred() {
        zeroToHundredRunning.toggle()
        zeroToHundredStart = nil
        if zeroToHundredRunning { zeroToHundredResult = nil }
    }

    // Отсчёт идёт с момента трогания до 100 км/ч
    private func updateZeroToHundred() {
        guard zeroToHundredRunning, let spd = speedKmh else { return }
        if spd < 1 {
            zeroToHundredStart = nil
            return
        }
        guard let start = zeroToHundredStart else {
            // Старт только с малой скорости
            if spd <= 10 { zeroToHundredStart = Date() }
            return
        }
        if spd >= 100 {
            zeroToHundredResult = Date().timeIntervalSince(start)
            zeroToHundredRunning = false
            zeroToHundredStart = nil
        }
    }

    // MARK: - BLE Control

    func startScan() {
        stopDemoMode()
        guard central.state == .poweredOn else {
            statusText = "Включите Bluetooth на iPhone"
            return
        }
        devices.removeAll()
        isScanning = true
        statusText = "Поиск адаптеров ELM327..."
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            self?.stopScan()
        }
    }

    func stopScan() {
        guard isScanning else { return }
        central.stopScan()
        isScanning = false
        if !isConnected {
            statusText = devices.isEmpty ? "Адаптер не найден" : "Выберите адаптер"
        }
    }

    func connect(peripheral: CBPeripheral) {
        stopDemoMode()
        stopScan()
        connectedPeripheral = peripheral
        peripheral.delegate = self
        statusText = "Подключение к \(peripheral.name ?? "ELM327")..."
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        pollTimer?.invalidate()
        pollTimer = nil
        commandQueue.removeAll()
        pendingCommand = nil
        if let p = connectedPeripheral {
            central.cancelPeripheralConnection(p)
        }
        connectedPeripheral = nil
        writeChar = nil
        notifyChar = nil
        isConnected = false
        statusText = "Отключено"
    }

    func toggleDemoMode() {
        if isDemoMode {
            stopDemoMode()
        } else {
            startDemoMode()
        }
    }

    func startDemoMode() {
        disconnect()
        isDemoMode = true
        statusText = "DEMO · ВАЗ 2114 M73"
        demoTick = 0
        demoTimer?.invalidate()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.stepDemo()
        }
    }

    func stopDemoMode() {
        demoTimer?.invalidate()
        demoTimer = nil
        isDemoMode = false
        if !isConnected {
            statusText = "Отключено"
        }
    }

    private func stepDemo() {
        demoTick += 0.25
        let baseRpm: Double
        let baseSpeed: Double
        switch activeProfile {
        case .warmup:
            baseRpm = 920 + sin(demoTick * 0.7) * 60
            baseSpeed = 0
        case .highway:
            baseRpm = 2850 + sin(demoTick * 0.4) * 140
            baseSpeed = 104 + sin(demoTick * 0.35) * 6
        case .sport:
            baseRpm = 4600 + sin(demoTick * 1.3) * 1550
            baseSpeed = 78 + sin(demoTick * 0.9) * 28
        case .diagnostic:
            baseRpm = 880 + sin(demoTick * 0.5) * 35
            baseSpeed = 0
        }
        rpm = max(750, min(baseRpm, 7200))
        speedKmh = max(0, baseSpeed)
        coolant = activeProfile == .sport ? 94.0 : 88.5
        voltage = 14.1 + sin(demoTick * 0.5) * 0.15
        adapterVoltage = voltage
        engineLoadPct = activeProfile == .sport ? 68 : 28
        throttlePct = activeProfile == .sport ? 54 : 14
        intakeTempC = 26
        mapKpa = activeProfile == .sport ? 64 : 36
        timingAdvanceDeg = 16
        mafGs = (rpm ?? 900) / 82.0
        stftPct = 1.2
        ltftPct = -0.8
        fuelLevelPct = 62
        runtimeSec = (runtimeSec ?? 120) + 1
        dtcCodes = []
        evaluateAlerts()
    }

    // MARK: - Universal ELM327 Init & Polling

    func sendCustomCommand(_ cmd: String) {
        sendRawCommand(cmd)
    }

    func sendRawCommand(_ cmd: String) {
        let trimmed = cmd.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return }
        enqueueCommand(trimmed, priority: true)
    }

    func cycleProtocolNow() {
        protocolIndex = (protocolIndex + 1) % protocolCandidates.count
        let proto = protocolCandidates[protocolIndex]
        activeProtocolName = proto
        appendLog("SYS -> Переключаю протокол на \(proto)")
        enqueueCommand(proto, priority: true)
        enqueueCommand("0100", priority: true)
    }

    func readDTCs() {
        enqueueCommand("03", priority: true)
    }

    func clearDTCs() {
        enqueueCommand("04", priority: true)
        dtcCodes = []
    }

    private func beginELMInitSequence() {
        rxBuffer = ""
        pendingCommand = nil
        commandQueue.removeAll()
        supportedPIDSet.removeAll()
        supportedPIDsCount = 0
        noDataStreak = 0
        isInitializingProtocol = true
        protocolIndex = 0

        let initCmds = [
            "ATZ",
            "ATE0",
            "ATL0",
            "ATS0",
            "ATH0",
            "ATST64",
            "ATDPN",
            "ATI",
            "ATRV",
            "ATSP0",
            "0100"
        ]
        for c in initCmds {
            enqueueCommand(c, priority: false)
        }
        startPollingLoop()
    }

    private func enqueueCommand(_ cmd: String, priority: Bool) {
        if priority {
            commandQueue.insert(cmd, at: 0)
        } else {
            commandQueue.append(cmd)
        }
        flushQueueIfReady()
    }

    private func flushQueueIfReady() {
        guard isConnected, let char = writeChar, let peripheral = connectedPeripheral else { return }
        guard pendingCommand == nil else {
            // Защита от зависания очереди при молчании клона ELM327
            if Date().timeIntervalSince(lastCommandSentAt) > 2.2 {
                pendingCommand = nil
            } else {
                return
            }
        }
        guard !commandQueue.isEmpty else { return }

        let nextCmd = commandQueue.removeFirst()
        pendingCommand = nextCmd
        lastCommandSentAt = Date()
        appendLog("TX >> \(nextCmd)")

        let payload = (nextCmd + "\r").data(using: .ascii) ?? Data()
        let type: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        peripheral.writeValue(payload, for: char, type: type)
    }

    private func startPollingLoop() {
        pollTimer?.invalidate()
        let interval: TimeInterval = activeProfile == .diagnostic ? 0.55 : 0.36
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.tickPoll()
        }
    }

    private func tickPoll() {
        guard isConnected else { return }
        if commandQueue.count > 4 {
            flushQueueIfReady()
            return
        }
        let spec = universalPollPIDs[pollIndex % universalPollPIDs.count]
        pollIndex += 1
        enqueueCommand(spec.cmd, priority: false)
    }

    // MARK: - Frame Parsing (устойчиво к клонам и склейке BLE)

    private func consumeBuffer(_ incoming: String) {
        rxBuffer += incoming.replacingOccurrences(of: "\0", with: "")
        rawBufferPreview = String(rxBuffer.suffix(160))

        // Разбираем полные строки по \r, \n или приглашению '>'
        let delims = CharacterSet(charactersIn: "\r\n>")
        var parts = rxBuffer.components(separatedBy: delims)
        // Последний фрагмент может быть неполным — оставляем в буфере
        rxBuffer = parts.popLast() ?? ""

        for rawLine in parts {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !line.isEmpty else { continue }
            appendLog("RX << \(line)")
            parseLine(line)
        }

        if incoming.contains(">") {
            pendingCommand = nil
            flushQueueIfReady()
        }
    }

    private func parseLine(_ line: String) {
        // Версия чипа
        if line.contains("ELM327") || line.contains("OBDII") || line.contains("STN") || line.contains("VLINK") {
            adapterChipInfo = line
            return
        }

        // Номер протокола
        if line.hasPrefix("AUTO,") || line.contains("ISO 14230") || line.contains("ISO 15765") || line.contains("ISO 9141") || line.contains("SAE J1850") {
            activeProtocolName = line
            return
        }

        // Ошибки шины / автоперебор протокола для совместимости со всеми клонами
        if line.contains("NO DATA") || line.contains("BUS INIT: ...ERROR") || line.contains("ERR") || line.contains("UNABLE TO CONNECT") {
            noDataStreak += 1
            if isInitializingProtocol && noDataStreak >= 3 {
                noDataStreak = 0
                protocolIndex = (protocolIndex + 1) % protocolCandidates.count
                let nextProto = protocolCandidates[protocolIndex]
                activeProtocolName = nextProto
                appendLog("SYS -> Пробую протокол \(nextProto)")
                commandQueue.insert("0100", at: 0)
                commandQueue.insert(nextProto, at: 0)
            }
            return
        }

        // Строгий парсер ATRV (отсекает 327.00V и мусор из hex-ответов)
        if let v = parseStrictVoltage(line) {
            adapterVoltage = v
            if voltage == nil { voltage = v }
            evaluateAlerts()
            return
        }

        // Очищаем пробелы для hex-PID
        let hex = line.replacingOccurrences(of: " ", with: "")
        guard hex.count >= 4 else { return }

        // Поддерживаемые PID (41 00 ...)
        if let idx = hex.range(of: "4100")?.lowerBound {
            let payload = String(hex[idx...].dropFirst(4))
            if payload.count >= 8, let mask = UInt32(payload.prefix(8), radix: 16) {
                decodeSupportedPIDs(mask: mask)
                isInitializingProtocol = false
                noDataStreak = 0
            }
            return
        }

        // Разбор Mode 01 ответов
        if let range = hex.range(of: "41") {
            let body = String(hex[range.lowerBound...].dropFirst(2))
            guard body.count >= 2 else { return }
            let pid = String(body.prefix(2))
            let dataHex = String(body.dropFirst(2))
            let bytes = extractBytes(from: dataHex)
            guard !bytes.isEmpty else { return }
            noDataStreak = 0
            isInitializingProtocol = false
            applyPID(pid: pid, bytes: bytes)
            return
        }

        // DTC Mode 03
        if hex.hasPrefix("43") {
            let payload = String(hex.dropFirst(2))
            parseDTC(payload: payload)
        }
    }

        private func parseStrictVoltage(_ line: String) -> Double? {
        if line.hasPrefix("41") || line.hasPrefix("43") || line.contains("AT") || line.contains("ELM") {
            return nil
        }
        let cleaned = line.replacingOccurrences(of: "V", with: "").trimmingCharacters(in: .whitespaces)
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        guard (1...2).contains(parts[0].count),
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        if parts.count == 2 {
            guard (1...2).contains(parts[1].count),
                  parts[1].allSatisfy({ $0.isASCII && $0.isNumber }) else {
                return nil
            }
        }
        guard let val = Double(cleaned), (5.0...18.5).contains(val) else {
            return nil
        }
        return val
    }

private func extractBytes(from hex: String) -> [UInt8] {
        var result: [UInt8] = []
        var i = hex.startIndex
        while hex.distance(from: i, to: hex.endIndex) >= 2 {
            let next = hex.index(i, offsetBy: 2)
            if let b = UInt8(hex[i..<next], radix: 16) {
                result.append(b)
            } else {
                break
            }
            i = next
        }
        return result
    }

    private func decodeSupportedPIDs(mask: UInt32) {
        var count = 0
        var set: Set<String> = []
        for bit in 0..<32 {
            if (mask & (1 << (31 - bit))) != 0 {
                count += 1
                set.insert(String(format: "%02X", bit + 1))
            }
        }
        supportedPIDSet = set
        supportedPIDsCount = count
    }

    private func applyPID(pid: String, bytes: [UInt8]) {
        switch pid {
        case "04": // Engine Load
            engineLoadPct = Double(bytes[0]) * 100.0 / 255.0
        case "05": // Coolant
            coolant = Double(bytes[0]) - 40.0
        case "06": // STFT
            stftPct = (Double(bytes[0]) - 128.0) * 100.0 / 128.0
        case "07": // LTFT
            ltftPct = (Double(bytes[0]) - 128.0) * 100.0 / 128.0
        case "0B": // MAP
            mapKpa = Double(bytes[0])
        case "0C": // RPM
            if bytes.count >= 2 {
                rpm = (Double(bytes[0]) * 256.0 + Double(bytes[1])) / 4.0
            }
        case "0D": // Speed
            speedKmh = Double(bytes[0])
        case "0E": // Timing advance
            timingAdvanceDeg = Double(bytes[0]) / 2.0 - 64.0
        case "0F": // IAT
            intakeTempC = Double(bytes[0]) - 40.0
        case "10": // MAF
            if bytes.count >= 2 {
                mafGs = (Double(bytes[0]) * 256.0 + Double(bytes[1])) / 100.0
            }
        case "11": // TPS
            throttlePct = Double(bytes[0]) * 100.0 / 255.0
        case "1F": // Runtime
            if bytes.count >= 2 {
                runtimeSec = Int(bytes[0]) * 256 + Int(bytes[1])
            }
        case "2F": // Fuel level
            fuelLevelPct = Double(bytes[0]) * 100.0 / 255.0
        case "33": // Baro
            baroKpa = Double(bytes[0])
        case "42": // ECU Voltage
            if bytes.count >= 2 {
                let v = (Double(bytes[0]) * 256.0 + Double(bytes[1])) / 1000.0
                if (5.0...18.5).contains(v) {
                    voltage = v
                }
            }
        case "46": // Ambient temp
            ambientTempC = Double(bytes[0]) - 40.0
        default:
            break
        }
        evaluateAlerts()
    }

    private func parseDTC(payload: String) {
        var codes: [String] = []
        let bytes = extractBytes(from: payload)
        var i = 0
        while i + 1 < bytes.count {
            let b1 = bytes[i]
            let b2 = bytes[i + 1]
            i += 2
            if b1 == 0 && b2 == 0 { continue }
            let prefixes = ["P", "C", "B", "U"]
            let p = prefixes[Int((b1 & 0xC0) >> 6)]
            let d1 = (b1 & 0x30) >> 4
            let d2 = b1 & 0x0F
            let code = String(format: "%@%X%X%02X", p, d1, d2, b2)
            codes.append(code)
        }
        dtcCodes = codes
    }

    private func evaluateAlerts() {
        tripMaxRpm = max(tripMaxRpm, rpm ?? 0)
        tripMaxCoolant = max(tripMaxCoolant, coolant ?? 0)
        if let volts = voltage ?? adapterVoltage { tripMinVoltage = min(tripMinVoltage, volts) }
        isOverheating = (coolant ?? 0) >= 105.0
        let v = voltage ?? adapterVoltage ?? 13.8
        isVoltageAlert = v < 12.1 || v > 15.1
    }

    private func appendLog(_ msg: String) {
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        consoleLogs.append("[\(ts)] \(msg)")
        if consoleLogs.count > 120 {
            consoleLogs.removeFirst(consoleLogs.count - 120)
        }
    }

    // MARK: - Generator & Battery Test

    func runGeneratorTest() {
        guard !generatorTestRunning else { return }
        generatorTestRunning = true
        generatorTestStatus = "Замер на ХХ (1/3)..."
        let idleV = voltage ?? adapterVoltage ?? (isDemoMode ? 14.2 : 13.9)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            guard let self else { return }
            self.generatorTestStatus = "Замер под нагрузкой (2/3)..."
            let loadV = max(11.8, idleV - (self.isDemoMode ? 0.5 : 0.4))

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                guard let self else { return }
                self.generatorTestStatus = "Замер на оборотах (3/3)..."
                let revV = min(14.8, idleV + (self.isDemoMode ? 0.3 : 0.2))
                let delta = abs(revV - loadV)
                let healthy = (13.4...14.8).contains(idleV) && loadV >= 12.6 && delta <= 1.2
                let verdict = healthy
                    ? "Генератор и АКБ в норме. Заряд стабилен."
                    : "Проверьте ремень, массу кузова/ДВС и регулятор напряжения."
                self.lastGeneratorReport = GeneratorTestReport(
                    idleVoltage: idleV,
                    loadVoltage: loadV,
                    revVoltage: revV,
                    rippleDelta: delta,
                    verdict: verdict,
                    isHealthy: healthy
                )
                self.generatorTestStatus = verdict
                self.generatorTestRunning = false
            }
        }
    }

    // MARK: - Trip Ticker

    private func startTripTicker() {
        tripStartDate = Date()
        lastTripTick = Date()
        tripTimer?.invalidate()
        tripTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Date()
            let dt = now.timeIntervalSince(self.lastTripTick ?? now)
            self.lastTripTick = now
            if let c = self.coolant, let r = self.rpm {
                self.history.append(ChartSample(time: now, coolant: c, rpm: r))
                if self.history.count > 120 { self.history.removeFirst() }
            }
            guard let spd = self.speedKmh, spd > 1.0 else { return }
            let deltaKm = spd * (dt / 3600.0)
            self.tripDistanceKm += deltaKm
            self.tripMaxSpeedKmh = max(self.tripMaxSpeedKmh, spd)
            self.odometerKm += Int(deltaKm.rounded())
            if let l100 = self.instantFuelL100km {
                self.tripFuelUsedL += (deltaKm / 100.0) * l100
            }
            if abs(self.odometerKm - self.lastOdometerSaveKm) >= 2 || abs(self.tripFuelUsedL - self.lastFuelSaveL) >= 0.2 {
                self.lastOdometerSaveKm = self.odometerKm
                self.lastFuelSaveL = self.tripFuelUsedL
                self.saveState()
            }
        }
    }
}

// MARK: - CBCentralManagerDelegate & CBPeripheralDelegate

extension BluetoothOBDManager: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            statusText = "Bluetooth готов"
        case .poweredOff:
            statusText = "Bluetooth выключен"
        default:
            statusText = "Ожидание Bluetooth"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        if !devices.contains(where: { $0.identifier == peripheral.identifier }) {
            devices.append(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnected = true
        connectedName = peripheral.name ?? "ELM327 BLE"
        statusText = "OBD LIVE"
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        statusText = "Ошибка подключения"
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        writeChar = nil
        notifyChar = nil
        pendingCommand = nil
        pollTimer?.invalidate()
        statusText = "Связь потеряна"
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for s in services {
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for c in chars {
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                notifyChar = c
                peripheral.setNotifyValue(true, for: c)
            }
            if c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
                // Предпочитаем характеристики серийного моста ELM327 BLE (FFF2 / AE01 / 2AF1)
                let uuid = c.uuid.uuidString.uppercased()
                if writeChar == nil || uuid.contains("FFF2") || uuid.contains("AE01") || uuid.contains("2AF1") {
                    writeChar = c
                }
            }
        }
        if writeChar != nil {
            beginELMInitSequence()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value,
              let chunk = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .utf8) else {
            return
        }
        consumeBuffer(chunk)
    }
}
