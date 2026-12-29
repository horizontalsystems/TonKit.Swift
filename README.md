# TonKit.Swift

`TonKit.Swift` is a native(Swift) toolkit for TON network. it's based on TonKeeper libraries. It's implemented and used by [Unstoppable Wallet](https://github.com/horizontalsystems/unstoppable-wallet-ios), a multi-currency crypto wallet.

## Core Features

- [x] Local storage of account data (TON, JETTONS balances and transactions)
- [x] Synchronization over **HTTP/WebSocket**
- [x] **Watch accounts**. Restore with any address


## Usage

### Initialization

First you need to initialize an `TonKit.Kit` instance

```swift
import TonKit

//from TonSwift library
let address = try FriedlyAddress(string: "0x...")


let TonKit = try Kit.instance(
    type: .watch(address), 
    network: .mainnet, 
    walletId: "unique_wallet_id", 
    minLogLevel: .error
)
```

### Starting and Stopping

`TonKit.Kit` instance requires to be started with `start` command. This start the process of synchronization with the blockchain state.

```swift
TonKit.start()
TonKit.stop()
```

### Sending with an external signer

The kit never needs a seed or a secret key. Implement `ISigner` over whatever holds the key (keychain, hardware key) and pass it when a transfer is signed:

```swift
struct MySigner: ISigner {
    let publicKey: Data // 32-byte ed25519 public key of the wallet

    func sign(message: Data) async throws -> Data {
        // message: the 32-byte representation hash of the wallet's signing-message cell
        // return the 64-byte ed25519 signature (R || S) over exactly these bytes
    }
}

let signer = MySigner(publicKey: publicKey)
let contract = try Kit.contract(publicKey: signer.publicKey) // V4R2; Kit.address(publicKey:) gives its address

let transferData = try tonKit.transferData(recipient: recipient, amount: .amount(value: value), comment: nil)

let fee = try await Kit.emulate(transferData: transferData, contract: contract, network: .mainNet) // no signer involved
let boc = try await Kit.boc(transferData: transferData, contract: contract, signer: signer, network: .mainNet)
try await Kit.send(boc: boc, contract: contract, network: .mainNet)
```

Jetton transfers and TON Connect payloads (`Kit.transferData(sender:validUntil:payloads:)`) are signed the same way: they only differ in the `TransferData`.

The kit builds and hashes the message itself. It verifies the returned signature against `signer.publicKey` and the hash it asked to sign, and throws `Kit.SignError` (`invalidPublicKey`, `invalidSignatureLength`, `invalidSignature`) instead of returning a message. An error thrown by the signer, `CancellationError` included, is rethrown unchanged. The message is valid for 5 minutes from the moment it is built (or until `validUntil`, if earlier), which includes the time the signer takes.

`Kit.boc(transferData:contract:secretKey:network:)` is deprecated and returns the same message as before.

## Installation

### Swift Package Manager

[Swift Package Manager](https://www.swift.org/package-manager) is a dependency manager for Swift projects. You can install it with the following command:

```swift
dependencies: [
    .package(url: "https://github.com/horizontalsystems/TonKit.Swift.git", .upToNextMajor(from: "1.0.0"))
]
```

## Prerequisites

* Xcode 10.0+
* Swift 5.5+
* iOS 15+


## Example Project

All features of the library are used in example project located in `iOS Example` folder. It can be referred as a starting point for usage of the library.

## License

The `TonKit.Swift` toolkit is open source and available under the terms of the [MIT License](https://github.com/horizontalsystems/TonKit.Swift/blob/master/LICENSE).

