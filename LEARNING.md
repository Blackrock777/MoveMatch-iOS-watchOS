# How MoveMatch works

The Watch captures its own exercise data and owns the active workout. The iPhone displays incoming state, stores completed workouts and manages routine editing.

```mermaid
flowchart LR
    Motion["Watch Core Motion"] --> Detect["Selected movement detector"]
    Detect --> Run["Watch workout and rest state"]
    Detect --> Stats["Optional motion insights"]
    Stats --> Run
    Health["Watch HealthKit session"] --> Run
    Run --> WatchUI["Watch display and haptics"]
    Run -->|Latest state| Link["WatchConnectivity"]
    Run -->|Finished summary| Archive["Watch workout file and queue"]
    Archive -->|Queued summary| Link
    Link -->|State and completed workouts| Phone["iPhone live view and history"]
    Phone -->|Receipt after save| Link
    Editor["iPhone routine editor"] -->|Versioned catalog| Link
    Link --> Download["Saved Watch routine library"]
    Download --> Run
```

## From wrist motion to a rep

An accelerometer measures linear acceleration. The raw signal includes gravity. A gyroscope measures angular velocity around the Watch’s axes. Core Motion combines sensor readings to return a gravity vector, user acceleration with gravity removed, attitude, rotation rate and sensor timestamps. The app samples at 40 Hz by default. During calibration, acceleration and rotation help it wait for a steady wrist before capturing each pose. [Apple’s guide to processed motion](https://developer.apple.com/documentation/coremotion/getting-processed-device-motion-data)

**Bicep Curl** calibrates an arm-down pose and a curled pose. It measures the three-dimensional angle between the current gravity vector and each captured pose. A low-pass filter smooths both distances. The detector follows bottom, rising, raised, falling and bottom, with distinct thresholds for entering and leaving an endpoint. The gyroscope estimates how each pose distance is changing to confirm motion toward the top and back toward the start. The wrist can take a curved path between the two poses.

**Lateral Raise and Triceps Kickback** share a tracker with distinct calibration ranges, target zones and return timing. It checks that gravity reaches both calibrated poses in three dimensions and that the gyroscope supports the travel on each leg. A continuous rep can reverse without a hold. Similar wrist rotations can imitate either exercise. The sensor observes the Watch’s motion, so calibration cannot isolate the shoulder or elbow.

**Front Raise** checks the same three-dimensional pose distances with a separate tracker tuned for a smooth change of direction. Both raise trackers and the kickback tracker check that changes in gravity direction are plausible given the adjacent gyroscope tilt rates before smoothing. This keeps a single implausible endpoint from promoting a partial rep. **Bodyweight Squat**, **Dumbbell Shoulder Press** and **Single-Arm Dumbbell Row** use manual logging and skip wrist calibration. The iPhone exercise guide draws original poses from joint positions. Workout summaries store raw sensor counts separately from logged counts for fully automatic sets. [Physical validation steps](Docs/EXERCISE-VALIDATION.md)

## From reps to sets

A `WorkoutBlock` gives one exercise, set count, rep target and rest duration. `WorkoutRun` turns those blocks into an ordered series. The goal gives one haptic per set. **Done Set** closes the current set with the logged reps and starts rest. Rest expiry makes the next set ready. **Resume This Set** reopens the current set. Exercise changes require calibration again.

**Count Manually** lets you skip calibration or switch during a set while keeping your logged reps. The mode stays active for consecutive sets of that exercise. A mixed sensor and manual set is excluded from automatic count comparisons because the sensor observed only part of it.

**Recalibrate** refreshes both poses within an active set. The previous reps and sensor count stay with the set. Wrist range and tempo estimates restart with the new reference poses.

Workout time uses device uptime, includes programmed rest and excludes explicit pauses. Rest uses the same monotonic clock, so a change to the device’s wall clock does not jump the countdown. The phone uses the Watch’s most recent deadline for the live countdown and shows the last received data when updates are delayed.

The Watch writes an atomic checkpoint as the workout progresses. It stores elapsed time and remaining rest as durations, so recovery works even if the device uptime has restarted. A restored workout opens paused. When HealthKit can recover the same session, MoveMatch reattaches to it. Otherwise the workout can continue in the foreground with local logging. The workout ID lets recovery recognize any summary that already reached history.

Optional set weight stores the amount, unit and whether that amount is total or per hand. **Next Set Weight** stores a separate override for the upcoming set through rest and recovery. A set's last-workout reference matches the exercise and the load basis when one was selected. Older workouts still open without a weight value.

The completed summary keeps the original set plan. **Repeat Workout** uses the actual logged weight at each set position while keeping the planned rep targets, order and rest. A new workout gets a new ID and a reference to the source session for showing the same set from last time. Earlier summaries recreate only the sets they recorded with the default rest. iPhone **Save as Routine** opens the same plan in the routine editor.

## What Motion Insights measure

The optional observer reads the detector’s progress without deciding whether a rep counts. It estimates the time from the first meaningful departure to the detector’s confirmed finish. The highest measured wrist angle splits that interval into up and down tempo. Per-set values include average range relative to calibration and the spread between the smallest and largest measured peak. An observed partial arc is a meaningful departure and return that stayed below the raise threshold. Noise, gaps and interrupted candidates are excluded where the observer can identify them.

These values use detector timing and sensor observations before any correction to logged repetitions. They do not measure joint angles or exercise form, and cannot assess injury risk or medical conditions. MoveMatch retains the aggregates only when Motion Insights is enabled. Raw samples are never stored by the production workout flow.

A Watch Debug build has an opt-in console recorder. It logs the two calibration poses, relative sample times, gravity, user acceleration and rotation rate when a segment ends. The Mac replay tool runs those samples through the same shared detector, so a missed rep can be reproduced without guessing what the wrist did. An independent tally and timestamps still establish what actually happened. [Capture and replay instructions](Docs/EXERCISE-VALIDATION.md#replay-an-actual-tracking-segment)

## HealthKit and independence

The Watch asks to write workouts and read heart rate and active energy. A traditional strength training session keeps the Watch workout active in the background when permissions allow. The builder provides available measurements and saves one HealthKit workout for the entire session, including routines with several exercises. A missing measurement displays as **Unavailable** because HealthKit does not disclose read denial. MoveMatch’s local summary holds its own set breakdown. [Apple’s workout-session guide](https://developer.apple.com/documentation/healthkit/running-workout-sessions)

Live snapshots include the builder’s cumulative active energy in kcal. The summary uses the final value after collection ends. This estimate covers the entire workout and is independent of the weight and rep entries. The optional snapshot field lets older phone and Watch builds keep exchanging messages. [Apple’s measurement guide](https://support.apple.com/en-us/105002)

The optional Watch heart-rate reminder uses the newest sample’s HealthKit timestamp. Above-limit samples must span at least eight seconds. Repeating the same timestamp during a calorie update cannot confirm an alert. The reminder clears when readings fall at least five bpm below the limit, after 20 seconds without a current sample, or on pause or finish. These intervals control the UI response to intermittent readings. The preference stays on the Watch. SwiftUI triggers one warning haptic when the banner first appears. Further above-limit readings keep that same banner active. MoveMatch also posts a VoiceOver announcement. [HealthKit sample times](https://developer.apple.com/documentation/healthkit/hkstatistics/mostrecentquantitydateinterval()) · [SwiftUI warning feedback](https://developer.apple.com/documentation/swiftui/sensoryfeedback/warning)

## Sync and local storage

- `sendMessage` provides immediate state when reachable. `updateApplicationContext` carries recent state with the set phase and rest deadline for later delivery. Sequence numbers prevent an earlier update reopening a finished workout.
- `transferUserInfo` queues individual summaries and receipts. The Watch writes the summary and pending ID in one atomic operation. The iPhone deduplicates by workout ID and acknowledges only after saving.
- The iPhone owns corrections to completed workouts. Each save increments the workout's correction revision, queues it for the Watch and updates the iPhone's History and Progress. The Watch applies newer revisions and includes the revision in its receipt. A delayed original or earlier edit cannot overwrite a newer correction. Sensor counts and Apple Health measurements are preserved.
- The phone’s latest routine catalog travels in the opposite direction using application context. The Watch ignores stale versions and acknowledges the version it has persisted. Routine updates do not alter a plan already selected for the current workout.
- The app stores a protected Codable archive in each device’s Application Support folder. Optional fields preserve older data. A legacy summary becomes a one-set breakdown when read. [Apple’s WatchConnectivity guide](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)

## Adding another exercise

First describe a specific variant, collect labelled physical traces and record confusable movements. Check what the wrist can observe and write test traces with invalid examples. Only then add another calibration profile and detector. See the [future exercise evaluation and ML roadmap](Docs/ML-ROADMAP.md).

## Comparing fixed weights

The One Pair builder creates ordinary workout blocks. A 6 kg pair means 6 kg total for a goblet squat using one dumbbell and 6 kg per hand for a floor press. The Watch looks for the same exercise and set number within that exercise, so moving rows earlier does not turn a second row set into a comparison with a squat. It compares normalized mass within one gram and keeps total and per-hand entries separate. Interrupted sessions and zero counts are excluded. Explicit Repeat Workout still compares against the chosen session.

Manual target entry only works on an empty, running manual set. The user can adjust the result before finishing. These entries never become sensor detections. See the [paired-device test](Docs/ONE-PAIR.md).

## Why fixed-weight progression uses two workouts

A total of 16 reps could be 8 and 8 or 10 and 6. Only the first pair meets both targets for two sets of eight. FixedWeightProgression checks individual sets from the two most recent matching, distinct, fully logged sessions. Two is a product rule for this prototype. It is not a physiological threshold. The choices use the user's recorded performance and never change their weight or save automatically.

An optional tempo field travels in the routine block, Watch checkpoint and saved plan. Legacy blocks decode with no cue. A three-second lowering instruction describes intent. Measured wrist motion, where available, remains separate. When replaying a workout, blocks with different tempo cues stay separate.
