import BigInt
import CryptoKit
import Foundation
import struct TonAPI.EmulateMessageToWalletRequestParamsInner
@testable import TonKit
import TonSwift
import XCTest

final class SignerTests: XCTestCase {
    private static let seed = Data(repeating: 7, count: 32)
    private static let publicKey = try! Curve25519.Signing.PrivateKey(rawRepresentation: seed).publicKey.rawRepresentation
    private static let secretKey = seed + publicKey

    private static let seqno: UInt64 = 7
    private static let networkTime = 1_000_000

    private let contract = WalletV4R2(publicKey: SignerTests.publicKey)

    private func sender(api: SignerMockApi = SignerMockApi()) -> TransactionSender {
        TransactionSender(api: api, contract: contract, cache: TransferContextCache())
    }

    private func tonTransfer() throws -> TransferData {
        let address = try contract.address()

        return try TransferData(
            sender: address,
            sendMode: .walletDefault(),
            validUntil: nil,
            internalMessages: [.internal(to: address, value: 1_000_000, bounce: false, textPayload: "memo")]
        )
    }

    private func jettonTransfer() throws -> TransferData {
        let address = try contract.address()
        let jettonWallet = try WalletV4R2(publicKey: Data(repeating: 9, count: 32)).address()

        let message = try JettonTransferMessage.internalMessage(
            jettonAddress: jettonWallet,
            amount: BigInt(12345),
            bounce: true,
            to: jettonWallet,
            from: address,
            comment: "memo"
        )

        return TransferData(sender: address, sendMode: .walletDefault(), validUntil: nil, internalMessages: [message])
    }

    /// The message as the kit built it before signers existed.
    private func referenceBoc(transferData: TransferData) throws -> String {
        try ExternalMessageTransferBuilder.externalMessageTransfer(
            contract: contract,
            sender: transferData.sender,
            sendMode: transferData.sendMode,
            seqno: Self.seqno,
            internalMessages: transferData.internalMessages,
            timeout: UInt64(Self.networkTime + 5 * 60),
            signer: WalletTransferSecretKeySigner(secretKey: Self.secretKey),
            accountStatus: .active
        )
    }

    private func signingHash(transferData: TransferData) throws -> Data {
        let transfer = try ExternalMessageTransferBuilder.transfer(
            contract: contract,
            sendMode: transferData.sendMode,
            seqno: Self.seqno,
            internalMessages: transferData.internalMessages,
            timeout: UInt64(Self.networkTime + 5 * 60)
        )

        return try ExternalMessageTransferBuilder.signingHash(transfer: transfer)
    }

    private func assertSignError(_ expected: Kit.SignError, signer: MockSigner, api: SignerMockApi = SignerMockApi(), file: StaticString = #filePath, line: UInt = #line) async throws {
        do {
            _ = try await sender(api: api).boc(transferData: tonTransfer(), signer: signer)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch let error as Kit.SignError {
            XCTAssertEqual(error, expected, file: file, line: line)
        }
    }

    func testSignerAndSecretKeyPathsBuildTheSameTonTransfer() async throws {
        let transferData = try tonTransfer()
        let signer = MockSigner(publicKey: Self.publicKey, secretKey: Self.secretKey)

        let viaSigner = try await sender().boc(transferData: transferData, signer: signer)
        let viaSecretKey = try await sender().boc(transferData: transferData, secretKey: Self.secretKey)

        XCTAssertEqual(viaSigner, try referenceBoc(transferData: transferData))
        XCTAssertEqual(viaSecretKey, viaSigner)
    }

    func testSignerAndSecretKeyPathsBuildTheSameJettonTransfer() async throws {
        let transferData = try jettonTransfer()
        let signer = MockSigner(publicKey: Self.publicKey, secretKey: Self.secretKey)

        let viaSigner = try await sender().boc(transferData: transferData, signer: signer)
        let viaSecretKey = try await sender().boc(transferData: transferData, secretKey: Self.secretKey)

        XCTAssertEqual(viaSigner, try referenceBoc(transferData: transferData))
        XCTAssertEqual(viaSecretKey, viaSigner)
    }

    func testSignerReceivesTheSigningMessageHashOnce() async throws {
        let transferData = try tonTransfer()
        let signer = MockSigner(publicKey: Self.publicKey, secretKey: Self.secretKey)

        _ = try await sender().boc(transferData: transferData, signer: signer)

        XCTAssertEqual(signer.messages, [try signingHash(transferData: transferData)])
        XCTAssertEqual(signer.messages.first?.count, 32)
    }

    func testSignatureOfAnotherKeyIsRefused() async throws {
        let otherSeed = Data(repeating: 8, count: 32)
        let otherSecretKey = try otherSeed + Curve25519.Signing.PrivateKey(rawRepresentation: otherSeed).publicKey.rawRepresentation

        try await assertSignError(.invalidSignature, signer: MockSigner(publicKey: Self.publicKey, secretKey: otherSecretKey))
    }

    func testSignatureOverOtherBytesIsRefused() async throws {
        let signer = MockSigner(publicKey: Self.publicKey, secretKey: Self.secretKey, transform: { message in
            var message = message
            message[0] ^= 1
            return message
        })

        try await assertSignError(.invalidSignature, signer: signer)
    }

    func testSignatureOfWrongLengthIsRefused() async throws {
        try await assertSignError(.invalidSignatureLength, signer: MockSigner(publicKey: Self.publicKey, result: .success(Data(repeating: 0, count: 63))))
        try await assertSignError(.invalidSignatureLength, signer: MockSigner(publicKey: Self.publicKey, result: .success(Data(repeating: 0, count: 65))))
    }

    func testDummySignatureIsRefused() async throws {
        try await assertSignError(.invalidSignature, signer: MockSigner(publicKey: Self.publicKey, result: .success(Data(repeating: 0, count: 64))))
    }

    func testPublicKeyOfWrongLengthIsRefusedBeforeAnyRequest() async throws {
        let api = SignerMockApi()
        let signer = MockSigner(publicKey: Self.publicKey + Data([0]), secretKey: Self.secretKey)

        try await assertSignError(.invalidPublicKey, signer: signer, api: api)

        XCTAssertEqual(api.calls, [])
        XCTAssertEqual(signer.messages, [])
    }

    func testSignerErrorIsRethrownUnchanged() async throws {
        let signer = MockSigner(publicKey: Self.publicKey, result: .failure(MockSigner.Failure()))

        do {
            _ = try await sender().boc(transferData: tonTransfer(), signer: signer)
            XCTFail("Expected the signer's error")
        } catch {
            XCTAssertTrue(error is MockSigner.Failure)
        }
    }

    func testCancellationIsRethrownUnchanged() async throws {
        let signer = MockSigner(publicKey: Self.publicKey, result: .failure(CancellationError()))

        do {
            _ = try await sender().boc(transferData: tonTransfer(), signer: signer)
            XCTFail("Expected CancellationError")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testCancellationWhileSigningReturnsNoMessage() async throws {
        let signer = MockSigner(publicKey: Self.publicKey, secretKey: Self.secretKey, result: { signature in
            withUnsafeCurrentTask { $0?.cancel() }
            return signature
        })

        let sender = sender()
        let transferData = try tonTransfer()
        let task = Task { try await sender.boc(transferData: transferData, signer: signer) }

        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        XCTAssertEqual(signer.messages.count, 1)
    }

    func testEmulationNeedsNoSigner() async throws {
        let api = SignerMockApi()

        do {
            _ = try await sender(api: api).emulate(transferData: tonTransfer())
            XCTFail("The mock does not emulate")
        } catch {
            XCTAssertTrue(error is SignerMockApi.Unused)
        }

        let transferData = try tonTransfer()
        let expected = try ExternalMessageTransferBuilder.externalMessageTransfer(
            contract: contract,
            sender: transferData.sender,
            sendMode: transferData.sendMode,
            seqno: Self.seqno,
            internalMessages: transferData.internalMessages,
            timeout: UInt64(Self.networkTime + 5 * 60),
            signer: WalletTransferEmptyKeySigner(),
            accountStatus: .active
        )

        XCTAssertEqual(api.emulatedBocs, [expected])
    }

    func testSlicesOfLargerBuffersAreAccepted() async throws {
        let transferData = try tonTransfer()
        let signer = MockSigner(publicKey: (Data([0]) + Self.publicKey).dropFirst(), secretKey: Self.secretKey, result: { (Data([0]) + $0).dropFirst() })

        let boc = try await sender().boc(transferData: transferData, signer: signer)

        XCTAssertEqual(boc, try referenceBoc(transferData: transferData))
        XCTAssertEqual(try Kit.address(publicKey: (Data([0]) + Self.publicKey).dropFirst()), try contract.address())
    }

    func testAddressOfPublicKey() throws {
        XCTAssertEqual(try Kit.address(publicKey: Self.publicKey), try contract.address())
        XCTAssertEqual(try Kit.contract(publicKey: Self.publicKey).address(), try contract.address())

        XCTAssertThrowsError(try Kit.address(publicKey: Data(repeating: 1, count: 31))) { error in
            XCTAssertEqual(error as? Kit.SignError, .invalidPublicKey)
        }
    }
}

private final class MockSigner: ISigner, @unchecked Sendable {
    struct Failure: Error {}

    let publicKey: Data
    private let sign: (Data) throws -> Data
    private let lock = NSLock()
    private var _messages = [Data]()

    var messages: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return _messages
    }

    /// Signs like the secret-key path does, optionally over something else than it was asked to.
    init(publicKey: Data, secretKey: Data, transform: @escaping (Data) -> Data = { $0 }, result: @escaping (Data) -> Data = { $0 }) {
        self.publicKey = publicKey
        sign = { try result(WalletTransferSecretKeySigner(secretKey: secretKey).signMessage(transform($0))) }
    }

    init(publicKey: Data, result: Result<Data, Error>) {
        self.publicKey = publicKey
        sign = { _ in try result.get() }
    }

    private func record(_ message: Data) {
        lock.lock()
        defer { lock.unlock() }
        _messages.append(message)
    }

    func sign(message: Data) async throws -> Data {
        record(message)
        return try sign(message)
    }
}

private final class SignerMockApi: IApi {
    struct Unused: Error {}

    private(set) var calls = [String]()
    private(set) var emulatedBocs = [String]()

    func getAccount(address: Address) async throws -> Account {
        calls.append("account")
        return Account(address: address, balance: 0, status: .active)
    }

    func getAccountSeqno(address _: Address) async throws -> Int {
        calls.append("seqno")
        return 7
    }

    func getRawTime() async throws -> Int {
        calls.append("time")
        return 1_000_000
    }

    func emulate(boc: String, params _: [EmulateMessageToWalletRequestParamsInner]?) async throws -> EmulateResult {
        emulatedBocs.append(boc)
        throw Unused()
    }

    func getAccountJettonBalances(address _: Address) async throws -> [JettonBalance] { throw Unused() }
    func getEvents(address _: Address, beforeLt _: Int64?, startTimestamp _: Int64?, limit _: Int) async throws -> [Event] { throw Unused() }
    func getJettonInfo(address _: Address) async throws -> Jetton { throw Unused() }
    func send(boc _: String) async throws { throw Unused() }
}
