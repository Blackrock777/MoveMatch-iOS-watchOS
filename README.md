# MoveMatch

MoveMatch is a native iPhone and Apple Watch gym assistant for Apple Developer Academy Challenge 3. The Watch counts repetitions, manages sets and rest, and runs routines offline. The iPhone shows live progress, workout history and activity charts.

## The idea

I built MoveMatch for lifters who repeat a small set of dumbbell workouts and want to leave their phone in their bag. The Watch helps count reps and shows what you lifted last time. The iPhone keeps the workout history and lets you compare sessions by reps and weight.

[Project overview](Docs/PROJECT-OVERVIEW.md) · [TestFlight beta, listed as MoveCatch](https://testflight.apple.com/join/7uNKxnfq)

![MoveMatch Bento board with the iPhone exercise guide, Apple Watch workout screen, project learning goal and TestFlight QR code](Docs/movematch-bento.png)

## Features

- **Progress at the same weight** in the iPhone routine editor compares your latest two matching sessions. Hit each set target twice to choose an extra rep per set, an extra set or a tempo cue. Review the draft before saving. [How to try it on Watch](Docs/ONE-PAIR.md#progress-without-heavier-dumbbells)

- **One pair, no bench** builds an editable goblet squat, dumbbell floor press and bent-over row routine from the weight of one dumbbell. Open **Routines** on iPhone. Update both devices before syncing these new exercises. [Product review and test walkthrough](Docs/ONE-PAIR.md)
- For any manual exercise, tap **Log 8** on an empty set with a target of eight, adjust the count and finish the set. Watch shows the last matching set at the same weight when available, even after reordering exercises.

- Choose Bicep Curl, Lateral Raise, Front Raise or Triceps Kickback for calibrated Watch counting. Log Bodyweight Squats, Dumbbell Shoulder Presses and Single-Arm Dumbbell Rows manually. **Recalibrate** on Watch after a grip or wrist change to keep logging the same set.
- Open **Today → Exercise Guide** for original offline demonstrations with playback, pose controls and written cues. Open a synced set’s **Compare Rep Count** to compare raw Watch detections with an independent hand tally. [Exercise testing guide](Docs/EXERCISE-VALIDATION.md)
- Configure sets, reps and rest for a quick workout. The Watch gives a goal haptic and keeps counting. Tap **Done Set** when you put the weight down to start rest, even if you finished below your target. Skip rest, add 15 seconds, or start the next set when ready.
- Correct the count with minus and plus. Tap **Resume This Set** to return from rest. Use **Count Manually** during calibration or a set to switch to manual logging.
- Add weight in Quick Workout, a routine or a set. Choose kilograms or pounds and whether the weight is total or per hand. Use **Next Set Weight** during rest to change the upcoming set's load. Tap a set in iPhone **History** to correct its logged reps or weight after the workout.
- Tap **Repeat Workout** on the Watch to reuse the last finished session's exercise order, rep targets, rest and logged weights. The matching set from that session appears during the workout. Repeating works offline from the Watch's own history. Older workouts use the sets they recorded and the default rest.
- Tap **Save as Routine** in an iPhone workout's details to name and edit a session for future use on the Watch. The Today tab surfaces the latest workout and a matched improvement when your history supports one.
- See **Active calories** during a Watch workout, on iPhone Live and in the completed summary when Apple Health provides them. This is an Apple Watch estimate for the whole workout. Use the recorded weight and reps to compare individual sets. [How Apple Watch estimates calories](https://support.apple.com/en-us/105002)
- Set an optional **Heart Rate Alert** on the Watch before starting. Sustained readings above your selected bpm trigger one warning haptic and display a training reminder with a Pause Workout button. The alert is off by default. Ask a clinician about your exercise heart-rate target if you have a heart condition or take medication that affects your heart rate. [American Heart Association](https://www.heart.org/en/healthy-living/exercise-and-physical-activity/fitness-basics/target-heart-rates)
- Reopen the Watch app after an interruption to resume the recovered workout or finish it. A saved rest countdown restarts when you resume.
- Build and reorder routines on iPhone. The Watch keeps its last downloaded library and copies the selected routine before starting. If the exercise changes, it asks for the new calibration before tracking.
- Use **Dashboard**, **Live Workout**, **History**, **Progress** and **Routines** on iPhone. Charts use recorded workouts, with daily and weekly views and an exercise filter.
- In **Progress → Strength progress**, compare the best logged weight from each session at the same exercise, rep count and load basis. Pick a rep count or let MoveMatch use a comparable set. The chart shows up to eight matching sessions. You can also see rep changes at the same weight.
- Opt in to **Motion Insights** on Watch to see per-set estimates of wrist range, tempo, duration and partial arcs in iPhone workout details.

## Requirements

| Target | Minimum OS | Frameworks |
| --- | --- | --- |
| iPhone | iOS 17 | SwiftUI, WatchConnectivity, Charts |
| Apple Watch | watchOS 10 | SwiftUI, Core Motion, HealthKit, WatchConnectivity, WatchKit |
| Shared unit tests | macOS 14 or iOS 17 | Foundation, XCTest |

Open the committed `MoveMatch.xcodeproj` directly. XcodeGen is only needed when changing the Xcode project structure. The apps have no third-party runtime dependencies.

## Run on your devices

1. Open `MoveMatch.xcodeproj`. In **Signing & Capabilities** on both app targets, check your Apple Developer team and automatic signing. The Watch target needs a HealthKit-enabled development profile.
2. Connect and unlock your paired iPhone and Watch. Enable Developer Mode and select the physical devices in Xcode. Run **MoveMatch** on the iPhone, then **MoveMatchWatch** on the Watch. [Apple’s Device Hub guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)
3. Open **Live Workout** on the iPhone. On Watch configure a quick workout, or choose a routine after its iPhone status says **Available on Apple Watch**. Allow the desired Health permissions and do the two calibration poses.
4. Work through the [physical-device checklist](Docs/DEVICE-TESTING.md). **Sensor Debug** in the Watch Debug build shows gravity, acceleration, rotation and the detector phase. The [motion replay instructions](Docs/EXERCISE-VALIDATION.md#replay-an-actual-tracking-segment) explain how to capture an actual set for offline debugging.

## Build and test

```sh
swift test
xcodebuild -project MoveMatch.xcodeproj -list
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatch -showdestinations
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatchWatch -showdestinations
```

With those destinations installed, Xcode 27.3 can use the following examples.

```sh
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatch \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' \
  -parallel-testing-enabled NO test
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatchWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch SE 3 (40mm),OS=27.2' build
```

In a Watch simulator Debug build, use **Synthetic Demo** to exercise the curl detector and set controls. You can also launch with `--synthetic-demo` or `--synthetic-gym-demo` for a short two-set example. The synthetic session bypasses Apple Health, workout history and companion sync.

## Architecture and data

| Location | Responsibility |
| --- | --- |
| `Apps/Watch` | Workout UI, sensor capture, calibration and HealthKit session management |
| `Apps/iOS` | Activity dashboard, live view, workout details, charts and routine editor |
| `Apps/Shared` | WatchConnectivity, shared SwiftUI components and archive paths |
| `Sources/MoveMatchCore` | Exercise detectors, workout state, data models, persistence and analytics |
| `Tests/MoveMatchCoreTests` | Synthetic sensor traces, timers, migrations, analytics and local sync behavior |

The Watch owns the active workout. It writes the completed summary and pending delivery ID locally before sending. The phone writes the summary once by workout ID and then sends a receipt. History edits are saved on iPhone and queued back to Watch for future weight references. A separate, versioned routine catalog travels from iPhone to Watch and is acknowledged after saving. Existing workouts without set fields display as one recorded set. The normal workout flow keeps raw motion in memory. MoveMatch stores summaries and routines on the paired devices. [Learning guide](LEARNING.md) · [Privacy policy](Docs/PRIVACY.md)

## Validation and limitations

- Continuous lifts, partial movements and abrupt sensor jumps are covered by synthetic tests. Physical accuracy across wrists, grips and tempos still needs independently counted Watch trials. [Physical validation steps](Docs/EXERCISE-VALIDATION.md)
- The Watch senses one wrist. Grip rotation, loose fit, torso movement and exercises with similar wrist trajectories can cause missed or extra counts. Motion Insights describe wrist motion relative to your calibration.
- Allow Apple Health workout writing for Watch background runtime. A motion-only workout pauses when the app is backgrounded. The Watch checkpoints completed reps, set changes and rest state so they can be recovered after relaunch. A rep interrupted before detection may need to be logged manually.
- Live updates can be delayed or temporarily unavailable. The phone shows the last accepted snapshot while waiting. Queued workout delivery requires an actual paired device test. Update both apps together to exchange the new exercise and set data.
- Progress groups sessions by their local completion date. Exercise filters count that exercise’s repetitions. Frequency and duration describe full sessions that contained the selected exercise.
- Automatic exercise classification requires labeled Watch recordings and its own validation. [Engineering review](Docs/ENGINEERING-REVIEW.md) · [Machine learning roadmap](Docs/ML-ROADMAP.md)

## Inspiration

- **Gymatic Workout Tracker** inspired automatic repetition counting.
- **Watch Sensor Logger** inspired examining motion sensor signals during development.
- **Gentler Streak** inspired the presentation of workout and health metrics.
