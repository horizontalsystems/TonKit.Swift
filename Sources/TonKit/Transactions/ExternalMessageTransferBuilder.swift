import Foundation
import TonSwift

public struct ExternalMessageTransferBuilder {
    private init() {}

    public static func externalMessageTransfer(
        contract: WalletContract,
        sender: Address,
        sendMode: SendMode = .walletDefault(),
        seqno: UInt64,
        internalMessages: [MessageRelaxed],
        timeout: UInt64?,
        signer: WalletTransferSigner,
        accountStatus: Account.Status
    ) throws -> String {
        let transfer = try transfer(contract: contract, sendMode: sendMode, seqno: seqno, internalMessages: internalMessages, timeout: timeout)
        let signature = try transfer.signMessage(signer: signer)

        return try externalMessage(contract: contract, sender: sender, transfer: transfer, signature: signature, accountStatus: accountStatus)
    }

    static func transfer(contract: WalletContract, sendMode: SendMode, seqno: UInt64, internalMessages: [MessageRelaxed], timeout: UInt64?) throws -> WalletTransfer {
        let transferData = WalletTransferData(
            seqno: seqno,
            messages: internalMessages,
            sendMode: sendMode,
            timeout: timeout
        )

        return try contract.createTransfer(args: transferData, messageType: .ext)
    }

    /// The bytes a wallet signs: the representation hash of the signing-message cell.
    static func signingHash(transfer: WalletTransfer) throws -> Data {
        try transfer.signingMessage.endCell().hash()
    }

    static func externalMessage(contract: WalletContract, sender: Address, transfer: WalletTransfer, signature: Data, accountStatus: Account.Status) throws -> String {
        let body = Builder()
        try body.store(data: signature)
        try body.store(transfer.signingMessage)
        let transferCell = try body.endCell()

        let externalMessage = Message.external(
            to: sender,
            stateInit: accountStatus.stateInitRequired ? contract.stateInit : nil,
            body: transferCell
        )

        let cell = try Builder().store(externalMessage).endCell()
        return try cell.toBoc().base64EncodedString()
    }
}
