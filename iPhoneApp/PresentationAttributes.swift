import ActivityKit
import Foundation

struct PresentationAttributes: ActivityAttributes {
    var macName: String

    struct ContentState: Codable, Hashable {
        var timer: TimerState
        /// False while the link to the computer is down
        var isConnected: Bool
    }
}
