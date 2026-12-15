# MoveMatch

MoveMatch is a native iPhone and Apple Watch app for Apple Developer Academy Challenge 3. It counts bicep curls on the wrist so you can focus on the movement, then sends the workout to your iPhone for review.

## What you can do

- Set a goal on Apple Watch, capture two wrist positions, and start a Bicep Curl workout. The default goal is 10.
- Watch the rep count, elapsed time and heart rate, and feel a single haptic at the goal. Pause, resume and finish from the Watch.
- Save strength workouts to Apple Health. When HealthKit provides them, the summary includes average heart rate and active energy.
- Follow the workout live on a reachable iPhone. The Watch keeps counting with the iPhone app closed or out of reach. Finished workouts sync when the system can deliver them.
- Review your latest workout, workout details and a recent-reps chart on iPhone. The chart appears after three recorded workouts.

## Platforms and frameworks

| Target | Minimum OS | Frameworks |
| --- | --- | --- |
| MoveMatch for iPhone | iOS 17 | SwiftUI, WatchConnectivity, Charts |
| MoveMatch for Apple Watch | watchOS 10 | SwiftUI, Core Motion, HealthKit, WatchConnectivity, WatchKit |
| MoveMatchCore | macOS 14 for command-line tests | Foundation, XCTest |

Both apps use Swift, Codable and Swift concurrency. The committed Xcode project opens directly. XcodeGen is optional and is only needed to regenerate the project from `project.yml` after structural changes. The apps have no third-party runtime dependencies.

## Run on your devices

1. Open `MoveMatch.xcodeproj` and confirm your Apple Developer team under **Signing & Capabilities** on both targets. Automatic signing is configured for the locally identified team. On the Watch target, resolve signing with an explicit HealthKit-enabled profile. See [TestFlight and signing](Docs/TESTFLIGHT.md).
2. Pair your Watch with your iPhone. Connect the iPhone to your Mac and enable Developer Mode on both devices. In Xcode’s Device Hub, verify that it can see the pair. [Apple’s device setup](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)
3. Run **MoveMatch** on the iPhone, then **MoveMatchWatch** on the paired Apple Watch. If the Watch app is already installed through the embedded iPhone build, you can launch it from the Watch.
4. Open **Live Workout** on the iPhone and tap **Start Workout** on the Watch. Review the Health permissions. Capture the down and curled poses, lower your arm, and tap **Begin**.
5. Follow the [physical-device checklist](Docs/DEVICE-TESTING.md). Use **Sensor Debug** in a Debug Watch build to inspect processed motion and tune thresholds.

## Build and test

```sh
swift test
xcodebuild -list -project MoveMatch.xcodeproj
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatch -showdestinations
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatchWatch -showdestinations
```

With a matching simulator runtime installed, copy destination names from that output. Example commands for the verified simulator pair follow.

```sh
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatch \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatchWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Ultra 4 (49mm),OS=27.2' CODE_SIGNING_ALLOWED=NO build
```

In a Debug Watch simulator build, tap **Synthetic Demo**. It feeds an artificial gravity trace through the real curl detector. It also accepts the `--synthetic-demo` launch argument in the simulator for smoke testing. The demo displays a **Synthetic Motion** banner and keeps its output out of Apple Health, workout history and companion sync.

## Architecture

```text
Apps/Watch/           Calibration, workout screens, motion and HealthKit services
Apps/iOS/             Dashboard, live workout, history, details and privacy
Apps/Shared/          WatchConnectivity, archive location and shared SwiftUI views
Sources/MoveMatchCore/ Motion math, curl detector, workout state, Codable archive
Tests/                Synthetic motion and workout/sync/persistence unit tests
Config/               Watch Info.plist and HealthKit entitlement
Docs/                 Device test checklist, TestFlight guide and privacy policy
```

The Watch view model owns the current workout. Core Motion samples go through calibration and the detector in the local Swift package. The app combines the rep count with HealthKit metrics and publishes only processed snapshots. It writes the completed summary and pending delivery ID into one local JSON transaction. The iPhone writes the summary once by workout ID and then sends a receipt. Read [LEARNING.md](LEARNING.md) for the architecture diagram, sensor math and presentation notes.

## HealthKit and privacy

The Watch target requests permission to write workouts and read heart rate and active energy. It uses the HealthKit entitlement, purpose strings, Watch workout background processing and the audio background mode required for workout haptics. The iPhone reads synced metrics from MoveMatch’s local archive. Missing readings display as **Unavailable**. MoveMatch has no account, analytics or app-operated server. [Apple’s workout-session guide](https://developer.apple.com/documentation/healthkit/running-workout-sessions)

## Verification and limitations

- Xcode 27.3 built the iPhone and Watch simulator apps, and both launched on a simulated iPhone 17 and Watch Ultra 4 running OS 27.2. The Watch demo counted synthetic curls on screen. The shared package passed 16 unit tests on macOS.
- An unsigned Release archive verified the device build and embedded Watch app. The signed archive is blocked by the local wildcard profile, which lacks HealthKit. See [TestFlight and signing](Docs/TESTFLIGHT.md).
- Accuracy on a physical Watch, real HealthKit measurements, haptics and cross-device delivery still need the paired-device tests. This version expects upright, controlled curls with the elbow near the side and a steady wrist. The algorithm can miss short or off-plane curls and may count a different movement with a similar angle and timing.
- A workout with HealthKit write access gets workout background runtime. Motion-only workouts pause when MoveMatch goes into the background. An app termination can lose an in-progress set. Finished workouts already saved locally survive relaunch.
- Live updates can pause when Apple Watch or iPhone is unreachable or suspended. The phone shows the last accepted reading while waiting. Delayed summaries arrive independently when watchOS and iOS can deliver them.

## Inspiration

- **Gymatic Workout Tracker** inspired automatic repetition counting.
- **Watch Sensor Logger** inspired examining motion sensor signals during development.
- **Gentler Streak** inspired the presentation of workout and health metrics.
