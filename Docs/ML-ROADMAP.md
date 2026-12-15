# Future exercise recognition

The current release uses manual exercise selection and exercise-specific rules. There is no trained classifier in this project. A classifier is useful only if it can distinguish movements on previously unseen people and devices.

## What to validate first

| Exercise | What the wrist can observe | What to measure before expanding support |
| --- | --- | --- |
| Bicep curl | A repeatable rotation relative to gravity for upright curls with a steady wrist | Count accuracy across grip, wrist, pace and strap fit. Include partial curls and routine transitions. |
| Lateral raise | A calibrated sideways wrist tilt plus gyroscope direction and distance | Compare with forward raises, reaching sideways and wrist turns. Validate seated and standing cases separately. |
| Overhead triceps extension | Some overhead extensions rotate the forearm substantially. Kickbacks use a different starting pose and path. | Validate this as a separate movement from the existing experimental kickback. Compare with presses, curls and adjusting equipment. Capture the full return before deciding on a detector. |
| Shoulder press | A press can involve vertical translation with little wrist tilt. Acceleration changes around reversal and may resemble other reaching motions. | Try one press variant under observation. Check whether a repeatable wrist signal separates it from overhead extensions and unrelated reaching across users. |

A Watch’s orientation and acceleration describe the wrist. They cannot directly observe the range or load at a joint. [Apple’s Core Motion guide](https://developer.apple.com/documentation/coremotion/getting-processed-device-motion-data)

## Collect and label a local dataset

1. Build a separate, opt-in developer recorder around the existing Core Motion service. Capture monotonic timestamps, gravity, user acceleration and rotation rate at a known sampling rate. Use relative attitude only if it improves held-out performance and can be reproduced during inference.
2. Keep the recordings on the watch, paired phone or development Mac. Use a research identifier and note wrist side, Watch orientation, placement, device model and session identifier. Exclude HealthKit readings and personal identifiers. Keep recordings out of Git and provide a way to delete them.
3. Record guided sets of one variant at a time across multiple sessions, people, tempos and wrists. Include idle, rest, going to the starting pose, half reps and confusable movements. Keep recordings in separate files so windows from one set can stay in the same split.
4. Label exercise spans with timestamps from an observer or a controlled annotation workflow. If testing rep counts, label rep starts and ends independently of the app’s detector. Put ambiguous intervals in an unknown or transition class. [Apple’s annotated activity data sources](https://developer.apple.com/documentation/createml/mlactivityclassifier/datasource)

## Train and evaluate on the Mac

1. Align sample intervals, reject large gaps and apply identical preprocessing during training and playback. Compare a compact Create ML activity classifier to the rule-based detector and simpler motion features. Start with windows long enough to contain part of a rep, then tune the window length and overlap on the validation data. [Apple’s activity classifier](https://developer.apple.com/documentation/createml/mlactivityclassifier)
2. Split by participant for the final test and use distinct sessions in validation. Never split overlapping windows from one recording across train and test. Freeze class definitions and confidence thresholds before running the held-out evaluation.
3. Report class precision and recall, confusion matrix, macro F1, false detections per idle minute, time to recognize an exercise and counting error against manual labels. Review individual wrists and devices as well as overall results. Advance when results improve on manual selection in the intended use case and false detections during rests are acceptable. [Apple’s classifier evaluation API](https://developer.apple.com/documentation/createml/mlactivityclassifier/evaluation(on:featurecolumns:labelcolumn:recordingfilecolumn:))
4. Include idle and unknown in the confidence policy. A transition that resembles several exercises should keep the selected exercise or ask the user to confirm.

## Integrate a validated model on watchOS

Export the trained Core ML model and include it in the Watch target. Use the same feature units, axes and sampling interval as the dataset. Run predictions over a bounded window off the UI update path, and profile CPU, memory, battery and inference latency on the oldest supported Watch. Start with an optional suggestion before a set. Keep the user’s selection authoritative and retain the independent repetition detectors. Test manual fallback for low confidence, interrupted motion and unsupported devices before enabling suggestions by default. [Apple’s Core ML integration guide](https://developer.apple.com/documentation/coreml/integrating-a-core-ml-model-into-your-app)
