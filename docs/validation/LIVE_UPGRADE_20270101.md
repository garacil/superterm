# Live-upgrade validation — 2027-01-01

The GNU/Linux live-upgrade mechanism was exercised with Free Pascal 3.2.4.
The result comprises **120 distinct regression suites on the isolated upgrade
code** and **five focused integration suites on the later profile code**.
These are different source cuts, not 121 suites all executed on one current
revision. The [structured result](LIVE_UPGRADE_20270101.json) records the
revisions, source hashes and complete regression inventory.

## Source cuts

| Scope | Source | Result |
| --- | --- | --- |
| Broad regression | `9c9d15633d825c0d1a8c9665e471d99cc6681321` plus the [six-file validation patch](LIVE_UPGRADE_20270101.patch) | 120 distinct suites passed. |
| Current integration | `ef1b87a88cf6b0b4e7c19811dce6abf55fdf1f5d` plus the source hashes in the JSON record | `server_upgrade`, `profile_ssh`, `ssh_transport`, `language` and `contract_manifest` passed. |

The patch adds the worker-output drain, upgrade/SSH coverage, help-alias
coverage and the isolated language fixture. Its reconstruction was compared
byte for byte with the tested isolated source files. The temporary source
copies, compiled units and disposable binaries were removed after review.

## Observed behavior

- The daemon executed a replacement image with the same PID, process birth
  identity and listener socket. Multiple viewers remained attached.
- Original shell processes and variables, inactive-tab history and split
  geometry remained usable after attached and detached upgrades.
- An observer received 200 numbered live lines without omissions, duplication
  or reordering across exec. The server history retained the same sequence.
- The upgrade command also completed from a terminal window inside the
  session being updated.
- Two real incoming OpenSSH viewers continued receiving output. An outgoing
  interactive SSH pane kept the same remote shell process and variable.
  The listeners and executable used for this test were disposable fixtures.
- A controlled rehearsal failure refused the candidate. A controlled restore
  failure returned to the original executable and working shells.
- A server without upgrade support refused the request and retained its
  original executable and shell.
- Installing the validated binary preserved the configuration and the
  existing operational server's process and executing image. Installation
  did not automatically update that unsupported server or restart SSH.

## Execution qualifications

The initial sequential runner was stopped through its cleanup handler to
continue the remaining independent suites in three groups. The 39 completed
suites were retained. All remaining suites, including the interrupted case,
were subsequently completed; the JSON inventory counts each suite once.

Two environment/fixture issues were kept in the local record:

- The language test reused a fixed HOME whose configuration lock belonged to
  another account. The same failure was reproduced with the preceding
  release. Giving the fixture a fresh HOME made its checks pass.
- A root-run contextual-help witness could not traverse a custom private
  temporary directory after dropping privileges. The unchanged help contract
  passed when executed as the ordinary user; the unprivileged release-boundary
  check also passed.

During final cleanup, a signal-resistant descendant from the pre-existing
termination fault fixture remained after its assertions passed. The exact
fixture processes were retired. Auditing that fixture's PID reporting remains
an open follow-up. This record neither changes product teardown nor claims a
global application certificate.

## Reproduce the isolated source cut

From a checkout containing this report, use a separate worktree:

```sh
git worktree add --detach ../superterm-upgrade-check 9c9d15633d825c0d1a8c9665e471d99cc6681321
cd ../superterm-upgrade-check
git apply ../superterm/docs/validation/LIVE_UPGRADE_20270101.patch
./configure
make test
```

Adjust the path to the report checkout if it is not named `superterm`.
The normal suite has platform-specific skips. Real incoming and outgoing
OpenSSH coverage requires the isolated privileged listener procedure already
documented in [SSH_SERVER.md](../SSH_SERVER.md#automated-tests-covering-the-integration).
The ordinary-user target must be an existing account; no production SSH
service or credentials are required by the fixture.

For focused execution after `make release test-runtime`:

```sh
SUPERTERM_TEST_BIN="$PWD/bin/superterm-test" \
SUPERTERM_RELEASE_BIN="$PWD/bin/superterm" \
python3 test/run_tests.py server_upgrade_test.py
```

These local results are separate from GitHub Actions. Live upgrade is
GNU/Linux-only; no macOS live-upgrade execution is claimed. Raw machine logs
and private milestone records remain local. See the [operator guide](../LIVE_UPGRADE.md)
for compatibility limits and return codes.

## Release 5.2.18 checks

After changing the release version, eight focused suites passed as an ordinary
user: live upgrade, profile/SSH persistence, language, CLI, CLI help, behavior
contracts, reference checksums and suite inventory. Real OpenSSH transport
also passed in its isolated privileged fixture with the ordinary target
account.

The tarball, Arch, Debian and RPM files were extracted. Every executable
reported `superterm 5.2.18` and exposed upgrade help; their stripped executable
bytes were identical. The full live-upgrade test, including controlled
rollback and ordered output, then passed against that packaged executable.
Every distribution file has a verified `.sha256` companion. The eight asset
names match 5.2.17 after replacing the version; no macOS files are included.
