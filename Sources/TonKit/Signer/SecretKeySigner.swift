import Foundation
import TonSwift

/// The signer behind the deprecated secret-key API: a 64-byte NaCl secret key, seed followed by public key.
struct SecretKeySigner: ISigner {
    private let secretKey: Data

    init(secretKey: Data) {
        self.secretKey = secretKey
    }

    var publicKey: Data {
        Data(secretKey.suffix(32))
    }

    func sign(message: Data) async throws -> Data {
        try WalletTransferSecretKeySigner(secretKey: secretKey).signMessage(message)
    }
}
