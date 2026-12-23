import UIKit

final class OperationSummaryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private enum Section {
        case details
        case warnings
        case restart
    }

    private struct DetailRow {
        let key: String
        let value: String
        let emphasized: Bool
        let monospaced: Bool
        let stacked: Bool
    }

    private let summary: OperationSummary
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let doneButton = UIButton(type: .system)
    private var sections: [Section] = []
    private var detailRows: [DetailRow] = []

    init(summary: OperationSummary) {
        self.summary = summary
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close,
            target: self,
            action: #selector(handleClose)
        )

        buildData()
        setupTableView()
        setupFooterBar()
        buildHeaderView()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sizeHeaderToFit()
    }

    private func buildData() {
        var rows: [DetailRow] = [
            DetailRow(
                key: L10n.tr("summary.label.before"),
                value: summary.before,
                emphasized: false,
                monospaced: false,
                stacked: false
            ),
            DetailRow(
                key: L10n.tr("summary.label.after"),
                value: summary.after,
                emphasized: true,
                monospaced: false,
                stacked: false
            ),
            DetailRow(
                key: L10n.tr("summary.label.dir_mode"),
                value: summary.directoryModeAfter,
                emphasized: false,
                monospaced: true,
                stacked: false
            ),
        ]

        if let backupName = summary.backupName {
            let key = summary.kind == .restored
                ? L10n.tr("summary.label.backup_used")
                : L10n.tr("summary.label.backup_saved")
            rows.append(DetailRow(key: key, value: backupName, emphasized: false, monospaced: true, stacked: true))
        }
        if let saved = summary.savedCurrentAs {
            rows.append(DetailRow(
                key: L10n.tr("summary.label.displaced"),
                value: saved,
                emphasized: false,
                monospaced: true,
                stacked: true
            ))
        }

        detailRows = rows
        sections = [.details]
        if !summary.warnings.isEmpty {
            sections.append(.warnings)
        }
        sections.append(.restart)
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .systemGroupedBackground
        tableView.cellLayoutMarginsFollowReadableWidth = true
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(KeyValueRowCell.self, forCellReuseIdentifier: KeyValueRowCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "PlainRowCell")
        view.addSubview(tableView)
    }

    private func setupFooterBar() {
        let footer = UIView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.backgroundColor = .systemGroupedBackground

        let separator = UIView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.backgroundColor = .separator
        footer.addSubview(separator)

        var config = UIButton.Configuration.filled()
        config.cornerStyle = .large
        config.baseBackgroundColor = .systemBlue
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        var title = AttributedString(L10n.tr("common.done"))
        title.font = SimLinkFont.preferred(.headline, weight: .semibold)
        config.attributedTitle = title
        doneButton.configuration = config
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        doneButton.accessibilityIdentifier = "summary-done-button"
        doneButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        footer.addSubview(doneButton)

        view.addSubview(footer)

        let pixel = 1.0 / UIScreen.main.scale
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: footer.topAnchor),

            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            separator.topAnchor.constraint(equalTo: footer.topAnchor),
            separator.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: footer.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: pixel),

            doneButton.topAnchor.constraint(equalTo: footer.topAnchor, constant: 12),
            doneButton.leadingAnchor.constraint(equalTo: footer.layoutMarginsGuide.leadingAnchor, constant: 4),
            doneButton.trailingAnchor.constraint(equalTo: footer.layoutMarginsGuide.trailingAnchor, constant: -4),
            doneButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            doneButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])
    }

    private func buildHeaderView() {
        let container = UIView()

        let isRestore = summary.kind == .restored
        let symbolName = isRestore ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill"
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 48, weight: .regular)
        let iconView = UIImageView(image: UIImage(systemName: symbolName, withConfiguration: symbolConfig))
        iconView.tintColor = isRestore ? .systemBlue : .systemGreen
        iconView.contentMode = .scaleAspectFit

        let titleLabel = UILabel()
        titleLabel.text = summary.title
        titleLabel.font = SimLinkFont.preferred(.title2, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        let messageLabel = UILabel()
        messageLabel.text = summary.message
        messageLabel.font = SimLinkFont.preferred(.subheadline, weight: .regular)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [iconView, titleLabel, messageLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.setCustomSpacing(14, after: iconView)
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
        ])

        tableView.tableHeaderView = container
    }

    private func sizeHeaderToFit() {
        guard let header = tableView.tableHeaderView else { return }
        let width = tableView.bounds.width
        guard width > 0 else { return }
        let targetSize = CGSize(width: width, height: UIView.layoutFittingCompressedSize.height)
        let size = header.systemLayoutSizeFitting(
            targetSize,
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        if abs(header.frame.height - size.height) > 0.5 || abs(header.frame.width - width) > 0.5 {
            header.frame = CGRect(x: 0, y: 0, width: width, height: size.height)
            tableView.tableHeaderView = header
        }
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    // MARK: - UITableViewDataSource

    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .details: return detailRows.count
        case .warnings: return summary.warnings.count
        case .restart: return 1
        }
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch sections[section] {
        case .details: return L10n.tr("summary.section.result")
        case .warnings: return L10n.tr("summary.section.warnings")
        case .restart: return nil
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {
        case .details:
            let row = detailRows[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: KeyValueRowCell.reuseID, for: indexPath) as! KeyValueRowCell
            cell.configure(
                key: row.key,
                value: row.value,
                tint: row.emphasized ? .label : .secondaryLabel,
                monospaced: row.monospaced,
                stacked: row.stacked
            )
            return cell

        case .warnings:
            let cell = tableView.dequeueReusableCell(withIdentifier: "PlainRowCell", for: indexPath)
            cell.selectionStyle = .none
            cell.backgroundColor = .secondarySystemGroupedBackground
            var config = cell.defaultContentConfiguration()
            config.text = summary.warnings[indexPath.row]
            config.textProperties.font = SimLinkFont.preferred(.footnote, weight: .regular)
            config.textProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "exclamationmark.triangle")
            config.imageProperties.tintColor = .systemOrange
            cell.contentConfiguration = config
            return cell

        case .restart:
            let cell = tableView.dequeueReusableCell(withIdentifier: "PlainRowCell", for: indexPath)
            cell.selectionStyle = .none
            cell.backgroundColor = .secondarySystemGroupedBackground
            var config = cell.defaultContentConfiguration()
            config.text = L10n.tr("summary.restart_notice")
            config.textProperties.font = SimLinkFont.preferred(.subheadline, weight: .medium)
            config.textProperties.color = .systemBlue
            config.image = UIImage(systemName: "power")
            config.imageProperties.tintColor = .systemBlue
            cell.contentConfiguration = config
            return cell
        }
    }
}
