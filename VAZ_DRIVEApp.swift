import SwiftUI

@main
struct VAZ_DRIVEApp: App {
    @StateObject private var bluetooth = BluetoothOBDManager()
    @StateObject private var mediaPlayer = MediaPlayerManager()
    @StateObject private var gps = GPSLocationManager()
    @AppStorage("vazdrive.nightMode") private var nightMode = false

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environmentObject(bluetooth)
                .environmentObject(mediaPlayer)
                .environmentObject(gps)
                .preferredColorScheme(nightMode ? .dark : .light)
        }
    }
}
