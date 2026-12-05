# SDK spec

What every SDK must do, written once: the values, the shared texts and the test vectors that the back office and each SDK check themselves against. The rules are in the [appendix of the contract](../docs/contract.md#appendix-sdk-rules); a rule changes there and here first, then the suites fail until each side follows.

Only invented data lives here: no customer, no real email, no real key.

## Files and their readers

| File | What it holds | Pest | `flutter test` | Web module tests | Android SDK (JUnit) | iOS SDK (Swift) |
|---|---|---|---|---|---|---|
| `limits.json` | The limits and delays of the SDKs | Form and video limits | All | Form, video, diagnostics, sent reports | All | All |
| `texts.json` | The texts several SDKs, or the back office, show | `SdkDefaultTextsTest` checks every copy | | | | |
| `payloads/` | A payload of each platform, as the SDKs send it, with an example `context.sdk` that each suite replaces with its own | Accepted | Written by the plugin | Written by the module | Written by the SDK | Written by the SDK |
| `payloads/released/` | The payload of each published version of an SDK, `<sdk>-<version>.json`, written by that version and never edited | Accepted forever | | | | |
| `vectors/payload.json` | How the fields the user typed are written | Accepted and kept | Yes | Yes | Yes | Yes |
| `vectors/truncation.json` | How a diagnostic text over its limit is cut | Kept as cut, accepted uncut | Yes | No, see below | Yes | Yes |
| `vectors/form-rules.json` | Which fields the form lets through | Accepted or refused | Yes | No, see below | Yes | Yes |
| `vectors/retry.json` | What a queue does after each answer | | Yes | No queue | Yes | Yes |
| `vectors/queue.json` | How long and how many reports the queue keeps | | Yes | No queue | Yes | Yes |
| `vectors/done-topics.json` | The sent reports kept, and the done topics told | | Yes | Yes | Yes | Yes |
| `vectors/dates.json` | How a date kept on the device is read, up to the microseconds the plugin writes | | Yes | No, it reads only the dates it wrote | | Yes |
| `scenarios/` | How the back office answers each situation | Replayed | | | Replayed by its fake back office | Replayed by its fake back office |
| `state/flutter-0.4.0/` | The state the Flutter plugin 0.4.0 keeps on the device | | Read back | | Read back | Read back |
| `vectors/photo-edits.json` | How the photo editor measures and hides | | Yes | No, see below | Yes | Yes |
| `vectors/screenshot-masking.json` | Which text fields a screenshot covers, and the color of its boxes | | Hints and values: Flutter has no identifier | Yes | Yes | Yes |
| `theme-tokens.json` | The theme tokens an app may give a native SDK | | Follows the `ThemeData` of the app instead | Its accent color instead | Read by its theme | Read by its theme |

`state/flutter-0.4.0.json` says what an SDK taking over from that version must read in it. `flutter test test/sdk_spec/write_state.dart`, from `flutter/`, writes the state of the plugin of the checkout again: run it once per new format, never to make a test pass.

The tests live in `tests/Feature/IntakeContractTest.php`, `VideoUploadTest.php` and `SdkDefaultTextsTest.php` for the back office, `flutter/test/sdk_spec/` for the plugin, `web/tests/sdk-spec.spec.ts` for the web module, `android/heardfix-core/src/test/` for the Android SDK and `ios/Tests/` for the iOS SDK. The Jest tests of the React Native SDK, in `react-native/src/__tests__/`, read `theme-tokens.json` only: the iOS and Android SDKs it wraps follow the rest.

## Known gaps

What the SDKs do differently from the rules, kept as is until a task aligns them:

- The web module cuts a diagnostic text at its limit without `[truncated]`, counting UTF-16 code units, and the back office keeps the limit then adds `[truncated]`. The web module does not read `vectors/truncation.json`.
- The web module checks its form with the browser: it counts the texts in UTF-16 code units and the email in characters, refuses an accented local part such as `élodie@exemple.fr`, which the plugin and the back office accept, and counts the title before trimming it. It does not read `vectors/form-rules.json`.
- The Flutter plugin keeps a queue folder whose `entry.json` cannot be read: reading the queue then fails, and no report of it leaves until the folder is removed. The Android SDK deletes such a folder, as the appendix of the contract says.
- The web module rounds the average color of a mask block, and keeps its alpha, where the rule keeps the integer part of an opaque color. It rounds the width and the height of a dragged area rather than its corners. It does not read `vectors/photo-edits.json`.
