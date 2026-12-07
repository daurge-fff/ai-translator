import SwiftUI

/// The Google mark, drawn as four arcs.
///
/// It is not an asset from the SDK: a vector keeps it crisp at any size, follows
/// the light and dark appearance, and carries no licence question. The geometry
/// is the standard four-segment "G": blue, red, yellow, green, with the bar
/// running inward from the right.
struct GoogleMark: View {
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            // Blue: the top-right arc, from twelve o'clock round to three.
            arc(start: -50, end: 40, color: Color(red: 0.26, green: 0.52, blue: 0.96))
            // Red: the upper-left arc.
            arc(start: 180, end: 270, color: Color(red: 0.92, green: 0.26, blue: 0.21))
            // Yellow: the lower-left arc.
            arc(start: 90, end: 180, color: Color(red: 0.98, green: 0.74, blue: 0.02))
            // Green: the bottom arc.
            arc(start: 0, end: 90, color: Color(red: 0.20, green: 0.66, blue: 0.33))

            // The crossbar that turns the circle into a G.
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                Rectangle()
                    .fill(Color(red: 0.26, green: 0.52, blue: 0.96))
                    .frame(width: side * 0.30, height: side * 0.155)
                    .position(x: side * 0.72, y: side * 0.5)
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func arc(start: Double, end: Double, color: Color) -> some View {
        Circle()
            .trim(from: start / 360, to: end / 360)
            .stroke(color, style: StrokeStyle(lineWidth: size * 0.19, lineCap: .butt))
            .rotationEffect(.degrees(-90))
            .frame(width: size * 0.81, height: size * 0.81)
    }
}

#Preview {
    HStack(spacing: 16) {
        GoogleMark(size: 20)
        GoogleMark(size: 32)
        GoogleMark(size: 48)
    }
    .padding()
    .background(.black)
}
