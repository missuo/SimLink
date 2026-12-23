import UIKit

enum SimLinkFont {
    static func preferred(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let descriptor = base.fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
        return UIFont(descriptor: descriptor, size: base.pointSize)
    }

    static func monospaced(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let mono = UIFont.monospacedSystemFont(ofSize: base.pointSize, weight: weight)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: mono)
    }
}

final class TagPillLabel: UILabel {
    var insets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = SimLinkFont.preferred(.caption2, weight: .semibold)
        adjustsFontForContentSizeCategory = true
        textAlignment = .center
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        clipsToBounds = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(
            width: size.width + insets.left + insets.right,
            height: size.height + insets.top + insets.bottom
        )
    }

    func applyStyle(text: String, textColor: UIColor, backgroundColor: UIColor) {
        self.text = text
        self.textColor = textColor
        self.backgroundColor = backgroundColor
    }
}

// MARK: - Slot Segmented Picker Cell

final class SlotSegmentedCell: UITableViewCell {
    static let reuseID = "SlotSegmentedCell"

    let segmentedControl = UISegmentedControl(items: ["", ""])
    var onSlotChanged: ((CarrierSlot) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        segmentedControl.accessibilityIdentifier = "slot-picker"
        segmentedControl.addTarget(self, action: #selector(handleChange), for: .valueChanged)
        contentView.addSubview(segmentedControl)

        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            segmentedControl.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            segmentedControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            segmentedControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            segmentedControl.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(
        selectedSlot: CarrierSlot,
        slot1Descriptor: CarrierDescriptor,
        slot2Descriptor: CarrierDescriptor,
        enabled: Bool
    ) {
        let title1 = slot1Descriptor.isKnown
            ? "\(CarrierSlot.one.title) · \(slot1Descriptor.shortName)"
            : CarrierSlot.one.title
        let title2 = slot2Descriptor.isKnown
            ? "\(CarrierSlot.two.title) · \(slot2Descriptor.shortName)"
            : CarrierSlot.two.title

        if segmentedControl.titleForSegment(at: 0) != title1 {
            segmentedControl.setTitle(title1, forSegmentAt: 0)
        }
        if segmentedControl.titleForSegment(at: 1) != title2 {
            segmentedControl.setTitle(title2, forSegmentAt: 1)
        }
        let targetIndex = selectedSlot == .one ? 0 : 1
        if segmentedControl.selectedSegmentIndex != targetIndex {
            segmentedControl.selectedSegmentIndex = targetIndex
        }
        segmentedControl.isEnabled = enabled
    }

    @objc private func handleChange() {
        let slot: CarrierSlot = segmentedControl.selectedSegmentIndex == 0 ? .one : .two
        Haptics.selection()
        onSlotChanged?(slot)
    }
}

// MARK: - Status Overview Cell

final class StatusOverviewCell: UITableViewCell {
    static let reuseID = "StatusOverviewCell"

    private let linkLabel = UILabel()
    private let statusPill = TagPillLabel()
    private let separatorLine = UIView()

    private let currentCaptionLabel = UILabel()
    private let currentNameLabel = UILabel()
    private let currentCodeLabel = UILabel()

    private let arrowImageView = UIImageView()

    private let targetCaptionLabel = UILabel()
    private let targetNameLabel = UILabel()
    private let targetCodeLabel = UILabel()

    private let routeLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        linkLabel.font = SimLinkFont.monospaced(.caption1, weight: .medium)
        linkLabel.textColor = .secondaryLabel
        linkLabel.adjustsFontForContentSizeCategory = true
        linkLabel.lineBreakMode = .byTruncatingMiddle

        let headerRow = UIStackView(arrangedSubviews: [linkLabel, UIView(), statusPill])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8

        separatorLine.backgroundColor = .separator
        separatorLine.translatesAutoresizingMaskIntoConstraints = false
        separatorLine.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale).isActive = true

        currentCaptionLabel.font = SimLinkFont.preferred(.caption1, weight: .medium)
        currentCaptionLabel.textColor = .secondaryLabel
        currentCaptionLabel.adjustsFontForContentSizeCategory = true

        currentNameLabel.font = SimLinkFont.preferred(.title2, weight: .semibold)
        currentNameLabel.textColor = .label
        currentNameLabel.adjustsFontForContentSizeCategory = true
        currentNameLabel.adjustsFontSizeToFitWidth = true
        currentNameLabel.minimumScaleFactor = 0.75
        currentNameLabel.lineBreakMode = .byTruncatingTail

        currentCodeLabel.font = SimLinkFont.monospaced(.footnote, weight: .regular)
        currentCodeLabel.textColor = .secondaryLabel
        currentCodeLabel.adjustsFontForContentSizeCategory = true

        let leftColumn = UIStackView(arrangedSubviews: [currentCaptionLabel, currentNameLabel, currentCodeLabel])
        leftColumn.axis = .vertical
        leftColumn.alignment = .leading
        leftColumn.spacing = 4

        arrowImageView.contentMode = .scaleAspectFit
        arrowImageView.tintColor = .tertiaryLabel
        arrowImageView.setContentHuggingPriority(.required, for: .horizontal)
        arrowImageView.setContentCompressionResistancePriority(.required, for: .horizontal)

        targetCaptionLabel.font = SimLinkFont.preferred(.caption1, weight: .medium)
        targetCaptionLabel.textColor = .secondaryLabel
        targetCaptionLabel.textAlignment = .right
        targetCaptionLabel.adjustsFontForContentSizeCategory = true

        targetNameLabel.font = SimLinkFont.preferred(.title2, weight: .semibold)
        targetNameLabel.textAlignment = .right
        targetNameLabel.adjustsFontForContentSizeCategory = true
        targetNameLabel.adjustsFontSizeToFitWidth = true
        targetNameLabel.minimumScaleFactor = 0.75
        targetNameLabel.lineBreakMode = .byTruncatingTail

        targetCodeLabel.font = SimLinkFont.monospaced(.footnote, weight: .regular)
        targetCodeLabel.textColor = .secondaryLabel
        targetCodeLabel.textAlignment = .right
        targetCodeLabel.adjustsFontForContentSizeCategory = true

        let rightColumn = UIStackView(arrangedSubviews: [targetCaptionLabel, targetNameLabel, targetCodeLabel])
        rightColumn.axis = .vertical
        rightColumn.alignment = .trailing
        rightColumn.spacing = 4

        let comparisonRow = UIStackView(arrangedSubviews: [leftColumn, arrowImageView, rightColumn])
        comparisonRow.axis = .horizontal
        comparisonRow.alignment = .center
        comparisonRow.spacing = 12

        leftColumn.widthAnchor.constraint(equalTo: rightColumn.widthAnchor).isActive = true

        routeLabel.font = SimLinkFont.preferred(.caption1, weight: .regular)
        routeLabel.textColor = .secondaryLabel
        routeLabel.numberOfLines = 0
        routeLabel.adjustsFontForContentSizeCategory = true
        routeLabel.accessibilityIdentifier = "route-summary"

        let mainStack = UIStackView(arrangedSubviews: [headerRow, separatorLine, comparisonRow, routeLabel])
        mainStack.axis = .vertical
        mainStack.spacing = 14
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.setCustomSpacing(10, after: headerRow)
        mainStack.setCustomSpacing(16, after: separatorLine)
        mainStack.setCustomSpacing(14, after: comparisonRow)

        contentView.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            mainStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),
            mainStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            mainStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(
        slot: CarrierSlot,
        status: CSWorkspaceStatus?,
        current: CarrierDescriptor,
        selected: CarrierDescriptor,
        isCurrentTargetSelected: Bool,
        modeSummary: String,
        isModeAvailable: Bool
    ) {
        let modeText = status?.directoryModeString ?? "—"
        linkLabel.text = "\(slot.linkName) · \(modeText)"

        let pillText: String
        let pillTextColor: UIColor
        let pillBgColor: UIColor

        if let status {
            if !status.accessReady {
                pillText = L10n.tr("switch.status.pill.not_ready")
                pillTextColor = .systemOrange
                pillBgColor = UIColor.systemOrange.withAlphaComponent(0.12)
            } else if status.linkKind == .missing {
                pillText = L10n.tr("switch.status.pill.missing")
                pillTextColor = .systemOrange
                pillBgColor = UIColor.systemOrange.withAlphaComponent(0.12)
            } else if status.linkKind != .symbolicLink {
                pillText = L10n.tr("switch.status.pill.invalid")
                pillTextColor = .systemRed
                pillBgColor = UIColor.systemRed.withAlphaComponent(0.12)
            } else if isCurrentTargetSelected {
                pillText = L10n.tr("switch.status.pill.active")
                pillTextColor = .systemGreen
                pillBgColor = UIColor.systemGreen.withAlphaComponent(0.12)
            } else {
                pillText = L10n.tr("switch.status.pill.ready")
                pillTextColor = .secondaryLabel
                pillBgColor = .tertiarySystemFill
            }
        } else {
            pillText = L10n.tr("common.not_detected")
            pillTextColor = .secondaryLabel
            pillBgColor = .tertiarySystemFill
        }
        statusPill.applyStyle(text: pillText, textColor: pillTextColor, backgroundColor: pillBgColor)

        currentCaptionLabel.text = L10n.tr("switch.status.current_label")
        currentNameLabel.text = current.shortName
        currentCodeLabel.text = current.code

        targetCaptionLabel.text = isCurrentTargetSelected
            ? L10n.tr("switch.status.same_target")
            : L10n.tr("switch.status.target_label")
        targetNameLabel.text = selected.shortName
        targetNameLabel.textColor = isCurrentTargetSelected ? .secondaryLabel : .systemBlue
        targetCodeLabel.text = selected.code

        let symbolName = isCurrentTargetSelected ? "checkmark" : "arrow.right"
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        arrowImageView.image = UIImage(systemName: symbolName, withConfiguration: config)
        arrowImageView.tintColor = isCurrentTargetSelected ? .systemGreen : .tertiaryLabel

        routeLabel.text = modeSummary
        routeLabel.textColor = (status == nil || isModeAvailable) ? .secondaryLabel : .systemOrange
    }
}

// MARK: - Target Option Cell

final class TargetOptionCell: UITableViewCell {
    static let reuseID = "TargetOptionCell"

    private let titleLabel = UILabel()
    private let currentTag = TagPillLabel()
    private let detailLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .secondarySystemGroupedBackground

        titleLabel.font = SimLinkFont.preferred(.body, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 1

        currentTag.applyStyle(
            text: L10n.tr("switch.target.current_badge"),
            textColor: .secondaryLabel,
            backgroundColor: .tertiarySystemFill
        )

        let titleRow = UIStackView(arrangedSubviews: [titleLabel, currentTag, UIView()])
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = 8

        detailLabel.font = SimLinkFont.preferred(.footnote, weight: .regular)
        detailLabel.textColor = .secondaryLabel
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [titleRow, detailLabel])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(target: CarrierTarget, isSelected: Bool, isCurrentActive: Bool) {
        titleLabel.text = target.title
        currentTag.isHidden = !isCurrentActive
        detailLabel.text = "\(target.code) · \(target.subtitle)"
        accessoryType = isSelected ? .checkmark : .none
        accessibilityIdentifier = "target-\(target.rawValue)"
        accessibilityLabel = "\(target.title), \(target.code), \(target.subtitle)"
        accessibilityTraits = isSelected ? [.button, .selected] : [.button]
    }
}

// MARK: - Switch Option Cell

final class SwitchOptionCell: UITableViewCell {
    static let reuseID = "SwitchOptionCell"

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    let toggleSwitch = UISwitch()
    var onToggle: ((Bool) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        titleLabel.font = SimLinkFont.preferred(.body, weight: .regular)
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        subtitleLabel.font = SimLinkFont.preferred(.footnote, weight: .regular)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 4

        toggleSwitch.addTarget(self, action: #selector(handleToggle), for: .valueChanged)
        toggleSwitch.setContentHuggingPriority(.required, for: .horizontal)
        toggleSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [textStack, toggleSwitch])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 14
        row.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(
        title: String,
        subtitle: String,
        isOn: Bool,
        isEnabled: Bool,
        identifier: String
    ) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        titleLabel.textColor = isEnabled ? .label : .secondaryLabel
        if toggleSwitch.isOn != isOn {
            toggleSwitch.setOn(isOn, animated: true)
        }
        toggleSwitch.isEnabled = isEnabled
        toggleSwitch.accessibilityIdentifier = identifier
        toggleSwitch.accessibilityLabel = title
    }

    @objc private func handleToggle() {
        onToggle?(toggleSwitch.isOn)
    }
}

// MARK: - Checklist Option Cell

final class ChecklistOptionCell: UITableViewCell {
    static let reuseID = "ChecklistOptionCell"

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .secondarySystemGroupedBackground

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),
        ])

        titleLabel.font = SimLinkFont.preferred(.subheadline, weight: .medium)
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        subtitleLabel.font = SimLinkFont.preferred(.footnote, weight: .regular)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 4

        let row = UIStackView(arrangedSubviews: [iconView, textStack])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(title: String, subtitle: String, isChecked: Bool, identifier: String) {
        titleLabel.text = title
        subtitleLabel.text = subtitle

        let config = UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)
        let imageName = isChecked ? "checkmark.circle.fill" : "circle"
        iconView.image = UIImage(systemName: imageName, withConfiguration: config)
        iconView.tintColor = isChecked ? .systemBlue : .tertiaryLabel

        accessibilityIdentifier = identifier
        accessibilityLabel = title
        accessibilityValue = isChecked ? L10n.tr("switch.check.confirmed") : L10n.tr("switch.check.unconfirmed")
        accessibilityTraits = isChecked ? [.button, .selected] : [.button]
    }
}

// MARK: - Primary Action Cell

final class PrimaryActionCell: UITableViewCell {
    static let reuseID = "PrimaryActionCell"

    let button = UIButton(type: .system)
    var onTap: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        button.translatesAutoresizingMaskIntoConstraints = false
        button.accessibilityIdentifier = "switch-button"
        button.addTarget(self, action: #selector(handleTap), for: .touchUpInside)

        contentView.addSubview(button)
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            button.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(title: String, isEnabled: Bool, isWorking: Bool) {
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .large
        config.baseBackgroundColor = .systemBlue
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
        config.showsActivityIndicator = isWorking
        config.imagePadding = 8
        var attributed = AttributedString(title)
        attributed.font = SimLinkFont.preferred(.headline, weight: .semibold)
        config.attributedTitle = attributed
        button.configuration = config
        button.isEnabled = isEnabled && !isWorking
        button.accessibilityLabel = title
    }

    @objc private func handleTap() {
        Haptics.light()
        onTap?()
    }
}

// MARK: - Access Banner Cell

final class AccessBannerCell: UITableViewCell {
    static let reuseID = "AccessBannerCell"

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let errorLabel = UILabel()
    private let pickButton = UIButton(type: .system)
    private let retryButton = UIButton(type: .system)

    var onPickFolder: (() -> Void)?
    var onRetry: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
        iconView.image = UIImage(systemName: "folder.badge.questionmark", withConfiguration: symbolConfig)
        iconView.tintColor = .systemOrange
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.font = SimLinkFont.preferred(.headline, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        let titleRow = UIStackView(arrangedSubviews: [iconView, titleLabel])
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = 10

        messageLabel.font = SimLinkFont.preferred(.subheadline, weight: .regular)
        messageLabel.textColor = .secondaryLabel
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0

        errorLabel.font = SimLinkFont.monospaced(.caption2, weight: .regular)
        errorLabel.textColor = .tertiaryLabel
        errorLabel.adjustsFontForContentSizeCategory = true
        errorLabel.numberOfLines = 0

        pickButton.addTarget(self, action: #selector(handlePick), for: .touchUpInside)
        retryButton.addTarget(self, action: #selector(handleRetry), for: .touchUpInside)

        let buttonRow = UIStackView(arrangedSubviews: [pickButton, retryButton])
        buttonRow.axis = .horizontal
        buttonRow.distribution = .fillProportionally
        buttonRow.spacing = 10

        let stack = UIStackView(arrangedSubviews: [titleRow, messageLabel, errorLabel, buttonRow])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(14, after: errorLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(title: String, message: String, errorText: String?, isRefreshing: Bool) {
        titleLabel.text = title
        messageLabel.text = message
        errorLabel.text = errorText
        errorLabel.isHidden = (errorText ?? "").isEmpty

        var pickConfig = UIButton.Configuration.filled()
        pickConfig.cornerStyle = .medium
        pickConfig.baseBackgroundColor = .systemBlue
        pickConfig.baseForegroundColor = .white
        pickConfig.title = L10n.tr("switch.access.pick_folder")
        pickConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        pickButton.configuration = pickConfig

        var retryConfig = UIButton.Configuration.tinted()
        retryConfig.cornerStyle = .medium
        retryConfig.title = L10n.tr("switch.access.recheck")
        retryConfig.showsActivityIndicator = isRefreshing
        retryConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        retryButton.configuration = retryConfig
        retryButton.isEnabled = !isRefreshing
    }

    @objc private func handlePick() { onPickFolder?() }
    @objc private func handleRetry() { onRetry?() }
}

// MARK: - Backup Item Cell

final class BackupItemCell: UITableViewCell {
    static let reuseID = "BackupItemCell"

    private let titleLabel = UILabel()
    private let badgeLabel = TagPillLabel()
    private let metaLabel = UILabel()
    private let fileNameLabel = UILabel()
    private let targetPathLabel = UILabel()
    private let dividerH = UIView()
    private let dividerV = UIView()
    private let restoreButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    var onRestore: (() -> Void)?
    var onDelete: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        titleLabel.font = SimLinkFont.preferred(.headline, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true

        let headerRow = UIStackView(arrangedSubviews: [titleLabel, badgeLabel, UIView()])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8

        metaLabel.font = SimLinkFont.preferred(.subheadline, weight: .regular)
        metaLabel.textColor = .secondaryLabel
        metaLabel.adjustsFontForContentSizeCategory = true
        metaLabel.numberOfLines = 0

        fileNameLabel.font = SimLinkFont.monospaced(.caption2, weight: .regular)
        fileNameLabel.textColor = .secondaryLabel
        fileNameLabel.adjustsFontForContentSizeCategory = true
        fileNameLabel.numberOfLines = 2
        fileNameLabel.lineBreakMode = .byTruncatingMiddle

        targetPathLabel.font = SimLinkFont.monospaced(.caption2, weight: .regular)
        targetPathLabel.textColor = .tertiaryLabel
        targetPathLabel.adjustsFontForContentSizeCategory = true
        targetPathLabel.numberOfLines = 2
        targetPathLabel.lineBreakMode = .byTruncatingMiddle

        let infoStack = UIStackView(arrangedSubviews: [headerRow, metaLabel, fileNameLabel, targetPathLabel])
        infoStack.axis = .vertical
        infoStack.spacing = 5
        infoStack.setCustomSpacing(10, after: metaLabel)
        infoStack.translatesAutoresizingMaskIntoConstraints = false

        let pixel = 1.0 / UIScreen.main.scale
        dividerH.backgroundColor = .separator
        dividerH.translatesAutoresizingMaskIntoConstraints = false

        dividerV.backgroundColor = .separator
        dividerV.translatesAutoresizingMaskIntoConstraints = false

        restoreButton.accessibilityIdentifier = "restore-backup-button"
        restoreButton.addTarget(self, action: #selector(handleRestore), for: .touchUpInside)

        deleteButton.accessibilityIdentifier = "delete-backup-button"
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)

        var restoreConfig = UIButton.Configuration.plain()
        restoreConfig.baseForegroundColor = .systemBlue
        var restoreTitle = AttributedString(L10n.tr("common.restore"))
        restoreTitle.font = SimLinkFont.preferred(.subheadline, weight: .semibold)
        restoreConfig.attributedTitle = restoreTitle
        restoreButton.configuration = restoreConfig

        var deleteConfig = UIButton.Configuration.plain()
        deleteConfig.baseForegroundColor = .systemRed
        var deleteTitle = AttributedString(L10n.tr("common.delete"))
        deleteTitle.font = SimLinkFont.preferred(.subheadline, weight: .regular)
        deleteConfig.attributedTitle = deleteTitle
        deleteButton.configuration = deleteConfig

        restoreButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.translatesAutoresizingMaskIntoConstraints = false

        let actionBar = UIView()
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        actionBar.addSubview(restoreButton)
        actionBar.addSubview(dividerV)
        actionBar.addSubview(deleteButton)

        contentView.addSubview(infoStack)
        contentView.addSubview(dividerH)
        contentView.addSubview(actionBar)

        NSLayoutConstraint.activate([
            infoStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 15),
            infoStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            infoStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            dividerH.topAnchor.constraint(equalTo: infoStack.bottomAnchor, constant: 14),
            dividerH.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            dividerH.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            dividerH.heightAnchor.constraint(equalToConstant: pixel),

            actionBar.topAnchor.constraint(equalTo: dividerH.bottomAnchor),
            actionBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            actionBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            actionBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            actionBar.heightAnchor.constraint(equalToConstant: 46),

            dividerV.centerXAnchor.constraint(equalTo: actionBar.centerXAnchor),
            dividerV.topAnchor.constraint(equalTo: actionBar.topAnchor, constant: 10),
            dividerV.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor, constant: -10),
            dividerV.widthAnchor.constraint(equalToConstant: pixel),

            restoreButton.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor),
            restoreButton.trailingAnchor.constraint(equalTo: dividerV.leadingAnchor),
            restoreButton.topAnchor.constraint(equalTo: actionBar.topAnchor),
            restoreButton.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor),

            deleteButton.leadingAnchor.constraint(equalTo: dividerV.trailingAnchor),
            deleteButton.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            deleteButton.topAnchor.constraint(equalTo: actionBar.topAnchor),
            deleteButton.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(
        item: CSBackupItem,
        descriptor: CarrierDescriptor,
        isLatestRecord: Bool,
        savedDateText: String?,
        isWorking: Bool
    ) {
        titleLabel.text = descriptor.fullName

        if isLatestRecord {
            badgeLabel.applyStyle(
                text: L10n.tr("backups.badge.latest"),
                textColor: .systemBlue,
                backgroundColor: UIColor.systemBlue.withAlphaComponent(0.10)
            )
            badgeLabel.isHidden = false
        } else if !item.automatic {
            badgeLabel.applyStyle(
                text: L10n.tr("backups.badge.manual"),
                textColor: .secondaryLabel,
                backgroundColor: .tertiarySystemFill
            )
            badgeLabel.isHidden = false
        } else {
            badgeLabel.applyStyle(
                text: L10n.tr("backups.badge.automatic"),
                textColor: .secondaryLabel,
                backgroundColor: .tertiarySystemFill
            )
            badgeLabel.isHidden = false
        }

        if let savedDateText {
            metaLabel.text = L10n.tr("backups.meta.code_date", descriptor.code, savedDateText)
        } else {
            metaLabel.text = L10n.tr("backups.meta.code_only", descriptor.code)
        }

        fileNameLabel.text = item.name
        targetPathLabel.text = item.target

        restoreButton.isEnabled = !isWorking
        deleteButton.isEnabled = !isWorking
    }

    @objc private func handleRestore() { onRestore?() }
    @objc private func handleDelete() { onDelete?() }
}

// MARK: - Diagnostics Key-Value Cell

final class KeyValueRowCell: UITableViewCell {
    static let reuseID = "KeyValueRowCell"

    private let stackView = UIStackView()
    private let keyLabel = UILabel()
    private let valueLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        keyLabel.font = SimLinkFont.preferred(.subheadline, weight: .regular)
        keyLabel.textColor = .secondaryLabel
        keyLabel.adjustsFontForContentSizeCategory = true
        keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        keyLabel.setContentHuggingPriority(.required, for: .horizontal)

        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.numberOfLines = 0

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(keyLabel)
        stackView.addArrangedSubview(valueLabel)
        contentView.addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            stackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(
        key: String,
        value: String,
        tint: UIColor? = nil,
        monospaced: Bool = false,
        stacked: Bool = false
    ) {
        keyLabel.text = key
        valueLabel.text = value
        valueLabel.textColor = tint ?? .label

        if stacked {
            stackView.axis = .vertical
            stackView.alignment = .fill
            stackView.spacing = 5
            keyLabel.font = SimLinkFont.preferred(.caption1, weight: .medium)
            valueLabel.font = monospaced
                ? SimLinkFont.monospaced(.footnote, weight: .regular)
                : SimLinkFont.preferred(.subheadline, weight: .regular)
            valueLabel.textAlignment = .natural
        } else {
            stackView.axis = .horizontal
            stackView.alignment = .firstBaseline
            stackView.spacing = 12
            keyLabel.font = SimLinkFont.preferred(.subheadline, weight: .regular)
            valueLabel.font = monospaced
                ? SimLinkFont.monospaced(.subheadline, weight: .regular)
                : SimLinkFont.preferred(.subheadline, weight: .medium)
            valueLabel.textAlignment = .right
        }
    }
}

// MARK: - Log Viewer Cell

final class LogViewerCell: UITableViewCell {
    static let reuseID = "LogViewerCell"

    private let textView = UITextView()
    private let dividerH = UIView()
    private let dividerV = UIView()
    let copyButton = UIButton(type: .system)
    let shareButton = UIButton(type: .system)

    var onCopy: (() -> Void)?
    var onShare: ((UIView) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .secondarySystemGroupedBackground

        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = true
        textView.backgroundColor = .clear
        textView.font = UIFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        textView.textColor = .secondaryLabel
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        textView.translatesAutoresizingMaskIntoConstraints = false

        let pixel = 1.0 / UIScreen.main.scale
        dividerH.backgroundColor = .separator
        dividerH.translatesAutoresizingMaskIntoConstraints = false

        dividerV.backgroundColor = .separator
        dividerV.translatesAutoresizingMaskIntoConstraints = false

        copyButton.accessibilityIdentifier = "log-copy-button"
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        copyButton.addTarget(self, action: #selector(handleCopy), for: .touchUpInside)

        shareButton.accessibilityIdentifier = "log-share-button"
        shareButton.translatesAutoresizingMaskIntoConstraints = false
        shareButton.addTarget(self, action: #selector(handleShare), for: .touchUpInside)

        let actionBar = UIView()
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        actionBar.addSubview(copyButton)
        actionBar.addSubview(dividerV)
        actionBar.addSubview(shareButton)

        contentView.addSubview(textView)
        contentView.addSubview(dividerH)
        contentView.addSubview(actionBar)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: contentView.topAnchor),
            textView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            textView.heightAnchor.constraint(equalToConstant: 190),

            dividerH.topAnchor.constraint(equalTo: textView.bottomAnchor),
            dividerH.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            dividerH.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            dividerH.heightAnchor.constraint(equalToConstant: pixel),

            actionBar.topAnchor.constraint(equalTo: dividerH.bottomAnchor),
            actionBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            actionBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            actionBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            actionBar.heightAnchor.constraint(equalToConstant: 48),

            dividerV.centerXAnchor.constraint(equalTo: actionBar.centerXAnchor),
            dividerV.topAnchor.constraint(equalTo: actionBar.topAnchor, constant: 10),
            dividerV.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor, constant: -10),
            dividerV.widthAnchor.constraint(equalToConstant: pixel),

            copyButton.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor),
            copyButton.trailingAnchor.constraint(equalTo: dividerV.leadingAnchor),
            copyButton.topAnchor.constraint(equalTo: actionBar.topAnchor),
            copyButton.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor),

            shareButton.leadingAnchor.constraint(equalTo: dividerV.trailingAnchor),
            shareButton.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            shareButton.topAnchor.constraint(equalTo: actionBar.topAnchor),
            shareButton.bottomAnchor.constraint(equalTo: actionBar.bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(text: String, hasLog: Bool, copied: Bool) {
        textView.text = hasLog ? text : L10n.tr("diag.log.empty")

        var copyConfig = UIButton.Configuration.plain()
        copyConfig.baseForegroundColor = hasLog ? (copied ? .systemGreen : .systemBlue) : .tertiaryLabel
        copyConfig.image = UIImage(
            systemName: copied ? "checkmark" : "doc.on.doc",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        )
        copyConfig.imagePadding = 6
        var copyTitle = AttributedString(copied ? L10n.tr("diag.log.copied") : L10n.tr("diag.log.copy"))
        copyTitle.font = SimLinkFont.preferred(.subheadline, weight: .medium)
        copyConfig.attributedTitle = copyTitle
        copyButton.configuration = copyConfig
        copyButton.isEnabled = hasLog

        var shareConfig = UIButton.Configuration.plain()
        shareConfig.baseForegroundColor = hasLog ? .systemBlue : .tertiaryLabel
        shareConfig.image = UIImage(
            systemName: "square.and.arrow.up",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        )
        shareConfig.imagePadding = 6
        var shareTitle = AttributedString(L10n.tr("diag.log.share"))
        shareTitle.font = SimLinkFont.preferred(.subheadline, weight: .medium)
        shareConfig.attributedTitle = shareTitle
        shareButton.configuration = shareConfig
        shareButton.isEnabled = hasLog
    }

    @objc private func handleCopy() { onCopy?() }
    @objc private func handleShare() { onShare?(shareButton) }
}
