import SwiftUI
import AVFoundation
import AppKit

/* ============================================================
   Audio recording (port of Android AudioModal.kt)
   Max 10 minutes, m4a/AAC, preview playback, insert as data URL.
   ============================================================ */

private let maxRecordSeconds = 600

struct AudioRecorderView: View {
    var onClose: () -> Void
    var onInsert: (String) -> Void
    @Environment(\.catatan) private var c

    @State private var recording = false
    @State private var elapsed = 0
    @State private var hasRecording = false
    @State private var playing = false
    @State private var progress: Double = 0
    @State private var errorText: String?
    @State private var outputURL: URL?
    @State private var recorder: AVAudioRecorder?
    @State private var player: AVAudioPlayer?
    @State private var ticker: Task<Void, Never>?
    @State private var playTicker: Task<Void, Never>?

    var body: some View {
        AppModal(icon: "mic", title: "Rekam audio",
                 subtitle: "Maksimal 10 menit · tersimpan di catatan",
                 onClose: {
            if recording { stopRecording() }
            onClose()
        }, footer: {
            HStack(spacing: 8) {
                Spacer()
                AppButton(text: "Batal", type: .ghost) {
                    if recording { stopRecording() }
                    onClose()
                }
                AppButton(text: "Sisipkan rekaman", type: .primary,
                          enabled: hasRecording && !recording) {
                    guard let url = outputURL, let data = try? Data(contentsOf: url) else { return }
                    onInsert("data:audio/mp4;base64," + data.base64EncodedString())
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 3) {
                    Text(formatDuration(elapsed))
                        .font(.system(size: 30, weight: .bold).monospacedDigit())
                        .foregroundStyle(recording ? c.danger : c.text)
                    Text(recording ? "Merekam…" : hasRecording ? "Rekaman siap" : "Siap merekam")
                        .font(.system(size: 10.5)).foregroundStyle(c.text3)
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 3) {
                    ForEach(0..<24, id: \.self) { i in
                        let height: CGFloat = recording
                            ? CGFloat(12 + ((elapsed * 7 + i * 13) % 55))
                            : hasRecording ? CGFloat(10 + ((i * 17) % 30)) : 6
                        RoundedRectangle(cornerRadius: 2)
                            .fill(recording ? c.danger : hasRecording ? c.accent : c.borderStrong)
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                    }
                }
                .frame(height: 64)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(c.surface2))

                VStack(spacing: 4) {
                    Button {
                        if recording { stopRecording() } else { startRecording() }
                    } label: {
                        Image(systemName: recording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(recording ? .white : c.accentFg)
                            .frame(width: 64, height: 64)
                            .background(Circle().fill(recording ? c.danger : c.accent))
                    }
                    .buttonStyle(.plain)
                    Text(recording ? "Klik untuk menghentikan" : "Klik untuk mulai merekam")
                        .font(.system(size: 10.5)).foregroundStyle(c.text3)
                }
                .frame(maxWidth: .infinity)

                if hasRecording {
                    HStack(spacing: 9) {
                        Button { togglePlay() } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(c.accentStrong)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(c.accentSoft))
                        }
                        .buttonStyle(.plain)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(c.borderStrong)
                                Capsule().fill(c.accent)
                                    .frame(width: CGFloat(max(0, min(1, progress))) * geo.size.width)
                            }
                        }
                        .frame(height: 4)
                        TextActionButton(text: "Rekam ulang") {
                            player?.stop(); playing = false; progress = 0
                            startRecording()
                        }
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 10).fill(c.surface2))
                }

                if let errorText = errorText {
                    Text(errorText).font(.system(size: 10.5)).foregroundStyle(c.danger)
                }
                Text("Rekaman disimpan sebagai bagian dari catatan. Maksimal 10 menit.")
                    .font(.system(size: 10)).foregroundStyle(c.text3)
            }
        }
        .onDisappear {
            ticker?.cancel()
            playTicker?.cancel()
            recorder?.stop()
            player?.stop()
        }
    }

    private func startRecording() {
        errorText = nil
        let doStart = {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mynote-recordings", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("rec-\(nowMs()).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            do {
                let rec = try AVAudioRecorder(url: url, settings: settings)
                rec.record()
                recorder = rec
                outputURL = url
                elapsed = 0
                playing = false
                hasRecording = false
                progress = 0
                recording = true
                startTicker()
            } catch {
                errorText = "Tidak dapat memulai rekaman. Periksa izin mikrofon dan penyimpanan."
            }
        }

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            doStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    if granted { doStart() }
                    else { errorText = "Akses mikrofon ditolak. Izinkan mikrofon di pengaturan lalu coba lagi." }
                }
            }
        default:
            errorText = "Akses mikrofon ditolak. Izinkan mikrofon di pengaturan lalu coba lagi."
        }
    }

    private func stopRecording() {
        ticker?.cancel()
        var stopped = false
        if let rec = recorder {
            rec.stop()
            stopped = FileManager.default.fileExists(atPath: rec.url.path) &&
                ((try? Data(contentsOf: rec.url).count) ?? 0) > 0
        }
        recorder = nil
        recording = false
        hasRecording = stopped
        if !stopped {
            if let url = outputURL { try? FileManager.default.removeItem(at: url) }
            outputURL = nil
            errorText = "Rekaman terlalu singkat. Coba rekam kembali."
        }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { break }
                await MainActor.run {
                    if !recording { return }
                    elapsed += 1
                    if elapsed >= maxRecordSeconds {
                        stopRecording()
                        errorText = "Batas 10 menit tercapai. Rekaman dihentikan otomatis."
                    }
                }
            }
        }
    }

    private func togglePlay() {
        guard let url = outputURL else { return }
        if playing {
            player?.pause()
            playing = false
            playTicker?.cancel()
            return
        }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
        playing = true
        playTicker?.cancel()
        playTicker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if Task.isCancelled { break }
                await MainActor.run {
                    guard let player = player, player.duration > 0 else { return }
                    progress = player.currentTime / player.duration
                    if !player.isPlaying { playing = false; progress = 0 }
                }
            }
        }
    }
}
