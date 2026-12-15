# Physical-device test checklist

Do this with a paired iPhone and Apple Watch. Use a Debug build to inspect sensors and a Release or internal TestFlight build for a final pass. For the background tests, stop the Xcode debugger and launch MoveMatch from the physical devices. A debugger can affect whether watchOS suspends an app. [Apple’s WatchConnectivity testing guidance](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)

| Check | How to test | Expected result |
| --- | --- | --- |
| Pair and install | Confirm Developer Mode on both devices. Run the iPhone scheme, then the Watch scheme on the paired Watch. | MoveMatch opens from both Home Screens. |
| Health permissions | Open the Watch app and select **Start Workout**. Allow workouts, heart rate and active energy. | The authorization sheet describes each requested use and calibration follows. |
| Calibration | Wear the Watch snugly. Stand upright, elbow by your side and palm forward. Capture the down pose, then curl the wrist toward the shoulder with a steady wrist and capture the raised pose. Return to the down pose and begin. | Both holds complete. A shaky or too-small calibration asks for another attempt. Calibration movements do not count as reps. |
| Ten counted curls | Have an observer count 10 controlled curls, about a second up and a second down with a brief full return. | Compare the detected count with 10 and record the result. The target for a controlled set is 10, pending hardware validation. |
| False positives | Add wrist shakes, half curls and unrelated arm movements between sets. Try different tempos and both wrists with fresh calibration. | Record false counts and misses. A half curl or long pause at the top should not produce a rep. |
| Watch pause and resume | Pause halfway through a curl. Move while paused. Resume, return fully to the bottom and perform a full curl. | Count and elapsed time freeze during pause. An incomplete motion from before the pause is not counted. |
| Live metrics and haptic | Check the Watch timer and heart rate. Continue to the target, then perform an extra rep. | Time and available heart rate update. Exactly one goal haptic occurs. The goal does not end the workout. |
| iPhone live view | Open **Live Workout** on iPhone while performing curls. Pause and resume on Watch. | iPhone reflects the current count, goal, time, available heart rate and state. |
| Watch independence and reconnection | Close the iPhone app, then power off the iPhone or put it out of range. Keep exercising on Watch. With Health access granted, lower the wrist and raise it again. | Watch tracking continues. After reconnection, the iPhone catches up with the current state. When the live view is open but the Watch is out of reach, it identifies delayed data and shows the last received time. |
| Finish while offline | Finish on Watch with the iPhone out of range. Relaunch the Watch app before reconnecting. Bring the phone back and open both apps. | Watch saves the summary first. iPhone eventually shows one matching history entry, and the Watch clears its pending receipt. Apple controls delivery timing. |
| Finish and verify Apple Health | Open the finished workout in Health or Fitness. Check the duration and any available averages. | Exactly one strength workout is saved for the run. Paused time is excluded from the MoveMatch duration. Missing measurements show **Unavailable**. |
| Relaunch history | Force quit and reopen the iPhone app. Disconnect and reconnect again. | The history row, timestamps and count survive. A delayed or retried transfer creates no duplicates. |
| Permission denied | In Apple Health, revoke heart-rate read access and retry. Then disable sharing workouts and repeat. | Missing measurements show **Unavailable**. With workout write access disabled, foreground motion tracking remains available and pauses when backgrounded. |
| Accessibility | Turn on VoiceOver and increase text size on both devices. Try goal selection, calibration, Pause/Resume and Finish. | VoiceOver reads the rep count, goal and controls. You can scroll to all controls and read key values. |

Record model, OS version, wrist, strap fit, rep target, manual count, detected count and notes. Repeat at least three controlled sets before reporting accuracy to mentors or external testers. Keep real health readings and identifying information out of GitHub.

| Date / device | Wrist and setup | Manual reps | Detected reps | False counts, misses and notes |
| --- | --- | ---: | ---: | --- |
| | | | | |

If the count differs, use **Sensor Debug** to compare arc progress at the bottom and top and check whether the detector falls out of the calibrated plane. Adjust one threshold at a time and repeat the same test. Changes apply for the current app run, and the next start of sensor collection uses the selected sample rate.
