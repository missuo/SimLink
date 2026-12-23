import UIKit

enum LiquidGlass {
    enum VerticalBarCompression {
        case prefersTabBar
        case prefersBarItems
    }

    enum BarItemPriority {
        case low
        case standard
        case high
    }

    static func configureTabBarController(_ controller: UITabBarController) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Keep all 3 top-level utility tabs 1-tap reachable even when scrolled
            // to the bottom action button or access log.
            controller.tabBarMinimizeBehavior = .never
        }
        #endif
    }

    static func configureNavigationBar(for viewController: UIViewController, scrollView: UIScrollView) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            viewController.navigationItem.standardAppearance = nil
            viewController.navigationItem.scrollEdgeAppearance = nil
            configureScrollEdges(for: scrollView)
            return
        }
        #endif

        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        viewController.navigationItem.standardAppearance = standard

        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        viewController.navigationItem.scrollEdgeAppearance = scrollEdge
    }

    static func configureScrollEdges(for scrollView: UIScrollView) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            scrollView.topEdgeEffect.style = .soft
            scrollView.bottomEdgeEffect.style = .soft
        }
        #endif
    }

    static func configureVerticalBar(
        for navigationItem: UINavigationItem,
        compression: VerticalBarCompression
    ) {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            switch compression {
            case .prefersTabBar:
                navigationItem.verticalBarCompressionBehavior = .prefersTabBar
            case .prefersBarItems:
                navigationItem.verticalBarCompressionBehavior = .prefersBarItems
            }
        }
        #endif
    }

    static func applyVisibilityPriority(_ priority: BarItemPriority, to item: UIBarButtonItem) {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            switch priority {
            case .low:
                item.visibilityPriority = .low
            case .standard:
                item.visibilityPriority = .standard
            case .high:
                item.visibilityPriority = .high
            }
        }
        #endif
    }

    /// Creates a bar button item carrying both image and title so vertical-bar
    /// overflow menus and expanded forms on iPhone Duo always have a label.
    static func makeBarButtonItem(
        title: String,
        systemImage: String,
        target: AnyObject?,
        action: Selector,
        priority: BarItemPriority = .standard,
        identifier: String? = nil
    ) -> UIBarButtonItem {
        let item = UIBarButtonItem(
            image: UIImage(systemName: systemImage),
            style: .plain,
            target: target,
            action: action
        )
        item.title = title
        item.accessibilityLabel = title
        item.accessibilityIdentifier = identifier
        applyVisibilityPriority(priority, to: item)
        return item
    }

    static func makeMenuBarButtonItem(
        title: String,
        systemImage: String,
        priority: BarItemPriority = .standard,
        identifier: String? = nil
    ) -> UIBarButtonItem {
        let item = UIBarButtonItem(image: UIImage(systemName: systemImage), menu: nil)
        item.title = title
        item.accessibilityLabel = title
        item.accessibilityIdentifier = identifier
        applyVisibilityPriority(priority, to: item)
        return item
    }

    static func setSubtitle(_ subtitle: String?, on navigationItem: UINavigationItem) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            navigationItem.subtitle = subtitle
            navigationItem.largeSubtitle = subtitle
        }
        #endif
    }

    static func prominentButtonConfiguration(
        title: String,
        font: UIFont = SimLinkFont.preferred(.headline, weight: .semibold),
        tint: UIColor = .systemBlue,
        isEnabled: Bool = true,
        showsActivityIndicator: Bool = false
    ) -> UIButton.Configuration {
        var config: UIButton.Configuration
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            config = isEnabled ? .prominentGlass() : .glass()
            config.cornerStyle = .capsule
            if isEnabled {
                config.baseBackgroundColor = tint
                config.baseForegroundColor = .white
            } else {
                config.baseForegroundColor = .secondaryLabel
            }
        } else {
            config = .filled()
            config.cornerStyle = .large
            config.baseBackgroundColor = tint
            config.baseForegroundColor = .white
        }
        #else
        config = .filled()
        config.cornerStyle = .large
        config.baseBackgroundColor = tint
        config.baseForegroundColor = .white
        #endif

        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
        config.showsActivityIndicator = showsActivityIndicator
        config.imagePadding = 8
        var attributed = AttributedString(title)
        attributed.font = font
        config.attributedTitle = attributed
        return config
    }

    static func secondaryButtonConfiguration(
        title: String,
        font: UIFont = SimLinkFont.preferred(.subheadline, weight: .semibold),
        tint: UIColor = .systemBlue,
        showsActivityIndicator: Bool = false
    ) -> UIButton.Configuration {
        var config: UIButton.Configuration
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            config = .glass()
            config.cornerStyle = .capsule
            config.baseForegroundColor = tint
        } else {
            config = .tinted()
            config.cornerStyle = .medium
            config.baseForegroundColor = tint
        }
        #else
        config = .tinted()
        config.cornerStyle = .medium
        config.baseForegroundColor = tint
        #endif

        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        config.showsActivityIndicator = showsActivityIndicator
        config.imagePadding = 6
        var attributed = AttributedString(title)
        attributed.font = font
        config.attributedTitle = attributed
        return config
    }

    static func compactGlassButtonConfiguration(
        title: String? = nil,
        systemImage: String,
        tint: UIColor = .systemBlue,
        isEnabled: Bool = true
    ) -> UIButton.Configuration {
        var config: UIButton.Configuration
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            config = .glass()
            config.cornerStyle = .capsule
        } else {
            config = .tinted()
            config.cornerStyle = .capsule
        }
        #else
        config = .tinted()
        config.cornerStyle = .capsule
        #endif

        config.baseForegroundColor = isEnabled ? tint : .tertiaryLabel
        config.image = UIImage(
            systemName: systemImage,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        )
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
        if let title, !title.isEmpty {
            config.imagePadding = 5
            var attributed = AttributedString(title)
            attributed.font = SimLinkFont.preferred(.footnote, weight: .semibold)
            config.attributedTitle = attributed
        }
        return config
    }

    static func attachBottomEdgeInteraction(to container: UIView, scrollView: UIScrollView) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.scrollView = scrollView
            interaction.edge = .bottom
            container.addInteraction(interaction)
        }
        #endif
    }
}
