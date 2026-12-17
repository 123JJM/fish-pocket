import Foundation

/// How a call fails, as the page sees it: `FishPocketError` with a stable `code`.
struct MiniAppSDKError: Error {
    let code: String
    let message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }

    /// A call an imported app may not make (`MiniApp.imported`).
    static func restricted(_ method: String) -> MiniAppSDKError {
        MiniAppSDKError("restricted", "This Mini App was imported from a file and runs restricted: fishpocket.\(method) works once the user has their own Agent make it theirs.")
    }

    /// More than a widget may read in one go (`MiniAppWidgetLimits.loadBytes`).
    static let tooLarge = MiniAppSDKError("too-large", "A widget can read at most 1 MB each time it is drawn, storage and network together. Save a short summary for it under a key of its own.")
}
