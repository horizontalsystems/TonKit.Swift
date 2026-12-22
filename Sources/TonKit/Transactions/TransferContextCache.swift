import Foundation
import TonSwift

/// What a transfer needs besides its seqno, kept between the fee estimate and the signing that follows it:
/// the network clock's offset from the local one, and the wallets known to be deployed. Both were fetched for
/// every message, which tonapi.io refuses (429) for keyless clients a few messages in.
class TransferContextCache {
    private static let lock = NSLock()
    private static var instances = [Network: TransferContextCache]()

    static func shared(network: Network) -> TransferContextCache {
        lock.lock()
        defer { lock.unlock() }

        if let instance = instances[network] {
            return instance
        }

        let instance = TransferContextCache()
        instances[network] = instance
        return instance
    }

    private let ttl: TimeInterval
    private let now: () -> Date
    private let lock = NSLock()

    private var timeOffset: (value: TimeInterval, date: Date)?
    private var activeDates = [Address: Date]()

    init(ttl: TimeInterval = 10 * 60, now: @escaping () -> Date = { Date() }) {
        self.ttl = ttl
        self.now = now
    }

    private func fresh(_ date: Date) -> Bool {
        let age = now().timeIntervalSince(date)
        return age >= 0 && age < ttl
    }

    /// The network's time, from the offset last measured; nil when there is none, or it is older than the TTL.
    var networkTime: TimeInterval? {
        lock.lock()
        defer { lock.unlock() }

        guard let timeOffset, fresh(timeOffset.date) else {
            return nil
        }

        return now().timeIntervalSince1970 + timeOffset.value
    }

    func set(networkTime: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }

        let date = now()
        timeOffset = (networkTime - date.timeIntervalSince1970, date)
    }

    /// Only a deployed wallet is remembered: an undeployed one must be asked about again, since its first
    /// message carries the state init and the next one must not.
    func isActive(address: Address) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let date = activeDates[address] else {
            return false
        }

        return fresh(date)
    }

    func set(status: Account.Status, address: Address) {
        lock.lock()
        defer { lock.unlock() }

        if status == .active {
            activeDates[address] = now()
        } else {
            activeDates[address] = nil
        }
    }
}
