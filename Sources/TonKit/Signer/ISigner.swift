import Foundation

/// Signs for one TON wallet without handing its key to the kit.
///
/// - `publicKey`: the 32-byte ed25519 public key of the wallet contract.
/// - `sign(message:)`: receives the 32-byte representation hash of the wallet's signing-message cell (the
///   bytes a TON wallet contract checks the signature against) and returns the 64-byte ed25519 signature
///   `R || S` over exactly these bytes, with no further hashing or prefix.
///
/// The kit builds and hashes the message itself and verifies the returned signature against `publicKey`
/// before it returns a message that could be broadcast. An error thrown by the signer, `CancellationError`
/// included, is rethrown unchanged.
public protocol ISigner: Sendable {
    var publicKey: Data { get }
    func sign(message: Data) async throws -> Data
}
