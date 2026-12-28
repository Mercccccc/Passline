import Foundation

/// Deterministic 100% offline parser for Apple Wallet `.pkpass` files.
public enum PKPassImporter {
    public struct ParsedPKPass: Sendable {
        public let title: String
        public let subtitle: String
        public let providerName: String
        public let category: VoucherCategory
        public let timeMode: VoucherTimeMode
        public let startDateString: String?
        public let startTimeString: String?
        public let endDateString: String?
        public let confirmationCode: String
        public let seatOrRoomInfo: String
        public let locationName: String
        public let address: String
        public let latitude: Double?
        public let longitude: Double?
        public let notes: String
        public let barcodes: [DraftBarcode]
        public let rawSummaryText: String
    }

    public static func parse(pkpassData: Data) throws -> ParsedPKPass {
        let entries = try ZipArchive.readEntries(from: pkpassData)
        guard let passJSONData = entries["pass.json"] else {
            throw ZipArchive.ZipError.entryNotFound("pass.json")
        }
        guard let json = try JSONSerialization.jsonObject(with: passJSONData) as? [String: Any] else {
            throw ZipArchive.ZipError.invalidArchive
        }

        let description = (json["description"] as? String) ?? ""
        let organizationName = (json["organizationName"] as? String) ?? ""
        let serialNumber = (json["serialNumber"] as? String) ?? ""
        let relevantDateRaw = json["relevantDate"] as? String
        let expirationDateRaw = json["expirationDate"] as? String

        // Determine pass style & fields
        let styleKeyAndCategory: [(String, VoucherCategory)] = [
            ("boardingPass", .transport),
            ("eventTicket", .ticket),
            ("coupon", .dining),
            ("storeCard", .other),
            ("generic", .ticket)
        ]

        var matchedCategory: VoucherCategory = .ticket
        var styleDict: [String: Any] = [:]
        for (key, cat) in styleKeyAndCategory {
            if let dict = json[key] as? [String: Any] {
                matchedCategory = cat
                styleDict = dict
                break
            }
        }

        var allFields: [(label: String, value: String)] = []
        for section in ["headerFields", "primaryFields", "secondaryFields", "auxiliaryFields", "backFields"] {
            if let arr = styleDict[section] as? [[String: Any]] {
                for f in arr {
                    let label = (f["label"] as? String) ?? (f["key"] as? String) ?? ""
                    let value: String
                    if let s = f["value"] as? String {
                        value = s
                    } else if let n = f["value"] as? NSNumber {
                        value = n.stringValue
                    } else {
                        value = ""
                    }
                    if !value.isEmpty {
                        allFields.append((label, value))
                    }
                }
            }
        }

        // Refine category via keywords (e.g., Hotel or Onsen stored as generic pass)
        let fullText = ([description, organizationName] + allFields.map { "\($0.label) \($0.value)" }).joined(separator: " ").lowercased()
        if fullText.contains("hotel") || fullText.contains("check-in") || fullText.contains("ryokan") || fullText.contains("酒店") {
            matchedCategory = .hotel
        } else if fullText.contains("onsen") || fullText.contains("spa") || fullText.contains("温泉") || fullText.contains("風呂") {
            matchedCategory = .onsen
        } else if fullText.contains("train") || fullText.contains("shinkansen") || fullText.contains("flight") || fullText.contains("rail") || fullText.contains("新干线") {
            matchedCategory = .transport
        }

        // Parse wall-clock date/time from ISO-8601 relevantDate string (keep printed timezone offset as wall-clock!)
        let parsedStart = parseISO8601WallClock(relevantDateRaw)
        let parsedEnd = parseISO8601WallClock(expirationDateRaw)

        let timeMode: VoucherTimeMode
        if parsedStart.date != nil && parsedStart.time != nil {
            timeMode = .exact
        } else if parsedStart.date != nil {
            timeMode = .singleDay
        } else {
            timeMode = .flexiblePass
        }

        // Barcodes: support modern `barcodes` array and legacy `barcode` object
        var draftBarcodes: [DraftBarcode] = []
        var rawBarcodes: [[String: Any]] = []
        if let arr = json["barcodes"] as? [[String: Any]] {
            rawBarcodes.append(contentsOf: arr)
        } else if let single = json["barcode"] as? [String: Any] {
            rawBarcodes.append(single)
        }
        var seenPayloads = Set<String>()
        for (idx, bc) in rawBarcodes.enumerated() {
            guard let msg = bc["message"] as? String, !msg.isEmpty else { continue }
            guard seenPayloads.insert(msg).inserted else { continue }
            let fmt = (bc["format"] as? String) ?? ""
            let sym = mapPKBarcodeFormat(fmt)
            let altText = (bc["altText"] as? String) ?? ""
            let codeNumber = idx + 1
            let defaultLabel = rawBarcodes.count > 1
                ? String(localized: "Code \(codeNumber)", bundle: .module)
                : String(localized: "Primary QR Code", bundle: .module)
            draftBarcodes.append(
                DraftBarcode(
                    label: altText.isEmpty ? defaultLabel : altText,
                    payload: msg,
                    symbology: sym
                )
            )
        }

        // Locations
        var lat: Double?
        var lon: Double?
        var locationName = ""
        if let locations = json["locations"] as? [[String: Any]], let first = locations.first {
            lat = first["latitude"] as? Double
            lon = first["longitude"] as? Double
            locationName = (first["relevantText"] as? String) ?? ""
        }

        // Extract seat/confirmation/address hints from fields
        let confirmation = firstFieldValue(in: allFields, matching: ["confirm", "booking", "order", "reservation", "reference", "pnr", "订单", "预约", "确认"]) ?? serialNumber
        let seat = firstFieldValue(in: allFields, matching: ["seat", "gate", "car", "room", "platform", "座", "车厢", "房"]) ?? ""
        let address = firstFieldValue(in: allFields, matching: ["address", "venue", "location", "地址", "地点"]) ?? ""
        if locationName.isEmpty {
            locationName = address
        }

        let primaryValues = (styleDict["primaryFields"] as? [[String: Any]])?
            .compactMap { $0["value"] as? String }
            .filter { !$0.isEmpty } ?? []
        let title = !description.isEmpty ? description : (!primaryValues.isEmpty ? primaryValues.joined(separator: " → ") : organizationName)
        let subtitle = primaryValues.isEmpty || primaryValues.joined(separator: " → ") == title
            ? organizationName
            : primaryValues.joined(separator: " · ")

        let notesLines = allFields.prefix(8).map { f in
            f.label.isEmpty ? f.value : "\(f.label): \(f.value)"
        }

        return ParsedPKPass(
            title: title.isEmpty ? String(localized: "Apple Wallet Pass", bundle: .module) : title,
            subtitle: subtitle,
            providerName: organizationName,
            category: matchedCategory,
            timeMode: timeMode,
            startDateString: parsedStart.date,
            startTimeString: parsedStart.time,
            endDateString: parsedEnd.date,
            confirmationCode: confirmation,
            seatOrRoomInfo: seat,
            locationName: locationName,
            address: address,
            latitude: lat,
            longitude: lon,
            notes: notesLines.joined(separator: "\n"),
            barcodes: draftBarcodes,
            rawSummaryText: notesLines.joined(separator: "\n")
        )
    }

    private static func mapPKBarcodeFormat(_ raw: String) -> BarcodeSymbology {
        switch raw {
        case "PKBarcodeFormatQR": .qr
        case "PKBarcodeFormatAztec": .aztec
        case "PKBarcodeFormatPDF417": .pdf417
        case "PKBarcodeFormatCode128": .code128
        default: .qr
        }
    }

    private static func firstFieldValue(in fields: [(label: String, value: String)], matching keywords: [String]) -> String? {
        for field in fields {
            let lower = field.label.lowercased()
            if keywords.contains(where: { lower.contains($0) }) {
                return field.value
            }
        }
        return nil
    }

    /// Extracts local YYYY-MM-DD and HH:mm directly from ISO-8601 string without shifting to device timezone.
    private static func parseISO8601WallClock(_ iso: String?) -> (date: String?, time: String?) {
        guard let iso, iso.count >= 10 else { return (nil, nil) }
        let datePart = String(iso.prefix(10))
        guard WallClockDate.parse(datePart) != nil else { return (nil, nil) }
        if iso.count >= 16, let tIndex = iso.firstIndex(of: "T") {
            let afterT = iso[iso.index(after: tIndex)...]
            let timePart = String(afterT.prefix(5))
            if WallClockTime.parse(timePart) != nil {
                return (datePart, timePart)
            }
        }
        return (datePart, nil)
    }
}
