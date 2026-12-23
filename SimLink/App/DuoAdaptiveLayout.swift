import UIKit

/// Display-scale-aware 1px hairline divider that tracks trait changes across
/// displays (e.g., iPhone Duo outer/inner screens or external displays) without
/// touching `UIScreen.main`.
final class HairlineView: UIView {
    enum Axis {
        case horizontal
        case vertical
    }

    private let axis: Axis
    private var thicknessConstraint: NSLayoutConstraint!

    init(axis: Axis) {
        self.axis = axis
        super.init(frame: .zero)
        backgroundColor = .separator
        translatesAutoresizingMaskIntoConstraints = false

        let initial = Self.hairlineThickness(for: traitCollection)
        thicknessConstraint = (axis == .horizontal)
            ? heightAnchor.constraint(equalToConstant: initial)
            : widthAnchor.constraint(equalToConstant: initial)
        thicknessConstraint.isActive = true

        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitDisplayScale.self]) { (self: HairlineView, _) in
                self.updateThickness()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateThickness()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 17.0), previousTraitCollection?.displayScale != traitCollection.displayScale {
            updateThickness()
        }
    }

    private func updateThickness() {
        thicknessConstraint.constant = Self.hairlineThickness(for: traitCollection)
    }

    private static func hairlineThickness(for traitCollection: UITraitCollection) -> CGFloat {
        let scale = traitCollection.displayScale
        return scale > 0 ? (1.0 / scale) : 0.5
    }
}

/// Resolved layout geometry for an adaptive single-or-dual-pane screen.
/// Driven purely by size classes, available safe-area space, and hardware
/// division regions (iPhone Duo fold) — never by device or orientation checks.
enum DuoSplitLayout: Equatable {
    case single
    case horizontalSplit(gutterMinX: CGFloat, gutterMaxX: CGFloat)
    case verticalSplit(gutterMinY: CGFloat, gutterMaxY: CGFloat)

    var isSplit: Bool {
        switch self {
        case .single:
            return false
        case .horizontalSplit, .verticalSplit:
            return true
        }
    }
}

private final class DuoSplitHostView: UIView {
    var onUpdateConstraints: ((DuoSplitHostView) -> Void)?
    private var lastLayoutSize: CGSize = .zero

    override func updateConstraints() {
        onUpdateConstraints?(self)
        super.updateConstraints()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsUpdateConstraints()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            setNeedsUpdateConstraints()
        }
    }
}

/// Reusable UIKit container that presents a single unified pane in compact
/// width (regular iPhone, iPhone Duo outer display, Split View half) and
/// flat portrait, and automatically splits into two fold-aware panes when
/// regular-width horizontal space is available (inner landscape, Book pose)
/// or when an active horizontal fold divides the screen (Tabletop pose).
class DuoAdaptiveSplitViewController: UIViewController {
    let primaryViewController: UIViewController
    let secondaryViewController: UIViewController

    private(set) var currentLayout: DuoSplitLayout = .single
    private var activeConstraints: [NSLayoutConstraint] = []
    private var hostView: DuoSplitHostView!

    private var primaryScrollView: UIScrollView?
    private var secondaryScrollView: UIScrollView?

    init(primary: UIViewController, secondary: UIViewController) {
        self.primaryViewController = primary
        self.secondaryViewController = secondary
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let host = DuoSplitHostView()
        host.backgroundColor = .systemGroupedBackground
        host.onUpdateConstraints = { [weak self] _ in
            self?.refreshAdaptiveLayout()
        }
        hostView = host
        view = host
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        attachChild(primaryViewController)
        attachChild(secondaryViewController)
        secondaryViewController.view.isHidden = true

        if #available(iOS 17.0, *) {
            registerForTraitChanges([
                UITraitHorizontalSizeClass.self,
                UITraitVerticalSizeClass.self,
            ]) { (self: DuoAdaptiveSplitViewController, _) in
                self.view.setNeedsUpdateConstraints()
            }
        }

        applyLayout(.single, force: true)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 17.0) {
            if previousTraitCollection?.horizontalSizeClass != traitCollection.horizontalSizeClass ||
                previousTraitCollection?.verticalSizeClass != traitCollection.verticalSizeClass {
                view.setNeedsUpdateConstraints()
            }
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsUpdateConstraints()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        refreshAdaptiveLayout()
    }

    /// Wires navigation bar & tab bar scroll-edge tracking to the pane scroll views.
    func registerScrollViews(primary: UIScrollView, secondary: UIScrollView?) {
        primaryScrollView = primary
        secondaryScrollView = secondary
        LiquidGlass.configureNavigationBar(for: self, scrollView: primary)
        if let secondary {
            LiquidGlass.configureScrollEdges(for: secondary)
        }
        setContentScrollView(primary, for: .top)
        setContentScrollView(primary, for: .bottom)
    }

    /// Subclasses override this to switch their primary pane between full-content
    /// (`.single`) and primary-only (split) sections.
    func adaptiveLayoutDidChange(to layout: DuoSplitLayout) {}

    private func attachChild(_ child: UIViewController) {
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        child.didMove(toParent: self)
    }

    private func refreshAdaptiveLayout() {
        let next = resolveLayout()
        applyLayout(next, force: false)
    }

    private func resolveLayout() -> DuoSplitLayout {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return .single }

        let safe = bounds.inset(by: view.safeAreaInsets)
        guard safe.width > 0, safe.height > 0 else { return .single }

        let minHorizontalPaneWidth: CGFloat = 300
        let minVerticalPaneHeight: CGFloat = 220

        // 1. Check hardware division regions (iPhone Duo fold) on iOS 27.1+.
        // Reading `reservedRegions` inside `updateConstraints()` lets UIKit
        // automatically re-invoke `updateConstraints()` whenever the fold changes.
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            let divisions = view.reservedRegions(kind: .division, options: [.includeInactive])

            // Active fold takes precedence so interactive controls always clear the curve.
            if let active = divisions.first(where: { $0.isActive && !$0.frame.isEmpty }) {
                if active.frame.height >= active.frame.width {
                    // Vertical fold (Book pose): side-by-side split aligned to the fold.
                    let minX = max(safe.minX, active.frame.minX)
                    let maxX = min(safe.maxX, active.frame.maxX)
                    let leftWidth = minX - safe.minX
                    let rightWidth = safe.maxX - maxX
                    if leftWidth >= minHorizontalPaneWidth, rightWidth >= minHorizontalPaneWidth {
                        return .horizontalSplit(gutterMinX: minX, gutterMaxX: maxX)
                    }
                } else {
                    // Horizontal fold (Tabletop / Laptop pose): top/bottom split.
                    let minY = max(safe.minY, active.frame.minY)
                    let maxY = min(safe.maxY, active.frame.maxY)
                    let topHeight = minY - safe.minY
                    let bottomHeight = safe.maxY - maxY
                    if topHeight >= minVerticalPaneHeight, bottomHeight >= minVerticalPaneHeight {
                        return .verticalSplit(gutterMinY: minY, gutterMaxY: maxY)
                    }
                }
            }

            // Flat inner landscape: align the two-column split with the inactive fold
            // when both halves comfortably fit, so nothing shifts when the user bends the device.
            if traitCollection.horizontalSizeClass == .regular,
               safe.width >= 660,
               safe.width > safe.height,
               let inactive = divisions.first(where: { !$0.isActive }) {
                let foldMidX = inactive.frame.isEmpty ? safe.midX : inactive.frame.midX
                let halfGap = max(0, inactive.frame.width * 0.5)
                let minX = max(safe.minX, foldMidX - halfGap)
                let maxX = min(safe.maxX, foldMidX + halfGap)
                let leftWidth = minX - safe.minX
                let rightWidth = safe.maxX - maxX
                if leftWidth >= minHorizontalPaneWidth, rightWidth >= minHorizontalPaneWidth {
                    return .horizontalSplit(gutterMinX: minX, gutterMaxX: maxX)
                }
            }
        }
        #endif

        // 2. General regular-width landscape adaptation (inner display flat, iPad, resizable window).
        if traitCollection.horizontalSizeClass == .regular,
           safe.width >= 660,
           safe.width > safe.height {
            let midX = safe.midX
            if (midX - safe.minX) >= minHorizontalPaneWidth,
               (safe.maxX - midX) >= minHorizontalPaneWidth {
                return .horizontalSplit(gutterMinX: midX, gutterMaxX: midX)
            }
        }

        return .single
    }

    private func applyLayout(_ layout: DuoSplitLayout, force: Bool) {
        guard force || !layoutsEffectivelyEqual(currentLayout, layout) else { return }
        let modeChanged = force || (currentLayout.isSplit != layout.isSplit)
        currentLayout = layout

        NSLayoutConstraint.deactivate(activeConstraints)
        activeConstraints.removeAll()

        let primaryView = primaryViewController.view!
        let secondaryView = secondaryViewController.view!

        switch layout {
        case .single:
            secondaryView.isHidden = true
            // Let single-pane table views extend edge-to-edge so grouped backgrounds
            // bleed under asymmetric vertical bars while UIKit insets cells safely.
            activeConstraints = [
                primaryView.topAnchor.constraint(equalTo: view.topAnchor),
                primaryView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                primaryView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                primaryView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ]

        case let .horizontalSplit(gutterMinX, gutterMaxX):
            secondaryView.isHidden = false
            // Respect asymmetric physical horizontal safe areas on both sides (normal
            // right vertical bar, RTL, and Split View left/right) while keeping vertical
            // bleed under Liquid Glass navigation/tab bars.
            let leftWidth = max(0, gutterMinX - view.safeAreaInsets.left)
            let rightWidth = max(0, view.bounds.width - view.safeAreaInsets.right - gutterMaxX)
            let isRTL = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let leftPane = isRTL ? secondaryView : primaryView
            let rightPane = isRTL ? primaryView : secondaryView
            activeConstraints = [
                leftPane.topAnchor.constraint(equalTo: view.topAnchor),
                leftPane.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                leftPane.leftAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leftAnchor),
                leftPane.widthAnchor.constraint(equalToConstant: leftWidth),

                rightPane.topAnchor.constraint(equalTo: view.topAnchor),
                rightPane.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                rightPane.rightAnchor.constraint(equalTo: view.safeAreaLayoutGuide.rightAnchor),
                rightPane.widthAnchor.constraint(equalToConstant: rightWidth),
            ]

        case let .verticalSplit(gutterMinY, gutterMaxY):
            secondaryView.isHidden = false
            // Tabletop pose: raised top half for overview/status, flat bottom half
            // for tappable controls. Both panes keep horizontal safe area bleed.
            activeConstraints = [
                primaryView.topAnchor.constraint(equalTo: view.topAnchor),
                primaryView.bottomAnchor.constraint(equalTo: view.topAnchor, constant: gutterMinY),
                primaryView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                primaryView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

                secondaryView.topAnchor.constraint(equalTo: view.topAnchor, constant: gutterMaxY),
                secondaryView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                secondaryView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                secondaryView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ]
        }

        NSLayoutConstraint.activate(activeConstraints)

        if let primaryTable = primaryScrollView as? UITableView {
            primaryTable.cellLayoutMarginsFollowReadableWidth = !layout.isSplit
        }
        if let secondaryTable = secondaryScrollView as? UITableView {
            secondaryTable.cellLayoutMarginsFollowReadableWidth = false
        }

        if modeChanged {
            adaptiveLayoutDidChange(to: layout)
        }
    }

    private func layoutsEffectivelyEqual(_ lhs: DuoSplitLayout, _ rhs: DuoSplitLayout) -> Bool {
        switch (lhs, rhs) {
        case (.single, .single):
            return true
        case let (.horizontalSplit(a1, a2), .horizontalSplit(b1, b2)):
            return abs(a1 - b1) < 0.5 && abs(a2 - b2) < 0.5
        case let (.verticalSplit(a1, a2), .verticalSplit(b1, b2)):
            return abs(a1 - b1) < 0.5 && abs(a2 - b2) < 0.5
        default:
            return false
        }
    }
}
