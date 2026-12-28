import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Raw extracted artifacts from PDF, Image, `.pkpass`, URL, or Plain Text before AI structuring.
public struct ExtractedInputBundle: Sendable {
    public var sourceKind: AttachmentKind
    public var originalFilename: String
    public var sourceURLString: String
    public var extractedText: String
    public var barcodes: [DraftBarcode]
    public var attachments: [DraftAttachment]
    /// Up to 3 downscaled JPEG pages/images for multimodal AI parsing.
    public var aiPreviewJPEGs: [Data]
    /// Pre-parsed deterministic result when input is a `.pkpass`.
    public var pkpassParsed: PKPassImporter.ParsedPKPass?

    public init(
        sourceKind: AttachmentKind,
        originalFilename: String = "",
        sourceURLString: String = "",
        extractedText: String = "",
        barcodes: [DraftBarcode] = [],
        attachments: [DraftAttachment] = [],
        aiPreviewJPEGs: [Data] = [],
        pkpassParsed: PKPassImporter.ParsedPKPass? = nil
    ) {
        self.sourceKind = sourceKind
        self.originalFilename = originalFilename
        self.sourceURLString = sourceURLString
        self.extractedText = extractedText
        self.barcodes = barcodes
        self.attachments = attachments
        self.aiPreviewJPEGs = aiPreviewJPEGs
        self.pkpassParsed = pkpassParsed
    }
}

public enum DocumentExtractor {
    public static func extract(fromFileURL url: URL) async throws -> ExtractedInputBundle {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let filename = url.lastPathComponent
        let ext = url.pathExtension.lowercased()

        if ext == "pkpass" {
            return try extractPKPass(data: data, filename: filename)
        } else if ext == "pdf" {
            return await extractPDF(data: data, filename: filename)
        } else if ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff"].contains(ext) {
            return await extractImages([(data, filename)])
        } else if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return extractPlainText(text, filename: filename)
        } else {
            return await extractImages([(data, filename)])
        }
    }

    public static func extractPKPass(data: Data, filename: String = "pass.pkpass") throws -> ExtractedInputBundle {
        let parsed = try PKPassImporter.parse(pkpassData: data)
        let attachment = DraftAttachment(
            kind: .pkpass,
            originalFilename: filename,
            fileData: data,
            rawText: parsed.rawSummaryText
        )
        return ExtractedInputBundle(
            sourceKind: .pkpass,
            originalFilename: filename,
            extractedText: parsed.rawSummaryText,
            barcodes: parsed.barcodes,
            attachments: [attachment],
            aiPreviewJPEGs: [],
            pkpassParsed: parsed
        )
    }

    public static func extractPDF(data: Data, filename: String = "ticket.pdf") async -> ExtractedInputBundle {
        var allTextParts: [String] = []
        var detectedBarcodes: [DraftBarcode] = []
        var seenPayloads = Set<String>()
        var previewJPEGs: [Data] = []

        if let pdf = PDFDocument(data: data) {
            let pageCount = min(pdf.pageCount, 6)
            for pageIndex in 0..<pageCount {
                autoreleasepool {
                    guard let page = pdf.page(at: pageIndex) else { return }
                    if let pageText = page.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pageText.isEmpty {
                        allTextParts.append("--- Page \(pageIndex + 1) ---\n\(pageText)")
                    }

                    // Render page at 2x scale for crisp barcode detection & multimodal AI
                    if let rendered = renderPDFPage(page, maxDimension: 1800) {
                        let pageNumber = pageIndex + 1
                        let pagePrefix = pageCount > 1 ? String(localized: "Page \(pageNumber)", bundle: .module) : nil
                        let pageBarcodes = detectBarcodes(in: rendered, pageLabelPrefix: pagePrefix)
                        for bc in pageBarcodes {
                            let key = "\(bc.symbology.rawValue):\(bc.payload)"
                            if seenPayloads.insert(key).inserted {
                                detectedBarcodes.append(bc)
                            }
                        }

                        // If PDF page had no embedded text (scanned PDF), run Vision OCR
                        let pageHasText = !(page.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                        if !pageHasText {
                            let ocrText = recognizeText(in: rendered)
                            if !ocrText.isEmpty {
                                allTextParts.append("--- Page \(pageIndex + 1) (OCR) ---\n\(ocrText)")
                            }
                        }

                        if previewJPEGs.count < 2, let jpeg = encodeCompressedJPEG(rendered, maxDimension: 1400, quality: 0.78) {
                            previewJPEGs.append(jpeg)
                        }
                    }
                }
            }
        }

        // Re-label multiple barcodes cleanly if unlabeled
        let normalizedBarcodes = relabelBarcodes(detectedBarcodes)
        let mergedText = allTextParts.joined(separator: "\n\n")
        let attachment = DraftAttachment(
            kind: .pdf,
            originalFilename: filename,
            fileData: data,
            rawText: mergedText
        )

        return ExtractedInputBundle(
            sourceKind: .pdf,
            originalFilename: filename,
            extractedText: mergedText,
            barcodes: normalizedBarcodes,
            attachments: [attachment],
            aiPreviewJPEGs: previewJPEGs
        )
    }

    public static func extractImages(_ items: [(data: Data, filename: String)]) async -> ExtractedInputBundle {
        var allTextParts: [String] = []
        var detectedBarcodes: [DraftBarcode] = []
        var seenPayloads = Set<String>()
        var attachments: [DraftAttachment] = []
        var previewJPEGs: [Data] = []

        for (index, item) in items.enumerated() {
            autoreleasepool {
                var pageOCR = ""
                if let cgImage = decodeCGImage(from: item.data) {
                    let imageNumber = index + 1
                    let imagePrefix = items.count > 1 ? String(localized: "Image \(imageNumber)", bundle: .module) : nil
                    let pageBarcodes = detectBarcodes(in: cgImage, pageLabelPrefix: imagePrefix)
                    for bc in pageBarcodes {
                        let key = "\(bc.symbology.rawValue):\(bc.payload)"
                        if seenPayloads.insert(key).inserted {
                            detectedBarcodes.append(bc)
                        }
                    }
                    pageOCR = recognizeText(in: cgImage)
                    if !pageOCR.isEmpty {
                        allTextParts.append(pageOCR)
                    }
                    if previewJPEGs.count < 3, let jpeg = encodeCompressedJPEG(cgImage, maxDimension: 1400, quality: 0.8) {
                        previewJPEGs.append(jpeg)
                    }
                }

                attachments.append(
                    DraftAttachment(
                        kind: .image,
                        originalFilename: item.filename.isEmpty ? "image_\(index + 1).jpg" : item.filename,
                        fileData: item.data,
                        rawText: pageOCR
                    )
                )
            }
        }

        return ExtractedInputBundle(
            sourceKind: .image,
            originalFilename: items.first?.filename ?? "screenshot.jpg",
            extractedText: allTextParts.joined(separator: "\n\n"),
            barcodes: relabelBarcodes(detectedBarcodes),
            attachments: attachments,
            aiPreviewJPEGs: previewJPEGs
        )
    }

    public static func extractPlainText(_ text: String, sourceURL: String = "", filename: String = "note.txt") -> ExtractedInputBundle {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachment = DraftAttachment(
            kind: .rawText,
            originalFilename: filename,
            fileData: nil,
            rawText: trimmed
        )
        return ExtractedInputBundle(
            sourceKind: .rawText,
            originalFilename: filename,
            sourceURLString: sourceURL,
            extractedText: trimmed,
            barcodes: [],
            attachments: [attachment],
            aiPreviewJPEGs: []
        )
    }

    // MARK: - Vision Helpers

    public static func detectBarcodes(in image: CGImage, pageLabelPrefix: String? = nil) -> [DraftBarcode] {
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        guard let observations = request.results, !observations.isEmpty else { return [] }

        // Order top-to-bottom, left-to-right (Vision y=0 is bottom, so higher y comes first)
        let sorted = observations.sorted { lhs, rhs in
            if abs(lhs.boundingBox.midY - rhs.boundingBox.midY) > 0.08 {
                return lhs.boundingBox.midY > rhs.boundingBox.midY
            }
            return lhs.boundingBox.midX < rhs.boundingBox.midX
        }

        var results: [DraftBarcode] = []
        for (idx, obs) in sorted.enumerated() {
            guard let payload = obs.payloadStringValue, !payload.isEmpty else { continue }
            let sym = mapVNSymbology(obs.symbology)
            let cropData = cropNormalizedBox(obs.boundingBox, from: image)
            let codeNumber = idx + 1
            let label: String
            if let prefix = pageLabelPrefix {
                label = sorted.count > 1
                    ? String(localized: "\(prefix) · Code \(codeNumber)", bundle: .module)
                    : prefix
            } else {
                label = sorted.count > 1
                    ? String(localized: "Code \(codeNumber)", bundle: .module)
                    : String(localized: "Primary QR Code", bundle: .module)
            }
            results.append(
                DraftBarcode(
                    label: label,
                    payload: payload,
                    symbology: sym,
                    croppedImageData: cropData
                )
            )
        }
        return results
    }

    public static func recognizeText(in image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return ""
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    public static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2200
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func encodeCompressedJPEG(_ image: CGImage, maxDimension: CGFloat = 1400, quality: CGFloat = 0.8) -> Data? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let scale = min(1.0, maxDimension / max(width, height))
        let targetW = max(1, Int(width * scale))
        let targetH = max(1, Int(height * scale))

        let resized: CGImage
        if scale < 0.99,
           let ctx = CGContext(
               data: nil,
               width: targetW,
               height: targetH,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: CGColorSpaceCreateDeviceRGB(),
               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
           ) {
            ctx.interpolationQuality = .high
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: targetW, height: targetH))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            resized = ctx.makeImage() ?? image
        } else {
            resized = image
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, resized, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    private static func renderPDFPage(_ page: PDFPage, maxDimension: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0 && bounds.height > 0 else { return nil }
        let scale = min(2.5, maxDimension / max(bounds.width, bounds.height))
        let width = Int(bounds.width * scale)
        let height = Int(bounds.height * scale)

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    private static func cropNormalizedBox(_ box: CGRect, from image: CGImage) -> Data? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let pad: CGFloat = 0.025
        let x = max(0, (box.origin.x - pad) * w)
        let y = max(0, (1.0 - box.origin.y - box.height - pad) * h)
        let cw = min(w - x, (box.width + pad * 2) * w)
        let ch = min(h - y, (box.height + pad * 2) * h)
        guard let cropped = image.cropping(to: CGRect(x: x, y: y, width: cw, height: ch)) else { return nil }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cropped, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func mapVNSymbology(_ sym: VNBarcodeSymbology) -> BarcodeSymbology {
        switch sym {
        case .qr: .qr
        case .aztec: .aztec
        case .pdf417: .pdf417
        case .code128: .code128
        case .ean13: .ean13
        case .dataMatrix: .dataMatrix
        default: .imageCrop
        }
    }

    private static func relabelBarcodes(_ barcodes: [DraftBarcode]) -> [DraftBarcode] {
        guard barcodes.count > 1 else { return barcodes }
        let defaultPrimaryLabel = String(localized: "Primary QR Code", bundle: .module)
        return barcodes.enumerated().map { idx, bc in
            var copy = bc
            if copy.label == defaultPrimaryLabel || copy.label == "主二维码" || copy.label.isEmpty {
                let codeNumber = idx + 1
                copy.label = String(localized: "Code \(codeNumber)", bundle: .module)
            }
            return copy
        }
    }
}
