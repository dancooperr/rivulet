// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  HomeCategoryBarView.swift
//  Rivulet
//
//  The tabs for Home's categories: "Home" first, then the user's own. Move focus onto a tab and
//  press Select to switch page. Shown only once a category exists. Sits under the shell's
//  first shelf row, as a section of its own (`HomeCategoryBarCell` hosts it).
//

import UIKit

@MainActor
final class HomeCategoryBarView: UIView {

    /// Height reserved for the category controls. The bar itself stays transparent.
    static let height: CGFloat = 88
    /// Where the bar's band starts: just under the sidebar pill (`ShellPillMetrics`).
    static let topOffset: CGFloat = ShellPillMetrics.contentClearance - 20

    private static let pillHeight: CGFloat = 60
    private static let sideInset: CGFloat = 80

    var onSelect: ((HomePage) -> Void)?

    private(set) var selected: HomePage = .home
    private var buttons: [(page: HomePage, button: UIButton)] = []

    private let scroll = UIScrollView()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        // Keep the bar transparent: the home backdrop already owns the full-screen
        // gradient/shading. A second gradient here creates a visible band where
        // the two treatments meet.

        scroll.showsHorizontalScrollIndicator = false
        scroll.clipsToBounds = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        stack.axis = .horizontal
        stack.spacing = 14
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            scroll.heightAnchor.constraint(equalToConstant: Self.pillHeight + 16),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: Self.sideInset),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -Self.sideInset),
            stack.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: Self.pillHeight),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The tab focus should land on, so a page switch leaves focus where the user pressed.
    var selectedButton: UIView? { buttons.first { $0.page == selected }?.button }

    /// True when the bar is on screen, so the page can inset its rows below it.
    var isVisibleBar: Bool { !isHidden }

    func configure(categories: [HomeCategory], selected page: HomePage) {
        isHidden = categories.isEmpty
        selected = HomeCategories.resolve(page, in: categories)
        let pages: [(HomePage, String)] =
            [(.home, String(localized: "Home"))] + categories.map { (.category($0.id), $0.label) }
        // Rebuilding the buttons would drop focus; reuse them when the set of tabs is unchanged.
        if pages.map(\.0) == buttons.map(\.page) {
            for (index, entry) in pages.enumerated() {
                buttons[index].button.configuration?.title = entry.1
                buttons[index].button.setNeedsUpdateConfiguration()
            }
            return
        }
        buttons.forEach { $0.button.removeFromSuperview() }
        buttons = pages.map { page, title in
            let button = makeButton(title: title, page: page)
            stack.addArrangedSubview(button)
            return (page, button)
        }
    }

    private func makeButton(title: String, page: HomePage) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 32, bottom: 0, trailing: 32)
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            self?.onSelect?(page)
        })
        // Same colours as the sidebar rows: focused = solid white capsule, selected = translucent.
        button.configurationUpdateHandler = { [weak self] button in
            guard let self else { return }
            let isSelected = self.selected == page
            var config = button.configuration ?? .plain()
            let focused = button.isFocused
            config.background.backgroundColor = focused ? UIColor.white.withAlphaComponent(0.91)
                : isSelected ? UIColor.white.withAlphaComponent(0.14) : .clear
            config.baseForegroundColor = focused ? .black
                : isSelected ? .white : UIColor.white.withAlphaComponent(0.7)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = UIFont.systemFont(ofSize: 29, weight: isSelected ? .semibold : .medium)
                return out
            }
            button.configuration = config
        }
        button.heightAnchor.constraint(equalToConstant: Self.pillHeight).isActive = true
        return button
    }

    /// Repaint every tab after the selection moved.
    func refreshSelection() {
        buttons.forEach { $0.button.setNeedsUpdateConfiguration() }
    }
}


/// Hosts the controller's single `HomeCategoryBarView` as a section under the first row. The view is
/// shared and moved in rather than rebuilt, so its focus and selection survive a snapshot apply.
@MainActor
final class HomeCategoryBarCell: UICollectionViewCell {
    static let reuseID = "HomeCategoryBarCell"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The tabs take focus, not the cell around them.
    override var canBecomeFocused: Bool { false }

    func host(_ bar: HomeCategoryBarView) {
        guard bar.superview !== contentView else { return }
        bar.removeFromSuperview()
        bar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: contentView.topAnchor),
            bar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }
}
