import Foundation
import Combine

extension BluetoothOBDManager {

    private static let overheatThresholdKey = "vazdrive.overheatThreshold"
    private static let autoReconnectKey     = "vazdrive.autoReconnect"

    // MARK: - Тест АКБ / генератора

    var batteryTestResult: String {
        guard let v = voltage ?? adapterVoltage else {
            return "Нет данных о напряжении. Запустите тест (ATRV)."
        }
        if v < 11.8 {
            return String(format: "АКБ разряжена: %.1f В — требуется зарядка", v)
        }
        if v < 12.6 {
            return String(format: "Напряжение ниже нормы: %.1f В", v)
        }
        if v <= 14.8 {
            return String(format: "Норма: %.1f В — генератор и АКБ в порядке", v)
        }
        return String(format: "Перенапряжение: %.1f В — проверьте регулятор", v)
    }

    // MARK: - Порог перегрева ОЖ

    var overheatThreshold: Double {
        get { (UserDefaults.standard.object(forKey: Self.overheatThresholdKey) as? Double) ?? 98.0 }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.overheatThresholdKey)
            objectWillChange.send()
        }
    }

    // MARK: - Автопереподключение BLE

    var autoReconnect: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.autoReconnectKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: Self.autoReconnectKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.autoReconnectKey)
            objectWillChange.send()
        }
    }

    // MARK: - Время работы двигателя (PID 011F). Пока источника нет — nil.

    var runTimeSec: Int? { nil }

    // MARK: - История для графиков Chart

    struct ChartSample: Identifiable {
        let id = UUID()
        let time: Date
        let coolant: Double
        let rpm: Double
    }

    var history: [ChartSample] { [] }

    // MARK: - Сброс статистики поездки (заглушка)
    // Если в BluetoothOBDManager есть сеттеры для trip* — раскомментируйте тело.
    // Пока просто уведомляем UI, чтобы кнопка не падала и не была пустой.

    func resetTripStats() {
        objectWillChange.send()
    }
}
