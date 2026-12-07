import SwiftUI
import AVFoundation
import AppKit

/* ============================================================
   Audio playback for note audio blocks
   ============================================================ */

enum AudioSource {
    /// Resolve a media pointer or data URL to a playable file URL.
    static func fileURL(for src: String) -> URL? {
        if src.hasPrefix(MediaStore.prefix) {
            return MediaStore.shared.fileFor(src)
        }
        if src.hasPrefix("data:"), let comma = src.firstIndex(of: ",") {
            let meta = src[..<comma].lowercased()
            let payload = String(src[src.index(after: comma)...])
            guard let data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]) else { return nil }
            let ext: String
            if meta.contains("audio/mp4") || meta.contains("audio/mpeg") { ext = "m4a" }
            else if meta.contains("audio/wav") { ext = "wav" }
            else { ext = "aac" }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mynote-audio", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(UUID().uuidString + "." + ext)
            do { try data.write(to: url); return url } catch { return nil }
        }
        if src.hasPrefix("http"), let url = URL(string: src) { return url }
        let url = URL(fileURLWithPath: src)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

final class AudioPlaybackController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var currentSource: String?

    func toggle(_ src: String) {
        if currentSource != src {
            stop()
            currentSource = src
            guard let url = AudioSource.fileURL(for: src) else { return }
            player = try? AVAudioPlayer(contentsOf: url)
            player?.delegate = self
            duration = player?.duration ?? 0
        }
        guard let player = player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            stopTimer()
        } else {
            player.play()
            isPlaying = true
            startTimer()
        }
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
        progress = 0
        duration = 0
        currentSource = nil
        stopTimer()
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self, let player = self.player else { return }
            if player.duration > 0 { self.progress = player.currentTime / player.duration }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        progress = 0
        stopTimer()
    }
}

struct AudioPlayerRow: View {
    var src: String
    var onDelete: (() -> Void)?
    @StateObject private var controller = AudioPlaybackController()
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 9) {
            Button {
                controller.toggle(src)
            } label: {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(c.accentStrong)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(c.accentSoft))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text("Rekaman audio").font(.system(size: 12, weight: .medium)).foregroundStyle(c.text2)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(c.borderStrong)
                        Capsule().fill(c.accent)
                            .frame(width: CGFloat(max(0, min(1, controller.progress))) * geo.size.width)
                    }
                }
                .frame(height: 4)
            }
            if controller.duration > 0 {
                Text(formatDuration(Int(controller.duration)))
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(c.text3)
            }
            if let onDelete = onDelete {
                AppIconButton(icon: "trash", label: "Hapus rekaman", size: 26, action: onDelete)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(c.surface2))
        .onDisappear { controller.stop() }
    }
}
