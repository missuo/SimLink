import UIKit

final class BackupsViewController: DuoAdaptiveSplitViewController {
    private let store: SimLinkStore
    private let primaryPane: BackupsPaneTableViewController
    private let secondaryPane: BackupsPaneTableViewController
    private var observationID: UUID?

    private lazy var slotMenuBarItem: UIBarButtonItem = LiquidGlass.makeMenuBarButtonItem(
        title: L10n.tr("backups.section.slot"),
        systemImage: "simcard",
        priority: .high,
        identifier: "backups-slot-menu"
    )

    private lazy var refreshBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("common.refresh"),
        systemImage: "arrow.clockwise",
        target: self,
        action: #selector(handleRefresh),
        priority: .standard
    )

    init(store: SimLinkStore) {
        self.store = store
        self.primaryPane = BackupsPaneTableViewController(store: store, mode: .all)
        self.secondaryPane = BackupsPaneTableViewController(store: store, mode: .backupsList)
        super.init(primary: primaryPane, secondary: secondaryPane)
    }

    deinit {
        if let observationID { store.removeObserver(observationID) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.tr("tab.backups")
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItems = [refreshBarItem, slotMenuBarItem]
        LiquidGlass.configureVerticalBar(for: navigationItem, compression: .prefersTabBar)

        for pane in [primaryPane, secondaryPane] {
            pane.onConfirmRestore = { [weak self] item in
                self?.confirmRestore(item)
            }
            pane.onConfirmDelete = { [weak self] item in
                self?.confirmDelete(item)
            }
            pane.onConfirmCleanup = { [weak self] in
                self?.confirmCleanUpOldBackups()
            }
            pane.onRestoreDefault = { [weak self] in
                self?.startDefaultRestore()
            }
        }

        registerScrollViews(primary: primaryPane.tableView, secondary: secondaryPane.tableView)

        observationID = store.addObserver(self) { [weak self] _ in
            self?.syncUI()
        }
        syncUI()
    }

    override func adaptiveLayoutDidChange(to layout: DuoSplitLayout) {
        primaryPane.setMode(layout.isSplit ? .slotAndCleanup : .all)
        secondaryPane.syncUI()
    }

    private func syncUI() {
        updateNavBarState()
        primaryPane.syncUI()
        if currentLayout.isSplit {
            secondaryPane.syncUI()
        }
    }

    private func updateNavBarState() {
        LiquidGlass.setSubtitle("\(store.selectedSlot.title) · \(store.selectedSlot.linkName)", on: navigationItem)
        refreshBarItem.isEnabled = !store.isWorking && !store.isRefreshing
        slotMenuBarItem.isEnabled = !store.isWorking
        slotMenuBarItem.menu = UIMenu(children: CarrierSlot.allCases.map { slot in
            let descriptor = store.descriptor(for: slot)
            let title = descriptor.isKnown ? "\(slot.title) · \(descriptor.shortName)" : slot.title
            return UIAction(
                title: title,
                state: store.selectedSlot == slot ? .on : .off
            ) { [weak self] _ in
                Haptics.selection()
                self?.store.selectSlot(slot)
            }
        })
    }

    @objc private func handleRefresh() {
        Haptics.light()
        store.refresh()
    }

    // MARK: - Restore Default

    private func startDefaultRestore(code: String? = nil) {
        store.prepareDefaultRestore(code: code) { [weak self] step in
            guard let self else { return }
            switch step {
            case .needsCode:
                self.askForCarrierCode(message: L10n.tr("default.code.message", self.store.selectedSlot.title))
            case .notFound(let code):
                self.askForCarrierCode(message: L10n.tr("default.code.not_found", code))
            case .alreadyActive(let candidate):
                let alert = UIAlertController(
                    title: L10n.tr("default.already.title"),
                    message: L10n.tr("default.already.message", candidate.path),
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: L10n.tr("default.other_code"), style: .default) { [weak self] _ in
                    self?.askForCarrierCode()
                })
                alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
                self.present(alert, animated: true)
            case .choose(let code, let candidates, let verified):
                self.confirmDefault(code: code, candidates: candidates, verified: verified)
            }
        }
    }

    private func askForCarrierCode(message: String? = nil) {
        let alert = UIAlertController(
            title: L10n.tr("default.code.title"),
            message: message ?? L10n.tr("default.code.message", store.selectedSlot.title),
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "23410"
            field.keyboardType = .asciiCapableNumberPad
            field.accessibilityIdentifier = "carrier-code-field"
        }
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("default.code.find"), style: .default) { [weak self, weak alert] _ in
            let code = (alert?.textFields?.first?.text ?? "").filter { $0.isASCII && $0.isNumber }
            guard code.count == 5 || code.count == 6 else {
                self?.askForCarrierCode(message: L10n.tr("default.code.invalid"))
                return
            }
            self?.startDefaultRestore(code: code)
        })
        alert.addAction(UIAlertAction(title: L10n.tr("picker.from_list"), style: .default) { [weak self] _ in
            let picker = CarrierPickerViewController(currentPath: nil) { [weak self] path, verified in
                let candidate = CSDefaultCandidate()
                candidate.path = path
                self?.confirmDefault(code: (path as NSString).lastPathComponent, candidates: [candidate], verified: verified)
            }
            self?.present(UINavigationController(rootViewController: picker), animated: true)
        })
        present(alert, animated: true)
    }

    private func confirmDefault(code: String, candidates: [CSDefaultCandidate], verified: Bool) {
        let slot = store.selectedSlot
        var message = L10n.tr("default.confirm.message", slot.title, slot.linkName, code)
        if candidates.count == 1 {
            message += "\n\n" + candidates[0].path
        } else {
            message += "\n\n" + L10n.tr("default.confirm.choose")
        }
        if !verified { message += "\n\n" + L10n.tr("default.confirm.unverified") }
        let alert = UIAlertController(
            title: L10n.tr("default.confirm.title"),
            message: message,
            preferredStyle: .alert
        )
        for candidate in candidates {
            let entry = (candidate.path as NSString).lastPathComponent
            let name = candidate.bundleName.map { "\($0) (\(entry))" } ?? entry
            let title = candidates.count == 1 ? L10n.tr("common.restore") : name
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.store.restoreDefault(candidate)
            })
        }
        alert.addAction(UIAlertAction(title: L10n.tr("default.other_code"), style: .default) { [weak self] _ in
            self?.askForCarrierCode()
        })
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - Confirmation Alerts

    private func confirmRestore(_ item: CSBackupItem) {
        let descriptor = CarrierDescriptor.describe(item.target)
        let mode = String(format: "%04o", store.restoreModeForBackup(named: item.name))
        let message = L10n.tr(
            "backups.alert.restore.message",
            store.selectedSlot.title,
            store.selectedSlot.linkName,
            descriptor.fullName,
            descriptor.code,
            mode
        )
        let alert = UIAlertController(
            title: L10n.tr("backups.alert.restore.title"),
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.restore"), style: .default) { [weak self] _ in
            self?.store.restoreBackup(named: item.name)
        })
        present(alert, animated: true)
    }

    private func confirmDelete(_ item: CSBackupItem) {
        let descriptor = CarrierDescriptor.describe(item.target)
        var message = L10n.tr(
            "backups.alert.delete.message",
            store.selectedSlot.title,
            descriptor.fullName,
            descriptor.code
        )
        if store.backups.count == 1 {
            message += "\n\n" + L10n.tr("backups.alert.delete.last_warning")
        }
        let alert = UIAlertController(
            title: L10n.tr("backups.alert.delete.title"),
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.delete"), style: .destructive) { [weak self] _ in
            self?.store.deleteBackups(named: [item.name])
        })
        present(alert, animated: true)
    }

    private func confirmCleanUpOldBackups() {
        let oldItems = store.oldAutomaticBackups
        guard !oldItems.isEmpty else { return }
        let alert = UIAlertController(
            title: L10n.tr("backups.alert.cleanup.title", oldItems.count),
            message: L10n.tr("backups.alert.cleanup.message", store.selectedSlot.title),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.delete"), style: .destructive) { [weak self] _ in
            self?.store.deleteBackups(named: oldItems.map(\.name))
        })
        present(alert, animated: true)
    }
}

private final class BackupsPaneTableViewController: UITableViewController {
    enum PaneMode {
        case all
        case slotAndCleanup
        case backupsList
    }

    private enum Section {
        case slot
        case slotSummary
        case restoreDefault
        case cleanup
        case backup(index: Int)
        case empty
    }

    private let store: SimLinkStore
    private var mode: PaneMode
    private var activeSections: [Section] = []

    var onConfirmRestore: ((CSBackupItem) -> Void)?
    var onConfirmDelete: ((CSBackupItem) -> Void)?
    var onConfirmCleanup: (() -> Void)?
    var onRestoreDefault: (() -> Void)?

    init(store: SimLinkStore, mode: PaneMode) {
        self.store = store
        self.mode = mode
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .systemGroupedBackground
        tableView.cellLayoutMarginsFollowReadableWidth = (mode == .all)
        tableView.contentInset.bottom = 24
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 140
        tableView.sectionHeaderHeight = UITableView.automaticDimension
        tableView.sectionFooterHeight = UITableView.automaticDimension

        tableView.register(SlotSegmentedCell.self, forCellReuseIdentifier: SlotSegmentedCell.reuseID)
        tableView.register(KeyValueRowCell.self, forCellReuseIdentifier: KeyValueRowCell.reuseID)
        tableView.register(BackupItemCell.self, forCellReuseIdentifier: BackupItemCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "CleanupCell")
        tableView.register(EmptyBackupsCell.self, forCellReuseIdentifier: EmptyBackupsCell.reuseID)

        let pullRefresh = UIRefreshControl()
        pullRefresh.addTarget(self, action: #selector(handlePullRefresh), for: .valueChanged)
        refreshControl = pullRefresh

        rebuildSections()
    }

    func setMode(_ newMode: PaneMode) {
        guard mode != newMode else { return }
        mode = newMode
        tableView.cellLayoutMarginsFollowReadableWidth = (mode == .all)
        syncUI()
    }

    func syncUI() {
        rebuildSections()
        if !store.isRefreshing, refreshControl?.isRefreshing == true {
            refreshControl?.endRefreshing()
        }
        guard isViewLoaded else { return }
        UIView.performWithoutAnimation {
            tableView.reloadData()
        }
    }

    private func rebuildSections() {
        var next: [Section] = []
        switch mode {
        case .all:
            next.append(.slot)
            next.append(.restoreDefault)
            if store.backups.isEmpty {
                next.append(.empty)
            } else {
                if !store.oldAutomaticBackups.isEmpty {
                    next.append(.cleanup)
                }
                for index in store.backups.indices {
                    next.append(.backup(index: index))
                }
            }
        case .slotAndCleanup:
            next.append(.slot)
            next.append(.slotSummary)
            next.append(.restoreDefault)
            if !store.oldAutomaticBackups.isEmpty {
                next.append(.cleanup)
            }
        case .backupsList:
            if store.backups.isEmpty {
                next.append(.empty)
            } else {
                for index in store.backups.indices {
                    next.append(.backup(index: index))
                }
            }
        }
        activeSections = next
    }

    @objc private func handlePullRefresh() {
        store.refresh()
        if store.isDemoMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refreshControl?.endRefreshing()
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        activeSections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch activeSections[section] {
        case .slot, .restoreDefault, .cleanup, .backup, .empty:
            return 1
        case .slotSummary:
            return 3
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch activeSections[section] {
        case .slot:
            return L10n.tr("backups.section.slot")
        case .slotSummary:
            return L10n.tr("diag.section.status")
        case .cleanup:
            return L10n.tr("backups.section.cleanup")
        case .backup(let index):
            return index == 0 ? L10n.tr("backups.section.list", store.backups.count) : nil
        case .restoreDefault, .empty:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch activeSections[section] {
        case .restoreDefault:
            return L10n.tr("default.footer")
        case .slotSummary:
            return L10n.tr("backups.footer.info", store.selectedSlot.title, store.selectedSlot.linkName)
        case .backup(let index) where mode == .all && index == store.backups.count - 1:
            return L10n.tr("backups.footer.info", store.selectedSlot.title, store.selectedSlot.linkName)
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if case .backup(let index) = activeSections[section], index > 0 {
            return 6
        }
        return UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        if case .backup(let index) = activeSections[section], index < store.backups.count - 1 {
            return 8
        }
        return UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch activeSections[indexPath.section] {
        case .slot:
            let cell = tableView.dequeueReusableCell(withIdentifier: SlotSegmentedCell.reuseID, for: indexPath) as! SlotSegmentedCell
            cell.configure(
                selectedSlot: store.selectedSlot,
                slot1Descriptor: store.descriptor(for: .one),
                slot2Descriptor: store.descriptor(for: .two),
                enabled: !store.isWorking
            )
            cell.onSlotChanged = { [weak self] slot in
                self?.store.selectSlot(slot)
            }
            return cell

        case .slotSummary:
            let cell = tableView.dequeueReusableCell(withIdentifier: KeyValueRowCell.reuseID, for: indexPath) as! KeyValueRowCell
            switch indexPath.row {
            case 0:
                let desc = store.currentDescriptor
                let value = desc.isKnown ? "\(desc.fullName) · \(desc.code)" : L10n.tr("common.not_detected")
                cell.configure(key: L10n.tr("diag.row.current_target"), value: value)
            case 1:
                let dirMode = store.status?.directoryModeString ?? "—"
                let locked = store.isDirectoryLocked
                let desc = locked ? L10n.tr("diag.value.locked") : L10n.tr("diag.value.writable")
                cell.configure(
                    key: L10n.tr("diag.row.dir_mode"),
                    value: "\(dirMode) · \(desc)",
                    tint: locked ? .systemOrange : .systemGreen,
                    monospaced: true
                )
            default:
                cell.configure(
                    key: L10n.tr("diag.row.backups"),
                    value: "\(store.backups.count)",
                    monospaced: true
                )
            }
            return cell

        case .restoreDefault:
            let cell = tableView.dequeueReusableCell(withIdentifier: "CleanupCell", for: indexPath)
            let color: UIColor = store.canRestoreDefault ? .systemBlue : .secondaryLabel
            cell.backgroundColor = .secondarySystemGroupedBackground
            var config = cell.defaultContentConfiguration()
            config.text = L10n.tr("default.button")
            config.textProperties.color = color
            config.textProperties.font = SimLinkFont.preferred(.subheadline, weight: .semibold)
            config.image = UIImage(systemName: "simcard")
            config.imageProperties.tintColor = color
            cell.contentConfiguration = config
            cell.accessibilityIdentifier = "restore-default-button"
            cell.accessibilityTraits = store.canRestoreDefault ? [.button] : [.button, .notEnabled]
            return cell

        case .cleanup:
            let cell = tableView.dequeueReusableCell(withIdentifier: "CleanupCell", for: indexPath)
            cell.backgroundColor = .secondarySystemGroupedBackground
            var config = cell.defaultContentConfiguration()
            config.text = L10n.tr("backups.cleanup.button", store.oldAutomaticBackups.count)
            config.textProperties.color = store.isWorking ? .secondaryLabel : .systemRed
            config.textProperties.font = SimLinkFont.preferred(.subheadline, weight: .semibold)
            config.image = UIImage(systemName: "trash")
            config.imageProperties.tintColor = store.isWorking ? .secondaryLabel : .systemRed
            cell.contentConfiguration = config
            cell.accessibilityIdentifier = "delete-old-backups-button"
            cell.accessibilityTraits = [.button]
            return cell

        case .backup(let index):
            let item = store.backups[index]
            let descriptor = CarrierDescriptor.describe(item.target)
            let isLatestRecord = store.backupRecord?.name == item.name
            let savedDate: String?
            if isLatestRecord, let createdAt = store.backupRecord?.createdAt {
                savedDate = store.formattedBackupDate(createdAt)
            } else if item.savedAt > 0 {
                savedDate = store.formattedBackupDate(Date(timeIntervalSince1970: TimeInterval(item.savedAt)))
            } else {
                savedDate = nil
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: BackupItemCell.reuseID, for: indexPath) as! BackupItemCell
            cell.configure(
                item: item,
                descriptor: descriptor,
                isLatestRecord: isLatestRecord,
                savedDateText: savedDate,
                isWorking: store.isWorking
            )
            cell.onRestore = { [weak self] in
                self?.onConfirmRestore?(item)
            }
            cell.onDelete = { [weak self] in
                self?.onConfirmDelete?(item)
            }
            return cell

        case .empty:
            let cell = tableView.dequeueReusableCell(withIdentifier: EmptyBackupsCell.reuseID, for: indexPath) as! EmptyBackupsCell
            cell.configure(slot: store.selectedSlot)
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if case .cleanup = activeSections[indexPath.section], !store.isWorking {
            onConfirmCleanup?()
        } else if case .restoreDefault = activeSections[indexPath.section], store.canRestoreDefault {
            onRestoreDefault?()
        }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard case .backup(let index) = activeSections[indexPath.section], !store.isWorking else { return nil }
        let item = store.backups[index]
        let deleteAction = UIContextualAction(style: .destructive, title: L10n.tr("common.delete")) { [weak self] _, _, done in
            self?.onConfirmDelete?(item)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [deleteAction])
    }
}

private final class EmptyBackupsCell: UITableViewCell {
    static let reuseID = "EmptyBackupsCell"

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        accessibilityIdentifier = "backups-empty-state"

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 34, weight: .regular)
        iconView.image = UIImage(systemName: "clock.arrow.circlepath", withConfiguration: symbolConfig)
        iconView.tintColor = .tertiaryLabel
        iconView.contentMode = .scaleAspectFit

        titleLabel.font = SimLinkFont.preferred(.headline, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontForContentSizeCategory = true

        messageLabel.font = SimLinkFont.preferred(.subheadline, weight: .regular)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [iconView, titleLabel, messageLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(14, after: iconView)
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 48),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -48),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(slot: CarrierSlot) {
        titleLabel.text = L10n.tr("backups.empty.title")
        messageLabel.text = L10n.tr("backups.empty.message", slot.title, slot.linkName)
    }
}
