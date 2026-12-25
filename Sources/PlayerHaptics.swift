import UIKit

@MainActor final class PlayerHaptics {
    static let shared=PlayerHaptics()
    static let key="playerHapticFeedback"
    private var gate=FeedbackGate()
    private lazy var light=UIImpactFeedbackGenerator(style:.light)
    private lazy var mark=UISelectionFeedbackGenerator()

    private func allowed(scrubbing:Bool=false)->Bool {
        let enabled=UserDefaults.standard.object(forKey:Self.key) as? Bool ?? true
        return enabled && gate.allow(at:ProcessInfo.processInfo.systemUptime,scrubbing:scrubbing)
    }
    func button(){
        guard allowed() else{return}
        light.impactOccurred(intensity:0.48)
    }
    func like(_ added:Bool){
        guard allowed() else{return}
        light.impactOccurred(intensity:added ? 0.72:0.38)
    }
    func tick(){
        guard allowed(scrubbing:true) else{return}
        mark.selectionChanged()
    }
}

@MainActor extension Player {
    func tapLike(_ song:Song) {
        let prior=liked(song)
        like(song)
        if liked(song) != prior {PlayerHaptics.shared.like(!prior)}
    }
}
