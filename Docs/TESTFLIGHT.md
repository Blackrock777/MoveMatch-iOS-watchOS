# TestFlight and distribution

## Build configuration

| Setting | Value |
| --- | --- |
| iPhone bundle ID | `com.kapiljeswani.movematch` |
| Watch bundle ID | `com.kapiljeswani.movematch.watchkitapp` |
| Version and build | 1.0 (1) |
| Signing | Automatic, team `957CG47R75` |
| Archive scheme | `MoveMatch` |
| Embedded Watch app | `Watch/MoveMatchWatch.app` |

Both targets have original 1024 × 1024 app icons, a matching version/build number and a privacy manifest. The Watch includes motion and HealthKit purpose strings, the HealthKit entitlement, workout processing and audio background modes, and its iPhone companion identifier. Release builds exclude Sensor Debug and Synthetic Demo.

## Resolve signing and test devices first

The signed archive attempt found only a wildcard provisioning profile for the Watch target. That profile lacks `com.apple.developer.healthkit`. The unsigned Release archive compiled with the embedded Watch app and cannot be uploaded.

1. In Xcode Settings → Accounts, confirm the listed team is the intended Apple Developer Program team.
2. In **Signing & Capabilities**, select that team and **Automatically manage signing** for both targets. Let Xcode register their explicit App IDs and generate matching profiles. If automatic signing cannot enable HealthKit, enable it for the **Watch App ID** in Certificates, Identifiers & Profiles, then refresh provisioning. If the IDs need to change, update `MOVEMATCH_BUNDLE_ID` in `project.yml` and regenerate. The Watch ID and its companion key derive from that setting.
3. Install on the paired physical devices and complete [DEVICE-TESTING.md](DEVICE-TESTING.md).

After you authorize Xcode to create or update the project’s signing resources, you can allow provisioning from the command line as well.

```sh
xcodebuild -project MoveMatch.xcodeproj -scheme MoveMatch \
  -destination 'generic/platform=iOS' \
  -archivePath DerivedData/MoveMatch.xcarchive \
  -allowProvisioningUpdates archive
```

## Archive, upload and submit for external review

- [ ] Create or confirm the **MoveMatch** iOS App Store Connect record for the iPhone bundle ID. The iOS archive includes its Watch companion.
- [ ] Publish the [privacy policy](PRIVACY.md) at a public HTTPS URL you control. Add a support contact and enter that URL under **App Privacy**. Set `MOVEMATCH_PRIVACY_POLICY_URL` in `project.yml` and regenerate so the Dashboard’s Privacy screen also links to it. Review the privacy answers against the exact release build. [App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/)
- [ ] Choose the **MoveMatch** scheme and **Any iOS Device**. Select **Product → Archive**. Confirm that Organizer lists the release and the archive contains its Watch app.
- [ ] Use **Distribute App** in Organizer and choose the App Store Connect/TestFlight upload workflow. Resolve validation and export compliance questions for the actual build, then wait for processing. Increment the build number for each replacement upload. [Apple’s upload guide](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
- [ ] Set up a small internal TestFlight group first. Verify installation of both targets and repeat the paired-device checklist on the uploaded build.
- [ ] Fill in the beta description, What to Test, a feedback email, and the review contact fields. Add the build to an external group and submit it for **TestFlight App Review** when ready. Wait for approval before inviting external testers. [Apple’s external-testing guide](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)

## Beta description

> MoveMatch counts controlled bicep curls on Apple Watch. Set a rep goal, calibrate two wrist positions, and track your reps and workout time. With Apple Health access, you can see available heart rate and active energy from the workout. The iPhone shows live progress when reachable and keeps your workout history.

## What to Test

> Install MoveMatch on your iPhone and paired Apple Watch. Open Live Workout on the iPhone. Start Bicep Curl on the Watch, allow the Health permissions you want to test, and follow the two calibration poses. Perform ten controlled curls and compare the Watch count with your manual count. Try Pause and Resume, check the goal haptic, and finish on the Watch. Run another set with the iPhone out of range, then reconnect and check that one workout appears in History and survives relaunch. In feedback, include the device models and OS versions, manual and detected counts, and the steps that reproduced any issue.

## Beta review notes

A paired Apple Watch is required to exercise workout tracking. No account or login is required. Start and finish on Apple Watch. The iPhone shows live progress and history after a Watch workout. Workout and health measurements depend on device availability and the tester’s Health permissions.
