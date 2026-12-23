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
        LiquidGlass.configureTabBarController(self)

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
        store.onPresentUpdate = { [weak self] release, isAutomatic in
            self?.presentUpdatePrompt(release, isAutomatic: isAutomatic)
        }
        store.onRequestFolderPicker = { [weak self] in
            self?.presentFolderPicker()
        }
        store.onRequestTabSwitch = { [weak self] tab in
            self?.selectedIndex = tab.rawValue
        }
    }

    /// Presents a modal view controller cleanly even if a confirmation alert or
    /// previous sheet is mid-dismissal (preventing UIKit from silently dropping
    /// fast error alerts or operation summaries).
    private func presentSafely(_ viewControllerToPresent: UIViewController, remainingRetries: Int = 8) {
        var current: UIViewController = self
        while let presented = current.presentedViewController {
            if presented.isBeingDismissed {
                if let coordinator = presented.transitionCoordinator {
                    coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                        self?.presentSafely(viewControllerToPresent, remainingRetries: max(0, remainingRetries - 1))
                    }
                } else if remainingRetries > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                        self?.presentSafely(viewControllerToPresent, remainingRetries: remainingRetries - 1)
                    }
                }
                return
            }
            current = presented
        }
        current.present(viewControllerToPresent, animated: true)
    }

    private func presentAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .default))
        presentSafely(alert)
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
        presentSafely(nav)
    }

    private func presentFolderPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        presentSafely(picker)
    }

    private func presentUpdatePrompt(_ release: UpdateRelease, isAutomatic: Bool) {
        var messageParts: [String] = [
            L10n.tr("update.prompt.versions", store.appMarketingVersion, release.displayTag)
        ]
        let notes = release.conciseNotes
        if !notes.isEmpty {
            messageParts.append(notes)
        }
        messageParts.append(L10n.tr("update.prompt.lcsign_hint", release.assetName))

        let alert = UIAlertController(
            title: L10n.tr("update.prompt.title", release.displayTag),
            message: messageParts.joined(separator: "\n\n"),
            preferredStyle: .alert
        )

        let installAction = UIAlertAction(title: L10n.tr("update.action.install_lcsign"), style: .default) { [weak self] _ in
            self?.openInLCSign(release)
        }
        alert.addAction(installAction)
        alert.addAction(UIAlertAction(title: L10n.tr("update.action.view_release"), style: .default) { [weak self] _ in
            self?.openExternalURL(release.htmlURL)
        })
        if isAutomatic {
            alert.addAction(UIAlertAction(title: L10n.tr("update.action.skip"), style: .default) { [weak self] _ in
                self?.store.skipUpdate(release)
            })
        }
        alert.addAction(UIAlertAction(title: L10n.tr("update.action.later"), style: .cancel))
        alert.preferredAction = installAction
        presentSafely(alert)
    }

    private func openInLCSign(_ release: UpdateRelease) {
        guard let importURL = release.lcsignImportURL else {
            openExternalURL(release.htmlURL)
            return
        }
        openExternalURL(importURL) { [weak self] opened in
            guard let self, !opened else { return }
            let fallback = UIAlertController(
                title: L10n.tr("update.lcsign_unavailable.title"),
                message: L10n.tr("update.lcsign_unavailable.message"),
                preferredStyle: .alert
            )
            fallback.addAction(UIAlertAction(title: L10n.tr("update.action.view_release"), style: .default) { [weak self] _ in
                self?.openExternalURL(release.htmlURL)
            })
            fallback.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
            self.presentSafely(fallback)
        }
    }

    private func openExternalURL(_ url: URL, completion: ((Bool) -> Void)? = nil) {
        if let windowScene = view.window?.windowScene {
            windowScene.open(url, options: nil) { success in
                DispatchQueue.main.async {
                    completion?(success)
                }
            }
        } else {
            UIApplication.shared.open(url, options: [:]) { success in
                DispatchQueue.main.async {
                    completion?(success)
                }
            }
        }
    }

    // MARK: - UIDocumentPickerDelegate

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        store.setCarrierFolder(url)
    }
}
