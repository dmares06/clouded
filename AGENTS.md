# AGENTS.md

## Build And Verification

- This is a macOS Xcode app. Use `cloudapp/Cloud.xcodeproj` as the build project.
- The active scheme is `Cloud`; the only target is `Cloud`; configurations are `Debug` and `Release`.
- Do not use the root `Clouded.xcworkspace` for terminal builds right now. `xcodebuild -list -workspace Clouded.xcworkspace` currently fails with `not a workspace file`.
- Verify code changes with:

```sh
xcodebuild build -project cloudapp/Cloud.xcodeproj -scheme Cloud -configuration Debug -destination platform=macOS,arch=arm64 -derivedDataPath cloudapp/DerivedData CODE_SIGNING_ALLOWED=NO
```

- There is currently no test action configured for the `Cloud` scheme; `xcodebuild test` fails with `Scheme Cloud is not currently configured for the test action`.
- Until a test target is added, use the build command above plus any focused manual macOS smoke check relevant to the changed UI or app behavior.
- Keep build artifacts under `cloudapp/DerivedData`; that path is already ignored by git.
