# AGENTS.md

## Build And Verification

- This is a macOS Xcode app. Use `cloudapp/Cloud.xcodeproj` as the build project.
- The active scheme is `Cloud`; the only target is `Cloud`; configurations are `Debug` and `Release`.
- Do not use the root `Clouded.xcworkspace` for terminal builds right now. `xcodebuild -list -workspace Clouded.xcworkspace` currently fails with `not a workspace file`.
- Verify code changes with:

```sh
xcodebuild build -project cloudapp/Cloud.xcodeproj -scheme Cloud -configuration Debug -destination platform=macOS,arch=arm64 -derivedDataPath cloudapp/DerivedData CODE_SIGNING_ALLOWED=NO
```

- The Mac `Cloud` scheme has no test action. Unit tests live in `cloudapp/Tests` (target `CloudedTests`) and run through the iPhone scheme on a simulator:

```sh
xcodebuild test -project cloudapp/Cloud.xcodeproj -scheme CloudedMobile -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath cloudapp/DerivedData -only-testing:CloudedTests
```

- `CloudedTests` compiles the `Shared`, `MobileShared` and `Tests` folders directly (no host app), so anything testable belongs in `Shared` or `MobileShared`, not in a view.
- To run the iPhone app in a simulator, build the `CloudedMobile` scheme *with* code signing. `CODE_SIGNING_ALLOWED=NO` strips the iCloud entitlement and the app crashes at launch.
- Verify changes with the Mac build above, the unit tests, and a focused manual smoke check of the changed UI.
- Keep build artifacts under `cloudapp/DerivedData`; that path is already ignored by git.
