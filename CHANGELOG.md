# Change Log

All notable changes to this project will be documented in this file.

## Current Version

### 1.3.0

- Add `ISigner`, a signer the caller injects so that the kit never receives a seed or secret key: `publicKey` is the 32-byte ed25519 key of the wallet, `sign(message:)` receives the 32-byte hash of the wallet's signing message and returns the 64-byte signature.
- Add `Kit.boc(transferData:contract:signer:network:)`. The kit verifies the signature against `signer.publicKey` and the hash it asked to sign before it returns the message, and throws the new `Kit.SignError` otherwise. An error of the signer, `CancellationError` included, is rethrown unchanged.
- Add `Kit.contract(publicKey:)` and `Kit.address(publicKey:)` for the V4R2 wallet of a public key.
- Deprecate `Kit.boc(transferData:contract:secretKey:network:)`. It returns the same message as before and now goes through the same verification, so a secret key whose last 32 bytes are not its public key is refused with `Kit.SignError`.
- `Kit.emulate(transferData:contract:network:)` is unchanged: it needs no signer.
