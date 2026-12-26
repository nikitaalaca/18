import SwiftUI
import WebKit
import CoreLocation

struct GoogleMapView: UIViewRepresentable {
    var userCoordinate: CLLocationCoordinate2D?
    var centerOnUserTrigger: Int
    var searchQuery: String = ""

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = true
        webView.isOpaque = false
        webView.backgroundColor = .clear

        let url = buildURL(coord: userCoordinate, query: searchQuery)
        context.coordinator.lastQuery = searchQuery
        context.coordinator.lastTrigger = centerOnUserTrigger
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let queryChanged = (context.coordinator.lastQuery != searchQuery)
        let triggerChanged = (context.coordinator.lastTrigger != centerOnUserTrigger)
        if queryChanged || triggerChanged {
            context.coordinator.lastQuery = searchQuery
            context.coordinator.lastTrigger = centerOnUserTrigger
            let url = buildURL(coord: userCoordinate, query: searchQuery)
            uiView.load(URLRequest(url: url))
        }
    }

    private func buildURL(coord: CLLocationCoordinate2D?, query: String) -> URL {
        let c = coord ?? CLLocationCoordinate2D(latitude: 53.1959, longitude: 45.0183)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var components: URLComponents
        if trimmed.isEmpty {
            components = URLComponents(string: String(format: "https://www.google.com/maps/@%.6f,%.6f,14z", c.latitude, c.longitude))!
        } else {
            components = URLComponents(string: "https://www.google.com/maps/search/")!
            components.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: trimmed)]
        }
        return components.url ?? URL(string: "https://www.google.com/maps")!
    }

    class Coordinator {
        var lastQuery: String = ""
        var lastTrigger: Int = 0
    }
}
