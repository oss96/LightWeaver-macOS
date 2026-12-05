import SwiftUI

/// Sizes its one subview to its ideal width up to `maximum`, and offers it no more, so a
/// one-line `Text` truncates instead of widening a control that is laid out at ideal size.
struct CappedWidthLayout: Layout {
    let maximum: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        return subview.sizeThatFits(cappedProposal(proposal, for: subview))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }

    private func cappedProposal(
        _ proposal: ProposedViewSize, for subview: LayoutSubview
    ) -> ProposedViewSize {
        let ideal = subview.sizeThatFits(.unspecified).width
        let available = proposal.width ?? ideal
        return ProposedViewSize(width: min(ideal, available, maximum), height: proposal.height)
    }
}
