public struct ExerciseGuide: Sendable {
    public let equipment: String
    public let startPose: String
    public let endPose: String
    public let setup: String
    public let movement: String
    public let finish: String
}

public extension Exercise {
    var guide: ExerciseGuide {
        switch self {
        case .bicepCurl:
            .init(equipment: "Dumbbell", startPose: "Arm down", endPose: "Curl up",
                  setup: "Stand tall with your elbow at your side and your palm facing forward. Keep your wrist straight.",
                  movement: "Bend your elbow to bring your hand toward your shoulder. Keep your upper arm still.",
                  finish: "Lower your hand slowly until you reach the starting position.")
        case .lateralRaise:
            .init(equipment: "Dumbbell", startPose: "Arm at your side", endPose: "Raise to the side",
                  setup: "Stand tall with your palm facing your thigh and a small bend in your elbow.",
                  movement: "Lift your arm out to the side toward shoulder height. Keep your elbow softly bent and your wrist steady.",
                  finish: "Lower your arm back to your side without swinging.")
        case .frontRaise:
            .init(equipment: "Dumbbell", startPose: "Hand in front of thigh", endPose: "Lift forward",
                  setup: "Stand tall with your hand in front of your thigh and a small bend in your elbow.",
                  movement: "Lift your arm straight ahead toward shoulder height. Keep the elbow angle and your wrist steady.",
                  finish: "Lower to the start under control. Keep your torso still.")
        case .tricepsKickback:
            .init(equipment: "Dumbbell and bench", startPose: "Elbow bent", endPose: "Extend your elbow",
                  setup: "Hinge forward and support yourself with your free hand on a bench. Keep your working upper arm alongside your torso with your elbow bent.",
                  movement: "Straighten the working arm behind you. Keep your upper arm in place and your wrist straight.",
                  finish: "Bend your elbow again slowly until your forearm returns to the start.")
        case .bodyweightSquat:
            .init(equipment: "No equipment", startPose: "Stand tall", endPose: "Lower into squat",
                  setup: "Stand with feet about shoulder-width apart and your weight balanced across both feet.",
                  movement: "Bend your hips and knees to sit down and back to a comfortable depth. Let your knees follow your toes.",
                  finish: "Press through your feet to stand tall. Tap Add Rep on Apple Watch.")
        case .dumbbellShoulderPress:
            .init(equipment: "Dumbbells", startPose: "Weights at shoulders", endPose: "Press overhead",
                  setup: "Sit or stand tall. Hold the dumbbells at shoulder height with your forearms upright.",
                  movement: "Press the dumbbells overhead without leaning back.",
                  finish: "Lower the dumbbells to shoulder height. Tap Add Rep on Apple Watch.")
        case .singleArmDumbbellRow:
            .init(equipment: "Dumbbell and bench", startPose: "Arm hanging", endPose: "Pull toward hip",
                  setup: "Support yourself on a bench with your free hand. Let the working arm hang below your shoulder.",
                  movement: "Pull your elbow back toward your hip while keeping your torso still.",
                  finish: "Lower the dumbbell to the start. Tap Add Rep on Apple Watch and use a separate set for each side.")
        }
    }
}
