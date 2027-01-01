import WidgetKit
#if !ENCORE_IOS15
import AppIntents
#endif

#if !ENCORE_IOS15
extension WidgetInfo {
    // Widgets with an App Intents configuration always run with their default intent here (IntentConfiguration.swift).
    @available(macOS 14.0, *)
    @_silgen_name("$s9WidgetKit0A4InfoV25widgetConfigurationIntent2ofxSgxm_t10AppIntents0aeF0RzlF")
    public func encoreConfigurationIntent<Intent: WidgetConfigurationIntent>(of type: Intent.Type) -> Intent? { nil }
}
#endif

extension WidgetCenter {
    @_silgen_name("$s9WidgetKit0A6CenterC21currentConfigurationsSayAA0A4InfoVGyYaKFTj")
    public func encoreConfigurations() async throws -> [WidgetInfo] {
        try await withCheckedThrowingContinuation { continuation in
            getCurrentConfigurations { result in
                switch result {
                case .success(let info): continuation.resume(returning: info)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }
}

extension WidgetCenter {
    // Relevance is for the Smart Stack of iOS 18: there is nothing to make anew here (Parcel, issue 356).
    @_silgen_name("$s9WidgetKit0A6CenterC19invalidateRelevance6ofKindySS_tF")
    public func encoreInvalidateRelevance(ofKind kind: String) {}
}
