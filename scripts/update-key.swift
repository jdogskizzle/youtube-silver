// Prints the public half of the update key given on standard input.
// The app carries it, to accept only updates signed with the private half.
import CryptoKit
import Foundation

let text = (readLine() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
guard let seed = Data(base64Encoded: text),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed) else {
    FileHandle.standardError.write(Data("The update key is not 32 bytes in base64.\n".utf8))
    exit(1)
}
print(key.publicKey.rawRepresentation.base64EncodedString())
