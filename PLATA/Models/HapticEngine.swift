import CoreHaptics
import UIKit

/// Tactile German precision instrument haptic feedback (knurled dial detents, mechanical shutter, darkroom switch).
@MainActor
final class HapticEngine {
    static let shared = HapticEngine()

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionGen = UISelectionFeedbackGenerator()

    private init() {
        lightImpact.prepare()
        mediumImpact.prepare()
        rigidImpact.prepare()
        selectionGen.prepare()
    }

    /// Fine vernier slider / knurled wheel detent tick
    func dialTick() {
        selectionGen.selectionChanged()
        selectionGen.prepare()
    }

    /// Optical glass filter click or bakelite key press
    func keyClick() {
        lightImpact.impactOccurred(intensity: 0.72)
        lightImpact.prepare()
    }

    /// Mechanical toggle switch snap (Silver / Selenium / Warm)
    func switchSnap() {
        mediumImpact.impactOccurred(intensity: 0.85)
        mediumImpact.prepare()
    }

    /// Crisp Leica-style mechanical shutter release or darkroom EXPOSE click
    func shutterRelease() {
        rigidImpact.impactOccurred(intensity: 1.0)
        rigidImpact.prepare()
    }
}
