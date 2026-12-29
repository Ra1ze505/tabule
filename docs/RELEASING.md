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

The GitHub workflow uses ad hoc signing and has no Apple signing certificate. To notarize a build on a Mac with a Developer ID Application certificate, set `CODE_SIGN_IDENTITY` to the signing identity and `NOTARY_PROFILE` to the saved `notarytool` profile name. The build script signs nested components, submits the app to Apple, and staples the notarization ticket before packaging.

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
