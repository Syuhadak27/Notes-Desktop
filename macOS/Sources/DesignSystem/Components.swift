import SwiftUI

/* ============================================================
   Shared macOS components mirroring Android Components.kt
   ============================================================ */

enum BtnType { case primary, ghost, danger, dangerGhost, neutral }

struct AppButton: View {
    var text: String
    var type: BtnType = .neutral
    var icon: String?
    var small = false
    var block = false
    var enabled = true
    var action: () -> Void
    @Environment(\.catatan) private var c

    private var bg: Color {
        switch type {
        case .primary: return c.accent
        case .ghost: return .clear
        case .danger: return c.danger
        case .dangerGhost: return c.dangerSoft
        case .neutral: return c.surface2
        }
    }
    private var fg: Color {
        switch type {
        case .primary: return c.accentFg
        case .ghost: return c.text2
        case .danger: return .white
        case .dangerGhost: return c.danger
        case .neutral: return c.text
        }
    }
    private var borderColor: Color {
        switch type {
        case .ghost: return c.border
        default: return .clear
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
                Text(text).font(.system(size: small ? 12.5 : 13.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(enabled ? fg : fg.opacity(0.45))
            .frame(minHeight: small ? 30 : 36)
            .frame(maxWidth: block ? .infinity : nil)
            .padding(.horizontal, small ? 11 : 15)
            .padding(.vertical, small ? 5 : 7)
            .background(RoundedRectangle(cornerRadius: small ? 9 : 11).fill(bg))
            .overlay(RoundedRectangle(cornerRadius: small ? 9 : 11).strokeBorder(borderColor, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: small ? 9 : 11))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct AppIconButton: View {
    var icon: String
    var label: String?
    var size: CGFloat = 34
    var active = false
    var tint: Color?
    var enabled = true
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.44, weight: .medium))
                .foregroundStyle(tint ?? (active ? c.accentStrong : c.text2))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 10).fill(active ? c.accentSoft : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .help(label ?? "")
        .accessibilityLabel(label ?? "")
    }
}

struct TextActionButton: View {
    var text: String
    var accent = false
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(accent ? c.accentStrong : c.text2)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct Pill: View {
    var label: String
    var count: Int?
    var active = false
    var leadingIcon: String?
    var onClick: (() -> Void)?

    @Environment(\.catatan) private var c

    var body: some View {
        let fg = active ? c.accentStrong : c.text2
        HStack(spacing: 5) {
            if let leadingIcon = leadingIcon {
                Image(systemName: leadingIcon).font(.system(size: 11))
            }
            Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1)
            if let count = count {
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(active ? fg : c.text3)
            }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 11)
        .frame(minHeight: 28)
        .background(Capsule().fill(active ? c.accentSoft : c.surface))
        .overlay(Capsule().strokeBorder(active ? c.accent.opacity(0.3) : c.border, lineWidth: 1))
        .contentShape(Capsule())
        .onTapGesture { onClick?() }
    }
}

struct CountBadge: View {
    var text: String
    var danger = false
    @Environment(\.catatan) private var c

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(danger ? c.danger : c.text3)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(Capsule().fill(danger ? c.dangerSoft : c.surface3))
    }
}

struct SectionLabel: View {
    var text: String
    @Environment(\.catatan) private var c

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .kerning(0.7)
            .foregroundStyle(c.text3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }
}

struct AppDivider: View {
    @Environment(\.catatan) private var c
    var body: some View {
        Rectangle().fill(c.border).frame(height: 1)
    }
}

struct SwitchRow: View {
    var title: String
    var subtitle: String?
    var checked: Bool
    var onChange: (Bool) -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(c.text)
                if let subtitle = subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(c.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Toggle("", isOn: Binding(get: { checked }, set: { onChange($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(c.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

struct SegmentedControl: View {
    var options: [(String, String)]
    var value: String
    var onChange: (String) -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let active = option.0 == value
                Button {
                    onChange(option.0)
                } label: {
                    Text(option.1)
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? c.text : c.text3)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7)
                            .fill(active ? c.surface : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(c.surface2))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(c.border, lineWidth: 1))
    }
}

struct SegmentedRow: View {
    var title: String
    var subtitle: String?
    var options: [(String, String)]
    var value: String
    var onChange: (String) -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(c.text)
            if let subtitle = subtitle {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(c.text3)
            }
            SegmentedControl(options: options, value: value, onChange: onChange)
                .padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct SliderRow: View {
    var title: String
    var subtitle: String?
    var value: Int
    var range: ClosedRange<Int>
    var suffix = ""
    var onChange: (Int) -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(c.text)
                    if let subtitle = subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(c.text3)
                    }
                }
                Spacer()
                Text("\(value)\(suffix)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(c.accentStrong)
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { onChange(Int($0.rounded()).clamped(to: range)) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 1
            )
            .tint(c.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct LinkRow: View {
    var title: String
    var subtitle: String?
    var icon: String
    var danger = false
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(danger ? c.danger : c.accentStrong)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(danger ? c.dangerSoft : c.accentSoft))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(danger ? c.danger : c.text)
                    if let subtitle = subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(c.text3).lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(c.text3)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/* ============================================================
   Modal shell (sheets)
   ============================================================ */

struct AppModal<Content: View, Footer: View>: View {
    var icon: String?
    var title: String
    var subtitle: String?
    var onClose: () -> Void
    var footer: (() -> Footer)?
    var content: () -> Content

    @Environment(\.catatan) private var c

    init(icon: String? = nil, title: String, subtitle: String? = nil,
         onClose: @escaping () -> Void,
         footer: (() -> Footer)? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.onClose = onClose
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.accentStrong)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(c.accentSoft))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(c.text)
                        .lineLimit(2)
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(c.text3)
                            .lineLimit(2)
                    }
                }
                Spacer()
                AppIconButton(icon: "xmark", label: "Tutup", size: 30, action: onClose)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.vertical, 12)

            AppDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    content()
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 460)

            if let footer = footer {
                AppDivider()
                footer()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
        }
        .frame(width: 560)
        .background(c.surface)
    }
}

extension AppModal where Footer == EmptyView {
    init(icon: String? = nil, title: String, subtitle: String? = nil,
         onClose: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.init(icon: icon, title: title, subtitle: subtitle, onClose: onClose,
                  footer: nil, content: content)
    }
}

struct ModalFooterButtons: View {
    var confirmText: String
    var onConfirm: () -> Void
    var cancelText = "Batal"
    var onCancel: () -> Void
    var confirmType: BtnType = .primary
    var enabled = true

    var body: some View {
        HStack(spacing: 7) {
            Spacer()
            AppButton(text: cancelText, type: .ghost, action: onCancel)
            AppButton(text: confirmText, type: confirmType, enabled: enabled, action: onConfirm)
        }
    }
}

/* ============================================================
   Empty state, progress, toast
   ============================================================ */

struct EmptyState: View {
    var icon: String
    var title: String
    var text: String
    var actionText: String?
    var onAction: (() -> Void)?
    var secondaryText: String?
    var onSecondary: (() -> Void)?
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(c.accentStrong)
                .frame(width: 74, height: 74)
                .background(RoundedRectangle(cornerRadius: 24).fill(c.accentSofter))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(c.border, lineWidth: 1))
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(c.text)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(c.text3)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 340)
                .padding(.top, 6)
            if let actionText = actionText, let onAction = onAction {
                AppButton(text: actionText, type: .primary, icon: "plus", action: onAction)
                    .padding(.top, 14)
            }
            if let secondaryText = secondaryText, let onSecondary = onSecondary {
                AppButton(text: secondaryText, type: .ghost, small: true, action: onSecondary)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 30)
    }
}

struct ThinProgress: View {
    var progress: Double
    var large = false
    @Environment(\.catatan) private var c

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(c.text3.opacity(0.16))
                Capsule()
                    .fill(c.accent)
                    .frame(width: CGFloat(max(0, min(1, progress))) * geo.size.width)
            }
        }
        .frame(height: large ? 7 : 5)
    }
}

struct ToastData: Identifiable, Equatable {
    var id: Int64
    var text: String
    var kind: String = "success"   // success | error | info
    var duration: Double = 3
}

struct ToastView: View {
    var data: ToastData
    @Environment(\.catatan) private var c

    private var icon: String {
        switch data.kind {
        case "error": return "exclamationmark.circle"
        case "info": return "info.circle"
        default: return "checkmark.circle"
        }
    }
    private var tint: Color {
        switch data.kind {
        case "error": return c.danger
        case "info": return c.accentStrong
        default: return c.success
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(tint)
            Text(data.text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(c.text)
                .lineLimit(3)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11).fill(c.surface))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(c.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .frame(maxWidth: 430)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
