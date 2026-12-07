import SwiftUI
import AppKit

/* ============================================================
   Hand drawing (port of Android DrawingModal.kt)
   Pen / marker / eraser, 8 colors, 4 sizes, undo, clear.
   Produces a PNG data URL on a white 1000×700 canvas.
   ============================================================ */

private let drawColors = [
    "#111827", "#ef4444", "#f97316", "#eab308",
    "#22c55e", "#0ea5e9", "#6366f1", "#ec4899"
]
private let drawSizes: [Double] = [2, 4, 8, 14]

struct DrawStroke: Identifiable, Equatable {
    var id = UUID()
    var points: [CGPoint] = []
    var color: String = "#111827"
    var width: Double = 4
    var marker = false
    var eraser = false
}

struct DrawingCanvasView: View {
    var onClose: () -> Void
    var onInsert: (String) -> Void
    @Environment(\.catatan) private var c

    @State private var strokes: [DrawStroke] = []
    @State private var current: DrawStroke?
    @State private var tool = "pen"
    @State private var colorIndex = 0
    @State private var sizeIndex = 1
    @State private var askClear = false

    private let canvasW: CGFloat = 1000
    private let canvasH: CGFloat = 700

    private var hasStroke: Bool { !strokes.isEmpty }

    var body: some View {
        AppModal(icon: "scribble", title: "Gambar tangan",
                 subtitle: "Gambar langsung di kertas catatan",
                 onClose: onClose,
                 footer: {
            HStack(spacing: 8) {
                Spacer()
                AppButton(text: "Batal", type: .ghost, action: onClose)
                AppButton(text: "Sisipkan gambar", type: .primary, enabled: hasStroke) {
                    if let png = renderPNG() { onInsert(png) }
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    ForEach(["pen", "marker", "eraser"], id: \.self) { value in
                        let label = value == "pen" ? "Pena" : value == "marker" ? "Stabilo" : "Penghapus"
                        Text(label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tool == value ? c.accentFg : c.text2)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(tool == value ? c.accent : c.surface2))
                            .contentShape(Rectangle())
                            .onTapGesture { tool = value }
                    }
                    Spacer()
                    AppIconButton(icon: "arrow.uturn.backward", label: "Urungkan", size: 30,
                                  enabled: !strokes.isEmpty) {
                        if !strokes.isEmpty { strokes.removeLast() }
                    }
                }

                HStack(spacing: 8) {
                    ForEach(drawColors.indices, id: \.self) { i in
                        ZStack {
                            Circle().fill(parseHex(drawColors[i]))
                            Circle().strokeBorder(colorIndex == i ? c.text : c.border,
                                                  lineWidth: colorIndex == i ? 2.5 : 1)
                        }
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                        .onTapGesture { colorIndex = i; tool = "pen" }
                    }
                }

                HStack(spacing: 7) {
                    Text("Ukuran").font(.system(size: 10.5)).foregroundStyle(c.text3)
                    ForEach(drawSizes.indices, id: \.self) { i in
                        ZStack {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(sizeIndex == i ? c.accentSoft : c.surface2)
                            Circle()
                                .fill(sizeIndex == i ? c.accentStrong : c.text3)
                                .frame(width: CGFloat(drawSizes[i] + 2), height: CGFloat(drawSizes[i] + 2))
                        }
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                        .onTapGesture { sizeIndex = i }
                    }
                    Spacer()
                    TextActionButton(text: "Bersihkan") { askClear = true }
                }

                GeometryReader { geo in
                    ZStack {
                        Color.white
                        Canvas { context, size in
                            let sx = size.width / canvasW
                            let sy = size.height / canvasH
                            var all = strokes
                            if let current = current { all.append(current) }
                            for stroke in all {
                                guard stroke.points.count > 0 else { continue }
                                var path = Path()
                                let pts = stroke.points.map { CGPoint(x: $0.x * sx, y: $0.y * sy) }
                                path.move(to: pts[0])
                                if pts.count == 1 { path.addLine(to: CGPoint(x: pts[0].x + 0.1, y: pts[0].y + 0.1)) }
                                else { for p in pts.dropFirst() { path.addLine(to: p) } }
                                let color = stroke.eraser ? Color.white
                                    : parseHex(stroke.color).opacity(stroke.marker ? 0.32 : 1)
                                context.stroke(path, with: .color(color),
                                               style: StrokeStyle(lineWidth: CGFloat(stroke.width * (stroke.marker ? 3 : 2)),
                                                                  lineCap: .round, lineJoin: .round))
                            }
                        }
                        if !hasStroke {
                            Text("Mulai menggambar di sini")
                                .font(.system(size: 12)).foregroundStyle(Color.gray)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(c.border, lineWidth: 1))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let point = CGPoint(
                                    x: min(canvasW, max(0, value.location.x / max(1, geo.size.width) * canvasW)),
                                    y: min(canvasH, max(0, value.location.y / max(1, geo.size.height) * canvasH))
                                )
                                if current == nil {
                                    current = DrawStroke(points: [point], color: drawColors[colorIndex],
                                                         width: drawSizes[sizeIndex],
                                                         marker: tool == "marker", eraser: tool == "eraser")
                                } else {
                                    current?.points.append(point)
                                }
                            }
                            .onEnded { _ in
                                if let stroke = current, stroke.points.count > 0 {
                                    strokes.append(stroke)
                                }
                                current = nil
                            }
                    )
                }
                .frame(height: 300)

                Text("Gambar disimpan sebagai bagian dari catatan dengan latar putih.")
                    .font(.system(size: 10)).foregroundStyle(c.text3)
            }
        }
        .alert("Bersihkan gambar?", isPresented: $askClear) {
            Button("Batal", role: .cancel) {}
            Button("Bersihkan", role: .destructive) { strokes = [] }
        } message: {
            Text("Semua goresan pada kanvas akan dihapus.")
        }
    }

    private func renderPNG() -> String? {
        let size = NSSize(width: canvasW, height: canvasH)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        for stroke in strokes {
            guard let first = stroke.points.first else { continue }
            let path = NSBezierPath()
            path.lineWidth = CGFloat(stroke.width * (stroke.marker ? 3 : 2))
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: NSPoint(x: first.x, y: canvasH - first.y))
            if stroke.points.count == 1 {
                path.line(to: NSPoint(x: first.x + 0.1, y: canvasH - first.y + 0.1))
            } else {
                for p in stroke.points.dropFirst() {
                    path.line(to: NSPoint(x: p.x, y: canvasH - p.y))
                }
            }
            let base = stroke.eraser ? NSColor.white : nsColor(stroke.color)
            (stroke.marker ? base.withAlphaComponent(0.32) : base).setStroke()
            path.stroke()
        }
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + png.base64EncodedString()
    }
}
