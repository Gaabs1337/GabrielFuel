import SwiftUI

/// One action revealed behind a swiped row.
struct RowSwipeAction {
    let label: String
    let systemImage: String
    let tint: Color
    let identifier: String
    let perform: () -> Void
}

/// Mail-style horizontal swipe for rows inside a ScrollView, where `.swipeActions`
/// isn't available. A short swipe opens the row on its action button; a long pull
/// runs the action directly. The drag is simultaneous, so taps, long-press menus and
/// vertical scrolling keep working — it only moves the row once the finger travels
/// decidedly sideways. `onSwipeBegan` lets the parent ignore its own day-swipe for
/// the same drag.
struct SwipeableRow<Content: View>: View {
    let id: UUID
    @Binding var openRowID: UUID?
    /// Revealed by swiping right.
    let leading: RowSwipeAction
    /// Revealed by swiping left.
    let trailing: RowSwipeAction
    var onSwipeBegan: () -> Void = {}
    @ViewBuilder let content: Content

    @State private var offset: CGFloat = 0
    @State private var restingOffset: CGFloat = 0
    @State private var axis: Axis?
    @State private var rowWidth: CGFloat = 0

    private let revealWidth: CGFloat = 84
    /// Share of the row width past which releasing runs the action directly.
    private let fullSwipeFraction: CGFloat = 0.55

    var body: some View {
        ZStack {
            if offset > 0 {
                actionButton(leading, alignment: .leading)
            } else if offset < 0 {
                actionButton(trailing, alignment: .trailing)
            }

            content
                // Opaque only while moved, matching the card (bgSecondary at 0.72
                // over the page) so the actions don't show through the row.
                .background {
                    if offset != 0 {
                        ZStack {
                            Color.bgPrimary
                            Color.bgSecondary.opacity(0.72)
                        }
                    }
                }
                .offset(x: offset)
                .simultaneousGesture(drag)
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { rowWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { _, width in rowWidth = width }
        })
        .clipped()
        .onChange(of: openRowID) { _, newID in
            if newID != id && (restingOffset != 0 || offset != 0) { close() }
        }
    }

    private func actionButton(_ action: RowSwipeAction, alignment: Alignment) -> some View {
        let past = rowWidth > 0 && abs(offset) > rowWidth * fullSwipeFraction
        // The tint fills the row, but the button itself covers only the uncovered
        // strip — a full-width button would sit under the row and steal its taps.
        let button = Button {
            run(action)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                Text(action.label)
                    .font(.appCaption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(width: max(revealWidth, abs(offset)))
            .frame(maxHeight: .infinity)
            .scaleEffect(past ? 1.08 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: past)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(action.identifier)

        return HStack(spacing: 0) {
            if alignment == .trailing { Spacer(minLength: 0) }
            button
            if alignment == .leading { Spacer(minLength: 0) }
        }
        .frame(maxHeight: .infinity)
        .background(action.tint)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let w = value.translation.width
                let h = value.translation.height
                if axis == nil {
                    axis = abs(w) > abs(h) * 1.3 ? .horizontal : .vertical
                    if axis == .horizontal {
                        onSwipeBegan()
                        openRowID = id
                    }
                }
                guard axis == .horizontal else { return }
                onSwipeBegan()
                offset = rubberBanded(restingOffset + w)
            }
            .onEnded { value in
                defer { axis = nil }
                guard axis == .horizontal else { return }
                let final = restingOffset + value.translation.width
                // A fling counts like a long pull.
                let projected = restingOffset + value.predictedEndTranslation.width
                let full = rowWidth > 0 ? rowWidth * fullSwipeFraction : CGFloat.greatestFiniteMagnitude
                let flingLimit = rowWidth > 0 ? rowWidth : CGFloat.greatestFiniteMagnitude
                if final > full || (final > revealWidth && projected > flingLimit) {
                    run(leading)
                } else if final < -full || (final < -revealWidth && projected < -flingLimit) {
                    run(trailing)
                } else if final > revealWidth * 0.6 {
                    settle(at: revealWidth)
                } else if final < -revealWidth * 0.6 {
                    settle(at: -revealWidth)
                } else {
                    close()
                }
            }
    }

    /// Past the full width the row follows the finger at a third of the speed.
    private func rubberBanded(_ x: CGFloat) -> CGFloat {
        let limit = rowWidth
        guard limit > 0, abs(x) > limit else { return x }
        let excess = abs(x) - limit
        return (limit + excess / 3) * (x < 0 ? -1 : 1)
    }

    private func settle(at x: CGFloat) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { offset = x }
        restingOffset = x
        openRowID = id
    }

    private func close() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { offset = 0 }
        restingOffset = 0
        if openRowID == id { openRowID = nil }
    }

    private func run(_ action: RowSwipeAction) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        close()
        action.perform()
    }
}
