import Foundation
import Combine

// Extension добавляет свойства, которых не хватает в BluetoothOBDManager:
//   • batteryTestResult — текст для карточки «Тест генератора и АКБ»
//   • overheatThreshold  — порог перегрева ОЖ (Binding<Double> для Slider)
//   • autoReconnect      — тумблер автопереподключения BLE (Binding<Bool>)
//   • history            — массив сэмплов для графиков (Chart)
//
// ВАЖНО: если в вашем BluetoothOBDManager уже есть подобные свойства
// (например batteryStatus / overheatTemp / reconnect), удалите этот extension
// и переименуйте вызовы в DashboardView под существующие имена.

extension BluetoothOBDManager {

    // MARK: - Ключи UserDefaults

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

    // MARK: - Порог перегрева ОЖ (Binding<Double>)

    var overheatThreshold: Double {
        get { (UserDefaults.standard.object(forKey: Self.overheatThresholdKey) as? Double) ?? 98.0 }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.overheatThresholdKey)
            objectWillChange.send()
        }
    }

    // MARK: - Автопереподключение BLE (Binding<Bool>)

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

    // MARK: - История для графиков (Chart)

    /// Один сэмпл телеметрии для графиков.
    struct ChartSample: Identifiable {
        let id = UUID()
        let time: Date
        let coolant: Double
        let rpm: Double
    }

    /// Пока возвращает пустую историю — карточка «Графики ОЖ и оборотов»
    /// отрисуется только когда массив не пуст. Чтобы графики заработали,
    /// перенесите это свойство внутрь BluetoothOBDManager и наполняйте
    /// его при каждом обновлении данных (в updateFromPID или аналоге).
    var history: [ChartSample] { [] }
}
