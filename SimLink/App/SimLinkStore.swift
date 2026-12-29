import CoreTelephony
import Darwin
import Foundation
import UIKit

enum CarrierTarget: String, CaseIterable {
    case cmcc
    case cmhk
    case ctm
    case nonPublic

    /// iOS releases have used numeric folders and named bundles over time.
    /// Try the original numeric paths first, then the named iOS 27 layout.
    var candidatePaths: [String] {
        switch self {
        case .cmcc:
            return [CSCMCCBundlePath, CSCMCCNamedBundlePath]
        case .cmhk:
            return [CSCMHKBundlePath, CSCMHKNamedBundlePath]
        case .ctm:
            return [CSCTMBundlePath, CSCTMNamedBundlePath]
        case .nonPublic:
            return [CSNonPublicBundlePath]
        }
    }

    var path: String { candidatePaths[0] }

    static func from(path: String?) -> CarrierTarget? {
        guard var path, !path.isEmpty else { return nil }
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        let name = (path as NSString).lastPathComponent
        switch name {
        case "46000", "CMCC_cn.bundle":
            return .cmcc
        case "45412", "CMCC_hk.bundle":
            return .cmhk
        case "45501", "CTM_mo.bundle":
            return .ctm
        case "NonPublicNetwork.bundle":
            return .nonPublic
        default:
            return nil
        }
    }

    var title: String {
        switch self {
        case .cmcc: return L10n.tr("carrier.cmcc.title")
        case .cmhk: return L10n.tr("carrier.cmhk.title")
        case .ctm: return L10n.tr("carrier.ctm.title")
        case .nonPublic: return L10n.tr("carrier.nonpublic.title")
        }
    }

    var shortName: String {
        switch self {
        case .cmcc: return "CMCC"
        case .cmhk: return "CMHK"
        case .ctm: return "CTM"
        case .nonPublic: return "NonPublic"
        }
    }

    var fullName: String {
        switch self {
        case .cmcc: return L10n.tr("carrier.cmcc.title")
        case .cmhk: return "CMHK"
        case .ctm: return "CTM"
        case .nonPublic: return L10n.tr("carrier.nonpublic.full")
        }
    }

    var code: String {
        switch self {
        case .cmcc: return "46000"
        case .cmhk: return "45412"
        case .ctm: return "45501"
        case .nonPublic: return L10n.tr("carrier.nonpublic.code")
        }
    }

    var subtitle: String {
        switch self {
        case .cmcc: return L10n.tr("carrier.cmcc.subtitle")
        case .cmhk: return L10n.tr("carrier.cmhk.subtitle")
        case .ctm: return L10n.tr("carrier.ctm.subtitle")
        case .nonPublic: return L10n.tr("carrier.nonpublic.subtitle")
        }
    }
}

enum CarrierSlot: Int, CaseIterable {
    case one = 1
    case two = 2

    var title: String {
        L10n.tr("slot.title", rawValue)
    }

    var linkName: String {
        switch self {
        case .one: return CSCarrier1LinkName
        case .two: return CSCarrier2LinkName
        }
    }
}

struct CarrierDescriptor: Equatable {
    let shortName: String
    let fullName: String
    let code: String
    let isKnown: Bool

    static var unknown: CarrierDescriptor {
        CarrierDescriptor(
            shortName: L10n.tr("carrier.unknown.short"),
            fullName: L10n.tr("carrier.unknown.full"),
            code: L10n.tr("common.not_detected"),
            isKnown: false
        )
    }

    static func from(target: CarrierTarget) -> CarrierDescriptor {
        CarrierDescriptor(
            shortName: target.shortName,
            fullName: target.fullName,
            code: target.code,
            isKnown: true
        )
    }

    private static func normalized(_ path: String) -> String {
        var value = path
        while value.count > 1 && value.hasSuffix("/") { value.removeLast() }
        return value
    }

    static func describe(_ target: String?) -> CarrierDescriptor {
        guard let target, !target.isEmpty else { return .unknown }
        let name = (normalized(target) as NSString).lastPathComponent
        switch name {
        case "46000", "CMCC_cn.bundle":
            return from(target: .cmcc)
        case "45412", "CMCC_hk.bundle":
            return from(target: .cmhk)
        case "45501", "CTM_mo.bundle":
            return from(target: .ctm)
        case "NonPublicNetwork.bundle":
            return from(target: .nonPublic)
        default:
            if let preset = CarrierPreset.named(name) {
                return CarrierDescriptor(shortName: preset.name, fullName: preset.name, code: name, isKnown: true)
            }
            let display = name.isEmpty ? L10n.tr("carrier.unknown.short") : name
            return CarrierDescriptor(
                shortName: display,
                fullName: display,
                code: L10n.tr("carrier.path_code"),
                isKnown: true
            )
        }
    }
}

struct BackupRecord: Codable, Equatable {
    let name: String
    let target: String
    let originalDirectoryMode: UInt32
    let createdAt: Date
    let slot: Int
}

private struct LegacyBackupRecord: Decodable {
    let name: String
    let target: String
    let originalDirectoryMode: UInt32
    let createdAt: Date
}

struct AlertNotice: Equatable {
    let id = UUID()
    let title: String
    let message: String
}

struct OperationSummary: Equatable {
    enum Kind: Equatable {
        case switched
        case restored
        case defaultRestored
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let message: String
    let before: String
    let after: String
    let backupName: String?
    let savedCurrentAs: String?
    let warnings: [String]
    let directoryModeAfter: String
}

/// What the UI has to do next to put the current SIM's own bundle back.
enum DefaultRestoreStep {
    /// iOS did not reveal the SIM's code; the user has to enter it.
    case needsCode
    case notFound(code: String)
    case alreadyActive(CSDefaultCandidate)
    /// More than one candidate means the user has to choose.
    case choose(code: String, candidates: [CSDefaultCandidate], verified: Bool)
}

enum SimLinkTab: Int {
    case switchCarrier = 0
    case backups = 1
    case diagnostics = 2
}

private enum DefaultsKey {
    static let backupRecords = "carrierswitch.backupRecords.v2"
    static let legacyBackupRecord = "carrierswitch.backupRecord.v1"
    static let selectedTarget = "carrierswitch.selectedTarget.v1"
    static let customTargetPath = "carrierswitch.customTargetPath.v1"
    static let selectedSlot = "carrierswitch.selectedSlot.v1"
    static let lockAfterSwitch = "carrierswitch.lockAfterSwitch.v1"
    static let writtenTargets = "carrierswitch.writtenTargets.v1"
}

final class SimLinkStore {
    private struct Observer {
        weak var owner: AnyObject?
        let handler: (SimLinkStore) -> Void
    }

    private(set) var status: CSWorkspaceStatus?
    private(set) var isRefreshing = false
    private(set) var isWorking = false
    private(set) var backupRecords: [BackupRecord] = []
    private(set) var selectedSlot: CarrierSlot = .one
    private(set) var autoDetectedSlot: CarrierSlot?
    private(set) var autoDetectionMessage = L10n.tr("switch.autodetect.detecting")
    private(set) var autoDetectionDetail = ""
    private(set) var selectedTarget: CarrierTarget = .nonPublic
    /// A bundle picked from the full list. Overrides selectedTarget when set.
    private(set) var customTargetPath: String?
    private(set) var acceptsSlot = false
    private(set) var acceptsDataLine = false
    private(set) var acceptsRestart = false
    private(set) var lockAfterSwitch = true
    private(set) var availableUpdate: UpdateRelease?
    private(set) var isCheckingForUpdates = false

    var onPresentAlert: ((AlertNotice) -> Void)?
    var onPresentSummary: ((OperationSummary) -> Void)?
    var onPresentUpdate: ((UpdateRelease, Bool) -> Void)?
    var onRequestFolderPicker: (() -> Void)?
    var onRequestTabSwitch: ((SimLinkTab) -> Void)?

    let isDemoMode: Bool

    private let defaults = UserDefaults.standard
    private let directory = CSCarrierBundleLinksPath
    private let telephonyInfo = CTTelephonyNetworkInfo()
    private let updateChecker = UpdateChecker()
    private var observers: [UUID: Observer] = [:]
    private var didStart = false
    private var didRunDiagnosticSwitch = false
    private var statusBySlot: [Int: CSWorkspaceStatus] = [:]
    private var slotWasManuallySelected = false
    private var writeGeneration = 0
    /// Per link name, the non-default target SimLink wrote last. Empty after a
    /// default or original link was put back. A live link that differs from this
    /// was set by the system, so it is worth keeping as the original.
    private var writtenTargets: [String: String] = [:]
    private var lastAlert: AlertNotice?

    private static let backupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    init() {
        let processArguments = ProcessInfo.processInfo.arguments
        #if DEBUG
        isDemoMode = processArguments.contains("--demo-ready") || processArguments.contains("--demo-needs-access")
        #else
        isDemoMode = false
        #endif

        if !isDemoMode {
            if let savedTarget = defaults.string(forKey: DefaultsKey.selectedTarget),
               let target = CarrierTarget(rawValue: savedTarget) {
                selectedTarget = target
            }
            customTargetPath = defaults.string(forKey: DefaultsKey.customTargetPath)
            if let savedSlot = CarrierSlot(rawValue: defaults.integer(forKey: DefaultsKey.selectedSlot)) {
                selectedSlot = savedSlot
            }
            if defaults.object(forKey: DefaultsKey.lockAfterSwitch) != nil {
                lockAfterSwitch = defaults.bool(forKey: DefaultsKey.lockAfterSwitch)
            }
            writtenTargets = defaults.dictionary(forKey: DefaultsKey.writtenTargets) as? [String: String] ?? [:]
            if let data = defaults.data(forKey: DefaultsKey.backupRecords),
               let records = try? JSONDecoder().decode([BackupRecord].self, from: data) {
                backupRecords = records
            } else if let data = defaults.data(forKey: DefaultsKey.legacyBackupRecord),
                      let legacy = try? JSONDecoder().decode(LegacyBackupRecord.self, from: data) {
                let migrated = BackupRecord(
                    name: legacy.name,
                    target: legacy.target,
                    originalDirectoryMode: legacy.originalDirectoryMode,
                    createdAt: legacy.createdAt,
                    slot: 1
                )
                backupRecords = [migrated]
                saveBackupRecords()
            }
        }

        #if DEBUG
        if isDemoMode {
            installDemoStatus(
                needsAccess: processArguments.contains("--demo-needs-access"),
                arguments: processArguments
            )
        }
        #endif
    }

    // MARK: - Observation

    @discardableResult
    func addObserver(_ owner: AnyObject, handler: @escaping (SimLinkStore) -> Void) -> UUID {
        let id = UUID()
        observers[id] = Observer(owner: owner, handler: handler)
        return id
    }

    func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    private func notifyObservers() {
        var dead: [UUID] = []
        for (id, entry) in observers {
            if entry.owner == nil {
                dead.append(id)
            } else {
                entry.handler(self)
            }
        }
        for id in dead {
            observers.removeValue(forKey: id)
        }
    }

    private func emitAlert(title: String, message: String) {
        let notice = AlertNotice(title: title, message: message)
        lastAlert = notice
        onPresentAlert?(notice)
    }

    private func emitSummary(_ summary: OperationSummary) {
        onPresentSummary?(summary)
    }

    func requestFolderPicker() {
        onRequestFolderPicker?()
    }

    // MARK: - Derived State

    var currentDescriptor: CarrierDescriptor {
        CarrierDescriptor.describe(status?.linkTarget)
    }

    var selectedDescriptor: CarrierDescriptor {
        customTargetPath.map { CarrierDescriptor.describe($0) } ?? CarrierDescriptor.from(target: selectedTarget)
    }

    private var selectedPaths: [String] {
        customTargetPath.map { [$0] } ?? selectedTarget.candidatePaths
    }

    func descriptor(for slot: CarrierSlot) -> CarrierDescriptor {
        CarrierDescriptor.describe(statusBySlot[slot.rawValue]?.linkTarget)
    }

    var isCurrentTargetSelected: Bool {
        guard let current = status?.linkTarget else { return false }
        let normalized = current.hasSuffix("/") ? String(current.dropLast()) : current
        return selectedPaths.contains(normalized)
    }

    var prerequisitesMet: Bool {
        acceptsSlot && acceptsDataLine && acceptsRestart
    }

    var isDirectoryLocked: Bool {
        guard let status, status.directoryReadable else { return false }
        return status.directoryMode & 0o222 == 0
    }

    var canSwitch: Bool {
        guard let status else { return false }
        return status.accessReady
            && status.linkKind == .symbolicLink
            && prerequisitesMet
            && !isCurrentTargetSelected
            && !isWorking
            && !isDirectoryLocked
    }

    var backups: [CSBackupItem] {
        status?.backups ?? []
    }

    var backupRecord: BackupRecord? {
        backupRecords.first(where: { $0.slot == selectedSlot.rawValue })
    }

    var canRestoreDefault: Bool {
        guard let status else { return false }
        return status.accessReady && status.linkKind == .symbolicLink && !isWorking && !isRefreshing
    }

    private var isLiveLinkOriginal: Bool {
        guard let live = status?.linkTarget else { return false }
        if let written = writtenTargets[selectedSlot.linkName] { return live != written }
        // Never switched by this version: earlier backups mean SimLink made the link.
        return !backups.contains(where: { $0.automatic })
    }

    private func recordWrittenTarget(_ target: String, slot: CarrierSlot) {
        writtenTargets[slot.linkName] = target
        if !isDemoMode { defaults.set(writtenTargets, forKey: DefaultsKey.writtenTargets) }
    }

    var activeBackup: CSBackupItem? {
        guard let record = backupRecord else { return nil }
        return backups.first(where: { $0.name == record.name })
    }

    private var newestAutomaticBackup: CSBackupItem? {
        let automatic = backups.filter { $0.automatic }
        return automatic.first(where: { $0.name == backupRecord?.name }) ?? automatic.first
    }

    var oldAutomaticBackups: [CSBackupItem] {
        guard let newest = newestAutomaticBackup else { return [] }
        return backups.filter { $0.automatic && $0.name != newest.name }
    }

    func formattedBackupDate(_ date: Date) -> String {
        Self.backupDateFormatter.string(from: date)
    }

    var switchButtonTitle: String {
        if isWorking { return L10n.tr("switch.button.working") }
        if let status, !status.accessReady { return L10n.tr("switch.button.need_access") }
        if isCurrentTargetSelected { return L10n.tr("switch.button.already_active") }
        if isDirectoryLocked { return L10n.tr("switch.button.unlock_first") }
        if !prerequisitesMet { return L10n.tr("switch.button.complete_checklist") }
        return L10n.tr("switch.button.ready", selectedDescriptor.shortName)
    }

    var accessBannerTitle: String {
        guard let status else { return L10n.tr("switch.access.title.loading") }
        if !status.directoryExists { return L10n.tr("switch.access.title.missing_dir") }
        return L10n.tr("switch.access.title.denied")
    }

    var accessBannerMessage: String {
        guard let status else {
            return L10n.tr("switch.access.message.loading", selectedSlot.title, selectedSlot.linkName)
        }
        if !status.directoryExists {
            return L10n.tr("switch.access.message.missing_dir")
        }
        return L10n.tr("switch.access.message.denied")
    }

    var activeModeSummary: String {
        guard let status else { return L10n.tr("switch.mode.detecting") }
        switch status.accessMode {
        case .direct:
            return L10n.tr("switch.mode.direct")
        case .worseQuery:
            return L10n.tr("switch.mode.worse_query")
        case .hotdog:
            return L10n.tr("switch.mode.hotdog")
        case .unavailable:
            if !status.directoryExists {
                return L10n.tr("switch.mode.unavailable_missing")
            }
            return status.worseQueryAvailable
                ? L10n.tr("switch.mode.unavailable_both")
                : L10n.tr("switch.mode.unavailable_hotdog_only")
        @unknown default:
            return L10n.tr("switch.mode.unavailable_both")
        }
    }

    var activeModeValue: String {
        guard let status else { return L10n.tr("diag.value.loading") }
        switch status.accessMode {
        case .direct:
            return L10n.tr("mode.value.direct")
        case .worseQuery:
            return L10n.tr("mode.value.worse_query")
        case .hotdog:
            return L10n.tr("mode.value.hotdog")
        case .unavailable:
            if !status.directoryExists {
                return L10n.tr("mode.value.unavailable_missing")
            }
            return status.worseQueryAvailable
                ? L10n.tr("mode.value.unavailable_both")
                : L10n.tr("mode.value.unavailable_hotdog_only")
        @unknown default:
            return L10n.tr("mode.value.unavailable_both")
        }
    }

    var isActiveModeAvailable: Bool {
        guard let status else { return false }
        return status.accessMode != .unavailable
    }

    var switchConfirmationMessage: String {
        var lines: [String] = []
        lines.append(
            L10n.tr(
                "switch.confirm.from_to",
                selectedSlot.title,
                selectedSlot.linkName,
                currentDescriptor.fullName,
                currentDescriptor.code,
                selectedDescriptor.fullName,
                selectedDescriptor.code
            )
        )
        lines.append(L10n.tr("switch.confirm.backup"))
        if lockAfterSwitch {
            lines.append(L10n.tr("switch.confirm.lock"))
        }
        lines.append(L10n.tr("switch.confirm.restart"))
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Automatic Data-Line Detection

    private func targetForCarrier(mcc: String?, mnc: String?, name: String?) -> CarrierTarget? {
        let mccDigits = (mcc ?? "").filter(\.isNumber)
        var mncDigits = (mnc ?? "").filter(\.isNumber)
        if mncDigits.count == 1 { mncDigits = "0" + mncDigits }

        if mccDigits == "460" && ["00", "02", "04", "07", "08"].contains(mncDigits) {
            return .cmcc
        }
        if mccDigits == "454" && ["12", "13"].contains(mncDigits) {
            return .cmhk
        }
        if mccDigits == "455" && ["01", "04"].contains(mncDigits) {
            return .ctm
        }

        let normalized = (name ?? "").uppercased()
        if normalized.contains("CMHK") || normalized.contains("PEOPLES") ||
            normalized.contains("CHINA MOBILE HONG KONG") {
            return .cmhk
        }
        if normalized.contains("CTM") || normalized.contains("COMPANHIA DE TELECOMUNICA") {
            return .ctm
        }
        if normalized.contains("CMCC") || normalized.contains("CHINA MOBILE") ||
            normalized.contains("中国移动") || normalized.contains("中國移動") {
            return .cmcc
        }
        return nil
    }

    private func applyTelephonyDetection(_ result: [String: Any]) {
        let slotNumber = (result["slot"] as? NSNumber)?.intValue ?? 0
        let source = result["source"] as? String ?? ""
        let detail = result["detail"] as? String ?? ""
        autoDetectionDetail = detail.isEmpty ? source : "\(source): \(detail)"

        if let slot = CarrierSlot(rawValue: slotNumber) {
            let descriptor = descriptor(for: slot)
            autoDetectedSlot = slot
            autoDetectionMessage = L10n.tr("switch.autodetect.detected", slot.title, descriptor.shortName)
            applyAutoSelectedSlotIfNeeded()
            return
        }

        if applyPublicCarrierFallback() { return }
        autoDetectedSlot = nil
        autoDetectionMessage = L10n.tr("switch.autodetect.unknown")
    }

    private func applyPublicCarrierFallback() -> Bool {
        guard let serviceID = telephonyInfo.dataServiceIdentifier,
              let providers = telephonyInfo.serviceSubscriberCellularProviders,
              let carrier = providers[serviceID] else { return false }

        let mcc = carrier.mobileCountryCode ?? ""
        let mnc = carrier.mobileNetworkCode ?? ""
        let displayName = (carrier.carrierName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if mcc == "65535" || mnc == "65535" || displayName == "--" || displayName.isEmpty {
            return false
        }
        guard let activeTarget = targetForCarrier(mcc: mcc, mnc: mnc, name: displayName) else {
            autoDetectedSlot = nil
            autoDetectionMessage = L10n.tr("switch.autodetect.unsupported", displayName)
            return true
        }

        let matches = CarrierSlot.allCases.filter {
            CarrierTarget.from(path: statusBySlot[$0.rawValue]?.linkTarget) == activeTarget
        }
        if matches.count == 1 {
            let slot = matches[0]
            autoDetectedSlot = slot
            autoDetectionMessage = L10n.tr("switch.autodetect.detected", slot.title, activeTarget.shortName)
            applyAutoSelectedSlotIfNeeded()
        } else {
            autoDetectedSlot = nil
            autoDetectionMessage = L10n.tr("switch.autodetect.ambiguous", activeTarget.shortName)
        }
        return true
    }

    private func setSelectedSlot(_ slot: CarrierSlot) {
        selectedSlot = slot
        status = statusBySlot[slot.rawValue]
        acceptsSlot = false
        acceptsDataLine = false
        acceptsRestart = false
        if !isDemoMode {
            defaults.set(slot.rawValue, forKey: DefaultsKey.selectedSlot)
        }
    }

    private func applyAutoSelectedSlotIfNeeded() {
        guard !slotWasManuallySelected, !isWorking, let detected = autoDetectedSlot,
              detected != selectedSlot else { return }
        setSelectedSlot(detected)
    }

    // MARK: - Lifecycle & Refresh

    func start() {
        if didStart { return }
        didStart = true
        #if DEBUG
        if isDemoMode {
            notifyObservers()
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--demo-diagnostics") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.onRequestTabSwitch?(.diagnostics)
                }
            }
            if args.contains("--demo-all-backups") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.onRequestTabSwitch?(.backups)
                }
            }
            if args.contains("--demo-auto-switch") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.performSwitch()
                }
            }
            if args.contains("--demo-update-available") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.installDemoUpdate(presentPrompt: true)
                }
            }
            return
        }
        #endif
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.checkForUpdatesIfNeeded()
        }
    }

    func refresh() {
        if isDemoMode {
            notifyObservers()
            return
        }
        if isRefreshing || isWorking { return }
        isRefreshing = true
        notifyObservers()

        let path = directory
        let generation = writeGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let first = CSInspectWorkspace(path, CSCarrier1LinkName)
            let second = CSInspectWorkspace(path, CSCarrier2LinkName)
            let telephony = CSDetectActiveDataSlot()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRefreshing = false
                guard generation == self.writeGeneration else {
                    self.refresh()
                    return
                }
                self.adopt([1: first, 2: second])
                self.applyTelephonyDetection(telephony)
                self.persistDiagnostics()
                self.notifyObservers()
                self.runDiagnosticSwitchIfRequested()
            }
        }
    }

    private func runDiagnosticSwitchIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard !isDemoMode, !didRunDiagnosticSwitch,
              arguments.contains("--diagnostic-try-switch") || arguments.contains("--diagnostic-try-switch-lock"),
              !isRefreshing, status?.accessReady == true else { return }
        didRunDiagnosticSwitch = true
        acceptsSlot = true
        acceptsDataLine = true
        acceptsRestart = true
        setLockAfterSwitch(arguments.contains("--diagnostic-try-switch-lock"))
        performSwitch()
    }

    private func adopt(_ nextStatuses: [Int: CSWorkspaceStatus]) {
        statusBySlot = nextStatuses
        status = nextStatuses[selectedSlot.rawValue] ?? nextStatuses[1] ?? nextStatuses[2]

        let survivors = backupRecords.filter { record in
            guard let slotStatus = nextStatuses[record.slot], slotStatus.accessReady else { return true }
            return slotStatus.backups.contains(where: { $0.name == record.name })
        }
        if survivors.count != backupRecords.count {
            backupRecords = survivors
            saveBackupRecords()
        }
    }

    private func applyStatus(_ newStatus: CSWorkspaceStatus?, slot: CarrierSlot) {
        if let newStatus {
            statusBySlot[slot.rawValue] = newStatus
        }
        if selectedSlot == slot {
            status = newStatus
        }
    }

    // MARK: - User Actions

    func selectSlot(_ slot: CarrierSlot) {
        guard !isWorking else { return }
        slotWasManuallySelected = true
        guard slot != selectedSlot else { return }
        setSelectedSlot(slot)
        notifyObservers()
    }

    func selectTarget(_ target: CarrierTarget) {
        guard selectedTarget != target || customTargetPath != nil else { return }
        selectedTarget = target
        customTargetPath = nil
        if !isDemoMode {
            defaults.removeObject(forKey: DefaultsKey.customTargetPath)
            defaults.set(target.rawValue, forKey: DefaultsKey.selectedTarget)
        }
        notifyObservers()
    }

    func selectCustomTarget(path: String) {
        guard customTargetPath != path else { return }
        customTargetPath = path
        if !isDemoMode { defaults.set(path, forKey: DefaultsKey.customTargetPath) }
        notifyObservers()
    }

    func toggleAcceptsSlot() {
        acceptsSlot.toggle()
        notifyObservers()
    }

    func toggleAcceptsDataLine() {
        acceptsDataLine.toggle()
        notifyObservers()
    }

    func toggleAcceptsRestart() {
        acceptsRestart.toggle()
        notifyObservers()
    }

    func setLockAfterSwitch(_ value: Bool) {
        guard lockAfterSwitch != value else { return }
        lockAfterSwitch = value
        if !isDemoMode {
            defaults.set(value, forKey: DefaultsKey.lockAfterSwitch)
        }
        notifyObservers()
    }

    func setBundleLinksLocked(_ locked: Bool) {
        guard !isWorking, !isRefreshing, let status, status.accessReady else { return }
        guard isDirectoryLocked != locked else { return }
        #if DEBUG
        if isDemoMode {
            mutateDemoMode(locked ? 0o555 : 0o755)
            notifyObservers()
            return
        }
        #endif

        let slot = selectedSlot
        isWorking = true
        writeGeneration += 1
        notifyObservers()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSSetBundleLinksLocked(
                self?.directory ?? CSCarrierBundleLinksPath,
                locked,
                slot.linkName
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                if let nextStatus = result.status {
                    self.applyStatus(nextStatus, slot: slot)
                }
                self.notifyObservers()
                if !result.ok {
                    Haptics.error()
                    self.emitAlert(
                        title: locked ? L10n.tr("alert.lock_failed") : L10n.tr("alert.unlock_failed"),
                        message: result.message
                    )
                } else {
                    Haptics.light()
                }
                self.refresh()
            }
        }
    }

    // MARK: - Switching

    func performSwitch() {
        guard canSwitch else { return }
        let paths = selectedPaths
        let slot = selectedSlot
        let backup = nextBackupName(slot: slot)
        #if DEBUG
        if isDemoMode {
            simulateSwitch(to: paths[0], backupName: backup, kind: .switched)
            return
        }
        #endif
        writeLink(candidates: paths, backup: backup, slot: slot,
                  lock: lockAfterSwitch, kind: .switched)
    }

    private func writeLink(candidates: [String], backup: String, slot: CarrierSlot,
                           lock: Bool, kind: OperationSummary.Kind) {
        // A locked folder would stop iOS from updating the link for the next SIM.
        let unlockFirst = kind == .defaultRestored && isDirectoryLocked
        isWorking = true
        writeGeneration += 1
        notifyObservers()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let path = self?.directory ?? CSCarrierBundleLinksPath
            let result: CSOperationResult
            let unlock = unlockFirst ? CSSetBundleLinksLocked(path, false, slot.linkName) : nil
            if let unlock, !unlock.ok {
                unlock.temporaryUnlockFailed = true
                result = unlock
            } else {
                result = CSSwitchLinkToCandidates(path, slot.linkName, candidates, backup, lock)
                if unlockFirst, !result.ok {
                    let relock = CSSetBundleLinksLocked(path, true, slot.linkName)
                    if !relock.ok { result.warnings += [relock.message] }
                    result.status = relock.status ?? result.status
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                if result.ok {
                    if let backupName = result.backupName,
                       let previousTarget = result.previousTarget {
                        let record = BackupRecord(
                            name: backupName,
                            target: previousTarget,
                            originalDirectoryMode: result.directoryModeBefore,
                            createdAt: Date(),
                            slot: slot.rawValue
                        )
                        self.replaceBackupRecord(record)
                    }
                    self.recordWrittenTarget(kind == .switched ? result.resultingTarget ?? "" : "", slot: slot)
                    Haptics.success()
                    self.notifyObservers()
                    self.emitSummary(self.summary(from: result, kind: kind, slot: slot))
                    self.refresh()
                } else {
                    Haptics.error()
                    self.notifyObservers()
                    let title = kind == .switched ? L10n.tr("alert.switch_failed") : L10n.tr("alert.default_failed")
                    self.emitAlert(title: title, message: self.failureMessage(from: result))
                    self.persistDiagnostics()
                    self.refresh()
                }
            }
        }
    }

    private func nextBackupName(slot: CarrierSlot) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = String(UUID().uuidString.prefix(6))
        let prefix = isLiveLinkOriginal ? CSOriginalBackupPrefix(slot.linkName) : "\(slot.linkName).carrierswitch-"
        return "\(prefix)\(formatter.string(from: Date()))-\(suffix).bak"
    }

    private func replaceBackupRecord(_ record: BackupRecord) {
        backupRecords.removeAll(where: { $0.slot == record.slot })
        backupRecords.append(record)
        saveBackupRecords()
    }

    private func saveBackupRecords() {
        if !isDemoMode, let data = try? JSONEncoder().encode(backupRecords) {
            defaults.set(data, forKey: DefaultsKey.backupRecords)
        }
    }

    // MARK: - Restoring the Current SIM's Default

    /// Looks up the built-in bundle for the SIM now in the selected slot. Backups
    /// are not used: they may belong to a SIM that is no longer inserted.
    func prepareDefaultRestore(code: String? = nil, completion: @escaping (DefaultRestoreStep) -> Void) {
        guard canRestoreDefault else { return }
        let slot = selectedSlot
        let liveTarget = status?.linkTarget
        #if DEBUG
        if isDemoMode {
            guard let code else { completion(.needsCode); return }
            let candidate = CSDefaultCandidate()
            candidate.path = "\(CSSystemCarrierBundlesPath)/\(code)"
            completion(.choose(code: code, candidates: [candidate], verified: true))
            return
        }
        #endif
        isWorking = true
        notifyObservers()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let sim = code == nil ? CSReadSIMIdentity(slot.rawValue) : nil
            let step: DefaultRestoreStep
            if let plmn = code ?? sim?["plmn"] {
                var verified = ObjCBool(false)
                let candidates = CSDefaultCandidates(CSSystemCarrierBundlesPath, plmn, sim?["gid1"], &verified)
                if candidates.isEmpty {
                    step = .notFound(code: plmn)
                } else if candidates.count == 1, candidates[0].path == liveTarget {
                    step = .alreadyActive(candidates[0])
                } else {
                    step = .choose(code: plmn, candidates: candidates, verified: verified.boolValue)
                }
            } else {
                step = .needsCode
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.notifyObservers()
                completion(step)
            }
        }
    }

    func restoreDefault(_ candidate: CSDefaultCandidate) {
        guard canRestoreDefault else { return }
        if candidate.path == status?.linkTarget {
            emitAlert(title: L10n.tr("default.already.title"), message: L10n.tr("default.already.message", candidate.path))
            return
        }
        let slot = selectedSlot
        let backup = nextBackupName(slot: slot)
        #if DEBUG
        if isDemoMode {
            simulateSwitch(to: candidate.path, backupName: backup, kind: .defaultRestored)
            return
        }
        #endif
        writeLink(candidates: [candidate.path], backup: backup, slot: slot, lock: false, kind: .defaultRestored)
    }

    // MARK: - Restoring

    func restoreModeForBackup(named name: String) -> UInt32 {
        if let record = backupRecord, record.name == name {
            return record.originalDirectoryMode
        }
        return 0o755
    }

    func restoreBackup(named name: String) {
        guard let item = backups.first(where: { $0.name == name }), !isWorking else { return }
        let slot = selectedSlot
        let mode = restoreModeForBackup(named: name)
        let currentIsOriginal = isLiveLinkOriginal
        #if DEBUG
        if isDemoMode {
            simulateRestore(name: name, target: item.target)
            return
        }
        #endif

        isWorking = true
        writeGeneration += 1
        notifyObservers()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSRestoreBackupKeepingOriginal(
                self?.directory ?? CSCarrierBundleLinksPath,
                slot.linkName,
                name,
                mode,
                currentIsOriginal
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                if result.ok {
                    if let savedName = result.savedCurrentAs,
                       let previousTarget = result.previousTarget {
                        self.replaceBackupRecord(BackupRecord(
                            name: savedName,
                            target: previousTarget,
                            originalDirectoryMode: result.directoryModeAfter,
                            createdAt: Date(),
                            slot: slot.rawValue
                        ))
                    }
                    self.recordWrittenTarget(item.original ? "" : result.resultingTarget ?? "", slot: slot)
                    Haptics.success()
                    self.notifyObservers()
                    self.emitSummary(self.summary(from: result, kind: .restored, slot: slot))
                    self.refresh()
                } else {
                    Haptics.error()
                    self.notifyObservers()
                    self.emitAlert(title: L10n.tr("alert.restore_failed"), message: self.failureMessage(from: result))
                    self.refresh()
                }
            }
        }
    }

    // MARK: - Deleting Backups

    func deleteBackups(named names: [String]) {
        guard !names.isEmpty, !isWorking else { return }
        let slot = selectedSlot
        #if DEBUG
        if isDemoMode {
            simulateDelete(names: names)
            Haptics.light()
            notifyObservers()
            return
        }
        #endif

        isWorking = true
        writeGeneration += 1
        notifyObservers()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSDeleteBackups(
                self?.directory ?? CSCarrierBundleLinksPath,
                slot.linkName,
                names
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                self.notifyObservers()
                self.refresh()
                if !result.ok {
                    Haptics.error()
                    self.emitAlert(title: L10n.tr("alert.delete_failed"), message: self.failureMessage(from: result))
                } else if !result.warnings.isEmpty {
                    Haptics.warning()
                    self.emitAlert(title: result.message, message: result.warnings.joined(separator: "\n"))
                } else {
                    Haptics.light()
                }
            }
        }
    }

    // MARK: - Access Setup

    func setCarrierFolder(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        let accepted = wq_hotdog_set_carrier_url(url)
        if accessed { url.stopAccessingSecurityScopedResource() }
        if accepted {
            wq_hotdog_reset()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.refresh()
            }
        } else {
            emitAlert(
                title: L10n.tr("alert.invalid_folder.title"),
                message: L10n.tr("alert.invalid_folder.message")
            )
        }
    }

    // MARK: - Updates & LCSign Handoff

    var appMarketingVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    func checkForUpdatesIfNeeded() {
        guard !isDemoMode, !isCheckingForUpdates else { return }
        guard updateChecker.shouldRunAutomaticCheck() else { return }
        checkForUpdates(manual: false)
    }

    func checkForUpdates(manual: Bool) {
        if isCheckingForUpdates { return }

        #if DEBUG
        if isDemoMode {
            if let existing = availableUpdate {
                onPresentUpdate?(existing, false)
            } else if manual {
                emitAlert(
                    title: L10n.tr("update.up_to_date.title"),
                    message: L10n.tr("update.up_to_date.message", appMarketingVersion)
                )
            }
            return
        }
        #endif

        if manual, let existing = availableUpdate {
            onPresentUpdate?(existing, false)
            return
        }

        isCheckingForUpdates = true
        notifyObservers()

        let currentVersion = appMarketingVersion
        updateChecker.checkForUpdates(currentVersion: currentVersion) { [weak self] outcome in
            guard let self else { return }
            self.isCheckingForUpdates = false
            switch outcome {
            case .updateAvailable(let release):
                self.availableUpdate = release
                self.notifyObservers()
                if manual || !self.updateChecker.isSkipped(release) {
                    self.onPresentUpdate?(release, !manual)
                }
            case .upToDate(let latest):
                self.availableUpdate = nil
                self.notifyObservers()
                if manual {
                    Haptics.light()
                    self.emitAlert(
                        title: L10n.tr("update.up_to_date.title"),
                        message: L10n.tr("update.up_to_date.message", latest)
                    )
                }
            case .failed(let reason):
                self.notifyObservers()
                if manual {
                    Haptics.warning()
                    self.emitAlert(
                        title: L10n.tr("update.check_failed.title"),
                        message: reason
                    )
                }
            }
        }
    }

    func skipUpdate(_ release: UpdateRelease) {
        updateChecker.markSkipped(release)
    }

    // MARK: - Diagnostics

    var appVersionDisplay: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    var fullAccessLog: String {
        let live = wq_log_text()
        if !live.isEmpty { return live }
        #if DEBUG
        if isDemoMode {
            let group = status?.appGroupIdentifier ?? "group.com.aaron.carrierswitch"
            let ready = status?.accessReady ?? false
            if ready {
                return """
                [wqfiles] App group: \(group)
                [wqfiles] route: auto (worse_query -> hotd0g)
                [wqfiles] wq_grant: /private/var/mobile/Library/Carrier Bundles/BundleLinks -> worse_query OK
                [wqfiles] inspect: Carrier1Bundle.bundle -> \(statusBySlot[1]?.linkTarget ?? "—")
                [wqfiles] inspect: Carrier2Bundle.bundle -> \(statusBySlot[2]?.linkTarget ?? "—")
                [wqfiles] dir mode: \(status?.directoryModeString ?? "0755") · backups: \(status?.backups.count ?? 0)
                [wqfiles] hotd0g carrier state: ready (demo)
                """
            } else {
                return """
                [wqfiles] App group: \(group)
                [wqfiles] route: auto (worse_query -> hotd0g)
                [wqfiles] wq_grant: worse_query refused; falling back to hotd0g
                [wqfiles] hotd0g: no FileProvider carrier selected
                [wqfiles] inspect: EPERM reading /private/var/mobile/Library/Carrier Bundles/BundleLinks
                """
            }
        }
        #endif
        return ""
    }

    var logTail: String {
        String(fullAccessLog.suffix(6500))
    }

    var accessLogLineCount: Int {
        let text = fullAccessLog
        guard !text.isEmpty else { return 0 }
        return text.components(separatedBy: .newlines).count
    }

    func makeExportFileURL(prefix: String, content: String) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileName = "\(prefix)-\(formatter.string(from: Date())).txt"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    var diagnosticsText: String {
        var lines: [String] = []
        lines.append("SimLink Diagnostics")
        lines.append("iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)")
        lines.append("App \(appVersionDisplay)")
        lines.append("")
        lines.append("BundleLinks: \(CSCarrierBundleLinksPath)")
        lines.append("slot: \(selectedSlot.title) · \(selectedSlot.linkName)")
        lines.append("autoDetection: \(autoDetectionMessage)")
        lines.append("autoDetectionDetail: \(autoDetectionDetail)")
        lines.append("dataServiceIdentifier: \(telephonyInfo.dataServiceIdentifier ?? "—")")
        if let status {
            lines.append("accessReady: \(status.accessReady)")
            lines.append("accessMode: \(Self.accessModeIdentifier(status.accessMode))")
            lines.append("directoryMode: \(status.directoryModeString)")
            if let attributes = try? FileManager.default.attributesOfItem(atPath: CSCarrierBundleLinksPath),
               let owner = attributes[.ownerAccountID] as? NSNumber {
                lines.append("directoryOwner: uid=\(owner) · appUid=\(getuid())")
            } else {
                lines.append("directoryOwner: unreadable · appUid=\(getuid())")
            }
            var directoryStat = stat()
            if lstat(CSCarrierBundleLinksPath, &directoryStat) == 0 {
                lines.append("directoryFlags: \(directoryStat.st_flags)")
            }
            let linkPath = (CSCarrierBundleLinksPath as NSString).appendingPathComponent(selectedSlot.linkName)
            var linkStat = stat()
            if lstat(linkPath, &linkStat) == 0 {
                lines.append("linkOwner: uid=\(linkStat.st_uid) · flags: \(linkStat.st_flags)")
            }
            lines.append("linkKind: \(Self.linkKindIdentifier(status.linkKind))")
            lines.append("linkTarget: \(status.linkTarget ?? "—")")
            lines.append("targetConfirmed: \(status.linkTargetExists) · isDirectory: \(status.linkTargetIsDirectory)")
            lines.append("backups: \(status.backups.count)")
            lines.append("worseQueryAvailable: \(status.worseQueryAvailable)")
            lines.append("appGroup: \(status.appGroupIdentifier ?? "—")")
            lines.append("hotdogStatus: \(status.hotdogStatus)")
            lines.append("carrierState: \(Self.carrierStateIdentifier(status.hotdogCarrierState))")
            if let error = status.accessError { lines.append("accessError: \(error)") }
        } else {
            lines.append("status: loading")
        }
        lines.append("")
        lines.append("— Access log (tail) —")
        let log = fullAccessLog
        if log.isEmpty {
            lines.append("(empty)")
        } else {
            lines.append(String(log.suffix(12000)))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Helpers

    private func failureMessage(from result: CSOperationResult) -> String {
        var parts: [String] = [result.message]
        if result.rollbackAttempted {
            parts.append(result.rollbackSucceeded ? L10n.tr("error.rollback_ok") : L10n.tr("error.rollback_failed"))
        }
        if !result.warnings.isEmpty {
            parts.append(result.warnings.joined(separator: "\n"))
        }
        if result.temporaryUnlockFailed {
            parts.append(L10n.tr("error.unlock_recovery_hint"))
        }
        if let accessError = result.status?.accessError, !accessError.isEmpty, accessError != result.message {
            parts.append(accessError)
        }
        return parts.joined(separator: "\n\n")
    }

    private func persistDiagnostics() {
        guard !isDemoMode,
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        var text = diagnosticsText
        if let lastAlert {
            text += "\n\n— Last alert —\n\(lastAlert.title)\n\(lastAlert.message)\n"
        }
        try? text.write(
            to: documents.appendingPathComponent("SimLinkDiagnostics.txt"),
            atomically: true,
            encoding: .utf8
        )
    }

    private func summary(from result: CSOperationResult, kind: OperationSummary.Kind, slot: CarrierSlot) -> OperationSummary {
        let before = CarrierDescriptor.describe(result.previousTarget)
        let after = CarrierDescriptor.describe(result.resultingTarget)
        let title: String
        let message: String
        switch kind {
        case .switched:
            title = L10n.tr("summary.switched.title")
            message = L10n.tr("summary.switched.message", slot.title, slot.linkName, after.fullName)
        case .restored:
            title = L10n.tr("summary.restored.title")
            message = L10n.tr("summary.restored.message", slot.title, slot.linkName)
        case .defaultRestored:
            title = L10n.tr("summary.default.title")
            message = L10n.tr("summary.default.message", slot.title, slot.linkName, after.fullName)
        }
        return OperationSummary(
            kind: kind,
            title: title,
            message: message,
            before: "\(before.fullName) · \(before.code)",
            after: "\(after.fullName) · \(after.code)",
            backupName: result.backupName,
            savedCurrentAs: result.savedCurrentAs,
            warnings: result.warnings,
            directoryModeAfter: String(format: "%04o", result.directoryModeAfter)
        )
    }

    private static func accessModeIdentifier(_ mode: CSAccessMode) -> String {
        switch mode {
        case .direct: return "direct"
        case .worseQuery: return "worse_query"
        case .hotdog: return "hotd0g"
        case .unavailable: return "unavailable"
        @unknown default: return "unavailable"
        }
    }

    private static func linkKindIdentifier(_ kind: CSLinkKind) -> String {
        switch kind {
        case .missing: return "missing"
        case .symbolicLink: return "symbolicLink"
        case .directory: return "directory"
        case .regularFile: return "regularFile"
        default: return "other"
        }
    }

    private static func carrierStateIdentifier(_ state: Int) -> String {
        switch state {
        case 0: return "missing"
        case 1: return "unchecked"
        case 2: return "ready"
        default: return "unknown"
        }
    }

    // MARK: - Simulator-Only Demo Data

    #if DEBUG
    private func makeDemoStatus(slot: CarrierSlot, target: String?, needsAccess: Bool) -> CSWorkspaceStatus {
        let status = CSWorkspaceStatus()
        status.linkName = slot.linkName
        status.directoryPath = directory
        status.directoryExists = true
        status.directoryReadable = !needsAccess
        status.accessReady = !needsAccess
        let args = ProcessInfo.processInfo.arguments
        if needsAccess {
            status.accessMode = .unavailable
        } else if args.contains("--demo-direct") {
            status.accessMode = .direct
        } else if args.contains("--demo-hotdog") {
            status.accessMode = .hotdog
            status.hotdogStatus = "active (BundleLinks)"
        } else {
            status.accessMode = .worseQuery
        }
        status.directoryMode = 0o755
        status.directoryModeString = "0755"
        status.linkKind = needsAccess ? .other : .symbolicLink
        status.linkTarget = needsAccess ? nil : target
        status.linkTargetExists = !needsAccess
        status.linkTargetIsDirectory = !needsAccess
        status.backups = []
        status.hotdogStatus = needsAccess
            ? "no FileProvider carrier; choose a folder under On My iPhone"
            : "hotd0g access ready (demo)"
        status.hotdogCarrierState = needsAccess ? 0 : 2
        status.worseQueryAvailable = true
        status.appGroupIdentifier = "group.com.aaron.carrierswitch"
        status.accessError = needsAccess
            ? L10n.tr("engine.error.dir_denied", "Operation not permitted")
            : nil
        return status
    }

    private func installDemoStatus(needsAccess: Bool, arguments: [String]) {
        let first = makeDemoStatus(
            slot: .one,
            target: needsAccess ? nil : CSCMHKNamedBundlePath,
            needsAccess: needsAccess
        )
        let second = makeDemoStatus(
            slot: .two,
            target: needsAccess ? nil : CSCTMNamedBundlePath,
            needsAccess: needsAccess
        )

        if !needsAccess, arguments.contains("--demo-with-backup") {
            let item = CSBackupItem()
            item.name = "Carrier1Bundle.bundle.carrierswitch-20261219-162350-6D5431.bak"
            item.target = CSCMHKNamedBundlePath
            item.automatic = true
            first.linkTarget = CSCMCCNamedBundlePath
            first.backups = [item]
            first.directoryMode = 0o555
            first.directoryModeString = "0555"
            second.directoryMode = 0o555
            second.directoryModeString = "0555"
            let record = BackupRecord(
                name: item.name,
                target: item.target,
                originalDirectoryMode: 0o755,
                createdAt: Date(),
                slot: 1
            )
            backupRecords = [record]

            if arguments.contains("--demo-old-backups") {
                let old = CSBackupItem()
                old.name = "Carrier1Bundle.bundle.carrierswitch-20261210-092000-A1B2C3.bak"
                old.target = CSCTMNamedBundlePath
                old.automatic = true
                let manual = CSBackupItem()
                manual.name = "Carrier1Bundle.bundle.bak"
                manual.target = CSCMHKNamedBundlePath
                first.backups = [item, old, manual]
            }
        }

        statusBySlot = [1: first, 2: second]
        autoDetectionDetail = "demo · simulated CoreTelephony data-service result"
        if needsAccess {
            autoDetectedSlot = nil
            autoDetectionMessage = L10n.tr("switch.autodetect.no_access")
        } else if arguments.contains("--demo-auto-data-slot2") {
            selectedSlot = .one
            autoDetectedSlot = .two
            autoDetectionMessage = L10n.tr("switch.autodetect.detected", CarrierSlot.two.title, "CTM")
            slotWasManuallySelected = false
            applyAutoSelectedSlotIfNeeded()
        } else if arguments.contains("--demo-slot2") {
            selectedSlot = .two
            autoDetectedSlot = .two
            autoDetectionMessage = L10n.tr("switch.autodetect.detected", CarrierSlot.two.title, "CTM")
            slotWasManuallySelected = true
        } else if arguments.contains("--demo-with-backup") {
            selectedSlot = .one
            autoDetectedSlot = .one
            autoDetectionMessage = L10n.tr("switch.autodetect.detected", CarrierSlot.one.title, "CMCC")
        } else {
            selectedSlot = .one
            autoDetectedSlot = .one
            autoDetectionMessage = L10n.tr("switch.autodetect.detected", CarrierSlot.one.title, "CMHK")
        }
        status = statusBySlot[selectedSlot.rawValue]
        acceptsSlot = true
        acceptsDataLine = true
        acceptsRestart = true
    }

    private func mutateDemoMode(_ mode: UInt32) {
        for status in statusBySlot.values {
            status.directoryMode = mode
            status.directoryModeString = String(format: "%04o", mode)
        }
        if let status { self.status = status }
    }

    private func simulateSwitch(to target: String, backupName: String, kind: OperationSummary.Kind) {
        let slot = selectedSlot
        let oldTarget = status?.linkTarget ?? ""
        isWorking = true
        notifyObservers()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, let status = self.status else { return }
            let item = CSBackupItem()
            item.name = backupName
            item.target = oldTarget
            item.original = backupName.hasPrefix(CSOriginalBackupPrefix(slot.linkName))
            item.automatic = !item.original
            status.backups = [item] + status.backups.filter { !$0.automatic && !(item.original && $0.original) }
            status.linkTarget = target
            status.linkTargetExists = true
            status.linkTargetIsDirectory = true
            status.linkKind = .symbolicLink
            if kind == .defaultRestored {
                self.mutateDemoMode(0o755)
            } else if self.lockAfterSwitch {
                self.mutateDemoMode(0o555)
            }
            self.recordWrittenTarget(kind == .switched ? target : "", slot: slot)
            self.status = status
            self.statusBySlot[slot.rawValue] = status
            self.isWorking = false
            self.replaceBackupRecord(BackupRecord(
                name: backupName,
                target: oldTarget,
                originalDirectoryMode: 0o755,
                createdAt: Date(),
                slot: slot.rawValue
            ))
            let before = CarrierDescriptor.describe(oldTarget)
            let after = CarrierDescriptor.describe(target)
            let key = kind == .switched ? "summary.switched" : "summary.default"
            Haptics.success()
            self.notifyObservers()
            self.emitSummary(OperationSummary(
                kind: kind,
                title: L10n.tr("\(key).title"),
                message: L10n.tr("\(key).message", slot.title, slot.linkName, after.fullName),
                before: "\(before.fullName) · \(before.code)",
                after: "\(after.fullName) · \(after.code)",
                backupName: backupName,
                savedCurrentAs: nil,
                warnings: [],
                directoryModeAfter: status.directoryModeString
            ))
        }
    }

    private func simulateDelete(names: [String]) {
        guard let status else { return }
        status.backups = status.backups.filter { !names.contains($0.name) }
        self.status = status
        adopt(statusBySlot)
    }

    private func installDemoUpdate(presentPrompt: Bool) {
        let demoRelease = UpdateRelease(
            tagName: "v2.1.0",
            version: "2.1.0",
            title: "SimLink v2.1.0",
            releaseNotes: "• iPhone Duo adaptive dual-pane layout & vertical bars\n• Liquid Glass polish\n• Auto-update handoff to LCSign",
            htmlURL: URL(string: "https://github.com/missuo/SimLink/releases/tag/v2.1.0")!,
            assetName: "SimLink-unsigned.ipa",
            downloadURL: URL(string: "https://github.com/missuo/SimLink/releases/download/v2.1.0/SimLink-unsigned.ipa")!,
            sha256: "02a08ef20bb27b85c7ced0a2d8b647f16e3b6898fd4b4fe5061955c080670151"
        )
        availableUpdate = demoRelease
        notifyObservers()
        if presentPrompt {
            onPresentUpdate?(demoRelease, true)
        }
    }

    private func simulateRestore(name: String, target: String) {
        let slot = selectedSlot
        isWorking = true
        notifyObservers()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, let status = self.status else { return }
            let oldTarget = status.linkTarget ?? ""
            status.linkTarget = target
            let replaced = CSBackupItem()
            replaced.name = "\(slot.linkName).carrierswitch.replaced-demo.bak"
            replaced.target = oldTarget
            replaced.automatic = true
            status.backups = [replaced] + status.backups.filter { !$0.automatic && $0.name != name }
            self.mutateDemoMode(0o755)
            self.status = status
            self.statusBySlot[slot.rawValue] = status
            self.isWorking = false
            self.replaceBackupRecord(BackupRecord(
                name: replaced.name,
                target: oldTarget,
                originalDirectoryMode: 0o755,
                createdAt: Date(),
                slot: slot.rawValue
            ))
            let before = CarrierDescriptor.describe(oldTarget)
            let after = CarrierDescriptor.describe(target)
            Haptics.success()
            self.notifyObservers()
            self.emitSummary(OperationSummary(
                kind: .restored,
                title: L10n.tr("summary.restored.title"),
                message: L10n.tr("summary.restored.message", slot.title, slot.linkName),
                before: "\(before.fullName) · \(before.code)",
                after: "\(after.fullName) · \(after.code)",
                backupName: name,
                savedCurrentAs: replaced.name,
                warnings: [],
                directoryModeAfter: status.directoryModeString
            ))
        }
    }
    #endif
}
