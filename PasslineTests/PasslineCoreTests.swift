import Foundation
@testable import Passline
import PasslineCore
import SwiftData
import Testing

@Suite("PasslineCore Tests")
struct PasslineCoreTests {
    @Test("Wall-clock date & time preserve printed local values without timezone shift")
    func testWallClockParsingAndDestinationResolution() {
        let date = WallClockDate.parse("2026-05-02")
        let time = WallClockTime.parse("14:30")
        #expect(date?.isoString == "2026-05-02")
        #expect(time?.formatted == "14:30")

        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let paris = TimeZone(identifier: "Europe/Paris")!
        let tokyoInstant = DestinationClock.resolveDate(dateString: "2026-05-02", timeString: "14:30", timeZone: tokyo)!
        let parisInstant = DestinationClock.resolveDate(dateString: "2026-05-02", timeString: "14:30", timeZone: paris)!
        // May 2 in Paris is CEST (UTC+2) vs Tokyo (UTC+9): 7 hours apart
        #expect(Int(parisInstant.timeIntervalSince(tokyoInstant)) == 7 * 3600)
    }

    @Test("TimelineEngine pins multi-day hotel across stay days and separates flexible passes")
    @MainActor
    func testTimelineEngineLayout() throws {
        let container = try PasslineModelContainerFactory.makeContainer(enableCloudKit: false, inMemory: true)
        let ctx = container.mainContext

        let trip = Trip(name: "关西行", destinationName: "京都", timeZoneIdentifier: "Asia/Tokyo")
        ctx.insert(trip)

        let hotel = Voucher(
            trip: trip,
            category: .hotel,
            title: "京都温泉旅馆",
            timeMode: .multiDaySpan,
            startDateString: "2026-05-01",
            startTimeString: "15:00",
            endDateString: "2026-05-03",
            endTimeString: "11:00"
        )
        let onsen = Voucher(
            trip: trip,
            category: .onsen,
            title: "岚山私汤",
            timeMode: .exact,
            startDateString: "2026-05-02",
            startTimeString: "17:30"
        )
        let pass = Voucher(
            trip: trip,
            category: .transport,
            title: "关西周游卡",
            timeMode: .flexiblePass,
            endDateString: "2026-05-05"
        )
        let usedTicket = Voucher(
            trip: trip,
            category: .ticket,
            title: "已用门票",
            timeMode: .exact,
            startDateString: "2026-05-01",
            startTimeString: "10:00",
            isUsed: true
        )
        ctx.insert(hotel)
        ctx.insert(onsen)
        ctx.insert(pass)
        ctx.insert(usedTicket)
        try ctx.save()

        let now = DestinationClock.resolveDate(dateString: "2026-05-01", timeString: "12:00", timeZone: trip.effectiveTimeZone)!
        let layout = TimelineEngine.buildLayout(
            vouchers: [hotel, onsen, pass, usedTicket],
            tripTimeZone: trip.effectiveTimeZone,
            now: now
        )

        #expect(layout.flexiblePasses.count == 1)
        #expect(layout.flexiblePasses.first?.title == "关西周游卡")
        #expect(layout.usedOrExpiredVouchers.count == 1)
        #expect(layout.daySections.count == 2)

        let day2 = layout.daySections.first { $0.date.isoString == "2026-05-02" }
        #expect(day2 != nil)
        #expect(day2?.pinnedStays.first?.title == "京都温泉旅馆")
        #expect(day2?.timedVouchers.first?.title == "岚山私汤")
        #expect(layout.upNextVoucher?.title == "京都温泉旅馆")
    }

    @Test("ZipArchive round-trip & PKPassImporter deterministic extraction")
    func testZipAndPKPassImporter() throws {
        let passJSON = """
        {
          "formatVersion": 1,
          "organizationName": "JR West",
          "description": "Shinkansen Nozomi 24",
          "serialNumber": "JR-558899",
          "relevantDate": "2026-05-02T10:15:00+09:00",
          "barcodes": [
            {
              "message": "JRW-NOZOMI24-QR-PAYLOAD",
              "format": "PKBarcodeFormatQR",
              "altText": "Car 7 Seat 12A"
            }
          ],
          "boardingPass": {
            "primaryFields": [{ "key": "route", "label": "Route", "value": "Tokyo -> Kyoto" }],
            "secondaryFields": [{ "key": "seat", "label": "Seat", "value": "7-12A" }]
          }
        }
        """.data(using: .utf8)!

        let archive = ZipArchive.createArchive(entries: [
            .init(path: "pass.json", data: passJSON),
            .init(path: "readme.txt", data: Data(repeating: 0x41, count: 512))
        ])

        let entries = try ZipArchive.readEntries(from: archive)
        #expect(entries["pass.json"] == passJSON)
        #expect(entries["readme.txt"]?.count == 512)

        let parsed = try PKPassImporter.parse(pkpassData: archive)
        #expect(parsed.title == "Shinkansen Nozomi 24")
        #expect(parsed.category == .transport)
        #expect(parsed.startDateString == "2026-05-02")
        #expect(parsed.startTimeString == "10:15")
        #expect(parsed.seatOrRoomInfo == "7-12A")
        #expect(parsed.barcodes.count == 1)
        #expect(parsed.barcodes.first?.payload == "JRW-NOZOMI24-QR-PAYLOAD")
    }

    @Test("TravelPackCodec export & deduplicated import round-trip")
    @MainActor
    func testTravelPackRoundTrip() throws {
        let srcContainer = try PasslineModelContainerFactory.makeContainer(enableCloudKit: false, inMemory: true)
        let srcCtx = srcContainer.mainContext

        let trip = Trip(name: "北海道冬日行", destinationName: "札幌", timeZoneIdentifier: "Asia/Tokyo")
        srcCtx.insert(trip)
        let voucher = Voucher(
            trip: trip,
            category: .onsen,
            title: "登别第一泷本馆",
            timeMode: .exact,
            startDateString: "2026-12-20",
            startTimeString: "15:00",
            confirmationCode: "NB-102938"
        )
        srcCtx.insert(voucher)
        srcCtx.insert(VoucherBarcode(voucher: voucher, sortOrder: 0, label: "成人 1", payload: "NOBORIBETSU-QR-1", symbology: .qr))
        srcCtx.insert(VoucherBarcode(voucher: voucher, sortOrder: 1, label: "成人 2", payload: "NOBORIBETSU-QR-2", symbology: .qr))
        srcCtx.insert(VoucherAttachment(voucher: voucher, sortOrder: 0, kind: .rawText, originalFilename: "mail.txt", rawText: "Confirmed"))
        try srcCtx.save()

        let packData = try TravelPackCodec.exportTrip(trip)

        // Import into fresh container twice to verify UUID deduplication
        let dstContainer = try PasslineModelContainerFactory.makeContainer(enableCloudKit: false, inMemory: true)
        let dstCtx = dstContainer.mainContext

        let firstImport = try TravelPackCodec.importPack(from: packData, into: dstCtx)
        #expect(firstImport.tripName == "北海道冬日行")
        #expect(firstImport.importedCount == 1)
        #expect(firstImport.updatedCount == 0)

        let secondImport = try TravelPackCodec.importPack(from: packData, into: dstCtx)
        #expect(secondImport.importedCount == 0)
        #expect(secondImport.updatedCount == 1)

        let fetchedVouchers = try dstCtx.fetch(FetchDescriptor<Voucher>())
        #expect(fetchedVouchers.count == 1)
        #expect(fetchedVouchers.first?.sortedBarcodes.count == 2)
    }

    @Test("BarcodeRenderer produces crisp CGImage for QR and Code128")
    func testBarcodeRendering() {
        let qr = BarcodeRenderer.renderCGImage(payload: "PASSLINE-TEST-QR-12345", symbology: .qr)
        #expect(qr != nil)
        #expect((qr?.width ?? 0) >= 200)

        let code128 = BarcodeRenderer.renderCGImage(payload: "ABC123456789", symbology: .code128)
        #expect(code128 != nil)
    }

    @Test("LocalHeuristicParser extracts hotel confirmation metadata from plain text")
    func testLocalHeuristicHotelText() {
        let text = """
        Booking.com Confirmation
        Kyoto Shijo Onsen Hotel
        Check-in: 2026-05-01 15:00
        Check-out: 2026-05-04 11:00
        Confirmation: BK-889922
        Door PIN: 4920
        """
        let bundle = DocumentExtractor.extractPlainText(text)
        let draft = LocalHeuristicParser.parse(bundle: bundle)
        #expect(draft.category == .hotel)
        #expect(draft.timeMode == .multiDaySpan)
        #expect(draft.startDateString == "2026-05-01")
        #expect(draft.endDateString == "2026-05-04")
        #expect(draft.confirmationCode == "BK-889922")
        #expect(draft.accessPin == "4920")
    }

    @Test("CloudBYOKParser enforces explicit user consent and decodes legacy AIConfiguration")
    func testCloudConsentEnforcement() async throws {
        // Legacy JSON without hasConsentedToCloudAIDataSharing should default to false
        let legacyJSON = """
        {
          "strategy": "cloudFirst",
          "cloudProvider": "geminiNative",
          "openAIBaseURL": "https://api.openai.com/v1",
          "openAIModel": "gpt-4.1-mini",
          "geminiBaseURL": "https://generativelanguage.googleapis.com/v1beta",
          "geminiModel": "gemini-2.5-flash",
          "sendOCRTextOnlyToCloud": true
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AIConfiguration.self, from: legacyJSON)
        #expect(decoded.hasConsentedToCloudAIDataSharing == false)
        #expect(decoded.canUseCloudAI(isChinaMainland: false) == false)

        let bundle = DocumentExtractor.extractPlainText("Sample Ticket 2026-05-01")
        do {
            _ = try await CloudBYOKParser.parse(bundle: bundle, config: decoded, isChinaMainland: false)
            Issue.record("Expected CloudBYOKParser.CloudError.consentRequired")
        } catch let error as CloudBYOKParser.CloudError {
            if case .consentRequired = error {
                // expected
            } else {
                Issue.record("Unexpected CloudError: \(error)")
            }
        }
    }

    @Test("Bilingual localization resolves EN and zh-Hans strings in PasslineCore and Passline app")
    func testBilingualLocalization() {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")
        let coreURL = PasslineConstants.resourceBundle.bundleURL
        let appURL = Bundle.main.bundleURL

        // PasslineCore single & multi-argument strings via LocalizedStringResource (explicit locale lookup)
        #expect(String(localized: LocalizedStringResource("Attraction Ticket", locale: en, bundle: .atURL(coreURL))) == "Attraction Ticket")
        #expect(String(localized: LocalizedStringResource("Attraction Ticket", locale: zh, bundle: .atURL(coreURL))) == "景点门票")
        #expect(String(localized: LocalizedStringResource("In \(2)h \(30)m", locale: en, bundle: .atURL(coreURL))) == "In 2h 30m")
        #expect(String(localized: LocalizedStringResource("In \(2)h \(30)m", locale: zh, bundle: .atURL(coreURL))) == "2 小时 30 分后")

        // Verify live runtime resolution matches active process language
        if Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true {
            #expect(VoucherCategory.ticket.displayName == "景点门票")
            #expect(String(localized: "Timeline") == "时间轴")
        } else {
            #expect(VoucherCategory.ticket.displayName == "Attraction Ticket")
            #expect(String(localized: "Timeline") == "Timeline")
        }

        // WallClockDate locale-aware formatting
        let date = WallClockDate(year: 2026, month: 5, day: 2)
        #expect(date.formattedMonthDayWeekday(locale: zh) == "5月2日 周六")
        #expect(date.formattedMonthDayWeekday(locale: en).contains("May"))
        #expect(date.formattedMonthDayWeekday(locale: en).contains("2"))

        // Main app bundle strings (host app) via explicit locale lookup
        #expect(String(localized: LocalizedStringResource("Timeline", locale: en, bundle: .atURL(appURL))) == "Timeline")
        #expect(String(localized: LocalizedStringResource("Timeline", locale: zh, bundle: .atURL(appURL))) == "时间轴")
        #expect(String(localized: LocalizedStringResource("Imported \"\("Kyoto")\": \(3) added, \(1) updated", locale: en, bundle: .atURL(appURL))) == "Imported \"Kyoto\": 3 added, 1 updated")
        #expect(String(localized: LocalizedStringResource("Imported \"\("Kyoto")\": \(3) added, \(1) updated", locale: zh, bundle: .atURL(appURL))) == "已导入「Kyoto」：新增 3 张，更新 1 张")
    }

    @Test("SampleDataSeeder produces trademark-free localized demo trip")
    @MainActor
    func testSampleDataSeederTrademarkFree() throws {
        let container = try PasslineModelContainerFactory.makeContainer(enableCloudKit: false, inMemory: true)
        let trip = SampleDataSeeder.createDemoTrip(in: container.mainContext)
        let vouchers = trip.safeVouchers
        #expect(vouchers.count == 5)

        let forbiddenBrands = ["booking.com", "klook", "teamlab", "jr west", "haruka", "airbnb"]
        let allText = ([trip.name, trip.destinationName] + vouchers.flatMap { v in
            [v.title, v.subtitle, v.providerName, v.confirmationCode, v.notes, v.locationName, v.address]
                + v.sortedBarcodes.map { "\($0.label) \($0.payload)" }
                + v.sortedAttachments.map { "\($0.originalFilename) \($0.rawText)" }
        }).joined(separator: " ").lowercased()

        for brand in forbiddenBrands {
            #expect(!allText.contains(brand), "Demo data should not contain third-party trademark: \(brand)")
        }
    }
}

@Suite("China Mainland Compliance & Maps Tests", .serialized)
struct ChinaMainlandComplianceTests {
    @Test("StorefrontCompliance evaluates CHN storefront and CN locale fallback accurately")
    func testStorefrontEvaluationRules() {
        // Explicit CHN storefront wins regardless of locale
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: "CHN", localeRegionCode: "US") == true)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: " chn ", localeRegionCode: nil) == true)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: "CHN", localeRegionCode: "CN") == true)

        // Explicit non-CHN storefront wins even if device locale region is CN
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: "USA", localeRegionCode: "CN") == false)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: "JPN", localeRegionCode: "CN") == false)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: "HKG", localeRegionCode: "CN") == false)

        // Unresolved storefront (nil or empty) falls back to Locale region == CN
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: nil, localeRegionCode: "CN") == true)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: "   ", localeRegionCode: "cn") == true)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: nil, localeRegionCode: "US") == false)
        #expect(StorefrontCompliance.evaluateIsChinaMainland(storefrontCountryCode: nil, localeRegionCode: nil) == false)
    }

    @Test("StorefrontCompliance runtime override and StorefrontComplianceMonitor reflect CHN vs non-CHN")
    @MainActor
    func testRuntimeOverrideAndMonitorSync() {
        defer {
            StorefrontCompliance.resetTestingOverrides()
            StorefrontComplianceMonitor.shared.syncFromComplianceState()
        }

        // CHN mode
        StorefrontCompliance.setTestingOverride(storefrontCountryCode: .some("CHN"), localeRegionCode: .some("US"))
        StorefrontComplianceMonitor.shared.syncFromComplianceState()
        #expect(StorefrontCompliance.isChinaMainland == true)
        #expect(StorefrontCompliance.isCloudBYOKAllowed == false)
        #expect(StorefrontCompliance.shouldShowAmap == true)
        #expect(StorefrontCompliance.shouldShowGoogleMaps == false)
        #expect(StorefrontComplianceMonitor.shared.isChinaMainland == true)
        #expect(StorefrontComplianceMonitor.shared.isCloudBYOKAllowed == false)
        #expect(StorefrontComplianceMonitor.shared.shouldShowAmap == true)
        #expect(StorefrontComplianceMonitor.shared.shouldShowGoogleMaps == false)

        // Non-CHN mode (USA)
        StorefrontCompliance.setTestingOverride(storefrontCountryCode: .some("USA"), localeRegionCode: .some("CN"))
        StorefrontComplianceMonitor.shared.syncFromComplianceState()
        #expect(StorefrontCompliance.isChinaMainland == false)
        #expect(StorefrontCompliance.isCloudBYOKAllowed == true)
        #expect(StorefrontCompliance.shouldShowAmap == false)
        #expect(StorefrontCompliance.shouldShowGoogleMaps == true)
        #expect(StorefrontComplianceMonitor.shared.isChinaMainland == false)
        #expect(StorefrontComplianceMonitor.shared.isCloudBYOKAllowed == true)

        // Fallback when storefront is nil and locale is CN
        StorefrontCompliance.setTestingOverride(storefrontCountryCode: .some(nil), localeRegionCode: .some("CN"))
        StorefrontComplianceMonitor.shared.syncFromComplianceState()
        #expect(StorefrontCompliance.isChinaMainland == true)
        #expect(StorefrontComplianceMonitor.shared.isChinaMainland == true)

        // Fallback when storefront is nil and locale is US
        StorefrontCompliance.setTestingOverride(storefrontCountryCode: .some(nil), localeRegionCode: .some("US"))
        StorefrontComplianceMonitor.shared.syncFromComplianceState()
        #expect(StorefrontCompliance.isChinaMainland == false)
        #expect(StorefrontComplianceMonitor.shared.isChinaMainland == false)
    }

    @Test("CloudBYOKParser and VoucherParsingOrchestrator hard-block cloud requests in CHN even with key and consent")
    func testCloudAIHardBlockedInChinaMainland() async throws {
        defer {
            StorefrontCompliance.resetTestingOverrides()
        }

        // Configure a valid-looking API key + explicit consent + cloudFirst strategy
        let testKey = "sk-test-china-compliance-key"
        let config = AIConfiguration(
            strategy: .cloudFirst,
            cloudProvider: .openAICompatible,
            openAIBaseURL: "https://invalid.local.test/v1",
            openAIModel: "gpt-4.1-mini",
            sendOCRTextOnlyToCloud: true,
            hasConsentedToCloudAIDataSharing: true
        )

        #expect(config.canUseCloudAI(isChinaMainland: false, apiKeyOverride: testKey) == true)
        #expect(config.canUseCloudAI(isChinaMainland: true, apiKeyOverride: testKey) == false)

        // Strategy options hide cloudFirst in CHN
        #expect(AIParsingStrategy.availableStrategies(allowCloudAI: true) == [.onDeviceFirst, .cloudFirst, .offlineOnly])
        #expect(AIParsingStrategy.availableStrategies(allowCloudAI: false) == [.onDeviceFirst, .offlineOnly])
        #expect(!AIParsingStrategy.onDeviceFirst.subtitle(allowCloudAI: false).localizedCaseInsensitiveContains("cloud"))

        let bundle = DocumentExtractor.extractPlainText("""
        故宫博物院门票
        2026-05-01 09:00
        订单号: BJ-20260501
        """)

        // 1. CloudBYOKParser directly refuses in CHN without performing any network request
        do {
            _ = try await CloudBYOKParser.parse(
                bundle: bundle,
                config: config,
                isChinaMainland: true,
                apiKeyOverride: testKey
            )
            Issue.record("Expected CloudBYOKParser.CloudError.unavailableInRegion in CHN mode")
        } catch let error as CloudBYOKParser.CloudError {
            #expect(error == .unavailableInRegion)
        }

        // 2. Also verify via global storefront override (default parameter path)
        StorefrontCompliance.setTestingOverride(storefrontCountryCode: .some("CHN"), localeRegionCode: .some("CN"))
        do {
            _ = try await CloudBYOKParser.parse(bundle: bundle, config: config, apiKeyOverride: testKey)
            Issue.record("Expected CloudBYOKParser to respect StorefrontCompliance.isChinaMainland")
        } catch let error as CloudBYOKParser.CloudError {
            #expect(error == .unavailableInRegion)
        }

        // 3. VoucherParsingOrchestrator skips Layer 3 in CHN for cloudFirst and forceCloud
        let forcedDraft = await VoucherParsingOrchestrator.parse(
            bundle: bundle,
            config: config,
            forceCloud: true,
            isChinaMainland: true,
            apiKeyOverride: testKey
        )
        #expect(forcedDraft.parseSource == .localHeuristic)
        #expect(forcedDraft.parseWarning == nil)
        #expect(forcedDraft.confirmationCode == "BJ-20260501")

        let cloudFirstDraft = await VoucherParsingOrchestrator.parse(
            bundle: bundle,
            config: config,
            forceCloud: false,
            isChinaMainland: true,
            apiKeyOverride: testKey
        )
        #expect(cloudFirstDraft.parseSource != .cloudOpenAI)
        #expect(cloudFirstDraft.parseSource != .cloudGemini)
        #expect(cloudFirstDraft.parseWarning == nil)
    }

    @Test("MapsNavigator routes visibility and generates properly encoded Amap app and web URLs")
    func testMapsNavigatorChinaAndAmapURLs() throws {
        // Provider visibility
        #expect(MapsNavigator.availableProviders(isChinaMainland: true) == [.appleMaps, .amap])
        #expect(MapsNavigator.availableProviders(isChinaMainland: false) == [.appleMaps, .googleMaps])

        // Amap native app URL without coordinates (keyword search with CJK & special characters)
        let appSearchURL = try #require(
            MapsNavigator.amapAppURL(
                name: "上海迪士尼 & 度假区",
                address: "上海市浦东新区川沙新镇",
                latitude: nil,
                longitude: nil
            )
        )
        #expect(appSearchURL.scheme == "iosamap")
        #expect(appSearchURL.host == "poi")
        let appSearchComponents = try #require(URLComponents(url: appSearchURL, resolvingAgainstBaseURL: false))
        let appSearchItems = Dictionary(uniqueKeysWithValues: (appSearchComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(appSearchItems["sourceApplication"] == "Passline")
        #expect(appSearchItems["name"] == "上海迪士尼 & 度假区 上海市浦东新区川沙新镇")
        #expect(appSearchURL.absoluteString.contains("%26")) // '&' inside name must be percent-encoded

        // Amap native app URL with coordinates
        let appCoordURL = try #require(
            MapsNavigator.amapAppURL(
                name: "北京南站",
                address: "北京市丰台区",
                latitude: 39.865195,
                longitude: 116.378517
            )
        )
        #expect(appCoordURL.scheme == "iosamap")
        #expect(appCoordURL.host == "viewMap")
        let appCoordComponents = try #require(URLComponents(url: appCoordURL, resolvingAgainstBaseURL: false))
        let appCoordItems = Dictionary(uniqueKeysWithValues: (appCoordComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(appCoordItems["sourceApplication"] == "Passline")
        #expect(appCoordItems["poiname"] == "北京南站")
        #expect(appCoordItems["lat"] == "39.865195")
        #expect(appCoordItems["lon"] == "116.378517")
        #expect(appCoordItems["dev"] == "0")

        // Amap web fallback URL without coordinates
        let webSearchURL = try #require(
            MapsNavigator.amapWebURL(
                name: "西湖景区",
                address: "杭州市西湖区",
                latitude: nil,
                longitude: nil
            )
        )
        #expect(webSearchURL.scheme == "https")
        #expect(webSearchURL.host == "uri.amap.com")
        #expect(webSearchURL.path == "/search")
        let webSearchComponents = try #require(URLComponents(url: webSearchURL, resolvingAgainstBaseURL: false))
        let webSearchItems = Dictionary(uniqueKeysWithValues: (webSearchComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(webSearchItems["keyword"] == "西湖景区 杭州市西湖区")

        // Amap web fallback URL with coordinates (Amap uses lon,lat order)
        let webMarkerURL = try #require(
            MapsNavigator.amapWebURL(
                name: "故宫博物院",
                address: "北京市东城区",
                latitude: 39.916345,
                longitude: 116.397155
            )
        )
        #expect(webMarkerURL.scheme == "https")
        #expect(webMarkerURL.host == "uri.amap.com")
        #expect(webMarkerURL.path == "/marker")
        let webMarkerComponents = try #require(URLComponents(url: webMarkerURL, resolvingAgainstBaseURL: false))
        let webMarkerItems = Dictionary(uniqueKeysWithValues: (webMarkerComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(webMarkerItems["position"] == "116.397155,39.916345")
        #expect(webMarkerItems["name"] == "故宫博物院")

        // Dispatch helper switches cleanly between app and web
        let installedURL = MapsNavigator.amapURL(name: "故宫", address: "", latitude: nil, longitude: nil, isAmapInstalled: true)
        let fallbackURL = MapsNavigator.amapURL(name: "故宫", address: "", latitude: nil, longitude: nil, isAmapInstalled: false)
        #expect(installedURL?.scheme == "iosamap")
        #expect(fallbackURL?.host == "uri.amap.com")
    }

    @Test("New China compliance and Amap strings resolve cleanly in EN and zh-Hans")
    func testNewComplianceLocalizations() {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")
        let coreURL = PasslineConstants.resourceBundle.bundleURL
        let appURL = Bundle.main.bundleURL

        #expect(String(localized: LocalizedStringResource("Amap", locale: en, bundle: .atURL(appURL))) == "Amap")
        #expect(String(localized: LocalizedStringResource("Amap", locale: zh, bundle: .atURL(appURL))) == "高德地图")
        #expect(String(localized: LocalizedStringResource("CFBundleDisplayName", table: "InfoPlist", locale: en, bundle: .atURL(appURL))) == "Passline")
        #expect(String(localized: LocalizedStringResource("CFBundleDisplayName", table: "InfoPlist", locale: zh, bundle: .atURL(appURL))) == "途票夹")
        #expect(String(localized: LocalizedStringResource("Cloud AI is not available in this region.", locale: en, bundle: .atURL(coreURL))) == "Cloud AI is not available in this region.")
        #expect(String(localized: LocalizedStringResource("Cloud AI is not available in this region.", locale: zh, bundle: .atURL(coreURL))) == "当前地区不支持第三方云端 AI 解析。")
    }
}
