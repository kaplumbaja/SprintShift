import SwiftUI
import OverlayRules

/// The bar with its buttons in a small tab on the side facing into the screen,
/// so the bar never gets wider: below it when the bar is at the top, above it at the bottom.
/// The tab's room is always kept (see-through while it is empty), so the bar never moves.
struct BarWithTab: View {
    enum Side { case below, above }

    let model: BarModel
    var side: Side = .below
    var squareTop = false
    var minBarWidth: CGFloat = 0
    var scrollSince: Date?
    var onButton: (BarButton) -> Void = { _ in }

    private var hasTab: Bool { model.rButton != nil || !model.buttons.isEmpty }

    var body: some View {
        var bare = model
        bare.rButton = nil
        bare.buttons = []
        bare.question = nil
        return VStack(alignment: .trailing, spacing: -1) {
            if side == .above { tabSlot }
            BarView(model: bare, squareTop: squareTop, minWidth: minBarWidth, scrollSince: scrollSince, onButton: onButton)
            if side == .below { tabSlot }
        }
        .fixedSize()
    }

    /// Always as tall as a tab; holds the tab only while there is one.
    private var tabSlot: some View {
        ZStack(alignment: .trailing) {
            tabBody(BarModel.sizer).hidden()
            if hasTab { tab }
        }
    }

    private var tab: some View { tabBody(model) }

    private func tabBody(_ model: BarModel) -> some View {
        HStack(spacing: 8) {
            if let r = model.rButton {
                tabButton(r)
                if !model.buttons.isEmpty { Rectangle().fill(BarStyle.divider).frame(width: 1, height: 16).padding(.horizontal, 4) }
            }
            if let q = model.question {
                Text(q).font(BarStyle.font(BarStyle.fontSize, .heavy)).foregroundStyle(.white).padding(.trailing, 4)
            }
            ForEach(Array(model.buttons.enumerated()), id: \.offset) { _, b in tabButton(b) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(tabShape.fill(BarStyle.background.opacity(model.solid ? 1 : BarStyle.faintOpacity)))
        .overlay(tabShape.strokeBorder(BarStyle.border, lineWidth: 1))
        .padding(.trailing, 16)
    }

    private func tabButton(_ b: BarButton) -> some View {
        Button { onButton(b) } label: { Text(b.label) }.buttonStyle(BarButtonStyle(kind: b))
    }

    /// Square where it joins the bar, rounded on the free side.
    private var tabShape: UnevenRoundedRectangle {
        let r: CGFloat = 12
        return side == .below
            ? UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: r, bottomTrailingRadius: r, topTrailingRadius: 0)
            : UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: r)
    }
}

extension BarModel {
    /// A tab with one button: what the empty tab slot measures its height by.
    static var sizer: BarModel {
        var m = BarModel()
        m.buttons = [.pause]
        return m
    }
}
