import UIKit

final class BackupsViewController: UITableViewController {
    private enum Section {
        case slot
        case cleanup
        case backup(index: Int)
        case empty
    }

    private let store: SimLinkStore
    private var observationID: UUID?
    private var activeSections: [Section] = []

    private lazy var refreshBarItem = UIBarButtonItem(
        image: UIImage(systemName: "arrow.clockwise"),
        style: .plain,
        target: self,
        action: #selector(handleRefresh)
    )

    init(store: SimLinkStore) {
        self.store = store
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit {
        if let observationID { store.removeObserver(observationID) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.tr("tab.backups")
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItem = refreshBarItem

        tableView.backgroundColor = .systemGroupedBackground
        tableView.cellLayoutMarginsFollowReadableWidth = true
        tableView.contentInset.bottom = 20
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 140
        tableView.sectionHeaderHeight = UITableView.automaticDimension
        tableView.sectionFooterHeight = UITableView.automaticDimension

        tableView.register(SlotSegmentedCell.self, forCellReuseIdentifier: SlotSegmentedCell.reuseID)
        tableView.register(BackupItemCell.self, forCellReuseIdentifier: BackupItemCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "CleanupCell")
        tableView.register(EmptyBackupsCell.self, forCellReuseIdentifier: EmptyBackupsCell.reuseID)

        let pullRefresh = UIRefreshControl()
        pullRefresh.addTarget(self, action: #selector(handlePullRefresh), for: .valueChanged)
        refreshControl = pullRefresh

        observationID = store.addObserver(self) { [weak self] _ in
            self?.syncUI()
        }
        syncUI()
    }

    private func rebuildSections() {
        var next: [Section] = [.slot]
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
        activeSections = next
    }

    private func syncUI() {
        rebuildSections()
        if !store.isRefreshing, refreshControl?.isRefreshing == true {
            refreshControl?.endRefreshing()
        }
        refreshBarItem.isEnabled = !store.isWorking && !store.isRefreshing
        UIView.performWithoutAnimation {
            tableView.reloadData()
        }
    }

    @objc private func handleRefresh() {
        Haptics.light()
        store.refresh()
    }

    @objc private func handlePullRefresh() {
        store.refresh()
        if store.isDemoMode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refreshControl?.endRefreshing()
            }
        }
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

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        activeSections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch activeSections[section] {
        case .slot, .cleanup, .backup, .empty:
            return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch activeSections[section] {
        case .slot:
            return L10n.tr("backups.section.slot")
        case .cleanup:
            return L10n.tr("backups.section.cleanup")
        case .backup(let index):
            return index == 0 ? L10n.tr("backups.section.list", store.backups.count) : nil
        case .empty:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch activeSections[section] {
        case .backup(let index) where index == store.backups.count - 1:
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
                self?.confirmRestore(item)
            }
            cell.onDelete = { [weak self] in
                self?.confirmDelete(item)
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
            confirmCleanUpOldBackups()
        }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard case .backup(let index) = activeSections[indexPath.section], !store.isWorking else { return nil }
        let item = store.backups[index]
        let deleteAction = UIContextualAction(style: .destructive, title: L10n.tr("common.delete")) { [weak self] _, _, done in
            self?.confirmDelete(item)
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
