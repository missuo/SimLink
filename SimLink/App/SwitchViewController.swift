import UIKit

final class SwitchViewController: DuoAdaptiveSplitViewController {
    private let store: SimLinkStore
    private let primaryPane: SwitchPaneTableViewController
    private let secondaryPane: SwitchPaneTableViewController
    private var observationID: UUID?
    private var didAutoScrollDemo = false

    private lazy var lockBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("switch.lock.master.title"),
        systemImage: "lock.open.fill",
        target: self,
        action: #selector(handleLockTapped),
        priority: .high,
        identifier: "nav-lock-button"
    )

    private lazy var refreshBarItem: UIBarButtonItem = LiquidGlass.makeBarButtonItem(
        title: L10n.tr("common.refresh"),
        systemImage: "arrow.clockwise",
        target: self,
        action: #selector(handleRefreshTapped),
        priority: .standard,
        identifier: "nav-refresh-button"
    )

    init(store: SimLinkStore) {
        self.store = store
        self.primaryPane = SwitchPaneTableViewController(store: store, mode: .all)
        self.secondaryPane = SwitchPaneTableViewController(store: store, mode: .controls)
        super.init(primary: primaryPane, secondary: secondaryPane)
    }

    deinit {
        if let observationID { store.removeObserver(observationID) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.tr("app.name")
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItems = [refreshBarItem, lockBarItem]
        LiquidGlass.configureVerticalBar(for: navigationItem, compression: .prefersTabBar)

        primaryPane.onRequestSwitchConfirmation = { [weak self] in
            self?.presentSwitchConfirmation()
        }
        primaryPane.onRequestCellularGuide = { [weak self] in
            self?.presentCellularSettingsGuide()
        }
        secondaryPane.onRequestSwitchConfirmation = { [weak self] in
            self?.presentSwitchConfirmation()
        }
        secondaryPane.onRequestCellularGuide = { [weak self] in
            self?.presentCellularSettingsGuide()
        }

        registerScrollViews(primary: primaryPane.tableView, secondary: secondaryPane.tableView)

        observationID = store.addObserver(self) { [weak self] _ in
            self?.syncUI()
        }
        syncUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
        if !didAutoScrollDemo && ProcessInfo.processInfo.arguments.contains("--demo-scroll-bottom") {
            didAutoScrollDemo = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self,
                      let targetTable = (self.currentLayout.isSplit ? self.secondaryPane.tableView : self.primaryPane.tableView) else {
                    return
                }
                let lastSection = max(0, targetTable.numberOfSections - 1)
                let lastRow = max(0, targetTable.numberOfRows(inSection: lastSection) - 1)
                targetTable.scrollToRow(at: IndexPath(row: lastRow, section: lastSection), at: .bottom, animated: true)
            }
        }
        #endif
    }

    override func adaptiveLayoutDidChange(to layout: DuoSplitLayout) {
        primaryPane.setMode(layout.isSplit ? .overview : .all)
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
        LiquidGlass.setSubtitle("\(store.selectedSlot.title) · \(store.activeModeValue)", on: navigationItem)

        let ready = store.status?.accessReady ?? false
        let locked = store.isDirectoryLocked
        lockBarItem.image = UIImage(systemName: locked ? "lock.fill" : "lock.open.fill")
        lockBarItem.tintColor = ready ? (locked ? .systemOrange : .systemGreen) : .tertiaryLabel
        lockBarItem.isEnabled = ready && !store.isWorking && !store.isRefreshing

        refreshBarItem.isEnabled = !store.isWorking && !store.isRefreshing
    }

    // MARK: - Actions

    @objc private func handleLockTapped() {
        Haptics.light()
        store.setBundleLinksLocked(!store.isDirectoryLocked)
    }

    @objc private func handleRefreshTapped() {
        Haptics.light()
        store.refresh()
    }

    private func presentSwitchConfirmation() {
        let alert = UIAlertController(
            title: L10n.tr("switch.confirm.title"),
            message: store.switchConfirmationMessage,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("switch.confirm.action"), style: .default) { [weak self] _ in
            self?.store.performSwitch()
        })
        present(alert, animated: true)
    }

    private func presentCellularSettingsGuide() {
        let alert = UIAlertController(
            title: L10n.tr("switch.check.settings_guide"),
            message: L10n.tr("switch.check.settings_guide.message", store.selectedSlot.title),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .default))
        present(alert, animated: true)
    }
}

private final class SwitchPaneTableViewController: UITableViewController {
    enum PaneMode {
        case all
        case overview
        case controls
    }

    private enum Section: Int {
        case access
        case slot
        case target
        case permissions
        case checklist
        case action
    }

    private let store: SimLinkStore
    private var mode: PaneMode
    private var activeSections: [Section] = []

    var onRequestSwitchConfirmation: (() -> Void)?
    var onRequestCellularGuide: (() -> Void)?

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
        tableView.estimatedRowHeight = 64
        tableView.sectionHeaderHeight = UITableView.automaticDimension
        tableView.sectionFooterHeight = UITableView.automaticDimension
        tableView.estimatedSectionHeaderHeight = 32
        tableView.estimatedSectionFooterHeight = 28

        tableView.register(AccessBannerCell.self, forCellReuseIdentifier: AccessBannerCell.reuseID)
        tableView.register(SlotSegmentedCell.self, forCellReuseIdentifier: SlotSegmentedCell.reuseID)
        tableView.register(StatusOverviewCell.self, forCellReuseIdentifier: StatusOverviewCell.reuseID)
        tableView.register(TargetOptionCell.self, forCellReuseIdentifier: TargetOptionCell.reuseID)
        tableView.register(SwitchOptionCell.self, forCellReuseIdentifier: SwitchOptionCell.reuseID)
        tableView.register(ChecklistOptionCell.self, forCellReuseIdentifier: ChecklistOptionCell.reuseID)
        tableView.register(PrimaryActionCell.self, forCellReuseIdentifier: PrimaryActionCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ActionTextCell")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "LoadingCell")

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
            if let status = store.status, !status.accessReady {
                next.append(.access)
            }
            next.append(contentsOf: [.slot, .target, .permissions, .checklist, .action])
        case .overview:
            if let status = store.status, !status.accessReady {
                next.append(.access)
            }
            next.append(contentsOf: [.slot, .target])
        case .controls:
            next.append(contentsOf: [.permissions, .checklist, .action])
        }
        activeSections = next
    }

    private var showsUseDataSlotRow: Bool {
        guard let detected = store.autoDetectedSlot else { return false }
        return detected != store.selectedSlot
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
        case .access:
            return 1
        case .slot:
            return showsUseDataSlotRow ? 3 : 2
        case .target:
            return CarrierTarget.allCases.count + 1
        case .permissions:
            return 2
        case .checklist:
            return 4
        case .action:
            return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch activeSections[section] {
        case .access:
            return nil
        case .slot:
            return L10n.tr("switch.section.slot")
        case .target:
            return L10n.tr("switch.section.target")
        case .permissions:
            return L10n.tr("switch.section.permissions")
        case .checklist:
            return L10n.tr("switch.section.checklist")
        case .action:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch activeSections[section] {
        case .access:
            return nil
        case .slot:
            return store.autoDetectionMessage
        case .target:
            return L10n.tr("switch.target.footer")
        case .permissions:
            return L10n.tr("switch.lock.footer")
        case .checklist:
            return nil
        case .action:
            return L10n.tr("switch.action.footer", store.selectedSlot.title, store.selectedSlot.linkName)
        }
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard let footer = view as? UITableViewHeaderFooterView else { return }
        switch activeSections[section] {
        case .slot:
            footer.textLabel?.accessibilityIdentifier = "auto-detection-message"
        case .action:
            footer.textLabel?.accessibilityIdentifier = "disclaimer"
        default:
            footer.textLabel?.accessibilityIdentifier = nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch activeSections[indexPath.section] {
        case .access:
            let cell = tableView.dequeueReusableCell(withIdentifier: AccessBannerCell.reuseID, for: indexPath) as! AccessBannerCell
            cell.configure(
                title: store.accessBannerTitle,
                message: store.accessBannerMessage,
                errorText: store.status?.accessError,
                isRefreshing: store.isRefreshing
            )
            cell.onPickFolder = { [weak self] in
                self?.store.requestFolderPicker()
            }
            cell.onRetry = { [weak self] in
                self?.store.refresh()
            }
            return cell

        case .slot:
            if indexPath.row == 0 {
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
            } else if indexPath.row == 1 {
                if store.status == nil {
                    let cell = tableView.dequeueReusableCell(withIdentifier: "LoadingCell", for: indexPath)
                    cell.selectionStyle = .none
                    cell.backgroundColor = .secondarySystemGroupedBackground
                    var config = cell.defaultContentConfiguration()
                    config.text = L10n.tr("switch.status.loading", store.selectedSlot.title, store.selectedSlot.linkName)
                    config.textProperties.color = .secondaryLabel
                    config.textProperties.font = SimLinkFont.preferred(.subheadline, weight: .regular)
                    cell.contentConfiguration = config
                    let spinner = UIActivityIndicatorView(style: .medium)
                    spinner.startAnimating()
                    cell.accessoryView = spinner
                    return cell
                }
                let cell = tableView.dequeueReusableCell(withIdentifier: StatusOverviewCell.reuseID, for: indexPath) as! StatusOverviewCell
                cell.configure(
                    slot: store.selectedSlot,
                    status: store.status,
                    current: store.currentDescriptor,
                    selected: store.selectedDescriptor,
                    isCurrentTargetSelected: store.isCurrentTargetSelected,
                    modeSummary: store.activeModeSummary,
                    isModeAvailable: store.isActiveModeAvailable
                )
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: "ActionTextCell", for: indexPath)
                cell.backgroundColor = .secondarySystemGroupedBackground
                cell.accessoryType = .none
                cell.accessoryView = nil
                var config = cell.defaultContentConfiguration()
                let detectedTitle = store.autoDetectedSlot?.title ?? ""
                config.text = L10n.tr("switch.autodetect.use_data_slot", detectedTitle)
                config.textProperties.color = .systemBlue
                config.textProperties.font = SimLinkFont.preferred(.subheadline, weight: .medium)
                config.image = UIImage(systemName: "antenna.radiowaves.left.and.right")
                config.imageProperties.tintColor = .systemBlue
                cell.contentConfiguration = config
                cell.accessibilityIdentifier = "use-data-slot"
                cell.accessibilityTraits = [.button]
                return cell
            }

        case .target where indexPath.row == CarrierTarget.allCases.count:
            let cell = tableView.dequeueReusableCell(withIdentifier: "ActionTextCell", for: indexPath)
            cell.backgroundColor = .secondarySystemGroupedBackground
            cell.accessoryView = nil
            cell.accessoryType = store.customTargetPath == nil ? .disclosureIndicator : .checkmark
            var config = cell.defaultContentConfiguration()
            config.text = L10n.tr("picker.more")
            config.textProperties.color = .systemBlue
            config.textProperties.font = SimLinkFont.preferred(.body, weight: .medium)
            if let path = store.customTargetPath {
                let selected = store.selectedDescriptor
                config.secondaryText = "\(selected.fullName) · \((path as NSString).lastPathComponent)"
                config.secondaryTextProperties.color = .secondaryLabel
            }
            cell.contentConfiguration = config
            cell.accessibilityIdentifier = "target-more"
            cell.accessibilityTraits = store.customTargetPath == nil ? [.button] : [.button, .selected]
            return cell

        case .target:
            let target = CarrierTarget.allCases[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: TargetOptionCell.reuseID, for: indexPath) as! TargetOptionCell
            let currentTarget = CarrierTarget.from(path: store.status?.linkTarget)
            cell.configure(
                target: target,
                isSelected: store.customTargetPath == nil && store.selectedTarget == target,
                isCurrentActive: currentTarget == target
            )
            return cell

        case .permissions:
            let cell = tableView.dequeueReusableCell(withIdentifier: SwitchOptionCell.reuseID, for: indexPath) as! SwitchOptionCell
            if indexPath.row == 0 {
                let ready = store.status?.accessReady ?? false
                let locked = store.isDirectoryLocked
                let modeText = store.status?.directoryModeString ?? "—"
                let subtitle: String
                if !ready {
                    subtitle = L10n.tr("switch.lock.master.unavailable")
                } else if locked {
                    subtitle = L10n.tr("switch.lock.master.locked", modeText)
                } else {
                    subtitle = L10n.tr("switch.lock.master.unlocked", modeText)
                }
                cell.configure(
                    title: L10n.tr("switch.lock.master.title"),
                    subtitle: subtitle,
                    isOn: !locked,
                    isEnabled: ready && !store.isWorking && !store.isRefreshing,
                    identifier: "bundlelinks-lock-toggle"
                )
                cell.onToggle = { [weak self] isWritable in
                    self?.store.setBundleLinksLocked(!isWritable)
                }
            } else {
                cell.configure(
                    title: L10n.tr("switch.lock.after.title"),
                    subtitle: L10n.tr("switch.lock.after.subtitle"),
                    isOn: store.lockAfterSwitch,
                    isEnabled: !store.isWorking,
                    identifier: "lock-after-switch-toggle"
                )
                cell.onToggle = { [weak self] shouldLock in
                    self?.store.setLockAfterSwitch(shouldLock)
                }
            }
            return cell

        case .checklist:
            if indexPath.row < 3 {
                let cell = tableView.dequeueReusableCell(withIdentifier: ChecklistOptionCell.reuseID, for: indexPath) as! ChecklistOptionCell
                switch indexPath.row {
                case 0:
                    cell.configure(
                        title: L10n.tr("switch.check.slot.title", store.selectedSlot.title),
                        subtitle: L10n.tr("switch.check.slot.subtitle", store.selectedSlot.linkName),
                        isChecked: store.acceptsSlot,
                        identifier: "check-slot"
                    )
                case 1:
                    cell.configure(
                        title: L10n.tr("switch.check.data.title", store.selectedSlot.title),
                        subtitle: L10n.tr("switch.check.data.subtitle"),
                        isChecked: store.acceptsDataLine,
                        identifier: "check-data"
                    )
                default:
                    cell.configure(
                        title: L10n.tr("switch.check.restart.title"),
                        subtitle: L10n.tr("switch.check.restart.subtitle"),
                        isChecked: store.acceptsRestart,
                        identifier: "check-restart"
                    )
                }
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: "ActionTextCell", for: indexPath)
                cell.backgroundColor = .secondarySystemGroupedBackground
                cell.accessoryType = .disclosureIndicator
                cell.accessoryView = nil
                var config = cell.defaultContentConfiguration()
                config.text = L10n.tr("switch.check.settings_guide")
                config.textProperties.color = .systemBlue
                config.textProperties.font = SimLinkFont.preferred(.subheadline, weight: .medium)
                cell.contentConfiguration = config
                cell.accessibilityIdentifier = "settings-guide-row"
                cell.accessibilityTraits = [.button]
                return cell
            }

        case .action:
            let cell = tableView.dequeueReusableCell(withIdentifier: PrimaryActionCell.reuseID, for: indexPath) as! PrimaryActionCell
            cell.configure(
                title: store.switchButtonTitle,
                isEnabled: store.canSwitch,
                isWorking: store.isWorking
            )
            cell.onTap = { [weak self] in
                self?.onRequestSwitchConfirmation?()
            }
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        switch activeSections[indexPath.section] {
        case .slot:
            if indexPath.row == 2, let detected = store.autoDetectedSlot {
                Haptics.selection()
                store.selectSlot(detected)
            }
        case .target where indexPath.row == CarrierTarget.allCases.count:
            let picker = CarrierPickerViewController(currentPath: store.customTargetPath) { [weak self] path, _ in
                self?.store.selectCustomTarget(path: path)
            }
            present(UINavigationController(rootViewController: picker), animated: true)
        case .target:
            let target = CarrierTarget.allCases[indexPath.row]
            Haptics.selection()
            store.selectTarget(target)
            if let statusSection = activeSections.firstIndex(of: .slot),
               let statusCell = tableView.cellForRow(at: IndexPath(row: 1, section: statusSection)) {
                HighRefresh.applyTransition(to: statusCell.layer, duration: 0.18)
            }
        case .checklist:
            switch indexPath.row {
            case 0:
                Haptics.selection()
                store.toggleAcceptsSlot()
            case 1:
                Haptics.selection()
                store.toggleAcceptsDataLine()
            case 2:
                Haptics.selection()
                store.toggleAcceptsRestart()
            case 3:
                onRequestCellularGuide?()
            default:
                break
            }
        default:
            break
        }
    }
}
