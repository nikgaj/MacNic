import AppKit
import Vision

enum ColorFormat: String, CaseIterable, Identifiable {
    case hex, rgb, hsl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hex: return "HEX (#3A7BFF)"
        case .rgb: return "RGB (rgb(58, 123, 255))"
        case .hsl: return "HSL (hsl(220, 100%, 61%))"
        }
    }

    func string(for color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let rgb = [c.redComponent, c.greenComponent, c.blueComponent].map { min(max($0, 0), 1) }
        let bytes = rgb.map { Int(($0 * 255).rounded()) }
        switch self {
        case .hex:
            return "#" + bytes.map { String(format: "%02X", $0) }.joined()
        case .rgb:
            return "rgb(\(bytes[0]), \(bytes[1]), \(bytes[2]))"
        case .hsl:
            let high = rgb.max()!, low = rgb.min()!, range = high - low
            let lightness = (high + low) / 2
            let saturation = range == 0 ? 0 : range / (1 - abs(2 * lightness - 1))
            var hue: CGFloat = 0
            if range > 0 {
                if high == rgb[0] {
                    hue = ((rgb[1] - rgb[2]) / range).truncatingRemainder(dividingBy: 6)
                } else if high == rgb[1] {
                    hue = (rgb[2] - rgb[0]) / range + 2
                } else {
                    hue = (rgb[0] - rgb[1]) / range + 4
                }
            }
            let degrees = (Int((hue * 60).rounded()) + 360) % 360
            return "hsl(\(degrees), \(Int((saturation * 100).rounded()))%, \(Int((lightness * 100).rounded()))%)"
        }
    }
}

enum TextRecognizer {
    /// Reads the text in an image, on this Mac. `completion` runs on the main thread.
    static func recognize(_ image: CGImage, completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(cgImage: image).perform([request])
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            DispatchQueue.main.async { completion(text) }
        }
    }
}
