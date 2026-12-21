import SwiftUI
import OverlayRules

/// The bar's colours and sizes: chapter 1's readability table and SprintShift's ride line.
enum BarStyle {
    static func color(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
    static let background = color(0x0f172a)       // slate 900
    static let border = color(0x1e293b)           // slate 800
    static let hardSoon = color(0xfb7185)         // rose 400: a hard interval is about to start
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
    var scrollSince: Date?      // the mouse is on the bar: a cut description scrolls
    var onButton: (BarButton) -> Void = { _ in }

    var body: some View {
        content
            .padding(.horizontal, BarStyle.padH)
            .padding(.vertical, BarStyle.padV)
            .fixedSize()
            .frame(minWidth: minWidth, alignment: .leading)
            .background(shape.fill(BarStyle.background.opacity(model.solid ? 1 : BarStyle.faintOpacity)))
            .overlay(shape.strokeBorder(borderColor, lineWidth: model.greenBorder || model.pinkBorder ? 2 : 1))
            .environment(\.colorScheme, .dark)
    }

    private var borderColor: Color {
        model.greenBorder ? BarStyle.color(.green) : model.pinkBorder ? BarStyle.hardSoon : BarStyle.border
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
            TopLineSetsWidth(spacing: 9) {
                HStack(spacing: BarStyle.itemGap) {
                    line(model.top)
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
                    // Fits into the top line's width: a long description ends in "…"
                    HStack(spacing: BarStyle.itemGap) {
                        ForEach(Array(second.enumerated()), id: \.offset) { i, seg in
                            if seg.runs.contains(where: \.scrolls) {
                                ScrollingText(text: styled(seg, tag: false).monospacedDigit(), since: scrollSince)
                                    .layoutPriority(-1)
                            } else {
                                if i == 0 { firstWord(seg) } else { segmentText(seg, tag: false) }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// The first item of each line (RIDING, NEXT, SPRINT IN…) is a small heavy tag.
    /// The state word takes the room of the longest one, so changing state never moves the rest.
    @ViewBuilder private func line(_ segments: [Segment]) -> some View {
        ForEach(Array(segments.enumerated()), id: \.offset) { i, seg in
            if i == 0 {
                firstWord(seg)
            } else if seg.runs.contains(where: \.scrolls) {
                slotSegment(seg)
            } else {
                segmentText(seg, tag: i == 0)
            }
        }
    }

    /// The first word of either line (RIDING, PAUSED…, NEXT, LAST, SPRINT IN 10s) takes the room
    /// of the longest one, so both lines' values start at the same place and a state change moves nothing.
    private func firstWord(_ seg: Segment) -> some View {
        ZStack(alignment: .leading) {
            segmentText(Segment([Run("PLAN DONE", .label)]), tag: true).hidden()
            segmentText(Segment([Run("SPRINT IN 88s", .label)]), tag: true).hidden()
            segmentText(seg, tag: true)
        }
    }

    /// The longest single RPE description: the room the top line keeps for the description,
    /// so the bar keeps its width from interval to interval. A longer one (a range) is cut and scrolls.
    static let descriptionRoom = "Super hard · 1–3 words, fast breathing"

    private func slotSegment(_ seg: Segment) -> some View {
        HStack(spacing: 0) {
            styled(Segment(seg.runs.filter { !$0.scrolls }), tag: false).monospacedDigit().lineLimit(1).fixedSize()
            styled(Segment([Run(Self.descriptionRoom, .label)]), tag: false).lineLimit(1).fixedSize().hidden()
                .overlay(alignment: .leading) {
                    ScrollingText(text: styled(Segment(seg.runs.filter(\.scrolls)), tag: false).monospacedDigit(), since: scrollSince)
                }
        }
    }

    @ViewBuilder private func segmentText(_ seg: Segment, tag: Bool, fits: Bool = false) -> some View {
        if fits {
            styled(seg, tag: tag).monospacedDigit().lineLimit(1).truncationMode(.tail)
        } else {
            styled(seg, tag: tag).monospacedDigit().lineLimit(1).fixedSize()
        }
    }

    private func styled(_ seg: Segment, tag: Bool) -> Text {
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

/// Lines one under the other, as wide as the first: the lines below fit into its width.
struct TopLineSetsWidth: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let width = first.sizeThatFits(.unspecified).width
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let width = first.sizeThatFits(.unspecified).width
        var y = bounds.minY
        for v in subviews {
            let p = ProposedViewSize(width: width, height: nil)
            let h = v.sizeThatFits(p).height
            v.place(at: CGPoint(x: bounds.minX, y: y), proposal: p)
            y += h + spacing
        }
    }
}

/// One line of text in the room it gets: cut with "…" at rest, and while `since` is set,
/// slides left until its end shows, holds there, jumps back and starts again.
struct ScrollingText: View {
    let text: Text
    let since: Date?
    @State private var fullWidth: CGFloat = 0

    static let speed: CGFloat = 40          // points per second
    static let startWait: Double = 0.6
    static let endHold: Double = 1.5

    var body: some View {
        let base = text.lineLimit(1).truncationMode(.tail)
        base
            .opacity(since == nil ? 1 : 0)
            .background(text.lineLimit(1).fixedSize().hidden()
                .background(GeometryReader { g in Color.clear.preference(key: FullWidthKey.self, value: g.size.width) }))
            .onPreferenceChange(FullWidthKey.self) { fullWidth = $0 }
            .overlay(alignment: .leading) {
                if let since {
                    GeometryReader { g in
                        let overflow = max(0, fullWidth - g.size.width)
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: overflow == 0)) { tl in
                            text.lineLimit(1).fixedSize()
                                .offset(x: -Self.offset(at: tl.date.timeIntervalSince(since), overflow: overflow))
                        }
                        .frame(width: g.size.width, alignment: .leading)
                        .clipped()
                    }
                }
            }
    }

    /// Wait, slide to the end, hold, then again from the start.
    static func offset(at t: Double, overflow: CGFloat) -> CGFloat {
        guard overflow > 0 else { return 0 }
        let slide = Double(overflow / speed)
        let cycle = startWait + slide + endHold
        let p = t.truncatingRemainder(dividingBy: cycle)
        if p < startWait { return 0 }
        if p < startWait + slide { return CGFloat(p - startWait) * speed }
        return overflow
    }
}

private struct FullWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
