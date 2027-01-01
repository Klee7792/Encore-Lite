// NSUserActivity.appEntityIdentifier (iOS 18.2) says which entity of the app is on the screen, for Siri and Apple Intelligence.
// iOS 16 never asks. An app that sets it called address 0 (Parcel, issue 356).
import AppIntents
import Foundation

extension NSUserActivity {
    @_silgen_name("$sSo14NSUserActivityC10AppIntentsE19appEntityIdentifierAC0fG0VSgvs")
    public func encoreSetEntityIdentifier(_ identifier: __owned EntityIdentifier?) {}
    @_silgen_name("$sSo14NSUserActivityC10AppIntentsE19appEntityIdentifierAC0fG0VSgvg")
    public func encoreEntityIdentifier() -> EntityIdentifier? { nil }
}
