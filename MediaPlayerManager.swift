import Foundation
import MediaPlayer
import UIKit
import Combine

@MainActor
final class MediaPlayerManager: ObservableObject {
    enum SourceProvider: String, CaseIterable, Identifiable {
        case youtubeMusic = "YouTube Music"
        case systemMusic = "Apple Music"
        var id: String { rawValue }
    }

    @Published var provider: SourceProvider = .youtubeMusic
    @Published var title = "YouTube Music"
    @Published var artist = "Быстрый запуск треков и подборок"
    @Published var isPlaying = false
    @Published var artwork: UIImage?
    @Published var authStatusText = "Внешнее приложение (URL-схема)"
    @Published var isAuthorized = false

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var isObserving = false

    init() {
        checkAuthorizationAndObserve()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func openYouTubeMusic(path: String = "") {
        let rawScheme = "youtubemusic://\(path)"
        if let url = URL(string: rawScheme), UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }
        if let webURL = URL(string: "https://music.youtube.com/\(path)") {
            UIApplication.shared.open(webURL)
        }
    }

    func requestAccessAndRefresh() {
        MPMediaLibrary.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                self.updateAuthState(status)
                if status == .authorized {
                    self.startObservingIfNeeded()
                    self.syncNowPlaying()
                }
            }
        }
    }

    func checkAuthorizationAndObserve() {
        let status = MPMediaLibrary.authorizationStatus()
        updateAuthState(status)
        if status == .authorized {
            startObservingIfNeeded()
            syncNowPlaying()
        }
    }

    private func updateAuthState(_ status: MPMediaLibraryAuthorizationStatus) {
        switch status {
        case .authorized:
            isAuthorized = true
            authStatusText = "Apple Music подключён"
        case .notDetermined:
            isAuthorized = false
            authStatusText = "Для Apple Music нужен доступ"
        case .denied, .restricted:
            isAuthorized = false
            authStatusText = "Нет доступа к медиатеке"
        @unknown default:
            isAuthorized = false
            authStatusText = "Неизвестный статус"
        }
    }

    private func startObservingIfNeeded() {
        guard !isObserving else { return }
        isObserving = true
        player.beginGeneratingPlaybackNotifications()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlaybackChanged),
            name: .MPMusicPlayerControllerNowPlayingItemDidChange,
            object: player
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlaybackChanged),
            name: .MPMusicPlayerControllerPlaybackStateDidChange,
            object: player
        )
    }

    @objc private func handlePlaybackChanged() {
        Task { @MainActor in self.syncNowPlaying() }
    }

    func syncNowPlaying() {
        if provider == .youtubeMusic {
            title = "YouTube Music"
            artist = "Откройте приложение или свою подборку"
            artwork = nil
            isPlaying = false
            return
        }
        isPlaying = (player.playbackState == .playing)
        if let item = player.nowPlayingItem {
            title = item.title ?? "Без названия"
            artist = item.artist ?? "Неизвестный исполнитель"
            artwork = item.artwork?.image(at: CGSize(width: 240, height: 240))
        } else {
            title = isAuthorized ? "Музыка не выбрана" : "Нет доступа к медиатеке"
            artist = isAuthorized ? "Запустите трек в Apple Music" : "Нажмите «Разрешить доступ»"
            artwork = nil
        }
    }

    func togglePlayPause() {
        if provider == .youtubeMusic { openYouTubeMusic(); return }
        guard isAuthorized else { requestAccessAndRefresh(); return }
        if player.playbackState == .playing { player.pause() }
        else { player.prepareToPlay(); player.play() }
        syncNowPlaying()
    }

    func nextTrack() {
        if provider == .youtubeMusic { openYouTubeMusic(); return }
        guard isAuthorized else { requestAccessAndRefresh(); return }
        player.skipToNextItem()
        syncNowPlaying()
    }

    func previousTrack() {
        if provider == .youtubeMusic { openYouTubeMusic(); return }
        guard isAuthorized else { requestAccessAndRefresh(); return }
        player.skipToPreviousItem()
        syncNowPlaying()
    }
}
