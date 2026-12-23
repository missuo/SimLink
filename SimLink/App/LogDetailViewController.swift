import UIKit

final class LogDetailViewController: UIViewController {
    private let store: SimLinkStore
    private let isEmbedded: Bool
    private let textView = UITextView()
    private var observationID: UUID?
    private var embeddedCopiedRecently = false

    // Embedded companion-pane header controls (kept near the log pane they act on).
    private let headerTitleLabel = UILabel()
    private let headerSubtitleLabel = UILabel()
    private let embeddedFindButton = UIButton(type: .system)
    private let embeddedCopyButton = UIButton(type: .system)
    private let embeddedShareButton = UIButton(type: .system)

    var scrollView: UIScrollView { textView }

    private lazy var copyBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("common.copy"),
        systemImage: "doc.on.doc",
        target: self,
        action: #selector(handleCopy),
        priority: .standard,
        identifier: "log-detail-copy-button"
    )

    private lazy var shareBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("diag.log.share"),
        systemImage: "square.and.arrow.up",
        target: self,
        action: #selector(handleShare),
        priority: .high,
        identifier: "log-detail-share-button"
    )

    private lazy var findBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("diag.log.find"),
        systemImage: "magnifyingglass",
        target: self,
        action: #selector(handleFind),
        priority: .high,
        identifier: "log-detail-find-button"
    )

    init(store: SimLinkStore, embedded: Bool = false) {
        self.store = store
        self.isEmbedded = embedded
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit {
        if let observationID { store.removeObserver(observationID) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.alwaysBounceVertical = true
        textView.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .label
        if #available(iOS 16.0, *) {
            textView.isFindInteractionEnabled = true
        }

        if isEmbedded {
            setupEmbeddedLayout()
        } else {
            setupStandaloneLayout()
        }

        observationID = store.addObserver(self) { [weak self] _ in
            self?.syncLog(scrollToBottom: false)
        }
        syncLog(scrollToBottom: true)
    }

    private func setupStandaloneLayout() {
        navigationItem.title = L10n.tr("diag.log.detail_title")
        navigationItem.largeTitleDisplayMode = .never
        LiquidGlass.configureNavigationBar(for: self, scrollView: textView)
        LiquidGlass.configureVerticalBar(for: navigationItem, compression: .prefersBarItems)
        view.backgroundColor = .systemBackground

        if #available(iOS 16.0, *) {
            navigationItem.rightBarButtonItems = [shareBarItem, copyBarItem, findBarItem]
        } else {
            navigationItem.rightBarButtonItems = [shareBarItem, copyBarItem]
        }

        textView.backgroundColor = .systemBackground
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        view.addSubview(textView)

        // Pin horizontally to safeAreaLayoutGuide so log lines and scrollbar never slide
        // under asymmetric vertical bars on iPhone Duo, while keeping top/bottom full-bleed
        // for Liquid Glass navigation/tab bar scroll edge effects.
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
    }

    private func setupEmbeddedLayout() {
        view.backgroundColor = .systemGroupedBackground

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true

        headerTitleLabel.text = L10n.tr("diag.log.detail_title")
        headerTitleLabel.font = SimLinkFont.preferred(.headline, weight: .semibold)
        headerTitleLabel.textColor = .label
        headerTitleLabel.adjustsFontForContentSizeCategory = true

        headerSubtitleLabel.font = SimLinkFont.preferred(.caption1, weight: .regular)
        headerSubtitleLabel.textColor = .secondaryLabel
        headerSubtitleLabel.adjustsFontForContentSizeCategory = true

        let titleStack = UIStackView(arrangedSubviews: [headerTitleLabel, headerSubtitleLabel])
        titleStack.axis = .vertical
        titleStack.spacing = 2

        embeddedFindButton.accessibilityLabel = L10n.tr("diag.log.find")
        embeddedFindButton.accessibilityIdentifier = "log-detail-find-button"
        embeddedFindButton.addTarget(self, action: #selector(handleFind), for: .touchUpInside)

        embeddedCopyButton.accessibilityLabel = L10n.tr("common.copy")
        embeddedCopyButton.accessibilityIdentifier = "log-copy-button"
        embeddedCopyButton.addTarget(self, action: #selector(handleEmbeddedCopy), for: .touchUpInside)

        embeddedShareButton.accessibilityLabel = L10n.tr("diag.log.share")
        embeddedShareButton.accessibilityIdentifier = "log-share-button"
        embeddedShareButton.addTarget(self, action: #selector(handleEmbeddedShare), for: .touchUpInside)

        var actions: [UIView] = [embeddedCopyButton, embeddedShareButton]
        if #available(iOS 16.0, *) {
            actions.insert(embeddedFindButton, at: 0)
        }
        let actionStack = UIStackView(arrangedSubviews: actions)
        actionStack.axis = .horizontal
        actionStack.spacing = 6
        actionStack.setContentHuggingPriority(.required, for: .horizontal)
        actionStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        let headerRow = UIStackView(arrangedSubviews: [titleStack, UIView(), actionStack])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        let divider = HairlineView(axis: .horizontal)

        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 14, bottom: 20, right: 14)

        card.addSubview(headerRow)
        card.addSubview(divider)
        card.addSubview(textView)
        view.addSubview(card)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            card.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            headerRow.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            headerRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            headerRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),

            divider.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 12),
            divider.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            textView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
    }

    private func syncLog(scrollToBottom: Bool) {
        let log = store.fullAccessLog
        let hasLog = !log.isEmpty
        let linesText = hasLog ? L10n.tr("diag.log.lines", store.accessLogLineCount) : nil

        textView.text = hasLog ? log : L10n.tr("diag.log.empty")
        textView.textColor = hasLog ? .label : .secondaryLabel

        if isEmbedded {
            headerSubtitleLabel.text = linesText ?? L10n.tr("diag.log.empty")
            embeddedFindButton.configuration = LiquidGlass.compactGlassButtonConfiguration(
                systemImage: "magnifyingglass",
                isEnabled: hasLog
            )
            embeddedFindButton.isEnabled = hasLog
            embeddedCopyButton.configuration = LiquidGlass.compactGlassButtonConfiguration(
                systemImage: embeddedCopiedRecently ? "checkmark" : "doc.on.doc",
                tint: embeddedCopiedRecently ? .systemGreen : .systemBlue,
                isEnabled: hasLog
            )
            embeddedCopyButton.isEnabled = hasLog
            embeddedShareButton.configuration = LiquidGlass.compactGlassButtonConfiguration(
                systemImage: "square.and.arrow.up",
                isEnabled: hasLog
            )
            embeddedShareButton.isEnabled = hasLog
        } else {
            LiquidGlass.setSubtitle(linesText, on: navigationItem)
            copyBarItem.isEnabled = hasLog
            shareBarItem.isEnabled = hasLog
            findBarItem.isEnabled = hasLog
        }

        if scrollToBottom, hasLog, textView.text.count > 0 {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let end = NSRange(location: max(0, (self.textView.text as NSString).length - 1), length: 1)
                self.textView.scrollRangeToVisible(end)
            }
        }
    }

    @objc private func handleCopy() {
        let log = store.fullAccessLog
        guard !log.isEmpty else { return }
        UIPasteboard.general.string = log
        Haptics.success()
        copyBarItem.image = UIImage(systemName: "checkmark")
        copyBarItem.tintColor = .systemGreen
        copyBarItem.title = L10n.tr("common.copied")
        copyBarItem.accessibilityLabel = L10n.tr("common.copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self else { return }
            self.copyBarItem.image = UIImage(systemName: "doc.on.doc")
            self.copyBarItem.tintColor = nil
            self.copyBarItem.title = L10n.tr("common.copy")
            self.copyBarItem.accessibilityLabel = L10n.tr("common.copy")
        }
    }

    @objc private func handleEmbeddedCopy() {
        let log = store.fullAccessLog
        guard !log.isEmpty else { return }
        UIPasteboard.general.string = log
        Haptics.success()
        embeddedCopiedRecently = true
        syncLog(scrollToBottom: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self else { return }
            self.embeddedCopiedRecently = false
            self.syncLog(scrollToBottom: false)
        }
    }

    @objc private func handleShare() {
        let log = store.fullAccessLog
        guard !log.isEmpty else { return }
        let item: Any = store.makeExportFileURL(prefix: "SimLink-Log", content: log) ?? log
        let activity = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = shareBarItem
        present(activity, animated: true)
    }

    @objc private func handleEmbeddedShare() {
        let log = store.fullAccessLog
        guard !log.isEmpty else { return }
        let item: Any = store.makeExportFileURL(prefix: "SimLink-Log", content: log) ?? log
        let activity = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = embeddedShareButton
        activity.popoverPresentationController?.sourceRect = embeddedShareButton.bounds
        present(activity, animated: true)
    }

    @objc private func handleFind() {
        if #available(iOS 16.0, *) {
            textView.findInteraction?.presentFindNavigator(showingReplace: false)
        }
    }
}
