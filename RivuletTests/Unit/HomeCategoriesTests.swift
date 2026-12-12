// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  HomeCategoriesTests.swift
//  RivuletTests
//
//  Which rows each Home page shows, and the edits the Categories settings make.
//  Pure functions only: nothing here touches UserDefaults.
//

import XCTest
@testable import Rivulet

final class HomeCategoriesTests: XCTestCase {

    private let rows = ["cw", "recentMovies", "recentShows", "collA", "collB"]
    private func cat(_ id: String, _ keys: [String]) -> HomeCategory { HomeCategory(id: id, name: id, rowKeys: keys) }
    private func shown(_ page: HomePage, _ categories: [HomeCategory]) -> [String] {
        HomeCategories.filter(rows, key: { $0 }, page: page, categories: categories)
    }

    func testWithNoCategoriesHomeShowsEveryRow() {
        XCTAssertEqual(shown(.home, []), rows)
    }

    func testHomeDropsRowsFiledInAnyCategory() {
        let categories = [cat("kids", ["collA"]), cat("tv", ["recentShows", "collB"])]
        XCTAssertEqual(shown(.home, categories), ["cw", "recentMovies"])
    }

    func testCategoryShowsOnlyItsRowsInHomeOrder() {
        let categories = [cat("tv", ["collB", "recentShows"])]
        XCTAssertEqual(shown(.category("tv"), categories), ["recentShows", "collB"])
    }

    func testRowInTwoCategoriesShowsOnBoth() {
        let categories = [cat("a", ["collA"]), cat("b", ["collA", "collB"])]
        XCTAssertEqual(shown(.category("a"), categories), ["collA"])
        XCTAssertEqual(shown(.category("b"), categories), ["collA", "collB"])
        XCTAssertFalse(shown(.home, categories).contains("collA"))
    }

    func testDeletedCategoryFallsBackToHome() {
        let categories = [cat("tv", ["collB"])]
        XCTAssertEqual(HomeCategories.resolve(.category("gone"), in: categories), .home)
        XCTAssertEqual(shown(.category("gone"), categories), ["cw", "recentMovies", "recentShows", "collA"])
    }

    func testTogglingAddsThenRemoves() {
        var categories = [cat("tv", [])]
        categories = HomeCategories.toggling("collA", in: "tv", categories: categories)
        XCTAssertEqual(categories[0].rowKeys, ["collA"])
        categories = HomeCategories.toggling("collA", in: "tv", categories: categories)
        XCTAssertEqual(categories[0].rowKeys, [])
    }

    func testMovingStaysInRange() {
        let categories = [cat("a", []), cat("b", []), cat("c", [])]
        XCTAssertEqual(HomeCategories.moving("c", by: -1, categories: categories).map(\.id), ["a", "c", "b"])
        XCTAssertEqual(HomeCategories.moving("a", by: -1, categories: categories).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(HomeCategories.moving("c", by: 1, categories: categories).map(\.id), ["a", "b", "c"])
    }

    func testPlaceholderNameSkipsNamesInUse() {
        let categories = [HomeCategory(id: "1", name: "Category 2", rowKeys: [])]
        XCTAssertEqual(HomeCategories.placeholderName(in: categories), "Category 3")
    }

    func testRoundTripThroughJSON() {
        let categories = [cat("a", ["x", "y"]), cat("b", [])]
        XCTAssertEqual(HomeCategories.decode(HomeCategories.encode(categories)), categories)
        XCTAssertEqual(HomeCategories.decode(Data("not json".utf8)), [])
        XCTAssertEqual(HomeCategories.decode(nil), [])
    }
}
