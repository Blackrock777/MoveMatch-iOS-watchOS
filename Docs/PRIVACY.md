# MoveMatch privacy policy

MoveMatch is a fitness app that uses Apple Watch motion to calibrate wrist position and count repetitions for the selected exercise. Raw motion stays in memory on your Watch. MoveMatch shares the processed workout state and completed summaries with the iPhone paired to that Watch.

If you grant Apple Health access, MoveMatch reads heart rate and active energy for use during your workout and may save a completed strength-training workout to Apple Health. A MoveMatch summary contains the exercise, start and end times, duration, repetitions, goal status, and any available average heart rate and active energy. If you enable Motion Insights, it also stores estimated wrist-motion aggregates for the set. The app stores summaries and workout routines locally on the paired devices. MoveMatch has no account, ads, analytics or app-operated server and does not sell or share workout information with third parties.

You can change Apple Health permissions in the Health app. To remove MoveMatch’s local history, delete the app from both devices. Workouts already saved to Apple Health can be managed separately in Health. Apple Health’s own storage and sync follow your device settings.

The development build offers optional trace capture through an Xcode launch argument. If enabled, it writes one bounded set of wrist motion and calibration samples to the local Xcode console and a temporary file in the Watch app container. It excludes HealthKit values and account identifiers. The app does not sync these captures.

The Watch stores one local checkpoint with active set progress, recorded weights, timing and the captured calibration poses. After a successful save, it removes the checkpoint. Completed set weights sync as part of the workout summary.

If you choose to send feedback through TestFlight, Apple’s TestFlight feedback process applies. Avoid including screenshots that show health information you do not wish to share.
