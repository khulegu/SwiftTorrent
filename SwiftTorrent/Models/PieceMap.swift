import Foundation

/// A torrent's pieces squeezed into a fixed number of slots, so a map of 40,000 pieces costs
/// no more to draw than one of 400. Drives the two bars at the top of the General tab.
struct PieceMap: Equatable {
    static let slotLimit = 400

    /// Share of each slot's pieces we have, 0...1.
    var have: [Double] = []
    /// Slots with a piece being downloaded right now.
    var downloading: [Bool] = []
    /// How common each slot's pieces are among connected peers, 0...1 (1 = the most common).
    var availability: [Double] = []

    init() {}

    /// - Parameters:
    ///   - states: one byte per piece; 0 = missing, 1 = have, 2 = downloading.
    ///   - peers: one byte per piece, the number of peers that have it.
    init(states: Data, peers: Data) {
        let states = [UInt8](states), peers = [UInt8](peers)
        for slot in Self.slots(count: states.count) {
            let pieces = states[slot]
            have.append(Double(pieces.count { $0 == 1 }) / Double(pieces.count))
            downloading.append(pieces.contains(2))
        }
        let most = Double(peers.max() ?? 0)
        guard most > 0 else { return }
        for slot in Self.slots(count: peers.count) {
            let total = peers[slot].reduce(0) { $0 + Int($1) }
            availability.append(Double(total) / Double(slot.count) / most)
        }
    }

    /// Splits `count` pieces into at most `slotLimit` ranges that are never empty.
    static func slots(count: Int) -> [Range<Int>] {
        let slots = min(count, slotLimit)
        return (0..<slots).map { ($0 * count / slots)..<(($0 + 1) * count / slots) }
    }
}
