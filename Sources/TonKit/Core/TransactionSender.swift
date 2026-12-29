import BigInt
import Foundation
import TonAPI
import TonSwift

class TransactionSender {
    private let api: IApi
    private let contract: WalletContract
    private let cache: TransferContextCache

    init(api: IApi, contract: WalletContract, cache: TransferContextCache) {
        self.api = api
        self.contract = contract
        self.cache = cache
    }

    private func safeTimeout(TTL: UInt64 = 5 * 60) async -> UInt64 {
        if let networkTime = cache.networkTime {
            return UInt64(networkTime) + TTL
        }

        do {
            let rawTime = try await api.getRawTime()
            cache.set(networkTime: TimeInterval(rawTime))
            return UInt64(rawTime) + TTL
        } catch {
            return UInt64(Date().timeIntervalSince1970) + TTL
        }
    }

    private func accountStatus(address: Address) async throws -> Account.Status {
        if cache.isActive(address: address) {
            return .active
        }

        let status = try await api.getAccount(address: address).status
        cache.set(status: status, address: address)
        return status
    }

    private func context(transferData: TransferData) async throws -> (seqno: UInt64, timeout: UInt64, accountStatus: Account.Status) {
        let seqno = try await api.getAccountSeqno(address: transferData.sender)
        var timeout = await safeTimeout()
        let accountStatus = try await accountStatus(address: transferData.sender)

        if let validUntil = transferData.validUntil {
            timeout = min(timeout, UInt64(validUntil))
        }

        return (UInt64(seqno), timeout, accountStatus)
    }
}

extension TransactionSender {
    func emulate(transferData: TransferData) async throws -> EmulateResult {
        let context = try await context(transferData: transferData)

        let boc = try ExternalMessageTransferBuilder.externalMessageTransfer(
            contract: contract,
            sender: transferData.sender,
            sendMode: transferData.sendMode,
            seqno: context.seqno,
            internalMessages: transferData.internalMessages,
            timeout: context.timeout,
            signer: WalletTransferEmptyKeySigner(),
            accountStatus: context.accountStatus
        )

        let params: [EmulateMessageToWalletRequestParamsInner] = [.init(address: transferData.sender.toString(), balance: 1_000_000_000)]
        return try await api.emulate(boc: boc, params: params)
    }

    func boc(transferData: TransferData, signer: any ISigner) async throws -> String {
        let publicKey = Data(signer.publicKey)
        try SignatureVerifier.validate(publicKey: publicKey)

        let context = try await context(transferData: transferData)

        let transfer = try ExternalMessageTransferBuilder.transfer(
            contract: contract,
            sendMode: transferData.sendMode,
            seqno: context.seqno,
            internalMessages: transferData.internalMessages,
            timeout: context.timeout
        )

        let hash = try ExternalMessageTransferBuilder.signingHash(transfer: transfer)
        let signature = try await Data(signer.sign(message: hash))
        try Task.checkCancellation()
        try SignatureVerifier.verify(signature: signature, message: hash, publicKey: publicKey)

        return try ExternalMessageTransferBuilder.externalMessage(
            contract: contract,
            sender: transferData.sender,
            transfer: transfer,
            signature: signature,
            accountStatus: context.accountStatus
        )
    }

    func boc(transferData: TransferData, secretKey: Data) async throws -> String {
        try await boc(transferData: transferData, signer: SecretKeySigner(secretKey: secretKey))
    }

    func send(boc: String) async throws {
        return try await api.send(boc: boc)
    }
}
