# Publishing Whichbit

The public build is ad hoc signed and unnotarized. Run these commands from the repository root on Apple silicon with Xcode, Python 3 and uv installed. Update the version and build in `packaging/Info.plist`, then update the README, changelog and website links. Run the [test suite](testing.md) and refresh [desktop captures](../website/README.md). Use `scripts/distribute` to build the disk image and checksum.

Run `scripts/check-release` to compare the app version, download links and release notes. Pass a local DMG path to check its filename and SHA-256 sidecar. When upgrading Ollama, update both the archive and extracted executable checksums in `scripts/package` after verifying the release.

Push the reviewed commit and check CI. Publish the version tag against that commit with the DMG and its matching .sha256 file. Download both from the public URLs, compare to the build, run `shasum -a 256 -c` with the checksum filename and `hdiutil verify` with the DMG filename. Mount read-only and check the app version, architecture, signature and Applications link. Deploy the website and check its links and images.

## Optional Developer ID distribution

Use an Apple silicon Mac with Xcode, uv and an active Apple Developer Program team. Build from a reviewed checkout with a clean Ollama cache so the packaging script verifies the pinned archive. Run `scripts/swift test` first.

1. Install the team's Developer ID Application certificate and private key in the login Keychain. Run `security find-identity -v -p codesigning` and copy the 40-character hash next to that identity.
2. Run `xcrun notarytool store-credentials Whichbit` interactively. Enter the Apple ID, team ID and an app-specific password when prompted. Keep credentials out of shell history and version control. To reuse a different profile, set WHICHBIT_NOTARY_PROFILE to its name.
3. Run the following from the repository root with the identity hash substituted.

```sh
WHICHBIT_SIGN_IDENTITY=YOUR_IDENTITY_HASH scripts/distribute --notarize
```

This submits the signed app archive and then the signed installer to Apple. The script checks acceptance, staples and validates both tickets, and checks Gatekeeper against the installer and mounted app. On rejection use `xcrun notarytool log SUBMISSION_ID --keychain-profile Whichbit` to inspect Apple's report. Do not publish a failed build.

Verify the checksum in dist/notarized and test a browser download on a clean Mac. Launch the app, run the bundled Ollama and ask a question in the sample notebook. Publish the DMG and checksum from dist/notarized together under the new version. Update the release links, installation copy and signing status on the website and in README.md only after checking the public download.
