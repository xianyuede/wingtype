// Check the exact ZIP against the public key embedded in the candidate.
import Foundation
import CryptoKit

let args = CommandLine.arguments
guard args.count == 4, let key = Data(base64Encoded: args[2]),
      let signature = Data(base64Encoded: args[3]),
      let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
      let archive = try? Data(contentsOf: URL(fileURLWithPath: args[1]), options: .mappedIfSafe),
      publicKey.isValidSignature(signature, for: archive) else {
    fputs("BLOCK: update signature does not match the embedded key or the final archive.\n", stderr)
    exit(3)
}
