import BigInt
import CryptoKit
import Foundation
import struct TonAPI.EmulateMessageToWalletRequestParamsInner
import TonSwift
@testable import TonKit
import XCTest

/// A fee estimate followed by a signing must not ask tonapi.io twice for what does not change between them.
final class TransactionSenderTests: XCTestCase {
    private var date = Date(timeIntervalSince1970: 1_000_000)

    private let secretKey: Data = {
        let seed = Data(repeating: 2, count: 32)
        return seed + (try! Curve25519.Signing.PrivateKey(rawRepresentation: seed)).publicKey.rawRepresentation
    }()

    private func contract() -> WalletContract {
        WalletV4R2(publicKey: Data(secretKey.suffix(32)))
    }

    private func transferData(sender: Address) -> TransferData {
        TransferData(
            sender: sender,
            sendMode: .walletDefault(),
            validUntil: nil,
            internalMessages: [.internal(to: sender, value: 1, bounce: false)]
        )
    }

    private func sender(api: MockApi, cache: TransferContextCache) throws -> (TransactionSender, TransferData) {
        let contract = contract()
        let transferData = try transferData(sender: contract.address())
        return (TransactionSender(api: api, contract: contract, cache: cache), transferData)
    }

    private func cache() -> TransferContextCache {
        TransferContextCache(ttl: 600) { [unowned self] in date }
    }

    func testSecondMessageAsksOnlyForSeqno() async throws {
        let api = MockApi(status: .active)
        let (sender, transferData) = try sender(api: api, cache: cache())

        _ = try await sender.boc(transferData: transferData, secretKey: secretKey)
        XCTAssertEqual(api.calls, ["seqno", "time", "account"])

        _ = try await sender.boc(transferData: transferData, secretKey: secretKey)
        XCTAssertEqual(api.calls, ["seqno", "time", "account", "seqno"])
    }

    func testUndeployedWalletIsAskedAboutEveryTime() async throws {
        let api = MockApi(status: .uninit)
        let (sender, transferData) = try sender(api: api, cache: cache())

        let first = try await sender.boc(transferData: transferData, secretKey: secretKey)
        api.status = .active
        let second = try await sender.boc(transferData: transferData, secretKey: secretKey)

        XCTAssertEqual(api.calls, ["seqno", "time", "account", "seqno", "account"])
        // the state init rides only the message to the undeployed wallet
        XCTAssertGreaterThan(first.count, second.count)
    }

    func testContextIsFetchedAgainAfterTtl() async throws {
        let api = MockApi(status: .active)
        let (sender, transferData) = try sender(api: api, cache: cache())

        _ = try await sender.boc(transferData: transferData, secretKey: secretKey)
        date = date.addingTimeInterval(601)
        _ = try await sender.boc(transferData: transferData, secretKey: secretKey)

        XCTAssertEqual(api.calls, ["seqno", "time", "account", "seqno", "time", "account"])
    }

    func testNetworkTimeFollowsLocalClockByMeasuredOffset() {
        let cache = cache()
        XCTAssertNil(cache.networkTime)

        cache.set(networkTime: 1_000_090)
        date = date.addingTimeInterval(30)

        XCTAssertEqual(cache.networkTime, 1_000_120)
    }

    func testFailedTimeRequestIsNotRemembered() async throws {
        let api = MockApi(status: .active)
        api.timeFails = true
        let (sender, transferData) = try sender(api: api, cache: cache())

        _ = try await sender.boc(transferData: transferData, secretKey: secretKey)
        _ = try await sender.boc(transferData: transferData, secretKey: secretKey)

        XCTAssertEqual(api.calls, ["seqno", "time", "account", "seqno", "time"])
    }
}

private final class MockApi: IApi {
    struct Unused: Error {}

    var status: Account.Status
    var timeFails = false
    private(set) var calls = [String]()

    init(status: Account.Status) {
        self.status = status
    }

    func getAccount(address: Address) async throws -> Account {
        calls.append("account")
        return Account(address: address, balance: 0, status: status)
    }

    func getAccountSeqno(address _: Address) async throws -> Int {
        calls.append("seqno")
        return 7
    }

    func getRawTime() async throws -> Int {
        calls.append("time")
        if timeFails {
            throw Unused()
        }
        return 1_000_000
    }

    func getAccountJettonBalances(address _: Address) async throws -> [JettonBalance] { throw Unused() }
    func getEvents(address _: Address, beforeLt _: Int64?, startTimestamp _: Int64?, limit _: Int) async throws -> [Event] { throw Unused() }
    func getJettonInfo(address _: Address) async throws -> Jetton { throw Unused() }
    func emulate(boc _: String, params _: [EmulateMessageToWalletRequestParamsInner]?) async throws -> EmulateResult { throw Unused() }
    func send(boc _: String) async throws { throw Unused() }
}
