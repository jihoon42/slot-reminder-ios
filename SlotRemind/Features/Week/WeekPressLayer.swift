import SwiftUI
import UIKit

/// The layer under the grid's blocks that takes a long press on an empty spot (docs/app-ios.md §2, UIKit exception
/// ③; §4). UIKit's recognizer rather than SwiftUI's `LongPressGesture`: the SwiftUI gesture reports `true` the
/// moment a finger lands and says nothing at the half second, so a finger brushing the grid opened the dialog on a
/// device. `UILongPressGestureRecognizer` begins only after `minimumPressDuration` with the finger still within
/// `allowableMovement`, and fails on its own when the finger moves further, so the scroll view scrolls as before.
/// A block over this layer takes its own touches.
struct WeekPressLayer: UIViewRepresentable {
    /// Half a second with the finger still (design.md §4.3).
    static let minimumPressDuration: TimeInterval = 0.5
    /// A finger that moves further than this is scrolling.
    static let allowableMovement: CGFloat = 10

    /// Where the press landed, in this layer's coordinates — x from the columns' leading edge, y from the top of
    /// the content, what `WeekGridMetrics.slot(at:)` takes.
    let onPress: (CGPoint) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let recognizer = UILongPressGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        recognizer.minimumPressDuration = Self.minimumPressDuration
        recognizer.allowableMovement = Self.allowableMovement
        recognizer.cancelsTouchesInView = false
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onPress = onPress
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPress: onPress)
    }

    @MainActor
    final class Coordinator: NSObject {
        var onPress: (CGPoint) -> Void

        init(onPress: @escaping (CGPoint) -> Void) {
            self.onPress = onPress
        }

        /// `.began` is the half second: the placeholder and the dialog go up then, whatever the finger does next.
        @objc func pressed(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let view = recognizer.view else { return }
            onPress(recognizer.location(in: view))
        }
    }
}
