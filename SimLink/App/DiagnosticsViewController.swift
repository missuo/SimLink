import UIKit

final class DiagnosticsViewController: DuoAdaptiveSplitViewController {
    private let store: SimLinkStore
    private let primaryPane: DiagnosticsPaneTableViewController
    private let secondaryLogPane: LogDetailViewController
    private var observationID: UUID?

    private lazy var copyBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("common.copy"),
        systemImage: "doc.on.doc",
        target: self,
        action: #selector(handleCopy),
        priority: .standard,
        identifier: "diagnostics-copy-button"
    )

    private lazy var shareBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("common.share"),
        systemImage: "square.and.arrow.up",
        target: self,
        action: #selector(handleShare),
        priority: .high,
        identifier: "diagnostics-share-button"
    )

    init(store: SimLinkStore) {
        self.store = store
        self.primaryPane = DiagnosticsPaneTableViewController(store: store, includesInlineLog: true)
        self.secondaryLogPane = LogDetailViewController(store: store, embedded: true)
        super.init(primary: primaryPane, secondary: secondaryLogPane)
    }

    deinit {
        if let observationID { store.removeObserver(observationID) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.tr("tab.diagnostics")
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItems = [shareBarItem, copyBarItem]
        LiquidGlass.configureVerticalBar(for: navigationItem, compression: .prefersTabBar)

        primaryPane.onRequestFullLog = { [weak self] in
            guard let self else { return }
            let detail = LogDetailViewController(store: self.store, embedded: false)
            self.navigationController?.pushViewController(detail, animated: true)
        }
        primaryPane.onRequestShareLog = { [weak self] sourceView in
            self?.handleShareLog(sourceView: sourceView)
        }

        registerScrollViews(primary: primaryPane.tableView, secondary: secondaryLogPane.scrollView)

        observationID = store.addObserver(self) { [weak self] _ in
            self?.syncUI()
        }
        syncUI()
    }

    override func adaptiveLayoutDidChange(to layout: DuoSplitLayout) {
        primaryPane.setIncludesInlineLog(!layout.isSplit)
    }

    private func syncUI() {
        LiquidGlass.setSubtitle(store.activeModeValue, on: navigationItem)
        primaryPane.syncUI()
    }

    @objc private func handleCopy() {
        UIPasteboard.general.string = store.diagnosticsText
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

    @objc private func handleShare() {
        let text = store.diagnosticsText
        let item: Any = store.makeExportFileURL(prefix: "SimLink-Diagnostics", content: text) ?? text
        let activity = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = shareBarItem
        present(activity, animated: true)
    }

    private func handleShareLog(sourceView: UIView) {
        let log = store.fullAccessLog
        guard !log.isEmpty else { return }
        let item: Any = store.makeExportFileURL(prefix: "SimLink-Log", content: log) ?? log
        let activity = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = sourceView
        activity.popoverPresentationController?.sourceRect = sourceView.bounds
        present(activity, animated: true)
    }
}

private final class DiagnosticsPaneTableViewController: UITableViewController {
    private enum Section: Int {
        case status
        case channels
        case environment
        case actions
        case log
    }

    private struct RowData {
        let key: String
        let value: String
        let tint: UIColor?
        let monospaced: Bool
        let stacked: Bool

        init(
            key: String,
            value: String,
            tint: UIColor? = nil,
            monospaced: Bool = false,
            stacked: Bool = false
        ) {
            self.key = key
            self.value = value
            self.tint = tint
            self.monospaced = monospaced
            self.stacked = stacked
        }
    }

    private let store: SimLinkStore
    private var includesInlineLog: Bool
    private var activeSections: [Section] = []
    private var logCopiedRecently = false

    private var statusRows: [RowData] = []
    private var channelRows: [RowData] = []
    private var environmentRows: [RowData] = []

    var onRequestFullLog: (() -> Void)?
    var onRequestShareLog: ((UIView) -> Void)?

    init(store: SimLinkStore, includesInlineLog: Bool) {
        self.store = store
        self.includesInlineLog = includesInlineLog
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .systemGroupedBackground
        tableView.cellLayoutMarginsFollowReadableWidth = includesInlineLog
        tableView.contentInset.bottom = 20
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        tableView.sectionHeaderHeight = UITableView.automaticDimension
        tableView.sectionFooterHeight = UITableView.automaticDimension

        tableView.register(KeyValueRowCell.self, forCellReuseIdentifier: KeyValueRowCell.reuseID)
        tableView.register(LogViewerCell.self, forCellReuseIdentifier: LogViewerCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ActionCell")

        let pullRefresh = UIRefreshControl()
        pullRefresh.addTarget(self, action: #selector(handlePullRefresh), for: .valueChanged)
        refreshControl = pullRefresh

        rebuildSections()
        rebuildRows()
    }

    func setIncludesInlineLog(_ includes: Bool) {
        guard includesInlineLog != includes else { return }
        includesInlineLog = includes
        tableView.cellLayoutMarginsFollowReadableWidth = includes
        syncUI()
    }

    func syncUI() {
        rebuildSections()
        rebuildRows()
        if !store.isRefreshing, refreshControl?.isRefreshing == true {
            refreshControl?.endRefreshing()
        }
        guard isViewLoaded else { return }
        UIView.performWithoutAnimation {
            tableView.reloadData()
        }
    }

    private func rebuildSections() {
        if includesInlineLog {
            activeSections = [.status, .channels, .environment, .actions, .log]
        } else {
            activeSections = [.status, .channels, .environment, .actions]
        }
    }

    private func rebuildRows() {
        var sRows: [RowData] = []
        var cRows: [RowData] = []

        if let status = store.status {
            sRows.append(RowData(
                key: L10n.tr("diag.row.file_access"),
                value: status.accessReady ? L10n.tr("diag.value.ready") : L10n.tr("diag.value.not_ready"),
                tint: status.accessReady ? .systemGreen : .systemOrange
            ))
            sRows.append(RowData(
                key: L10n.tr("diag.row.slot"),
                value: "\(store.selectedSlot.title) · \(store.selectedSlot.linkName)",
                monospaced: true,
                stacked: true
            ))
            sRows.append(RowData(
                key: L10n.tr("diag.row.autodetect"),
                value: store.autoDetectionMessage,
                stacked: true
            ))
            if !store.autoDetectionDetail.isEmpty {
                sRows.append(RowData(
                    key: L10n.tr("diag.row.autodetect_source"),
                    value: store.autoDetectionDetail,
                    monospaced: true,
                    stacked: true
                ))
            }
            let modeDesc = (status.directoryMode & 0o222 == 0)
                ? L10n.tr("diag.value.locked")
                : L10n.tr("diag.value.writable")
            sRows.append(RowData(
                key: L10n.tr("diag.row.dir_mode"),
                value: "\(status.directoryModeString) · \(modeDesc)",
                monospaced: true
            ))
            sRows.append(RowData(
                key: L10n.tr("diag.row.link_kind"),
                value: linkKindText(status.linkKind)
            ))
            let desc = store.currentDescriptor
            let targetValue = desc.isKnown ? "\(desc.fullName) · \(desc.code)" : L10n.tr("common.not_detected")
            sRows.append(RowData(
                key: L10n.tr("diag.row.current_target"),
                value: targetValue
            ))
            let targetCheck = status.linkTargetExists
                ? (status.linkTargetIsDirectory ? L10n.tr("diag.value.target_dir") : L10n.tr("diag.value.target_file"))
                : L10n.tr("diag.value.target_unverified")
            sRows.append(RowData(
                key: L10n.tr("diag.row.target_check"),
                value: targetCheck
            ))
            sRows.append(RowData(
                key: L10n.tr("diag.row.backups"),
                value: "\(status.backups.count)",
                monospaced: true
            ))

            cRows.append(RowData(
                key: L10n.tr("diag.row.active_mode"),
                value: store.activeModeValue,
                tint: store.isActiveModeAvailable ? .systemGreen : .systemOrange
            ))
            cRows.append(RowData(
                key: L10n.tr("diag.row.worse_query"),
                value: status.worseQueryAvailable ? L10n.tr("diag.value.available") : L10n.tr("diag.value.unavailable"),
                tint: status.worseQueryAvailable ? .systemGreen : .secondaryLabel
            ))
            cRows.append(RowData(
                key: L10n.tr("diag.row.app_group"),
                value: status.appGroupIdentifier ?? L10n.tr("diag.value.not_provided"),
                monospaced: true,
                stacked: true
            ))
            cRows.append(RowData(
                key: L10n.tr("diag.row.hotdog"),
                value: status.hotdogStatus,
                monospaced: true,
                stacked: true
            ))
            cRows.append(RowData(
                key: L10n.tr("diag.row.hotdog_relay"),
                value: carrierStateText(status.hotdogCarrierState),
                tint: status.accessReady ? .systemGreen : .systemOrange
            ))
            if let error = status.accessError, !error.isEmpty {
                cRows.append(RowData(
                    key: L10n.tr("diag.row.access_error"),
                    value: error,
                    tint: .systemOrange,
                    monospaced: true,
                    stacked: true
                ))
            }
        } else {
            sRows.append(RowData(
                key: L10n.tr("diag.row.file_access"),
                value: L10n.tr("diag.value.loading"),
                tint: .secondaryLabel
            ))
        }

        statusRows = sRows
        channelRows = cRows
        environmentRows = [
            RowData(
                key: L10n.tr("diag.row.bundlelinks"),
                value: CSCarrierBundleLinksPath,
                monospaced: true,
                stacked: true
            ),
            RowData(
                key: L10n.tr("diag.row.system"),
                value: "iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)"
            ),
            RowData(
                key: L10n.tr("diag.row.app_version"),
                value: "\(L10n.tr("app.name")) \(store.appVersionDisplay)",
                monospaced: true
            ),
        ]
    }

    @objc private func handlePullRefresh() {
        store.refresh()
        if store.isDemoMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refreshControl?.endRefreshing()
            }
        }
    }

    private func handleCopyLog() {
        let log = store.fullAccessLog
        guard !log.isEmpty else { return }
        UIPasteboard.general.string = log
        Haptics.success()
        logCopiedRecently = true
        reloadLogSection()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self else { return }
            self.logCopiedRecently = false
            self.reloadLogSection()
        }
    }

    private func reloadLogSection() {
        guard let logSection = activeSections.firstIndex(of: .log) else { return }
        UIView.performWithoutAnimation {
            tableView.reloadRows(at: [IndexPath(row: 0, section: logSection)], with: .none)
        }
    }

    private func linkKindText(_ kind: CSLinkKind) -> String {
        switch kind {
        case .missing: return L10n.tr("diag.link_kind.missing")
        case .symbolicLink: return L10n.tr("diag.link_kind.symlink")
        case .directory: return L10n.tr("diag.link_kind.directory")
        case .regularFile: return L10n.tr("diag.link_kind.regular")
        default: return L10n.tr("diag.link_kind.other")
        }
    }

    private func carrierStateText(_ state: Int) -> String {
        switch state {
        case 0: return L10n.tr("diag.relay.missing")
        case 1: return L10n.tr("diag.relay.unchecked")
        case 2: return L10n.tr("diag.relay.ready")
        default: return L10n.tr("diag.relay.unknown")
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        activeSections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch activeSections[section] {
        case .status: return statusRows.count
        case .channels: return channelRows.count
        case .environment: return environmentRows.count
        case .actions: return 3
        case .log: return 2
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch activeSections[section] {
        case .status: return L10n.tr("diag.section.status")
        case .channels: return L10n.tr("diag.section.channels")
        case .environment: return L10n.tr("diag.section.environment")
        case .actions: return L10n.tr("diag.section.actions")
        case .log: return L10n.tr("diag.section.log", store.logTail.count)
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch activeSections[section] {
        case .channels: return L10n.tr("diag.footer.channels")
        case .actions where !includesInlineLog: return L10n.tr("diag.footer.privacy")
        case .log: return L10n.tr("diag.footer.privacy")
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch activeSections[indexPath.section] {
        case .status:
            let row = statusRows[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: KeyValueRowCell.reuseID, for: indexPath) as! KeyValueRowCell
            cell.configure(key: row.key, value: row.value, tint: row.tint, monospaced: row.monospaced, stacked: row.stacked)
            return cell

        case .channels:
            let row = channelRows[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: KeyValueRowCell.reuseID, for: indexPath) as! KeyValueRowCell
            cell.configure(key: row.key, value: row.value, tint: row.tint, monospaced: row.monospaced, stacked: row.stacked)
            return cell

        case .environment:
            let row = environmentRows[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: KeyValueRowCell.reuseID, for: indexPath) as! KeyValueRowCell
            cell.configure(key: row.key, value: row.value, tint: row.tint, monospaced: row.monospaced, stacked: row.stacked)
            return cell

        case .actions:
            let cell = tableView.dequeueReusableCell(withIdentifier: "ActionCell", for: indexPath)
            cell.backgroundColor = .secondarySystemGroupedBackground
            cell.accessoryType = .none
            var config = cell.defaultContentConfiguration()
            if indexPath.row == 0 {
                config.text = store.isRefreshing ? L10n.tr("diag.action.rechecking") : L10n.tr("diag.action.recheck")
                config.image = UIImage(systemName: "arrow.clockwise")
                config.textProperties.color = store.isRefreshing ? .secondaryLabel : .systemBlue
                config.imageProperties.tintColor = store.isRefreshing ? .secondaryLabel : .systemBlue
                cell.accessibilityIdentifier = "diagnostics-recheck-row"
            } else if indexPath.row == 1 {
                config.text = L10n.tr("diag.action.pick_folder")
                config.image = UIImage(systemName: "folder")
                config.textProperties.color = .systemBlue
                config.imageProperties.tintColor = .systemBlue
                cell.accessibilityIdentifier = "diagnostics-folder-row"
            } else {
                if store.isCheckingForUpdates {
                    config.text = L10n.tr("update.action.checking")
                    config.image = UIImage(systemName: "arrow.down.circle")
                    config.textProperties.color = .secondaryLabel
                    config.imageProperties.tintColor = .secondaryLabel
                } else if let update = store.availableUpdate {
                    config.text = L10n.tr("update.action.install_available", update.displayTag)
                    config.image = UIImage(systemName: "arrow.down.circle.fill")
                    config.textProperties.color = .systemBlue
                    config.imageProperties.tintColor = .systemBlue
                } else {
                    config.text = L10n.tr("update.action.check")
                    config.image = UIImage(systemName: "arrow.down.circle")
                    config.textProperties.color = .systemBlue
                    config.imageProperties.tintColor = .systemBlue
                }
                cell.accessibilityIdentifier = "diagnostics-update-row"
            }
            config.textProperties.font = SimLinkFont.preferred(.body, weight: .regular)
            cell.contentConfiguration = config
            cell.accessibilityTraits = [.button]
            return cell

        case .log:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: LogViewerCell.reuseID, for: indexPath) as! LogViewerCell
                let log = store.fullAccessLog
                cell.configure(text: store.logTail, hasLog: !log.isEmpty, copied: logCopiedRecently)
                cell.onCopy = { [weak self] in
                    self?.handleCopyLog()
                }
                cell.onShare = { [weak self] sourceView in
                    self?.onRequestShareLog?(sourceView)
                }
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: "ActionCell", for: indexPath)
                cell.backgroundColor = .secondarySystemGroupedBackground
                cell.accessoryType = .disclosureIndicator
                var config = cell.defaultContentConfiguration()
                config.text = L10n.tr("diag.log.view_full")
                config.textProperties.font = SimLinkFont.preferred(.body, weight: .regular)
                config.textProperties.color = .systemBlue
                let lines = store.accessLogLineCount
                if lines > 0 {
                    config.secondaryText = L10n.tr("diag.log.lines", lines)
                    config.secondaryTextProperties.color = .secondaryLabel
                    config.secondaryTextProperties.font = SimLinkFont.preferred(.footnote, weight: .regular)
                }
                cell.contentConfiguration = config
                cell.accessibilityIdentifier = "log-view-full-row"
                cell.accessibilityTraits = [.button]
                return cell
            }
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch activeSections[indexPath.section] {
        case .actions:
            if indexPath.row == 0 {
                Haptics.light()
                store.refresh()
            } else if indexPath.row == 1 {
                store.requestFolderPicker()
            } else {
                Haptics.light()
                store.checkForUpdates(manual: true)
            }
        case .log:
            if indexPath.row == 1 {
                onRequestFullLog?()
            }
        default:
            break
        }
    }
}
