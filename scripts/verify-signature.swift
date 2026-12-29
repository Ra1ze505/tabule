import CryptoKit
import Foundation

// Verify against the public key embedded in the app, even if a different
// signing account was inadvertently selected on the release machine.
guard CommandLine.arguments.count == 4,
      let publicKey = Data(base64Encoded: CommandLine.arguments[1]),
      let signature = Data(base64Encoded: CommandLine.arguments[2]) else {
    fatalError("Expected public key, Ed25519 signature and archive path")
}
let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
guard key.isValidSignature(signature, for: data) else {
    FileHandle.standardError.write(Data("Invalid signature for the configured Tabule public key\n".utf8))
    exit(1)
}
