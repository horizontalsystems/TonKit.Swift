import CryptoKit
import Foundation

enum SignatureVerifier {
    static let publicKeyLength = 32
    static let signatureLength = 64

    static func validate(publicKey: Data) throws {
        guard publicKey.count == publicKeyLength, (try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey)) != nil else {
            throw Kit.SignError.invalidPublicKey
        }
    }

    static func verify(signature: Data, message: Data, publicKey: Data) throws {
        guard publicKey.count == publicKeyLength, let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else {
            throw Kit.SignError.invalidPublicKey
        }

        guard signature.count == signatureLength else {
            throw Kit.SignError.invalidSignatureLength
        }

        guard key.isValidSignature(signature, for: message) else {
            throw Kit.SignError.invalidSignature
        }
    }
}
