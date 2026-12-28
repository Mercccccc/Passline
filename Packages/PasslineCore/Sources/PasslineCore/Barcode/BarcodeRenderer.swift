import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

/// Generates crisp, high-contrast scannable barcode CGImages for fullscreen display.
public enum BarcodeRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func renderCGImage(
        payload: String,
        symbology: BarcodeSymbology,
        fallbackImageData: Data? = nil,
        targetWidth: CGFloat = 900
    ) -> CGImage? {
        if symbology != .imageCrop,
           !payload.isEmpty,
           let generated = generateVectorBarcode(payload: payload, symbology: symbology, targetWidth: targetWidth) {
            return generated
        }
        if let fallbackImageData,
           let source = CGImageSourceCreateWithData(fallbackImageData as CFData, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return image
        }
        return nil
    }

    private static func generateVectorBarcode(
        payload: String,
        symbology: BarcodeSymbology,
        targetWidth: CGFloat
    ) -> CGImage? {
        guard let messageData = payload.data(using: .utf8) ?? payload.data(using: .isoLatin1) else {
            return nil
        }

        let rawOutput: CIImage?
        switch symbology {
        case .qr:
            let filter = CIFilter.qrCodeGenerator()
            filter.message = messageData
            filter.correctionLevel = "M"
            rawOutput = filter.outputImage
        case .aztec:
            let filter = CIFilter.aztecCodeGenerator()
            filter.message = messageData
            filter.correctionLevel = 23
            rawOutput = filter.outputImage
        case .pdf417:
            let filter = CIFilter.pdf417BarcodeGenerator()
            filter.message = messageData
            rawOutput = filter.outputImage
        case .code128:
            let filter = CIFilter.code128BarcodeGenerator()
            filter.message = messageData
            filter.quietSpace = 10
            rawOutput = filter.outputImage
        case .ean13, .dataMatrix, .imageCrop:
            rawOutput = nil
        }

        guard let ciImage = rawOutput, ciImage.extent.width > 0 else { return nil }

        // Use integer pixel scaling so module edges stay razor-sharp for optical scanners.
        let scale = max(1, floor(targetWidth / ciImage.extent.width))
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ciContext.createCGImage(scaled, from: scaled.extent)
    }
}
