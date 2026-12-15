# How MoveMatch works

MoveMatch runs most of its logic on the Watch. Its iPhone app shows the Watch’s progress and stores the workouts it receives.

## Architecture and data flow

```mermaid
flowchart LR
    Motion["Core Motion on Watch"] --> Detector["Calibrated curl detector"]
    Detector --> Model["Watch workout view model"]
    Health["HealthKit workout session"] --> Model
    Model --> WatchUI["Watch display and goal haptic"]
    Model -->|Live snapshot| Link["WatchConnectivity"]
    Model -->|Finished summary| WatchJSON["Watch JSON archive and sync queue"]
    WatchJSON -->|Queued summary| Link
    Link --> Phone["iPhone view model"]
    Phone --> PhoneUI["Dashboard, Live Workout and History"]
    Phone -->|Save by workout ID| PhoneJSON["iPhone JSON archive"]
    PhoneJSON -->|Receipt after save| Link
    Link -->|Clear pending delivery| WatchJSON
```

### How the Watch app runs

The Xcode project has one iPhone target and one Watch app target. The iPhone build embeds the Watch app, with matching identifiers that identify the companion relationship. The Watch app has its own process and can start a workout while the phone app is closed. SwiftUI views observe their local view model. Framework delegate events return to the main actor before they change view state. [Apple’s watchOS project setup](https://developer.apple.com/documentation/watchos-apps/setting-up-a-watchos-project)

### What the motion sensors measure

An accelerometer can sense linear motion along three directions. Its raw measurement includes the effect of gravity. A gyroscope reports how fast the device rotates about three axes in radians per second. It responds when you turn your wrist, even if you are standing still.

Core Motion combines sensor readings into processed device-motion frames. A frame includes user acceleration with gravity removed, a gravity vector in Watch coordinates, rotation rate, attitude and a monotonic sensor timestamp. MoveMatch starts at 40 samples per second. During pose capture it uses acceleration and rotation rate to reject motion. The curl detector follows the changing gravity direction. The debug screen shows the processed readings including roll, pitch and yaw. [Apple’s guide to processed motion](https://developer.apple.com/documentation/coremotion/getting-processed-device-motion-data)

### How a curl becomes one rep

1. Hold the arm-down pose and then your raised curl pose. Each capture requires about three quarters of a second of steadiness. Together the two gravity directions define an arc in the wearer’s Watch coordinates.
2. On each sample, project gravity onto the plane of the calibrated arc. The signed angle along that plane tells the detector how far the wrist has moved. The app rejects samples far outside the learned plane. This is a wrist-motion proxy for the curl, rather than a direct measurement of elbow angle.
3. Smooth the angle with a time-based low-pass filter. The smoothing interval is in seconds so the detector behaves similarly at 25 and 50 Hz.
4. The detector first waits for a stable bottom pose. It then follows **bottom → rising → raised → falling → bottom**. To finish a rep, the wrist must reach the raised threshold, clear a lower threshold on the way down and settle near the bottom.
5. Different thresholds for entering and leaving a pose provide hysteresis. Minimum leg and rep times, an overall timeout, a short cooldown and a reset on sample gaps help reject noise and interrupted movements. Pausing discards any unfinished rep and resuming requires returning to the bottom.

The calibration adapts to how the Watch sits on your wrist. It assumes your curl follows roughly the same plane from rep to rep. Similar wrist rotations can produce a similar trace, which is why the physical test includes half reps and other movements.

### How Apple Health fits in

`HKHealthStore` asks to write workouts and read heart rate and active energy. A Watch `HKWorkoutSession` with the traditional strength training activity keeps the Watch workout active, including when you lower your wrist. Its `HKLiveWorkoutBuilder` receives samples. The app reads available statistics and uses an independent, pause-aware elapsed timer. If HealthKit withholds a reading, the app leaves it empty. Apple does not reveal whether read permission was denied, so missing values are labelled **Unavailable**.

Finishing stops the workout activity. After the session reports it has stopped, the live builder ends collection and saves the workout once. The service ends the HealthKit session when the builder finishes. MoveMatch’s own summary also contains fields such as the number of curl repetitions. [Apple’s HealthKit workout guide](https://developer.apple.com/documentation/healthkit/running-workout-sessions)

### How the phone catches up

`sendMessage` sends recent progress immediately when the counterpart is reachable. `updateApplicationContext` stores the latest state for later delivery. `transferUserInfo` queues each completed workout and its eventual receipt. A sequence number orders snapshots for the same workout. For different workouts the phone compares start dates. The phone keeps received summaries by UUID, so a retry never adds a second history row. [Apple’s WatchConnectivity guide](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)

### How local storage works

Each app uses its Application Support directory and a Codable JSON file. The Watch saves a summary and its pending ID together in a single atomic write, so it can retry delivery after relaunch. The phone sends a receipt only after its local write succeeds. MoveMatch applies file protection and excludes its own archive directory from device backups. The HealthKit workout remains subject to your Apple Health settings. [Apple’s guide to protecting HealthKit data](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)

## What to show your mentors

1. Start on the Watch. Explain the two calibration poses, then perform one slow curl. Show why the rep count changes on the way back down.
2. Open **Sensor Debug** in a Debug build. Point out which values change as you bend your arm and which values show wrist movement during the still poses.
3. Walk through `CurlDetector.ingest` and one synthetic test. Explain hysteresis and why a synthetic test cannot measure accuracy on a person.
4. Close or disconnect the iPhone during a set. Finish on Watch and reconnect. Show the single saved history record and explain why the pending summary survives a failed or delayed transfer.
5. Present a small result table with counted reps versus detected reps, the Watch model and fit, and any conditions that caused misses or extra counts. Use the [device testing sheet](Docs/DEVICE-TESTING.md).
