# MoveMatch engineering review

**Judgment.** MoveMatch is a credible native gym logger and an early automatic rep counter. I would accept a controlled Academy demo with manual backup. I would reject a claim that the Watch can reliably count arbitrary gym movements. Missing an entire real set is a core product failure. Simulator tests can expose logic defects and protect fixes. They cannot establish accuracy on a person.

| Priority | Finding | Action and acceptance criterion |
| --- | --- | --- |
| P0 | A lap through the lateral raise or kickback detector could fail because it expected a held top and bottom. The original curl detector also required settling at the bottom of every rep. | Removed those repeated holds and added ten-rep synthetic sets at several tempos and sample rates. Confirm each exercise with independently labeled continuous sets on hardware. |
| P0 | A curl could count an arc with no corroborating gyroscope signal. A front raise could accept angular speed from an unrelated axis or the wrong direction. | Require signed gyroscope travel in the calibrated direction on both legs. Test passive reaching, grip changes, partial movements and back-to-back sets before relying on the changes in production. |
| P0 | Unavailable motion or a failed calibration could block a routine. | Added **Count Manually** in calibration and live workouts. Preserve logged reps and omit the automatic count comparison for a set that switched modes. Verify a mixed routine with the Watch disconnected from the iPhone. |
| P0 | There is no independent physical validation dataset. The test samples are generated, and the previous Watch report of zero detected front raises has no raw trace attached. | Added opt-in Debug capture and replay. Capture labeled Watch sets and match detection times to reference reps. Track misses, extra counts and zero-count sets separately. |
| P1 | The wrist sensor measures the Watch. Different shoulder and elbow movements can produce similar wrist arcs. Presses and rows may also move the hand with very little change in wrist angle. | Added shoulder press and single-arm row as manual exercises with guides and original animations. Keep automatic modes experimental until there is evidence for each movement and supported variant. |
| P1 | If the Watch process dies before the summary is written, the in-progress rep and set state is lost. HealthKit recovery closes the orphaned session. | Add an atomic active-workout checkpoint and reconcile it with HealthKit and the completed summary by workout ID. Test process termination during lifting, rest and finalization. |
| P1 | Paired-device delivery, denied HealthKit access and tracking with the screen down still require real hardware. | Run the [physical-device checklist](DEVICE-TESTING.md). Verify one completed record on both devices after disconnect, reconnect and relaunch. Apple requires paired hardware to test queued user-info transfers. [WatchConnectivity documentation](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:)) |

With the same generated ten-rep traces, the previous detectors counted 9 curls, 8 lateral raises and 9 kickbacks. The updated detectors count 10 in those cases. The previous front-raise detector also counted both of the intentionally mismatched gyro traces. The updated detector rejects both. These comparisons measure logic changes on generated inputs. The reported zero-count set on the physical Watch remains to be reproduced.

A physical curl trial returned zero while visiting both calibrated poses. A subsequent local trace showed that the wrist curved far away from the plane through the two poses. The original arm-plane check dropped the middle of those movements. Curl tracking now checks distance to each calibrated pose in three dimensions, with the gyroscope confirming signed travel. Synthetic regressions cover paths that pass far from the original plane and brief sensor outliers. A controlled paired-device retest matched the independent count and the synced iPhone summary. Accuracy across additional wrists, grips and tempos remains open.

## What other projects do

GitHub stars and license metadata were checked on December 16, 2026. Stars measure interest. Read the license and data provenance separately.

| Repository | Stars | What applies to MoveMatch |
| --- | ---: | --- |
| [Microsoft RecoFit dataset](https://github.com/microsoft/Exercise-Recognition-from-Wearable-Sensors) | 41 | Inertial recordings and an evaluation precedent. Device and placement differ. The [dataset license](https://github.com/microsoft/Exercise-Recognition-from-Wearable-Sensors/blob/main/LICENSE) has separate terms. No dataset was imported. |
| [aparande/workout-tracker](https://github.com/aparande/workout-tracker) | 4 | An example of calibrating movements on an Apple Watch. No license was identified, so it was reviewed as a reference. |
| [Core Motion Data Collector](https://github.com/ericfesta2/core-motion-data-collector) | 3 | MIT-licensed example of capturing motion to the Xcode console. MoveMatch implements its own bounded trace with the calibration poses and sensor timestamps needed for detector replay. |
| [CrossFit IMU motion analysis](https://github.com/Yasmine56/crossfit-imu-motion-analysis) | 1 | An example of separating exercise sessions for training. No license was identified, so it was reviewed as a reference. |
| [FitCounter](https://github.com/52BaranHaydar/FitCounter) | 0 | MIT-licensed repetition counter powered by camera and pose landmarks. It is a different sensor pipeline. |
| [Free Exercise DB](https://github.com/yuhonas/free-exercise-db) | 2,256 | An exercise catalog. Check the README’s photography provenance notes before reusing images. MoveMatch uses original diagrams. |

The implementation adds no third-party code, media, dependencies or model weights. Research on resistance-training wearables reports that shoulder presses can be hard to count when there is little wrist rotation. Apple’s activity classifier can classify windows of wrist IMU data. It requires labeled examples and a separate evaluation of rep counting. [LEAN resistance-training study](https://pmc.ncbi.nlm.nih.gov/articles/PMC10222347/) · [Apple’s activity classifier](https://developer.apple.com/documentation/createml/mlactivityclassifier)

## Evidence required before changing the product claim

1. Label full reps, partials and mistakes from real watches. Use both wrists across several people, sessions, tempos and supported Watch configurations. Save a separate holdout set before tuning thresholds.
2. Record expected and detected reps, exact-count-set rate, mean absolute error, frames with gaps and false counts per minute of rest. Align each detected timestamp to a reference rep so a false positive does not hide a miss.
3. Use a simple predeclared release gate. For example, require at least 90% exact ten-rep sets and no zero-count full sets in the controlled holdout, with false counts reported separately for idle and reaching. The numbers are proposal targets. They are not measured results.
4. Evaluate any classifier against manual selection with participant-level holdout. Use an unknown class and allow abstention. Report the confusion matrix, latency and Watch battery cost before deployment. [ML roadmap](ML-ROADMAP.md)
