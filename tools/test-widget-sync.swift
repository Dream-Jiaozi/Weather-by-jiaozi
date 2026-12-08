import CryptoKit
import Foundation

@main
struct TestWidgetPairing {
    static func main() throws {
        let widget = WidgetCredentialLink.PrivateKey()
        let otherWidget = WidgetCredentialLink.PrivateKey()
        let sample = "test-fixture-not-a-real-credential"
        let token = try WidgetCredentialLink.seal(sample, to: widget.publicKey)
        precondition(token.hasPrefix("QYW1.") && !token.contains(sample))
        let clear = try WidgetCredentialLink.open(token, for: widget)
        precondition(clear == sample)
        precondition((try? WidgetCredentialLink.open(token, for: otherWidget)) == nil)
        precondition((try? WidgetCredentialLink.open(sample, for: widget)) == nil)
        var encrypted = WidgetCredentialLink.decode(String(token.dropFirst(5)))!
        encrypted[encrypted.count - 3] ^= 1
        precondition((try? WidgetCredentialLink.open("QYW1." + WidgetCredentialLink.encode(encrypted), for: widget)) == nil)
        let urlValue = WidgetCredentialLink.encode(widget.publicKey.rawRepresentation)
        precondition(WidgetCredentialLink.recipient(from: urlValue)?.rawRepresentation == widget.publicKey.rawRepresentation)
        precondition(WidgetCredentialLink.fingerprint(widget.publicKey).count == 6)
        let edge = String(repeating: "x", count: 256)
        let longest = try WidgetCredentialLink.seal(edge, to: widget.publicKey)
        let decoded = try WidgetCredentialLink.open(longest, for: widget)
        precondition(decoded == edge)
        print("PASS: device-bound widget grants; wrong recipient and tampered ciphertext rejected.")
    }
}
