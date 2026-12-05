import XCTest
@testable import PLATA

final class PlataEngineTests: XCTestCase {

    func testOpticalColorFilterWeightsSumToOne() {
        for filter in OpticalColorFilter.allCases {
            let w = filter.channelWeights
            let sum = w.x + w.y + w.z
            XCTAssertEqual(sum, 1.0, accuracy: 0.001, "Filter \(filter.rawValue) weights must sum to 1.0")
        }
    }

    func testBuiltInStocksCoverFineToGrittyRange() {
        let stocks = FilmStock.builtInStocks
        XCTAssertEqual(stocks.count, 6)
        guard let pan50 = stocks.first(where: { $0.id == "pan_50" }),
              let grit3200 = stocks.first(where: { $0.id == "grit_3200" }) else {
            return XCTFail("Missing PAN 50 or GRIT 3200 stock")
        }
        XCTAssertLessThan(pan50.params.grain, grit3200.params.grain)
        XCTAssertLessThan(pan50.params.grainSize, grit3200.params.grainSize)
    }

    @MainActor
    func testSaveCustomRecipeAppearsInCameraWheel() {
        let store = RecipeStore()
        let base = FilmStock.builtInStocks[2]
        var customParams = base.params
        customParams.shadows = -2.0
        customParams.toning = .selenium

        let created = store.saveCustomRecipe(name: "TOKYO NIGHT", basedOn: base, params: customParams)
        XCTAssertTrue(store.stocks.contains(where: { $0.id == created.id }))
        XCTAssertEqual(store.selectedStockId, created.id)
        store.deleteCustomRecipe(id: created.id)
    }
}
