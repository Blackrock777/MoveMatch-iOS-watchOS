# Exercise guides and count validation

Open **Today → Exercise Guide** on iPhone. Each movement has an offline illustration with Play, Pause, start and end poses, and a scrubber. The drawings are original MoveMatch vector animations. The app uses its own illustrations and coaching text.

| Movement | How it is logged | What to check on a physical Watch |
| --- | --- | --- |
| Bicep curl | Original calibrated curl detector | Full curls on the Watch wrist, partial curls, taking hold of a dumbbell and switching grips |
| Lateral raise | Experimental calibrated sideways arc | Raise to the side, repeat with new calibration on the other wrist, and try a forward reach during a separate control trial |
| Front raise | Experimental calibrated forward arc | Start at the thigh, raise forward, and return fully. Test each wrist and try a partial raise during a separate control trial |
| Triceps kickback | Experimental calibrated elbow-extension arc | Keep the working upper arm steady and use the Watch wrist. Vary pace, then try changing the upper-arm angle during a separate control trial |
| Bodyweight squat | Tap **Add Rep** on Watch | Confirm the count, set goals, rest and routine transitions while logging manually |

The front raise, lateral raise and kickback use calibrated gravity and gyroscope measurements. Front raises count a continuous lift and return. Lateral raises and kickbacks still look for a short hold at the top. Select the intended exercise manually. Similar wrist trajectories can register as the chosen movement. The squat uses manual logging because wrist position alone gives insufficient evidence about knee and hip movement.

## Compare detections on hardware

1. Put the Watch on the arm doing the movement. Use one set with a goal above the reference count so a target-triggered rest cannot cut off the trial. Calibrate with the same wrist orientation you plan to use for the set.
2. Have someone else tally 10 completed reps, or tally them independently while avoiding the on-screen count. On front raises, check that the Watch says **Lift straight ahead** before the first rep. Aim for continuous movement at your usual pace. Finish and let the workout sync.
3. On iPhone, open **History → workout → Set breakdown → Compare Rep Count**. Enter the hand tally. The comparison uses the uncorrected Watch detections. Earlier recorded sets lack that sensor field.
4. Repeat for each applicable wrist at two comfortable tempos. In separate sessions, log partial movements and ordinary reaching as a reference count of zero. Record the watch model, exercise, pace, reference count, detected count and difference. Exact-count sets, absolute rep error and false counts during the zero-rep trials measure different failure modes.
5. Keep each result with its trial conditions. This compares counts per set and cannot reveal the offsetting case where one rep was missed and an unrelated movement was counted.

## References

- The Apple Watch activity recognition repository illustrates a labeled wrist IMU collection workflow. Its exercise results are specific to its dataset. [Apple Watch Activity Recognition on GitHub](https://github.com/nthPerson/Apple_Watch_Activity_Recognition)
- The rep counter repository is a reference for how other Watch apps approach wrist motion and rep counting. MoveMatch uses its own implementation. [repcounter on GitHub](https://github.com/Aggarwal-Acharya/repcounter)
- The Free Exercise DB README flags separate provenance for exercise photography. MoveMatch’s animations have no dependency on that image collection. [Free Exercise DB on GitHub](https://github.com/yuhonas/free-exercise-db#copyright-and-license)
- Exercise cue references. [ACE Bodyweight Squat](https://www.acefitness.org/resources/everyone/exercise-library/135/bodyweight-squat/) · [ACE exercise library](https://www.acefitness.org/resources/everyone/exercise-library/) · [NSCA Basics of Strength and Conditioning](https://www.nsca.com/contentassets/116c55d64e1343d2b264e05aaf158a91/basics_of_strength_and_conditioning_manual.pdf)
