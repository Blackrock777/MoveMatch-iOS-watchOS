# Exercise guides and count validation

Open **Today → Exercise Guide** on iPhone. Each movement has an offline illustration with Play, Pause, start and end poses, and a scrubber. The drawings are original MoveMatch vector animations. The app uses its own illustrations and coaching text.

| Movement | How it is logged | What to check on a physical Watch |
| --- | --- | --- |
| Bicep curl | Calibrated curl detector | Full curls on the Watch wrist, partial curls, taking hold of a dumbbell and switching grips |
| Lateral raise | Calibrated sideways arc | Raise to the side, repeat with new calibration on the other wrist, and try a forward reach during a separate control trial |
| Front raise | Calibrated forward arc | Start at the thigh, raise forward, and return fully. Test each wrist and try a partial raise during a separate control trial |
| Triceps kickback | Calibrated elbow-extension arc | Keep the working upper arm steady and use the Watch wrist. Vary pace, then try changing the upper-arm angle during a separate control trial |
| Bodyweight squat | Log target or adjust manually | Confirm the count, set goals, rest and routine transitions while logging manually |
| Dumbbell shoulder press | Log target or adjust manually | Confirm manual counting and notes in the iPhone exercise guide |
| Single-arm dumbbell row | Log target or adjust manually | Use a separate set for each side. Check exercise history and routine transitions |
| Goblet squat | Manual | Check the single dumbbell is logged as total weight |
| Dumbbell floor press | Manual | Check the load per hand and a below-target set |
| Bent-over dumbbell row | Manual | Verify a separate history from the single-arm row |

The motion exercises compare gravity with both calibrated poses in three dimensions. The gyroscope must support movement toward the raised pose and back toward the start. Each exercise has its own pose thresholds and timing, and a curved wrist path can still qualify. Select the intended exercise manually. Similar wrist trajectories can register as the chosen movement. The squat, shoulder press and row use manual logging where wrist orientation gives insufficient evidence about the movement.

Start with three independently counted repetitions. Hold each pose steady during calibration. During the set, move continuously and return to the start on each rep. Try partial reps and ordinary reaching in a separate set. The detectors skip isolated bad samples and discard a candidate if usable motion is absent for more than 200 ms.

## Compare detections on hardware

The raises and kickback reject gravity jumps that would require more tilt than the gyroscope samples support. The regression case produces an extra rep with the earlier code at 25, 40 and 50 Hz. This result is from generated motion. Repeat the physical trials before making an accuracy claim for any exercise.

1. Put the Watch on the arm doing the movement. Use one set and calibrate with the same wrist orientation you plan to use for the set.
2. Have someone else tally 10 completed reps, or tally them independently while avoiding the on-screen count. Wait for the Watch to show the lift cue before the first rep. Aim for continuous movement at your usual pace. Finish and let the workout sync.
3. On iPhone, open **History → workout → Set breakdown → Compare Rep Count**. Enter the hand tally. The comparison uses the uncorrected Watch detections. Earlier recorded sets lack that sensor field.
4. Repeat for each applicable wrist at two comfortable tempos. In separate sessions, log partial movements and ordinary reaching as a reference count of zero. Record the watch model, exercise, pace, reference count, detected count and difference. Exact-count sets, absolute rep error and false counts during the zero-rep trials measure different failure modes.
5. Keep each result with its trial conditions. This compares counts per set and cannot reveal the offsetting case where one rep was missed and an unrelated movement was counted.

## Replay an actual tracking segment

1. Run the **MoveMatchWatch** Debug scheme on your physical Watch from Xcode. Temporarily add `--record-motion-trace` under **Edit Scheme → Run → Arguments Passed On Launch**. Keep the default curl thresholds for comparable replay.
2. Calibrate, complete the set and finish it. You can also pause to end the capture. The Debug build records the first tracking segment after launch, up to 4,500 samples. It prints a block from `MMTRACE,begin-v1` through `MMTRACE,end` and creates `tmp/MoveMatch.motiontrace` in the Watch app container. You can retrieve the file locally with `xcrun devicectl device copy from` if the console is unavailable.
3. Copy the full block into a local file ending in `.motiontrace`, which Git ignores. The log contains the exercise, calibration poses and wrist sensor samples. Keep it on your development devices. Remove the launch argument after the trial.
4. Run `swift run MoveMatchReplay /path/to/your.motiontrace` from the repository. Compare the detection times with an independent rep tally or time annotations. Each segment starts its clock at its first sample and replays with the detector in the current checkout.

Use **Recalibrate** after changing the grip or moving the Watch. Use **Count Manually** when you want to log the rest of the set yourself. Both actions preserve the logged count. Sets switched to manual are omitted from automatic count comparisons because the sensor only observed part of the set.

## References

- The Apple Watch activity recognition repository illustrates a labeled wrist IMU collection workflow. Its exercise results are specific to its dataset. [Apple Watch Activity Recognition on GitHub](https://github.com/nthPerson/Apple_Watch_Activity_Recognition)
- RecoFit uses segmented forearm motion recordings with independently labelled exercise periods and rep counts. Its reported accuracy applies to its hardware and evaluation. LEAN illustrates how motion recorded at the wrist can differ between a lateral raise and shoulder press. [RecoFit dataset on GitHub](https://github.com/microsoft/Exercise-Recognition-from-Wearable-Sensors) · [LEAN study](https://pmc.ncbi.nlm.nih.gov/articles/PMC10222347/)
- The engineering review documents the checked code and dataset references, their star counts and the changes made in MoveMatch. [Engineering review](ENGINEERING-REVIEW.md)
- The Free Exercise DB README flags separate provenance for exercise photography. MoveMatch’s animations have no dependency on that image collection. [Free Exercise DB on GitHub](https://github.com/yuhonas/free-exercise-db#copyright-and-license)
- Exercise cue references. [ACE Bodyweight Squat](https://www.acefitness.org/resources/everyone/exercise-library/135/bodyweight-squat/) · [ACE exercise library](https://www.acefitness.org/resources/everyone/exercise-library/) · [NSCA Basics of Strength and Conditioning](https://www.nsca.com/contentassets/116c55d64e1343d2b264e05aaf158a91/basics_of_strength_and_conditioning_manual.pdf)

Guide references for the new illustrations include [ACE goblet squat](https://www.acefitness.org/resources/everyone/exercise-library/362/goblet-squat/), [Muscle & Strength floor press](https://www.muscleandstrength.com/exercises/dumbbell-floor-press.html) and [Mayo Clinic bent-over row](https://www.mayoclinic.org/healthy-lifestyle/fitness/multimedia/bent-over-row/vid-20084680).
