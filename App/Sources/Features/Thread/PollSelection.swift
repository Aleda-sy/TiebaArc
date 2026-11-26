import Foundation

enum PollSelection {
    static func toggling(_ option: UInt64, in selected: Set<UInt64>, allowsMultiple: Bool) -> Set<UInt64> {
        if selected.contains(option) { return selected.subtracting([option]) }
        return allowsMultiple ? selected.union([option]) : [option]
    }
}
