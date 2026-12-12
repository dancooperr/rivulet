// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  HomeCategories.swift
//  Rivulet
//
//  User-made Home pages ("categories"), each a tab holding a chosen set of Home rows.
//  Ported from the Plex Launcher's Category / CategoryBar:
//    - Home shows every row that is not filed in any category.
//    - A category page shows only its own rows, in Home's own order (`HomeRowOrder`), so
//      ordering stays in one place and a row may sit in several categories.
//    - A category that no longer exists falls back to Home.
//  Row keys are `HomeRowOrder.key(for:)`, the same keys the Rows settings page uses.
//  Per Plex Home profile, like `HomeRowSettings`. NO #if os(...), lint-enforced.
//

import Foundation

nonisolated struct HomeCategory: Codable, Hashable, Identifiable, Sendable {
    let id: String
    var name: String
    var rowKeys: [String]

    /// What the tab says: the name, or a placeholder when it was cleared.
    var label: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Untitled") : trimmed
    }
}

/// Which page Home is showing. Not saved: Home always opens on `.home`.
nonisolated enum HomePage: Hashable, Sendable {
    case home
    case category(String)

    var categoryID: String? {
        if case .category(let id) = self { return id }
        return nil
    }
}

nonisolated enum HomeCategories {

    // MARK: - Pure logic (what the tests cover)

    /// `page`, or `.home` when it names a category that is gone.
    static func resolve(_ page: HomePage, in categories: [HomeCategory]) -> HomePage {
        guard case .category(let id) = page, categories.contains(where: { $0.id == id }) else { return .home }
        return page
    }

    /// The rows `page` shows, in the order given (already `HomeRowOrder.arrange`d).
    static func filter<T>(_ rows: [T], key: (T) -> String, page: HomePage, categories: [HomeCategory]) -> [T] {
        if categories.isEmpty { return rows }
        switch resolve(page, in: categories) {
        case .home:
            let filed = Set(categories.flatMap(\.rowKeys))
            return rows.filter { !filed.contains(key($0)) }
        case .category(let id):
            let own = Set(categories.first { $0.id == id }?.rowKeys ?? [])
            return rows.filter { own.contains(key($0)) }
        }
    }

    /// Adds `rowKey` to the category, or takes it out when it is already there.
    static func toggling(_ rowKey: String, in categoryID: String, categories: [HomeCategory]) -> [HomeCategory] {
        categories.map { category in
            guard category.id == categoryID else { return category }
            var copy = category
            if let at = copy.rowKeys.firstIndex(of: rowKey) {
                copy.rowKeys.remove(at: at)
            } else {
                copy.rowKeys.append(rowKey)
            }
            return copy
        }
    }

    /// Moves a category `delta` places along the tab bar; out of range does nothing.
    static func moving(_ categoryID: String, by delta: Int, categories: [HomeCategory]) -> [HomeCategory] {
        guard let from = categories.firstIndex(where: { $0.id == categoryID }) else { return categories }
        let to = from + delta
        guard categories.indices.contains(to) else { return categories }
        var copy = categories
        copy.insert(copy.remove(at: from), at: to)
        return copy
    }

    /// "Category 1", "Category 2"…: the first number not already a name.
    static func placeholderName(in categories: [HomeCategory]) -> String {
        let names = Set(categories.map(\.name))
        var n = categories.count + 1
        while names.contains("Category \(n)") { n += 1 }
        return "Category \(n)"
    }

    static func encode(_ categories: [HomeCategory]) -> Data? {
        try? JSONEncoder().encode(categories)
    }

    static func decode(_ data: Data?) -> [HomeCategory] {
        guard let data, let list = try? JSONDecoder().decode([HomeCategory].self, from: data) else { return [] }
        return list
    }

    // MARK: - Storage

    /// Posted with the same name as every other Home row change, so Home, which already
    /// rebuilds on `HomeRowSettings.changedNotification`, redraws without a new observer.
    static let changedNotification = HomeRowSettings.changedNotification

    private static var defaults: UserDefaults { .standard }

    private static var storageKey: String { HomeSettingsScope.key("homeCategories") }

    static var all: [HomeCategory] { decode(defaults.data(forKey: storageKey)) }

    private static func save(_ categories: [HomeCategory]) {
        if categories.isEmpty {
            defaults.removeObject(forKey: storageKey)
        } else {
            defaults.set(encode(categories), forKey: storageKey)
        }
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }

    /// Makes a category with a placeholder name and returns its id.
    @discardableResult
    static func add() -> String {
        let current = all
        let category = HomeCategory(id: UUID().uuidString, name: placeholderName(in: current), rowKeys: [])
        save(current + [category])
        return category.id
    }

    static func rename(_ id: String, to name: String) {
        save(all.map { $0.id == id ? HomeCategory(id: $0.id, name: name, rowKeys: $0.rowKeys) : $0 })
    }

    static func delete(_ id: String) {
        save(all.filter { $0.id != id })
    }

    static func move(_ id: String, by delta: Int) {
        save(moving(id, by: delta, categories: all))
    }

    static func toggleRow(_ rowKey: String, in id: String) {
        save(toggling(rowKey, in: id, categories: all))
    }

    static func isRow(_ rowKey: String, in id: String) -> Bool {
        all.first { $0.id == id }?.rowKeys.contains(rowKey) ?? false
    }

    /// Part of Home Rows' Reset: every row back on Home.
    static func reset() {
        guard !all.isEmpty else { return }
        save([])
    }
}
