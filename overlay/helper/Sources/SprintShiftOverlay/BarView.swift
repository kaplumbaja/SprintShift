import SwiftUI
import OverlayRules

/// The bar's colours and sizes: chapter 1's readability table and SprintShift's ride line.
enum BarStyle {
    static func color(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
    static let background = color(0x0f172a)       // slate 900
    static let border = color(0x1e293b)           // slate 800
    static let divider = color(0x334155)          // slate 700
    static let faintOpacity = 0.88
    static let fontSize: CGFloat = 14
    static let tagSize: CGFloat = 12
    static let itemGap: CGFloat = 24              // 1.5rem
    static let padH: CGFloat = 20                 // 1.25rem
    static let padV: CGFloat = 13.6               // 0.85rem
    static let radius: CGFloat = 16               // 1rem

    /// Inter when it loaded, else the system font.
    static func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        Fonts.interLoaded ? Font.custom(Fonts.family, fixedSize: size).weight(weight) : .system(size: size, weight: weight)
    }

    static func color(_ tone: Tone) -> Color {
        switch tone {
        case .label: return color(0xcbd5e1)
        case .number: return .white
        case .green: return color(0x6ee7b7)
        case .yellow: return color(0xfcd34d)
        case .pink: return color(0xfecdd3)
        case .grey: return color(0x94a3b8)
        }
    }
}

struct BarView: View {
    let model: BarModel
    var squareTop = false
    var minWidth: CGFloat = 0   // the widest it has been this ride, so it never shrinks back
    var onButton: (BarButton) -> Void = { _ in }

    var body: some View {
        content
            .padding(.horizontal, BarStyle.padH)
            .padding(.vertical, BarStyle.padV)
            .fixedSize()
            .frame(minWidth: minWidth, alignment: .leading)
            .background(shape.fill(BarStyle.background.opacity(model.solid ? 1 : BarStyle.faintOpacity)))
            .overlay(shape.strokeBorder(model.greenBorder ? BarStyle.color(.green) : BarStyle.border, lineWidth: model.greenBorder ? 2 : 1))
            .environment(\.colorScheme, .dark)
    }

    private var shape: UnevenRoundedRectangle {
        let r = BarStyle.radius
        return UnevenRoundedRectangle(topLeadingRadius: squareTop ? 0 : r, bottomLeadingRadius: r,
                                      bottomTrailingRadius: r, topTrailingRadius: squareTop ? 0 : r)
    }

    @ViewBuilder private var content: some View {
        if let message = model.message {
            Text(message)
                .font(BarStyle.font(BarStyle.fontSize, .semibold))
                .foregroundStyle(BarStyle.color(.yellow))
        } else {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: BarStyle.itemGap) {
                    line(model.top, stateWord: true)
                    if let note = model.note { segmentText(Segment([Run(note, .yellow)]), tag: false) }
                    if let r = model.rButton {
                        divider
                        button(r)
                    }
                    if !model.buttons.isEmpty {
                        divider
                        HStack(spacing: 8) {
                            if let q = model.question {
                                Text(q).font(BarStyle.font(BarStyle.fontSize, .heavy)).foregroundStyle(.white)
                                    .padding(.trailing, 8)
                            }
                            ForEach(Array(model.buttons.enumerated()), id: \.offset) { _, b in button(b) }
                        }
                    }
                }
                if let second = model.second {
                    Rectangle().fill(BarStyle.border).frame(height: 1)
                    HStack(spacing: BarStyle.itemGap) { line(second) }
                }
            }
        }
    }

    /// The first item of each line (RIDING, NEXT, SPRINT IN…) is a small heavy tag.
    /// The state word takes the room of the longest one, so changing state never moves the rest.
    @ViewBuilder private func line(_ segments: [Segment], stateWord: Bool = false) -> some View {
        ForEach(Array(segments.enumerated()), id: \.offset) { i, seg in
            if stateWord && i == 0 {
                ZStack(alignment: .leading) {
                    segmentText(Segment([Run("PLAN DONE", .label)]), tag: true).hidden()
                    segmentText(seg, tag: true)
                }
            } else {
                segmentText(seg, tag: i == 0)
            }
        }
    }

    private func segmentText(_ seg: Segment, tag: Bool) -> some View {
        seg.runs.reduce(Text("")) { text, run in
            var t = Text(run.text).foregroundColor(BarStyle.color(run.tone))
            if tag {
                t = t.font(BarStyle.font(BarStyle.tagSize, .heavy)).tracking(0.72)
            } else if run.tone == .label {
                t = t.font(BarStyle.font(BarStyle.fontSize, .regular))
            } else {
                t = t.font(BarStyle.font(BarStyle.fontSize, .heavy))
            }
            return text + t
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }

    private var divider: some View {
        Rectangle().fill(BarStyle.divider).frame(width: 1, height: 18)
    }

    private func button(_ b: BarButton) -> some View {
        Button { onButton(b) } label: { Text(b.label) }
            .buttonStyle(BarButtonStyle(kind: b))
    }
}

struct BarButtonStyle: ButtonStyle {
    let kind: BarButton

    func makeBody(configuration: Configuration) -> some View {
        let done = kind == .rpeRiseDone
        let end = kind == .endAsk || kind == .endNow
        configuration.label
            .font(BarStyle.font(12, .bold))
            .foregroundStyle(done ? Color.white : end ? BarStyle.color(0xfda4af) : BarStyle.color(0xe2e8f0))
            .padding(.horizontal, kind == .rpeRise || done ? 9 : 12)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 9.6)
                .fill(done ? BarStyle.color(0x047857) : configuration.isPressed ? BarStyle.divider : BarStyle.border))
            .overlay(RoundedRectangle(cornerRadius: 9.6)
                .strokeBorder(done ? BarStyle.color(0x34d399) : end ? BarStyle.color(0x9f1239) : BarStyle.divider, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
