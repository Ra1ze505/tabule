# Releasing Tabule

## Publish a stable release

1. Set `CFBundleShortVersionString` to the new `X.Y.Z` version in [Resources/Info.plist](../Resources/Info.plist). Increment `CFBundleVersion`, the integer build number Sparkle compares when checking for updates.
2. Write `docs/releases/vX.Y.Z.md`. Describe the changes, link to that tag’s `Tabule.dmg`, and state the signing status and minimum macOS version.
3. Run `./scripts/test.sh`, push the changes to `main`, and wait for [CI](https://github.com/Ra1ze505/tabule/actions/workflows/ci.yml) to pass.
4. From a clean checkout of `main`, run `./scripts/tag-release.sh`. The script checks the branch against GitHub, validates the version, and pushes an annotated tag to `origin`. **Pushing the tag starts publication automatically.**

The [Release workflow](https://github.com/Ra1ze505/tabule/actions/workflows/release.yml) checks that the tagged commit is on `main`, the version matches the tag, and both the version and build number have increased. It runs the tests, builds both architectures, verifies the unpacked app, signs the feed and archive, publishes the release, and checks the uploaded files.

| File | Purpose |
| --- | --- |
| `Tabule.dmg` | Finder installer with a link to Applications |
| `Tabule.zip` | Universal app archive for Sparkle updates |
| `appcast.xml` | Signed update feed with the build number and a link to the tagged archive |
| `SHA256SUMS` | SHA-256 checksums for the installer, archive and feed |

## Verify the release

Download all four files from the same release into an empty directory and run `shasum -a 256 -c SHA256SUMS`. For v0.2.0, the installer was added after publication. Check its digest against the [release notes](releases/v0.2.0.md) separately.

Check that the [latest stable feed](https://github.com/Ra1ze505/tabule/releases/latest/download/appcast.xml) matches the tag. On a test Mac running the previous release, choose **Check for Updates…** from the Tabule menu.

`./scripts/build-dmg.sh` installs the pinned dependencies from [requirements.txt](../scripts/dmg/requirements.txt) in a Python environment under `.build`. It packages the same app as the ZIP, mounts the image read-only, checks the Finder layout, the link to `/Applications`, the app signature and the contents of the bundle, then ejects the image.

## Signing and notarization

The maintainer stores the Ed25519 update key in Keychain under `app.tabule.switcher` and in the GitHub Actions secret `SPARKLE_PRIVATE_KEY`. The app pins the public key in `SUPublicEDKey`. Pull request CI runs without the private key. Only the signing step of the release workflow receives the secret. Review changes to the workflow and signing scripts before merging, and restrict who can push tags.

Keep a secure backup of the private key outside the repository. Losing it may prevent installed copies from accepting updates. Follow the [Sparkle documentation](https://sparkle-project.org/documentation/) for key rotation. Forks that distribute updates need their own key, repository and feed.

### Application signing in GitHub Actions

The Release workflow signs the app and nested Sparkle components with one persistent self-signed identity. Store the base64-encoded PKCS#12 file in the Actions secret `TABULE_SIGNING_P12_BASE64` and its password in `TABULE_SIGNING_PASSWORD`. Keep an encrypted backup. Only the app signing step receives these secrets. The workflow checks the signing tool against a pinned digest before that step. The app signing files are temporary and stay outside the workspace.

The workflow pins the public certificate fingerprint in `TABULE_CERT_SHA256`. It checks both architectures in the app and the unpacked ZIP before building the DMG. Missing credentials or an unexpected signer stop publication. Keep the same certificate and bundle identifier across releases. Changing either may require users to grant access again.

Ordinary CI uses ad hoc signing without release secrets. For local Apple notarization, use a Developer ID Application certificate in `CODE_SIGN_IDENTITY` and a saved `notarytool` profile in `NOTARY_PROFILE` instead of the self-signing variables.

### Test a stable self-signed identity locally

Ad hoc signatures identify a specific build. macOS can keep showing the previous build’s privacy switches as enabled even when the new executable has no access. A self-signed build can keep the same [designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/) across versions. It still lacks Apple notarization.

Run `./scripts/install-rcodesign.sh` to install [rcodesign 0.29.0](https://github.com/indygreg/apple-platform-rs/releases/tag/apple-codesign/0.29.0) in `.build/sign-tools`. Add that directory to your PATH. Set all three variables for both `build.sh` and `verify-bundle.sh`.

| Variable | Value |
| --- | --- |
| `TABULE_SIGNING_P12` | Path to an encrypted PKCS#12 file with the signing certificate and private key |
| `TABULE_SIGNING_PASSWORD_FILE` | Path to a temporary owner-only file containing its password |
| `TABULE_CERT_SHA256` | Pinned SHA-256 fingerprint of the original DER certificate, 64 hex digits without separators |

Keep the key and password outside the repository. Delete the temporary password file after signing. The build signs nested components and checks the certificate fingerprint and designated requirement for both architectures. Partial configuration or a different identity stops the build. Keep the Sparkle signing key separate.

Test two distinct builds through Sparkle on a clean Mac without installing or trusting the certificate. Grant Accessibility and Screen Recording to the first build only. After the update, check the app’s actual permission status and repeat after a normal relaunch. Record any Gatekeeper prompts separately. When migrating from an ad hoc build, users may need to grant both permissions once more. If a switch is on but access is still denied after a restart, remove that entry with **−** and add Tabule from Applications with **+**.

## Verify locally without publishing

These commands require the Tabule update key in Keychain. They leave GitHub and all tags unchanged.

```sh
export UPDATE_REPOSITORY=Ra1ze505/tabule
export OUTPUT_DIR="$PWD/.build/release-check"
./scripts/build.sh
./scripts/verify-bundle.sh "$OUTPUT_DIR"
./scripts/build-dmg.sh "$OUTPUT_DIR"
python3 scripts/release.py sign --dir "$OUTPUT_DIR"
(cd "$OUTPUT_DIR" && shasum -a 256 -c SHA256SUMS)
```

## Recover from an interrupted release

- Check the [workflow logs](https://github.com/Ra1ze505/tabule/actions/workflows/release.yml) and run `gh release view vX.Y.Z` to determine whether GitHub published the release.
- If the Apple silicon runner is still queued, cancel the run and wait for cancellation to finish. Confirm the tag has no release or draft. Run `gh workflow run release.yml --ref main -f tag=vX.Y.Z` to retry on Intel. GitHub uses the workflow from `main` and the source, version and release notes from the tag. This run still builds both architectures and verifies signatures.
- Before publication, fix transient environment failures and retry the same tag. Inspect any incomplete draft manually. The script refuses to overwrite an existing release.
- If verification fails after publication, download the files again and recheck the digests. For a broken build, mark the previous working release as latest and prepare a fix with a higher version and build number. Clients that already updated will not downgrade automatically.
- Never move a published tag or replace signed files. Publish code or package changes under a new version.
