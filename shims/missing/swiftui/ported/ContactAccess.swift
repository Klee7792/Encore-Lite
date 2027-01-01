// iOS 16 has no limited contact access, so there is nothing to
// add: the picker reports that the user granted no further contacts.
//
// Module ContactsUI (module-abi-name).
import SwiftUI

extension View {
    @available(iOS 18.0, *)
    public func contactAccessPicker(isPresented: Binding<Bool>,
                                    completionHandler: @escaping ([String]) -> ()) -> some View {
        onChange(of: isPresented.wrappedValue) { shown in
            guard shown else { return }
            DispatchQueue.main.async {
                isPresented.wrappedValue = false
                completionHandler([])
            }
        }
    }
}

/// Offers people the app may not see yet, while it only has limited access. Before iOS 18 an app sees all contacts or none, and with
/// all of them Apple's button is empty as well (Google Voice, issue 358).
@available(iOS 18.0, *)
@MainActor @preconcurrency public struct ContactAccessButton: View, Sendable {
    public enum Caption: String, Sendable {
        case email
        case phone
        case defaultText
    }
    public struct Style: Sendable {
        public static let automatic = Style()
        public init(imageTrailingEdgePadding: CGFloat? = nil, imageWidth: CGFloat? = nil, imageColor: Color? = nil) {}
    }
    public init(queryString query: String, ignoredEmails: Set<String>? = nil, ignoredPhoneNumbers: Set<String>? = nil,
                approvalCallback: (([String]) -> Void)? = nil) {}
    public var body: some View { EmptyView() }
}

extension View {
    @available(iOS 18.0, *)
    @MainActor @preconcurrency public func contactAccessButtonStyle(_ style: ContactAccessButton.Style) -> some View { self }
    @available(iOS 18.0, *)
    @MainActor @preconcurrency public func contactAccessButtonCaption(_ caption: ContactAccessButton.Caption) -> some View { self }
}
