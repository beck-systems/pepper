import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class AudioPlayerController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var loadedURL: URL? = nil
    @Published var canPlay: Bool = false

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func load(url: URL?) {
        stop()
        loadedURL = url
        canPlay = false
        duration = 0
        currentTime = 0

        guard let url else { return }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.prepareToPlay()
            player = p
            duration = p.duration
            canPlay = true
        } catch {
            // Video containers like .mp4/.mkv may not play directly in AVAudioPlayer,
            // though OpenAI Whisper + FFmpeg will still transcribe them cleanly.
            player = nil
            canPlay = false
        }
    }

    func togglePlay() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            timer?.invalidate()
            timer = nil
        } else {
            player.play()
            isPlaying = true
            startTimer()
        }
    }

    func seek(to seconds: Double, autoplay: Bool = false) {
        guard let player else { return }
        let clamped = max(0, min(player.duration, seconds))
        player.currentTime = clamped
        currentTime = clamped
        if autoplay && !player.isPlaying {
            player.play()
            isPlaying = true
            startTimer()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                self.isPlaying = player.isPlaying
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.currentTime = 0
            self?.timer?.invalidate()
            self?.timer = nil
        }
    }
}
