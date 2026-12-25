import Foundation
import Combine

// Расширение добавляет свойства, которых не хватает BluetoothOBDManager.
// batteryTestResult — текст для карточки «Тест генератора и АКБ».
// overheatThreshold — порог перегрева ОЖ, читается/пишется через UserDefaults,
// используется как Binding<Double> в Slider и как Double в Text.

extension BluetoothOBDManager {

    private static let overheatThresholdKey = "vazdrive.overheatThreshold"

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

    var overheatThreshold: Double {
        get {
            (UserDefaults.standard.object(forKey: Self.overheatThresholdKey) as? Double) ?? 98.0
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.overheatThresholdKey)
            objectWillChange.send()
        }
    }
}
