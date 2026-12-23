import UIKit

final class LogDetailViewController: UIViewController {
    private let store: SimLinkStore
    private let textView = UITextView()
    private var observationID: UUID?

    private lazy var copyBarItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "doc.on.doc"),
            style: .plain,
            target: self,
            action: #selector(handleCopy)
        )
        item.accessibilityLabel = L10n.tr("common.copy")
        item.accessibilityIdentifier = "log-detail-copy-button"
        return item
    }()

    private lazy var shareBarItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            style: .plain,
            target: self,
            action: #selector(handleShare)
        )
        item.accessibilityLabel = L10n.tr("diag.log.share")
        item.accessibilityIdentifier = "log-detail-share-button"
        return item
    }()

    private lazy var findBarItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            style: .plain,
            target: self,
            action: #selector(handleFind)
        )
        item.accessibilityLabel = L10n.tr("diag.log.find")
        item.accessibilityIdentifier = "log-detail-find-button"
        return item
    }()

    init(store: SimLinkStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit {
        if let observationID { store.removeObserver(observationID) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.tr("diag.log.detail_title")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemBackground

        if #available(iOS 16.0, *) {
            navigationItem.rightBarButtonItems = [shareBarItem, copyBarItem, findBarItem]
        } else {
            navigationItem.rightBarButtonItems = [shareBarItem, copyBarItem]
        }

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.alwaysBounceVertical = true
        textView.backgroundColor = .systemBackground
        textView.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .label
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        if #available(iOS 16.0, *) {
            textView.isFindInteractionEnabled = true
        }
        view.addSubview(textView)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        observationID = store.addObserver(self) { [weak self] _ in
            self?.syncLog(scrollToBottom: false)
        }
        syncLog(scrollToBottom: true)
    }

    private func syncLog(scrollToBottom: Bool) {
        let log = store.fullAccessLog
        let hasLog = !log.isEmpty
        textView.text = hasLog ? log : L10n.tr("diag.log.empty")
        textView.textColor = hasLog ? .label : .secondaryLabel
        copyBarItem.isEnabled = hasLog
        shareBarItem.isEnabled = hasLog
        findBarItem.isEnabled = hasLog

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
        copyBarItem.accessibilityLabel = L10n.tr("common.copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.copyBarItem.image = UIImage(systemName: "doc.on.doc")
            self?.copyBarItem.tintColor = nil
            self?.copyBarItem.accessibilityLabel = L10n.tr("common.copy")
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

    @objc private func handleFind() {
        if #available(iOS 16.0, *) {
            textView.findInteraction?.presentFindNavigator(showingReplace: false)
        }
    }
}
