import MoveMatchCore
import SwiftUI

struct ExerciseAnimation: View {
    let exercise: Exercise
    let progress: Double

    var body: some View {
        Canvas { context, canvas in
            var drawing = context
            let side = min(canvas.width, canvas.height)
            drawing.translateBy(x: (canvas.width - side) / 2, y: (canvas.height - side) / 2)
            drawing.scaleBy(x: side, y: side)

            for index in 1...8 {
                let position = Double(index) / 10 + 0.05
                stroke([point(position, 0.12), point(position, 0.90)], in: drawing,
                       color: .white.opacity(0.055), width: 0.002)
                stroke([point(0.05, position), point(0.95, position)], in: drawing,
                       color: .white.opacity(0.055), width: 0.002)
            }
            stroke([point(0.10, 0.90), point(0.90, 0.90)], in: drawing, color: .white.opacity(0.25), width: 0.004)
            switch exercise {
            case .bicepCurl, .frontRaise: standingSide(in: drawing)
            case .lateralRaise: lateral(in: drawing)
            case .tricepsKickback: kickback(in: drawing)
            case .bodyweightSquat, .gobletSquat: squat(in: drawing)
            case .dumbbellShoulderPress: shoulderPress(in: drawing)
            case .singleArmDumbbellRow, .bentOverRow: row(in: drawing)
            case .dumbbellFloorPress: floorPress(in: drawing)
            }
        }
        .aspectRatio(1.13, contentMode: .fit)
        .background(Color(red: 0.055, green: 0.075, blue: 0.089), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
    }

    private let silhouette = Color(red: 0.79, green: 0.87, blue: 0.90)
    private let farSide = Color(red: 0.31, green: 0.42, blue: 0.46)
    private let active = Color(red: 0.37, green: 0.88, blue: 0.93)

    private func standingSide(in context: GraphicsContext) {
        let hip = point(0.45, 0.56)
        let shoulder = point(0.45, 0.33)
        let ankle = point(0.44, 0.85)
        person(torso: [hip, shoulder, point(0.45, 0.27)], head: point(0.46, 0.21), in: context)
        leg([hip, point(0.46, 0.71), ankle, point(0.53, 0.89)], in: context, color: silhouette)
        let upperAngle = exercise == .bicepCurl ? .pi / 2 : radians(from: 88, to: 0)
        let lowerAngle = exercise == .bicepCurl ? radians(from: 82, to: -78) : upperAngle - 0.14
        let elbow = endpoint(shoulder, length: 0.163, angle: upperAngle)
        let wrist = endpoint(elbow, length: 0.145, angle: lowerAngle)
        arm([shoulder, elbow, wrist], weightAngle: lowerAngle + .pi / 2, in: context)
    }

    private func lateral(in context: GraphicsContext) {
        let shoulders = (point(0.40, 0.34), point(0.60, 0.34))
        let hip = point(0.50, 0.57)
        person(torso: [hip, point(0.50, 0.35), point(0.50, 0.28)], head: point(0.50, 0.21), in: context)
        stroke([point(0.45, 0.56), point(0.55, 0.56)], in: context, color: silhouette, width: 0.08)
        leg([point(0.46, 0.57), point(0.42, 0.72), point(0.40, 0.87), point(0.35, 0.89)],
            in: context, color: farSide)
        leg([point(0.54, 0.57), point(0.57, 0.72), point(0.60, 0.87), point(0.66, 0.89)],
            in: context, color: silhouette)
        stroke([shoulders.0, shoulders.1], in: context, color: silhouette, width: 0.058)
        let angle = radians(from: 82, to: 0)
        for (shoulder, direction) in [(shoulders.0, -1.0), (shoulders.1, 1.0)] {
            let elbow = endpoint(shoulder, length: 0.155, angle: angle, direction: direction)
            let wrist = endpoint(elbow, length: 0.135, angle: angle + 0.12, direction: direction)
            arm([shoulder, elbow, wrist], weightAngle: .pi / 2 + angle, in: context)
        }
    }

    private func kickback(in context: GraphicsContext) {
        let hip = point(0.38, 0.53)
        let shoulder = point(0.64, 0.41)
        stroke([point(0.67, 0.66), point(0.89, 0.66)], in: context, color: farSide, width: 0.025)
        for x in [0.70, 0.86] {
            stroke([point(x, 0.67), point(x, 0.90)], in: context, color: farSide, width: 0.015)
        }
        stroke([shoulder, point(0.70, 0.54), point(0.75, 0.65)], in: context, color: farSide, width: 0.038)
        leg([hip, point(0.46, 0.70), point(0.42, 0.87), point(0.50, 0.89)], in: context, color: silhouette)
        person(torso: [hip, shoulder, point(0.70, 0.37)], head: point(0.75, 0.33), in: context)
        let elbow = point(0.48, 0.46)
        let angle = radians(from: 93, to: 153)
        let wrist = endpoint(elbow, length: 0.147, angle: angle)
        arm([shoulder, elbow, wrist], weightAngle: angle + .pi / 2, in: context)
    }

    private func squat(in context: GraphicsContext) {
        let ankle = point(0.55, 0.86)
        let hip = point(0.55 - 0.14 * progress, 0.52 + 0.14 * progress)
        let shoulder = point(0.55 + 0.015 * progress, 0.30 + 0.16 * progress)
        let x = ankle.x - hip.x
        let y = ankle.y - hip.y
        let distance = hypot(x, y)
        let bend = sqrt(max(0, 0.175 * 0.175 - distance * distance / 4))
        let knee = point((ankle.x + hip.x) / 2 + y / distance * bend,
                         (ankle.y + hip.y) / 2 - x / distance * bend)
        leg([hip, knee, ankle, point(0.65, 0.89)], in: context, color: active)
        if exercise == .gobletSquat {
            let elbow = point(shoulder.x + 0.045, shoulder.y + 0.135)
            let wrist = point(shoulder.x + 0.118, shoulder.y + 0.045)
            arm([shoulder, elbow, wrist], weightAngle: .pi / 2, in: context)
        } else {
            squatReach(from: shoulder, in: context)
        }
        person(torso: [hip, shoulder, point(shoulder.x + 0.013, shoulder.y - 0.047)],
               head: point(shoulder.x + 0.034, shoulder.y - 0.103), in: context)
    }

    private func squatReach(from shoulder: CGPoint, in context: GraphicsContext) {
        let elbow = endpoint(shoulder, length: 0.140, angle: radians(from: 76, to: 2))
        let wrist = endpoint(elbow, length: 0.128, angle: radians(from: 70, to: -12))
        stroke([shoulder, elbow, wrist], in: context, color: farSide, width: 0.039)
    }

    // End-on view keeps the elbows and both weights visible throughout the press.
    private func floorPress(in context: GraphicsContext) {
        let center = point(0.5, 0.85)
        person(torso: [point(0.36, 0.85), point(0.64, 0.85)], head: point(0.5, 0.83), in: context)
        for side in [-1.0, 1.0] {
            let shoulder = point(center.x + side * 0.14, center.y)
            let elbow = endpoint(shoulder, length: 0.19, angle: radians(from: 7, to: -90), direction: side)
            let wrist = point(elbow.x, elbow.y - 0.18)
            arm([shoulder, elbow, wrist], weightAngle: 0, in: context)
        }
    }

    private func shoulderPress(in context: GraphicsContext) {
        let hip = point(0.50, 0.58)
        let shoulderCenter = point(0.50, 0.37)
        person(torso: [hip, shoulderCenter], head: point(0.50, 0.25), in: context)
        stroke([point(0.39, 0.37), point(0.61, 0.37)], in: context, color: silhouette, width: 0.058)
        for direction in [-1.0, 1.0] {
            let shoulder = point(shoulderCenter.x + direction * 0.10, shoulderCenter.y)
            leg([hip, point(0.50 + direction * 0.08, 0.74), point(0.50 + direction * 0.10, 0.88)],
                in: context, color: silhouette)
            let elbow = endpoint(shoulder, length: 0.13, angle: radians(from: 35, to: -80), direction: direction)
            let wrist = endpoint(elbow, length: 0.13, angle: radians(from: -90, to: -100), direction: direction)
            arm([shoulder, elbow, wrist], weightAngle: 0, in: context)
        }
    }

    private func row(in context: GraphicsContext) {
        let hip = point(0.37, 0.52)
        let shoulder = point(0.62, 0.41)
        person(torso: [hip, shoulder, point(0.68, 0.39)], head: point(0.74, 0.35), in: context)
        leg([hip, point(0.47, 0.70), point(0.42, 0.87), point(0.50, 0.89)], in: context, color: silhouette)
        if exercise == .singleArmDumbbellRow {
            stroke([point(0.67, 0.68), point(0.89, 0.68)], in: context, color: farSide, width: 0.025)
            stroke([point(0.78, 0.69), point(0.78, 0.90)], in: context, color: farSide, width: 0.02)
            stroke([shoulder, point(0.71, 0.55), point(0.76, 0.67)], in: context, color: farSide, width: 0.039)
        }
        let elbow = endpoint(shoulder, length: 0.14, angle: radians(from: 90, to: 160))
        let wrist = endpoint(elbow, length: 0.135, angle: radians(from: 90, to: exercise == .bentOverRow ? 78 : 116))
        arm([shoulder, elbow, wrist], weightAngle: 0, in: context)
    }

    private func person(torso: [CGPoint], head: CGPoint, in context: GraphicsContext) {
        stroke(torso, in: context, color: silhouette, width: 0.098)
        let bounds = CGRect(x: head.x - 0.048, y: head.y - 0.062, width: 0.096, height: 0.124)
        context.fill(Path(ellipseIn: bounds), with: .color(silhouette))
    }

    private func leg(_ points: [CGPoint], in context: GraphicsContext, color: Color) {
        stroke(points, in: context, color: color, width: 0.052)
    }

    private func arm(_ points: [CGPoint], weightAngle: Double, in context: GraphicsContext) {
        stroke(points, in: context, color: active, width: 0.044)
        guard let wrist = points.last else { return }
        var weights = context
        weights.translateBy(x: wrist.x, y: wrist.y)
        weights.rotate(by: .radians(weightAngle))
        stroke([point(-0.035, 0), point(0.035, 0)], in: weights, color: silhouette, width: 0.010)
        for x in [-0.037, 0.023] {
            let plate = CGRect(x: x, y: -0.020, width: 0.014, height: 0.040)
            weights.fill(Path(roundedRect: plate, cornerRadius: 0.004), with: .color(silhouette))
        }
    }

    private func stroke(_ points: [CGPoint], in context: GraphicsContext, color: Color, width: CGFloat) {
        guard let first = points.first else { return }
        var path = Path()
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func radians(from start: Double, to end: Double) -> Double {
        (start + (end - start) * progress) * .pi / 180
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func endpoint(_ origin: CGPoint, length: Double, angle: Double, direction: Double = 1) -> CGPoint {
        point(origin.x + direction * length * cos(angle), origin.y + length * sin(angle))
    }
}
