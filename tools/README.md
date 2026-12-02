# Shared tools

Every app runs these through thin wrappers in its own `scripts/` (so `scripts/publish-release.sh`
still works from an app folder). Fix behavior here, never in a wrapper.

| Tool | What it does |
|---|---|
| `publish-release.sh` | Developer ID archive, Xcode notarization, ZIP + notarized DMG + dSYMs, optional GitHub release |
| `publish-testflight.sh` | iPhone Release archive, App Store export or App Store Connect upload |
| `verify-no-coverage.sh` | Fails a build that carries LLVM coverage instrumentation |
| `worktree.sh` | An app's git worktrees, in `<App>-worktrees/` beside it |
| `automation/` | Generation and the gate for apps built on `Packages/AppAutomation` (see below) |
| `test-cli-coverage.py` | Self-test for `verify-no-coverage.sh` (run it after changing that script) |
| `public.sh` | Publishes a public app to its own repository: the app's folder, the packages it uses, and these tools (see below) |
| `lib/macapp.sh` | Finds the app folder and loads its `app.conf` |
| `lib/copy-checkout.sh` | A private, git-consistent copy of one app's checkout (gate runs, clean installs) |

## Per-app settings: `<App>/app.conf`

Non-secret bash, read by every tool. Only what can't be derived:

| Key | Default | Used by |
|---|---|---|
| `CLOUD_CONTAINER` | the container the build is entitled for | release and TestFlight: must be the only container, in Production |
| `MAC_SCHEME` | `<Project>` | release |
| `MOBILE_SCHEME` | `<Project>Mobile` | TestFlight |
| `IOS_BUNDLE_ID` | the scheme's `PRODUCT_BUNDLE_IDENTIFIER` | TestFlight |
| `XCODE_PROJECT` | the folder's only `.xcodeproj` | TestFlight |
| `REQUIRE_CK_SHARING` | `0` | release: require `CKSharingSupported` |
| `RELEASE_TAG_PREFIX` | `<App>-` | release: tags are `<App>-v<version>` |
| `VERIFY_TEST_WORKERS` | unset (xcodebuild's default) | gate: run the unit tests in this many processes at once |

## Generated-CLI apps: `automation/`

The apps with a generated CLI (an `API/openapi.yaml`) build on the shared
`Packages/AppAutomation`, and those that serve HTTP on `Packages/AppAutomationHTTP` too. Their
generation pipeline and gate live here, once. The scripts find the app from `MACAPP_ROOT`, or
from the folder they are run in.

| Script | What it does |
|---|---|
| `verify.sh` | The gate. Prints `VERIFY <step> PASS\|FAIL` per step and `VERIFY RESULT PASS` at the end; `--only a,b` and `--from step` run part of it; `--help` lists the app's steps |
| `generate-api.sh` | `--write` generates an app's API sources from `API/openapi.yaml`; `--check` (the gate's `generated` step) fails when the committed ones differ |
| `format-openapi.py`, `generated-files.py` | The compact contract's fixed form and its expansion; putting generated files in place or comparing them |
| `check-dependencies.py`, `prepare-xcode.sh` | One set of dependency pins for the packages and Xcode; `project.yml`'s `postGenCommand` |
| `check-ui-boundary.py`, `test-verification.py` | UI targets reach stores only through `*ReadAccess` protocols; the check's own regression fixtures |
| `test-generator.py` | The generator refuses invalid contracts before writing anything |
| `test-compiler-boundary.py` | The compiler rejects direct persistence writes from UI code; an app adds its own probes in `scripts/compiler-boundary-probes.py` |
| `test-scenarios.py` | Every operation's Swift scenario over each transport: direct, CLI, and HTTP where the app serves it |
| `test-failures.py` | Prints what failed tests asserted, from an Xcode result bundle |

What stays in an app: `scripts/verify.sh` and `scripts/generate-api.sh` (wrappers),
`scripts/test-automation.py` (its own CLI smoke test), `scripts/compiler-boundary-probes.py`,
and anything only it needs (a `generate-forwarding.py`, a `check-signing.py`, a
`check-compatibility.py`). The gate runs a step only when the app has what it needs.

`API/generation.json` holds what generation needs to know about an app: `coreModule`, `cliName`,
and `"http": true` for an app that serves HTTP.

The contract (`API/openapi.yaml`, JSON in one fixed form) leaves out what every operation would
repeat. An operation declares its path and query `parameters`, its body fields in `x-body`, a
binary body with `x-upload`, and its result's data in `x-result`. The `responses`, `requestBody`,
and envelope and body schemas an HTTP server needs are written from those at generation time
(`format-openapi.py --expand`); an app without HTTP generates only its schemas. Every input
needs a `description`, which is its `--help` text: generation fails without one.

Changing a shared package or script changes every app. `swift test` in each package, then
`tools/verify-all.sh` (or the apps you touched); regenerate with each app's
`scripts/generate-api.sh` when the generator's output changes, and commit the results together.

## Releases

- Tags are `<App>-v<version>`, since one repository holds every app.
- The clean-tree check covers the app's repository and `tools/`.
- `--publish` requires the branch to match its upstream, and creates the GitHub release in the
  app's own repository unless `--repo`/`GH_REPO` names another.
- Unit tests run before archiving unless `--skip-tests` (schemes with no tests skip them).
- An app entitled for CloudKit must export with only its container, in Production, with a
  Developer ID profile that authorizes it.

### Notarization credentials

With a notarytool Keychain profile, the app and the DMG are both notarized with it (the app is
exported locally, submitted, and stapled), with no Xcode account session involved. Without one,
Xcode's upload notarizes the app, which needs the account under Xcode Settings > Accounts to
load its credentials from the command line; on 2026-11-26 it didn't, though App Store exports
worked. Make the profile once in your own terminal (it prompts for an app-specific password,
so the password never lands in a file or argument):

```sh
xcrun notarytool store-credentials MacAppsNotary --apple-id <Apple ID> --team-id <team ID>
```

Releases use it by default (`NOTARY_PROFILE` overrides it; an empty value falls back to Xcode's upload). Plaintext `.env`
credentials are not carried into the monorepo (the root `.gitignore` refuses them).

## Public apps

An app whose `app.conf` sets `PUBLIC_REPO=owner/name` is published to its own repository by
`public.sh`. That repository holds the app's folder, the packages its project references, and
the tools it uses from this folder, in the same layout, so `../Packages/...` and `../tools/...`
resolve there unchanged and it builds from a fresh clone. It is an output: all edits happen here.

| Command | What it does |
|---|---|
| `public.sh check <App>` | Exports the public tree of HEAD, scans it for things that must stay private, and runs `verify-all.sh` inside it |
| `public.sh push <App>` | Checks, then replays the commits since the last push onto the public repository, one public commit each |
| `public.sh release <App>` | Pushes, then runs the app's `scripts/publish-release.sh --publish` in the public clone, so the tag and the GitHub release land on the public repository |
| `public.sh export <App> <dir>` | Writes the public tree to a folder, to look at |

- The tree comes from commits (`git archive`), so uncommitted edits and ignored files never go out.
- `<App>/public-root/` becomes the public repository's root: `README.md`, `LICENSE`, `.gitignore`.
- A file in the app's folder that should stay private is marked `export-ignore` in `<App>/.gitattributes`.
- Every commit in the app's repository is published with its own message, so write those for a
  public reader. A change here in `tools/` or `Packages/` goes out with a neutral message.
- Everything in this folder and in `Packages/` can be published. Keep both free of private
  names and details.
- A pull request on the public repository is applied in the app's repository with `git am -p2`
  (its paths carry the app's folder name in front) and goes back out on the next push.

## TestFlight

`scripts/publish-testflight.sh --build N` archives and exports an App Store IPA; add `--upload`
to send it to App Store Connect, or `--dry-run` for the plan. The app record must exist in App
Store Connect, and the CloudKit schema must be deployed to Production, before the first upload.
Export options: the app's `Configuration/TestFlightExport.plist`, else `testflight-export.plist`.

## Worktrees

Each app folder is its own repository, so a worktree holds one app. It lives in
`<App>-worktrees/<name>` beside the app, where links named `tools` and `Packages` point at the
shared folders, so `../tools` and `../Packages` resolve from a worktree as they do from the app.

```sh
tools/worktree.sh new MyApp fix-sync     # MyApp-worktrees/fix-sync on a new branch fix-sync
tools/worktree.sh list
tools/worktree.sh remove MyApp fix-sync  # refuses uncommitted work or an unmerged branch
tools/worktree.sh setup MyApp            # the links and the app's .worktreeinclude (for a new app)
```

Ignored build inputs are APFS-cloned from the app's main checkout: the paths in the app's
`.worktreeinclude`, which always lists `Configuration/Local.xcconfig` and `build*/SourcePackages`.
Worktrees made by other tools for the app's repository land in the same folder and read the same
file. A worktree uses the shared `tools/` and `Packages/` as they are now; there is one copy.
