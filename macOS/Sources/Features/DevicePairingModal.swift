import SwiftUI
import AppKit
import CoreImage

/* ============================================================
   DevicePairingModal — masuk Google di Mac lewat HP.

   Mac membuat kode pairing + QR, kamu memindainya dari browser
   HP lalu mengonfirmasi akun Google di halaman pairing browser,
   lalu Mac menukar ID token dari HP menjadi sesi Firebase
   sendiri (AuthManager). App Android tidak terlibat di alur ini;
   halaman pairing browser adalah tahap terpisah berikutnya.
   ============================================================ */

struct DevicePairingModal: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    @State private var session: PairingSession?
    @State private var statusText = "Membuat kode pairing…"
    @State private var errorText: String?
    @State private var secondsLeft = 0
    @State private var attempt = 0
    @State private var finished = false
    @State private var activeCode: String?

    @ViewBuilder private var footerContent: some View {
        if errorText != nil {
            AppButton(text: "Buat kode baru", type: .primary, block: true) {
                errorText = nil
                attempt += 1
            }
        } else {
            AppButton(text: "Batal", type: .ghost, block: true) { env.closeModal() }
        }
    }

    var body: some View {
        AppModal(icon: "qrcode", title: "Hubungkan dengan HP",
                 subtitle: "Pindai QR dari browser HP untuk mengonfirmasi akun Google",
                 onClose: { env.closeModal() },
                 footer: { footerContent }) {
            VStack(alignment: .leading, spacing: 12) {
                Text("1. Pindai QR di bawah dengan kamera HP — halaman pairing terbuka di browser.\n2. Masuk dan konfirmasi akun Google-mu di halaman tersebut. Bila QR lama, pindai dari halaman pairing yang sama.\n3. Halaman ini tertutup sendiri bila berhasil. Kode berlaku 5 menit dan hanya bisa dipakai sekali.")
                    .font(.system(size: 12))
                    .foregroundStyle(c.text2)
                    .fixedSize(horizontal: false, vertical: true)

                if let session = session {
                    HStack(alignment: .top, spacing: 16) {
                        if let image = qrImage(payload: session.payload) {
                            Image(nsImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 180, height: 180)
                                .padding(10)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(statusText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(c.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("Kode berlaku \(formatDuration(max(0, secondsLeft))) lagi. Jangan bagikan QR ini — siapa pun yang memindainya bisa menghubungkan akunmu.")
                                .font(.system(size: 11))
                                .foregroundStyle(c.text3)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("HP dan Mac harus sedang online saat menghubungkan.")
                                .font(.system(size: 11))
                                .foregroundStyle(c.text3)
                        }
                    }
                } else if errorText == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(statusText).font(.system(size: 12.5)).foregroundStyle(c.text2)
                    }
                }

                if let errorText = errorText {
                    Text(errorText)
                        .font(.system(size: 12))
                        .foregroundStyle(c.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task(id: attempt) {
            await runPairing()
        }
        .onDisappear {
            // Tutup tanpa selesai: batalkan node agar tidak menggantung.
            if !finished, let code = activeCode ?? session?.code {
                let auth = env.auth
                Task { await auth.cancelPairing(code: code) }
            }
        }
        .onChange(of: env.auth.currentUid) { uid in
            if uid != nil { finished = true }
        }
    }

    private func runPairing() async {
        do {
            statusText = "Membuat kode pairing…"
            let created = try await env.auth.startPairing()
            guard !Task.isCancelled else { return }
            session = created
            activeCode = created.code
            statusText = "Menunggu HP memindai QR…"
            secondsLeft = Int((created.expiresAt - nowMs()) / 1000)

            var tick = 0
            while !Task.isCancelled {
                tick += 1
                secondsLeft = Int((created.expiresAt - nowMs()) / 1000)
                if secondsLeft <= 0 {
                    errorText = "Kode pairing kedaluwarsa. Buat kode baru lalu pindai lagi dari HP."
                    await env.auth.cancelPairing(code: created.code)
                    return
                }
                if tick % 2 == 0 { // cek node tiap 2 detik, hitung mundur tiap detik
                    switch try? await env.auth.fetchPairing(code: created.code) {
                    case .claimed(let node):
                        statusText = "HP mengonfirmasi sebagai \(node.email ?? "akun Google")…"
                        do {
                            try await env.auth.completePairing(code: created.code, node: node)
                            finished = true
                            statusText = "Terhubung. Menyelesaikan masuk…"
                            return // observer auth menutup modal / membuka gabung data
                        } catch {
                            errorText = "Gagal menyelesaikan pairing: \(error.localizedDescription)"
                            await env.auth.cancelPairing(code: created.code)
                            return
                        }
                    case .expired:
                        errorText = "Kode pairing kedaluwarsa. Buat kode baru lalu pindai lagi dari HP."
                        await env.auth.cancelPairing(code: created.code)
                        return
                    case .gone:
                        errorText = "Kode pairing sudah tidak ada (mungkin kedaluwarsa atau dibatalkan). Buat kode baru."
                        return
                    case .pending, .none:
                        continue // jaringan sesaat terganggu pun ditunggu sampai kedaluwarsa
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            errorText = "\(error.localizedDescription) Periksa koneksi internet dan rules RTDB untuk node \"pairing\" (docs/FIREBASE_CONFIG_MACOS.md)."
        }
    }

    private func qrImage(payload: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
