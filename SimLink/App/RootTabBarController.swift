import UIKit
import UniformTypeIdentifiers

final class RootTabBarController: UITabBarController, UIDocumentPickerDelegate {
    private let store: SimLinkStore

    init(store: SimLinkStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()

        let switchVC = SwitchViewController(store: store)
        let switchNav = makeNavController(
            root: switchVC,
            title: L10n.tr("tab.switch"),
            imageName: "arrow.left.arrow.right",
            tag: SimLinkTab.switchCarrier.rawValue,
            identifier: "tab-switch"
        )

        let backupsVC = BackupsViewController(store: store)
        let backupsNav = makeNavController(
            root: backupsVC,
            title: L10n.tr("tab.backups"),
            imageName: "clock.arrow.circlepath",
            tag: SimLinkTab.backups.rawValue,
            identifier: "tab-backups"
        )

        let diagVC = DiagnosticsViewController(store: store)
        let diagNav = makeNavController(
            root: diagVC,
            title: L10n.tr("tab.diagnostics"),
            imageName: "waveform.path.ecg",
            tag: SimLinkTab.diagnostics.rawValue,
            identifier: "tab-diagnostics"
        )

        viewControllers = [switchNav, backupsNav, diagNav]
        bindStoreCallbacks()
    }

    private func makeNavController(
        root: UIViewController,
        title: String,
        imageName: String,
        tag: Int,
        identifier: String
    ) -> UINavigationController {
        let nav = UINavigationController(rootViewController: root)
        nav.navigationBar.prefersLargeTitles = true
        let item = UITabBarItem(
            title: title,
            image: UIImage(systemName: imageName),
            selectedImage: UIImage(systemName: imageName)
        )
        item.tag = tag
        item.accessibilityIdentifier = identifier
        nav.tabBarItem = item
        return nav
    }

    private func bindStoreCallbacks() {
        store.onPresentAlert = { [weak self] notice in
            self?.presentAlert(title: notice.title, message: notice.message)
        }
        store.onPresentSummary = { [weak self] summary in
            self?.presentSummary(summary)
        }
        store.onRequestFolderPicker = { [weak self] in
            self?.presentFolderPicker()
        }
        store.onRequestTabSwitch = { [weak self] tab in
            self?.selectedIndex = tab.rawValue
        }
    }

    private var topPresenter: UIViewController {
        var current: UIViewController = self
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }

    private func presentAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .default))
        topPresenter.present(alert, animated: true)
    }

    private func presentSummary(_ summary: OperationSummary) {
        let summaryVC = OperationSummaryViewController(summary: summary)
        let nav = UINavigationController(rootViewController: summaryVC)
        nav.modalPresentationStyle = .pageSheet
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 20
        }
        topPresenter.present(nav, animated: true)
    }

    private func presentFolderPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        topPresenter.present(picker, animated: true)
    }

    // MARK: - UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        store.setCarrierFolder(url)
    }
}
