# MoveMatch project overview

**Kapil Jeswani · Apple Developer Academy Challenge 3 · December 2026**

## The idea

During a strength workout, counting reps, starting a rest timer and remembering the last set compete for attention. I wanted to use the Apple Watch already on my wrist to count supported movements and keep the last workout close at hand. The iPhone would give me space to review what I did and plan the next session.

My learning goal was to turn wrist motion into a rep counter I could test on a physical Watch. I took inspiration from Gymatic Workout Tracker’s automatic counting, Watch Sensor Logger’s motion recording and Gentler Streak’s presentation of workout and health metrics.

## What I built

| On Apple Watch | On iPhone |
| --- | --- |
| Calibrate two poses and count curls, lateral raises, front raises and kickbacks. Log squats, shoulder presses and rows manually. | Follow an active session when connected and review synced workouts afterward. |
| Correct a count, recalibrate during a set, and tap **Done Set** to start rest. Change the upcoming weight during rest. | Correct logged weights and reps or save a completed session as a reusable routine. |
| Repeat the last finished workout from local history and see what you logged for the matching set. | Compare weight at the same rep count or reps at the same weight. |

Core Motion supplies wrist motion to the rep detectors. HealthKit supplies heart rate and estimated active energy when available and handles Apple Health workout saving. WatchConnectivity syncs summaries and routines between devices. The Watch can log a workout when the phone is out of reach.

## What it looks like

![MoveMatch Bento board showing the app icon, inspiration apps, a rep counter, iPhone exercise list, Apple Watch workout screen, and a TestFlight QR code](movematch-bento.png)

The iPhone screenshot shows the exercise library and its counting modes. The Watch screenshot shows the workout screen with simulator motion. The larger rep counter on the left illustrates how reps, sets and rest fit together.

## What I verified

The December 21 development build passed 86 automated tests, including cases where a bad motion sample previously turned a partial raise or kickback into a counted rep. These tests cover known failure cases. Independently counted sets on physical Watches are still needed to measure accuracy across different wrists, grips and tempos.

[Source code](https://github.com/Blackrock777/MoveMatch-iOS-watchOS) · [TestFlight beta, listed as MoveCatch](https://testflight.apple.com/join/7uNKxnfq)
