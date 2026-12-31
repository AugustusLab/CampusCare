import SwiftUI

extension View {
    func journalPanel() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }

    func journalPage() -> some View {
        frame(maxWidth: 620)
            .padding(.horizontal, 18).padding(.bottom, 24)
            .frame(maxWidth: .infinity)
    }
}

// The face and petal shape follow the student's chosen mood.
struct MoodFlower: View {
    let mood: String?
    private var index: Int { Self.names.firstIndex(of: mood ?? "") ?? 1 }
    static let names = ["Great", "Good", "OK", "Tired", "Exhausted"]

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 100
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: unit, y: unit)
            let colors: [Color] = [Color(red: 1, green: 0.55, blue: 0.14),
                                   Color(red: 1, green: 0.31, blue: 0.40),
                                   .teal, .blue, Color(red: 0.42, green: 0.39, blue: 0.75)]
            let color = colors[index]
            let count = [12, 9, 7, 6, 5][index]
            for i in 0..<count {
                var layer = context
                layer.rotate(by: .degrees(Double(i) * 360 / Double(count)))
                let petal = CGRect(x: -15, y: -49, width: 30, height: 47)
                layer.fill(Path(ellipseIn: petal), with: .color(color.opacity(0.55)))
            }
            context.fill(Path(ellipseIn: CGRect(x: -29, y: -29, width: 58, height: 58)), with: .color(color))
            var face = Path()
            for x in [-10.0, 10.0] {
                face.move(to: CGPoint(x: x - 3, y: -5))
                face.addQuadCurve(to: CGPoint(x: x + 3, y: -5),
                                  control: CGPoint(x: x, y: index < 2 ? -11 : -1))
            }
            face.move(to: CGPoint(x: -9, y: 8))
            face.addQuadCurve(to: CGPoint(x: 9, y: 8), control: CGPoint(x: 0, y: 19 - index * 5))
            context.stroke(face, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct WaterMarks: View {
    let cups: Int
    let target: Int
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: min(8, target)), spacing: 6) {
            ForEach(0..<target, id: \.self) { index in
                Image(systemName: index < cups ? "drop.fill" : "drop")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(index < cups ? Color.cyan : Color(.tertiaryLabel))
                    .frame(maxWidth: .infinity)
            }
        }.accessibilityHidden(true)
    }
}
