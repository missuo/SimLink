import UIKit

/// Searchable list of common carriers and, when iOS lets the app read the
/// folder, every carrier bundle built into this device.
final class CarrierPickerViewController: UITableViewController, UISearchResultsUpdating {
    private struct Item {
        let path: String
        let title: String
        let detail: String
        let searchText: String
    }

    private let currentPath: String?
    private let onPick: (String, Bool) -> Void
    private var presets: [Item] = []
    private var systemItems: [Item] = []
    private var isLoading = true
    private var canReadSystem = false
    private var query = ""

    init(currentPath: String?, onPick: @escaping (_ path: String, _ verified: Bool) -> Void) {
        self.currentPath = currentPath
        self.onPick = onPick
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.tr("picker.title")
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
        )
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = L10n.tr("picker.search")
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Carrier")
        showPresets(index: nil)
        load()
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let names = CSListCarrierBundles(CSSystemCarrierBundlesPath)
            let index = names == nil ? nil : CSCarrierBundleIndex(CSSystemCarrierBundlesPath)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoading = false
                self.canReadSystem = names != nil
                self.showPresets(index: index)
                self.systemItems = (names ?? []).map { name in
                    let preset = CarrierPreset.named(name)
                    let detail = preset.map { "\($0.name) · \($0.regionName)" } ?? ""
                    return Item(path: "\(CSSystemCarrierBundlesPath)/\(name)", title: name,
                                detail: detail, searchText: "\(name) \(detail)")
                }
                self.tableView.reloadData()
            }
        }
    }

    private func showPresets(index: [String: String]?) {
        presets = CarrierPreset.all.compactMap {
            guard let path = index == nil ? $0.path : index?[$0.code] else { return nil }
            let detail = "\($0.code) · \($0.regionName)"
            return Item(path: path, title: $0.name, detail: detail,
                        searchText: "\($0.name) \(detail) \($0.region)")
        }
    }

    private func items(in section: Int) -> [Item] {
        let source = section == 0 ? presets : systemItems
        return query.isEmpty ? source : source.filter { $0.searchText.localizedCaseInsensitiveContains(query) }
    }

    func updateSearchResults(for searchController: UISearchController) {
        query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items(in: section).count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? L10n.tr("picker.common") : L10n.tr("picker.system", items(in: 1).count)
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        if isLoading { return L10n.tr("picker.loading") }
        return canReadSystem ? nil : L10n.tr("picker.unreadable")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items(in: indexPath.section)[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "Carrier", for: indexPath)
        var config = cell.defaultContentConfiguration()
        config.text = item.title
        config.secondaryText = item.detail.isEmpty ? nil : item.detail
        config.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = config
        cell.accessoryType = item.path == currentPath ? .checkmark : .none
        cell.accessibilityIdentifier = "carrier-\((item.path as NSString).lastPathComponent)"
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let path = items(in: indexPath.section)[indexPath.row].path
        Haptics.selection()
        // An active search controller is presented on top of this screen.
        navigationItem.searchController?.isActive = false
        let presenter = navigationController?.presentingViewController ?? presentingViewController
        presenter?.dismiss(animated: true) { [onPick, canReadSystem] in onPick(path, canReadSystem) }
    }
}
