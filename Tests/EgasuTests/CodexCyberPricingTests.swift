import XCTest

@testable import Egasu

final class CodexCyberPricingTests: XCTestCase {
    private let pricing = TestPricing.bundled
    private let date = Date(timeIntervalSince1970: 1_795_910_400)
    private let specializedCases: [(model: String, atThreshold: Double, aboveThreshold: Double, cached: Double)] = [
        ("gpt-6.2-astra-law", 2.576, 4.952016, 3.317616),
        ("gpt-6-astra-law", 3.22, 6.19002, 4.21902),
        ("gpt-6.3-astra-healthcare", 2.576, 4.952016, 3.317616),
        ("gpt-6.2-astra-healthcare", 2.576, 4.952016, 3.317616),
        ("gpt-6.2-sol-healthcare", 0.644, 1.238004, 0.829404),
        ("gpt-6-astra-healthcare", 3.22, 6.19002, 4.21902),
        ("gpt-6.1-sol-healthcare", 0.644, 1.238004, 0.829404),
    ]

    func testBundledCyberBoundaryCountsCachedInputButNotOutputForQualifiedNames() throws {
        let cases: [(TokenBreakdown, Double)] = [
            (.init(input: 272_000, output: 10_000), 6.44),
            (.init(input: 272_001, output: 10_000), 12.38004),
            (.init(input: 200_000, cacheRead: 72_000, output: 1_000), 4.244),
            (.init(input: 200_001, cacheRead: 72_000, output: 1_000), 8.43804),
            (.init(input: 1, output: 300_000), 30.00002),
        ]
        for prefix in ["", "openai/"] {
            for suffix in ["", "-20261108", "-2026-11-08"] {
                let model = prefix + "gpt-6-cyber" + suffix
                for (tokens, expected) in cases {
                    let cost = try XCTUnwrap(CodexUsagePricing.estimate(model: model, tokens: tokens, pricing: pricing))
                    XCTAssertEqual(cost, expected, accuracy: 1e-9, model)
                }
            }
        }
    }

    func testBundledSpecializedModelsUseOfficialLongContextRates() throws {
        for entry in specializedCases {
            let cases: [(TokenBreakdown, Double)] = [
                (.init(input: 272_000, output: 10_000), entry.atThreshold),
                (.init(input: 272_001, output: 10_000), entry.aboveThreshold),
                (.init(input: 200_001, cacheRead: 72_000, output: 1_000), entry.cached),
            ]
            for prefix in ["", "openai/"] {
                for suffix in ["", "-20261108", "-2026-11-08"] {
                    let model = prefix + entry.model + suffix
                    for (tokens, expected) in cases {
                        XCTAssertEqual(
                            try XCTUnwrap(CodexUsagePricing.estimate(model: model, tokens: tokens, pricing: pricing)),
                            expected,
                            accuracy: 1e-9,
                            model
                        )
                    }
                }
            }
        }
    }

    func testNativeAndSharedSpecializedRecordsUseEachRequestTierInEitherOrder() throws {
        let cases =
            [("gpt-6-cyber", 6.44, 12.38004)]
            + specializedCases.map { ($0.model, $0.atThreshold, $0.aboveThreshold) }
        for (model, atThreshold, aboveThreshold) in cases {
            let events = [272_000, 272_001].enumerated().map { index, input in
                CodexLogUsageScanner.Event(
                    timestamp: date.addingTimeInterval(Double(index) * 86_400),
                    model: model,
                    input: input,
                    cached: 0,
                    output: 10_000,
                    reasoning: 0,
                    total: input + 10_000
                )
            }
            for ordered in [events, Array(events.reversed())] {
                let native = CodexLogUsageScanner.aggregate(events: ordered, since: .distantPast, pricing: pricing)
                XCTAssertEqual(native.series.daily.count, 2)
                XCTAssertEqual(try XCTUnwrap(native.series.daily.first?.costUSD), aboveThreshold, accuracy: 1e-9, model)
                XCTAssertEqual(try XCTUnwrap(native.series.daily.last?.costUSD), atThreshold, accuracy: 1e-9, model)
                for source in ["pi", "omp"] {
                    let records = ordered.map { event in
                        UsageRecord(
                            sourceID: source,
                            formatID: source + "-session",
                            kind: "message",
                            timestamp: event.timestamp,
                            providerID: "codex",
                            model: event.model,
                            tokens: .init(input: event.input, output: event.output),
                            totalTokens: event.total
                        )
                    }
                    let shared = UsageRecordFixture.history(
                        records: records,
                        providerID: "codex",
                        since: .distantPast,
                        pricing: pricing
                    )
                    XCTAssertEqual(shared.series, native.series, source)
                    XCTAssertEqual(shared.modelUsage, native.modelUsage, source)
                    XCTAssertTrue(shared.unknownModelsByDay.isEmpty, source)
                }
            }
        }
    }

    func testPublishedSpecializedLongContextWritesUseTheirBaseWriteMultiplier() throws {
        let cases = [
            ("gpt-6.2-astra-law", 2.36, 4.700016),
            ("gpt-6.3-astra-healthcare", 2.36, 4.700016),
            ("gpt-6.2-astra-healthcare", 2.36, 4.700016),
            ("gpt-6.2-sol-healthcare", 0.59, 1.175004),
        ]
        for (base, atThreshold, aboveThreshold) in cases {
            for model in [base, "openai/" + base + "-20261108"] {
                let short = TokenBreakdown(input: 200_000, cacheWrite5m: 72_000, output: 1_000)
                let long = TokenBreakdown(input: 200_001, cacheWrite5m: 72_000, output: 1_000)
                XCTAssertEqual(
                    try XCTUnwrap(CodexUsagePricing.estimate(model: model, tokens: short, pricing: pricing)),
                    atThreshold,
                    accuracy: 1e-9,
                    model
                )
                XCTAssertEqual(
                    try XCTUnwrap(CodexUsagePricing.estimate(model: model, tokens: long, pricing: pricing)),
                    aboveThreshold,
                    accuracy: 1e-9,
                    model
                )
                guard
                    case .priced(let cost) = CodexUsagePricing.estimateRecord(
                        record(model: model, tokens: long),
                        pricing: pricing
                    )
                else {
                    return XCTFail("Expected the published long-context write rate for \(model)")
                }
                XCTAssertEqual(cost, aboveThreshold, accuracy: 1e-9, model)
            }
        }
    }

    func testUnpublishedSpecializedLongContextWritesRemainUnsupported() {
        let tokens = TokenBreakdown(input: 200_001, cacheWrite5m: 72_000, output: 1_000)
        for base in ["gpt-6-astra-law", "gpt-6-astra-healthcare", "gpt-6.1-sol-healthcare"] {
            for model in [base, "openai/" + base + "-20261108"] {
                XCTAssertNil(CodexUsagePricing.estimate(model: model, tokens: tokens, pricing: pricing), model)
                guard
                    case .unsupportedUsage = CodexUsagePricing.estimateRecord(
                        record(model: model, tokens: tokens),
                        pricing: pricing
                    )
                else {
                    return XCTFail("Expected an unpublished long-context write rate for \(model)")
                }
            }
        }
    }

    func testSpecializedOneHourWritesRemainUnsupported() {
        for model in ["gpt-6-cyber"] + specializedCases.map(\.model) {
            for tokens in [TokenBreakdown(cacheWrite1h: 1_000), .init(input: 300_000, cacheWrite1h: 1_000)] {
                guard
                    case .unsupportedUsage = CodexUsagePricing.estimateRecord(
                        record(model: model, tokens: tokens),
                        pricing: pricing
                    )
                else {
                    return XCTFail("Expected unsupported cache retention for \(model)")
                }
            }
        }
    }

    func testCyberUnknownLongContextWritesAreCheckedForEachRequest() throws {
        let short = TokenBreakdown(input: 200_000, cacheWrite5m: 72_000, output: 1_000)
        let long = TokenBreakdown(input: 200_001, cacheWrite5m: 72_000, output: 1_000)
        for model in ["gpt-6-cyber", "openai/gpt-6-cyber-20261108", "openai/gpt-6-cyber-2026-11-08"] {
            var resolver = CodexUsagePricing.Resolver(pricing: pricing)
            for tokens in [long, short, long, short] {
                let cost = resolver.estimate(model: model, tokens: tokens)
                if tokens.promptTokens > 272_000 {
                    XCTAssertNil(cost, model)
                } else {
                    XCTAssertEqual(try XCTUnwrap(cost), 5.9, accuracy: 1e-9, model)
                }
            }
            let scan = UsageRecordFixture.history(
                records: [record(model: model, tokens: long)],
                providerID: "codex",
                since: .distantPast,
                pricing: pricing
            )
            XCTAssertEqual(scan.series.daily.first?.totalTokens, 273_001, model)
            XCTAssertNil(scan.series.daily.first?.costUSD, model)
            XCTAssertEqual(scan.unsupportedPricingRows, 1, model)
            XCTAssertNotNil(scan.pricingWarning, model)
            XCTAssertEqual(scan.unknownModelsByDay.values.first, [model])
        }
    }

    func testCyberAggregateRecordsDoNotApplyRequestLongContextRules() throws {
        var entry = record(tokens: .init(input: 200_001, cacheWrite5m: 72_000, output: 1_000))
        entry.granularity = .aggregate
        guard case .priced(let cost) = CodexUsagePricing.estimateRecord(entry, pricing: pricing) else {
            return XCTFail("Expected base rates for aggregate usage")
        }
        XCTAssertEqual(cost, 5.90002, accuracy: 1e-9)
    }

    func testCyberUnknownWriteBoundaryUsesExplicitThreshold() throws {
        let rates = ModelRates(
            inputPerMillion: 20,
            outputPerMillion: 100,
            cacheWritePerMillion: 25,
            cacheReadPerMillion: 2,
            longContextThresholdTokens: 300_000
        )
        let custom = ModelPricing(
            supplement: PricingSupplement(pricing: ["gpt-6-cyber": rates]),
            primary: PricingCatalog(),
            secondary: PricingCatalog()
        )
        let short = TokenBreakdown(input: 299_999, cacheWrite5m: 1)
        let long = TokenBreakdown(input: 300_000, cacheWrite5m: 1)
        XCTAssertEqual(
            try XCTUnwrap(CodexUsagePricing.estimate(model: "gpt-6-cyber", tokens: short, pricing: custom)),
            6.000005,
            accuracy: 1e-9
        )
        guard case .unsupportedUsage = CodexUsagePricing.estimateRecord(record(tokens: long), pricing: custom) else {
            return XCTFail("Expected an unpriced write above the explicit threshold")
        }
    }

    func testCyberReportedCostsTakePrecedenceOverUnknownLongContextWrites() {
        for reported in [0.0, 7.0] {
            var entry = record(tokens: .init(input: 200_001, cacheWrite5m: 72_000, output: 1_000))
            entry.recordedCostUSD = reported
            entry.zeroCostIsUnknown = false
            let scan = UsageRecordFixture.history(
                records: [entry],
                providerID: "codex",
                since: .distantPast,
                pricing: pricing
            )
            XCTAssertEqual(scan.series.daily.first?.costUSD, reported)
            XCTAssertEqual(scan.series.daily.first?.totalTokens, 273_001)
            XCTAssertEqual(scan.unsupportedPricingRows, 0)
            XCTAssertNil(scan.pricingWarning)
        }
    }

    func testSpecializedExplicitLongContextRatesAndThresholdArePreserved() throws {
        for base in ["gpt-6-cyber"] + specializedCases.map(\.model) {
            for explicitBaseRead in [false, true] {
                let rates = ModelRates(
                    inputPerMillion: 20,
                    outputPerMillion: 100,
                    cacheWritePerMillion: 25,
                    cacheReadPerMillion: 2,
                    inputAbove200kPerMillion: 41,
                    outputAbove200kPerMillion: 151,
                    cacheWriteAbove200kPerMillion: 55,
                    cacheReadAbove200kPerMillion: 5,
                    cacheReadIsExplicit: explicitBaseRead,
                    longContextThresholdTokens: 300_000
                )
                let model = "openai/" + base + "-20261108"
                let custom = ModelPricing(
                    supplement: PricingSupplement(),
                    primary: PricingCatalog(entries: [model: rates]),
                    secondary: PricingCatalog()
                )
                let short = TokenBreakdown(input: 250_000, cacheWrite5m: 25_000, cacheRead: 25_000, output: 1_000)
                let long = TokenBreakdown(input: 250_001, cacheWrite5m: 25_000, cacheRead: 25_000, output: 1_000)
                XCTAssertEqual(
                    try XCTUnwrap(CodexUsagePricing.estimate(model: model, tokens: short, pricing: custom)),
                    explicitBaseRead ? 5.775 : 6.225,
                    accuracy: 1e-9
                )
                XCTAssertEqual(
                    try XCTUnwrap(CodexUsagePricing.estimate(model: model, tokens: long, pricing: custom)),
                    11.901041,
                    accuracy: 1e-9
                )
                guard
                    case .priced(let cost) = CodexUsagePricing.estimateRecord(
                        record(model: model, tokens: long),
                        pricing: custom
                    )
                else {
                    return XCTFail("Expected the explicit long-context write rate")
                }
                XCTAssertEqual(cost, 11.901041, accuracy: 1e-9)
            }
        }
    }

    func testCyberMissingCacheReadRateUsesFullInputRate() throws {
        let rates = ModelRates(
            inputPerMillion: 20,
            outputPerMillion: 100,
            cacheWritePerMillion: 25,
            cacheReadPerMillion: 2,
            cacheReadIsExplicit: false
        )
        let custom = ModelPricing(
            supplement: PricingSupplement(pricing: ["gpt-6-cyber": rates]),
            primary: PricingCatalog(),
            secondary: PricingCatalog()
        )
        XCTAssertEqual(
            try XCTUnwrap(
                CodexUsagePricing.estimate(
                    model: "gpt-6-cyber",
                    tokens: .init(input: 200_001, cacheRead: 72_000, output: 1_000),
                    pricing: custom
                )
            ),
            11.03004,
            accuracy: 1e-9
        )
    }

    func testSpecializedRulesDoNotExtendToUnconfirmedPreviewModels() throws {
        let rates = ModelRates(
            inputPerMillion: 20,
            outputPerMillion: 100,
            cacheWritePerMillion: 25,
            cacheReadPerMillion: 2
        )
        for model in [
            "gpt-6-cyber-preview", "gpt-6.2-astra-law-preview", "gpt-6-astra-law-preview",
            "gpt-6.3-astra-healthcare-preview", "gpt-6.2-astra-healthcare-preview", "gpt-6.2-sol-healthcare-preview",
            "gpt-6-astra-healthcare-preview", "gpt-6.1-sol-healthcare-preview",
        ] {
            let custom = ModelPricing(
                supplement: PricingSupplement(pricing: [model: rates]),
                primary: PricingCatalog(),
                secondary: PricingCatalog()
            )
            let cost = try XCTUnwrap(
                CodexUsagePricing.estimate(
                    model: model,
                    tokens: .init(input: 272_001, output: 10_000),
                    pricing: custom
                )
            )
            XCTAssertEqual(cost, 6.44002, accuracy: 1e-9, model)
        }
    }

    private func record(model: String = "gpt-6-cyber", tokens: TokenBreakdown) -> UsageRecord {
        UsageRecordFixture.record(
            timestamp: date,
            providerID: "codex",
            model: model,
            cost: nil,
            tokens: tokens,
            total: tokens.totalTokens
        )
    }
}
