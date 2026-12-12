# Releasing xforge

xforge releases follow the same changelog-first flow as the
[XPhage compiler](https://github.com/xphage-lang/XPhage).

## How a release is cut

1. Make sure `CHANGELOG.md`'s `[Unreleased]` section describes the
   release, `VERSION` holds the version being released, and
   `src/main.xp` reports the same version (`xforge <version>`).
2. Tag and push:

   ```sh
   git tag v0.1.0
   git push origin v0.1.0
   ```

3. `.github/workflows/release.yml` then runs automatically:
   - **Preflight** fails in seconds if the tag does not match
     `VERSION` (and the version string in `src/main.xp`), or if
     `[Unreleased]` is empty. The extracted changelog notes are
     passed to the release job as an artifact, so the published
     body is exactly what preflight validated.
   - **Build** runs per platform (Linux x86_64 + ARM64, macOS
     arm64 only -- Intel Macs dropped, runners retired -- and
     Windows x86_64 + ARM64), downloading the
     latest official XPhage release archive for the platform
     (SHA256SUMS-verified via `scripts/fetch-xphage.sh`,
     fail-loud) to build xforge, and packaging
     `xforge-<version>-<triple>.tar.gz` (Windows: `.zip` with
     `xforge.exe` + bundled MinGW DLLs; binary + README +
     CHANGELOG + LICENSE + BUILD-INFO).
   - **GitHub Release** collects the archives, writes
     `SHA256SUMS`, and creates the release titled
     `xforge v<version>` with install notes, the asset list, and
     the changelog body. Any platform failure means no publish —
     a partial release is impossible by design.
   - **Update CHANGELOG.md** runs `scripts/cut-release.sh bump`
     and commits the emptied `[Unreleased]` back to the default
     branch as `github-actions[bot]`. Pull before your next push.

## Retrying a release

If a run fails after the tag exists (for example a macOS runner
queue cancellation), either re-run the failed jobs on the run
page, or dispatch the Release workflow manually with the existing
tag as its input. The release job refreshes assets and notes in
place instead of failing on "release already exists".

## Previewing notes locally

```sh
bash scripts/cut-release.sh notes v0.1.0
```

`notes` is read-only. `bump` rewrites `CHANGELOG.md` and is meant
for CI's post-release commit — do not run it by hand before
tagging, or `[Unreleased]` will be empty at preflight and the
release will refuse to publish.
