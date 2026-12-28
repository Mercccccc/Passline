import Foundation
import SwiftData

/// Serializable bundle format (`.travelpack`) for offline companion sharing via AirDrop / WeChat / Share Sheet.
public enum TravelPackCodec {
    public struct Manifest: Codable, Sendable {
        public let formatVersion: Int
        public let exportedAt: Date
        public let trip: TripDTO?
        public let vouchers: [VoucherDTO]

        public init(formatVersion: Int = 1, exportedAt: Date = Date(), trip: TripDTO?, vouchers: [VoucherDTO]) {
            self.formatVersion = formatVersion
            self.exportedAt = exportedAt
            self.trip = trip
            self.vouchers = vouchers
        }
    }

    public struct TripDTO: Codable, Sendable {
        public let id: UUID
        public let name: String
        public let destinationName: String
        public let timeZoneIdentifier: String
        public let startDateString: String?
        public let endDateString: String?
        public let accentHex: String
    }

    public struct VoucherDTO: Codable, Sendable {
        public let id: UUID
        public let categoryRaw: String
        public let title: String
        public let subtitle: String
        public let providerName: String
        public let timeModeRaw: String
        public let startDateString: String?
        public let startTimeString: String?
        public let endDateString: String?
        public let endTimeString: String?
        public let timeZoneOverrideIdentifier: String?
        public let confirmationCode: String
        public let accessPin: String
        public let seatOrRoomInfo: String
        public let locationName: String
        public let address: String
        public let latitude: Double?
        public let longitude: Double?
        public let sourceURL: String
        public let notes: String
        public let barcodes: [BarcodeDTO]
        public let attachments: [AttachmentDTO]
    }

    public struct BarcodeDTO: Codable, Sendable {
        public let id: UUID
        public let sortOrder: Int
        public let label: String
        public let payload: String
        public let symbologyRaw: String
        public let croppedImagePath: String?
    }

    public struct AttachmentDTO: Codable, Sendable {
        public let id: UUID
        public let sortOrder: Int
        public let kindRaw: String
        public let originalFilename: String
        public let filePath: String?
        public let rawText: String
    }

    public struct ImportSummary: Sendable {
        public let tripName: String?
        public let importedCount: Int
        public let updatedCount: Int
    }

    // MARK: - Export

    public static func exportTrip(_ trip: Trip) throws -> Data {
        let tripDTO = TripDTO(
            id: trip.id,
            name: trip.name,
            destinationName: trip.destinationName,
            timeZoneIdentifier: trip.timeZoneIdentifier,
            startDateString: trip.startDateString,
            endDateString: trip.endDateString,
            accentHex: trip.accentHex
        )
        return try encodePack(trip: tripDTO, vouchers: trip.safeVouchers)
    }

    public static func exportVoucher(_ voucher: Voucher) throws -> Data {
        let tripDTO = voucher.trip.map {
            TripDTO(
                id: $0.id,
                name: $0.name,
                destinationName: $0.destinationName,
                timeZoneIdentifier: $0.timeZoneIdentifier,
                startDateString: $0.startDateString,
                endDateString: $0.endDateString,
                accentHex: $0.accentHex
            )
        }
        return try encodePack(trip: tripDTO, vouchers: [voucher])
    }

    public static func writeTemporaryPack(data: Data, suggestedName: String) throws -> URL {
        let sanitized = suggestedName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = (sanitized.isEmpty ? "Passline" : sanitized) + ".\(PasslineConstants.travelPackExtension)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func encodePack(trip: TripDTO?, vouchers: [Voucher]) throws -> Data {
        var entries: [ZipArchive.Entry] = []
        var voucherDTOs: [VoucherDTO] = []

        for v in vouchers {
            var barcodeDTOs: [BarcodeDTO] = []
            for bc in v.sortedBarcodes {
                var cropPath: String?
                if let img = bc.croppedImageData {
                    let path = "barcodes/\(bc.id.uuidString).png"
                    entries.append(.init(path: path, data: img))
                    cropPath = path
                }
                barcodeDTOs.append(
                    BarcodeDTO(
                        id: bc.id,
                        sortOrder: bc.sortOrder,
                        label: bc.label,
                        payload: bc.payload,
                        symbologyRaw: bc.symbologyRaw,
                        croppedImagePath: cropPath
                    )
                )
            }

            var attachmentDTOs: [AttachmentDTO] = []
            for att in v.sortedAttachments {
                var filePath: String?
                if let fileData = att.fileData {
                    let ext = (att.originalFilename as NSString).pathExtension
                    let suffix = ext.isEmpty ? att.kind.rawValue : ext
                    let path = "attachments/\(att.id.uuidString).\(suffix)"
                    entries.append(.init(path: path, data: fileData))
                    filePath = path
                }
                attachmentDTOs.append(
                    AttachmentDTO(
                        id: att.id,
                        sortOrder: att.sortOrder,
                        kindRaw: att.kindRaw,
                        originalFilename: att.originalFilename,
                        filePath: filePath,
                        rawText: att.rawText
                    )
                )
            }

            voucherDTOs.append(
                VoucherDTO(
                    id: v.id,
                    categoryRaw: v.categoryRaw,
                    title: v.title,
                    subtitle: v.subtitle,
                    providerName: v.providerName,
                    timeModeRaw: v.timeModeRaw,
                    startDateString: v.startDateString,
                    startTimeString: v.startTimeString,
                    endDateString: v.endDateString,
                    endTimeString: v.endTimeString,
                    timeZoneOverrideIdentifier: v.timeZoneOverrideIdentifier,
                    confirmationCode: v.confirmationCode,
                    accessPin: v.accessPin,
                    seatOrRoomInfo: v.seatOrRoomInfo,
                    locationName: v.locationName,
                    address: v.address,
                    latitude: v.latitude,
                    longitude: v.longitude,
                    sourceURL: v.sourceURL,
                    notes: v.notes,
                    barcodes: barcodeDTOs,
                    attachments: attachmentDTOs
                )
            )
        }

        let manifest = Manifest(trip: trip, vouchers: voucherDTOs)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try encoder.encode(manifest)
        entries.insert(.init(path: "manifest.json", data: manifestData), at: 0)

        return ZipArchive.createArchive(entries: entries)
    }

    // MARK: - Import (with UUID deduplication)

    @MainActor
    public static func importPack(from data: Data, into context: ModelContext) throws -> ImportSummary {
        let files = try ZipArchive.readEntries(from: data)
        guard let manifestData = files["manifest.json"] else {
            throw ZipArchive.ZipError.entryNotFound("manifest.json")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(Manifest.self, from: manifestData)

        let existingTrips = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        let existingVouchers = (try? context.fetch(FetchDescriptor<Voucher>())) ?? []

        var targetTrip: Trip?
        if let dto = manifest.trip {
            if let match = existingTrips.first(where: { $0.id == dto.id }) {
                match.name = dto.name
                match.destinationName = dto.destinationName
                match.timeZoneIdentifier = dto.timeZoneIdentifier
                match.startDateString = dto.startDateString
                match.endDateString = dto.endDateString
                match.accentHex = dto.accentHex
                match.updatedAt = Date()
                targetTrip = match
            } else {
                let newTrip = Trip(
                    id: dto.id,
                    name: dto.name,
                    destinationName: dto.destinationName,
                    timeZoneIdentifier: dto.timeZoneIdentifier,
                    startDateString: dto.startDateString,
                    endDateString: dto.endDateString,
                    accentHex: dto.accentHex
                )
                context.insert(newTrip)
                targetTrip = newTrip
            }
        }

        var importedCount = 0
        var updatedCount = 0

        for dto in manifest.vouchers {
            let voucher: Voucher
            if let existing = existingVouchers.first(where: { $0.id == dto.id }) {
                voucher = existing
                updatedCount += 1
                // Replace barcodes & attachments with latest exported versions
                for oldBarcode in existing.sortedBarcodes { context.delete(oldBarcode) }
                for oldAttachment in existing.sortedAttachments { context.delete(oldAttachment) }
            } else {
                voucher = Voucher(id: dto.id, title: dto.title)
                context.insert(voucher)
                importedCount += 1
            }

            voucher.trip = targetTrip
            voucher.categoryRaw = dto.categoryRaw
            voucher.title = dto.title
            voucher.subtitle = dto.subtitle
            voucher.providerName = dto.providerName
            voucher.timeModeRaw = dto.timeModeRaw
            voucher.startDateString = dto.startDateString
            voucher.startTimeString = dto.startTimeString
            voucher.endDateString = dto.endDateString
            voucher.endTimeString = dto.endTimeString
            voucher.timeZoneOverrideIdentifier = dto.timeZoneOverrideIdentifier
            voucher.confirmationCode = dto.confirmationCode
            voucher.accessPin = dto.accessPin
            voucher.seatOrRoomInfo = dto.seatOrRoomInfo
            voucher.locationName = dto.locationName
            voucher.address = dto.address
            voucher.latitude = dto.latitude
            voucher.longitude = dto.longitude
            voucher.sourceURL = dto.sourceURL
            voucher.notes = dto.notes
            voucher.updatedAt = Date()

            for bcDTO in dto.barcodes {
                let cropData = bcDTO.croppedImagePath.flatMap { files[$0] }
                let bc = VoucherBarcode(
                    id: bcDTO.id,
                    voucher: voucher,
                    sortOrder: bcDTO.sortOrder,
                    label: bcDTO.label,
                    payload: bcDTO.payload,
                    symbology: BarcodeSymbology(rawValue: bcDTO.symbologyRaw) ?? .qr,
                    croppedImageData: cropData
                )
                context.insert(bc)
            }

            for attDTO in dto.attachments {
                let fileData = attDTO.filePath.flatMap { files[$0] }
                let att = VoucherAttachment(
                    id: attDTO.id,
                    voucher: voucher,
                    sortOrder: attDTO.sortOrder,
                    kind: AttachmentKind(rawValue: attDTO.kindRaw) ?? .image,
                    originalFilename: attDTO.originalFilename,
                    fileData: fileData,
                    rawText: attDTO.rawText
                )
                context.insert(att)
            }
        }

        try context.save()
        return ImportSummary(tripName: targetTrip?.name, importedCount: importedCount, updatedCount: updatedCount)
    }
}
