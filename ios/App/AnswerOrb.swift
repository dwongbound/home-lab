// The tiny orb where each of Jarvis's answers starts, so several in a row
// don't run together (2026-12-28). It never moves: one picture, drawn once
// and shared by every answer, so it costs nothing while scrolling.
import SwiftUI

struct AnswerOrb: View {
    static let size: CGFloat = 20
    /// The height of the first line of words, which it sits level with.
    @ScaledMetric private var line: CGFloat = 22

    var body: some View {
        Image(uiImage: Self.picture)
            .frame(width: Self.size, height: line)
            .accessibilityHidden(true)
    }

    /// The app's orb in small: 70 points around a soft core,
    /// the nearer ones brighter and bigger.
    private static let picture: UIImage = {
        let side = Double(size)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            /// Fills one round dot around a spot.
            func dot(_ x: Double, _ y: Double, _ radius: Double, _ color: UIColor) {
                color.setFill()
                context.cgContext.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
            let middle = side / 2, reach = side * 0.42
            let ice = UIColor(Theme.glacier)
            dot(middle, middle, side * 0.33, ice.withAlphaComponent(0.35))
            dot(middle, middle, side * 0.2, UIColor(red: 0.87, green: 0.95, blue: 1, alpha: 0.9))
            for i in 0..<70 {
                // Points spread evenly over a ball, along a spiral.
                let y = 1 - 2 * (Double(i) + 0.5) / 70
                let ring = (1 - y * y).squareRoot(), turn = Double(i) * 2.39996
                let near = ring * sin(turn)
                dot(middle + reach * ring * cos(turn), middle + reach * y, side * (0.023 + 0.012 * near), ice.withAlphaComponent(0.6 + 0.4 * near))
            }
        }
    }()
}
