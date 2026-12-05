import Foundation
import Vision

/// On-device OCR (Apple Vision), every language Vision supports, language detected automatically.
public enum TextRecognizer {
    public static func recognize(_ imageData: Data) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        if let all = try? request.supportedRecognitionLanguages() { request.recognitionLanguages = all }
        let handler = VNImageRequestHandler(data: imageData)
        guard (try? handler.perform([request])) != nil else { return "" }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
