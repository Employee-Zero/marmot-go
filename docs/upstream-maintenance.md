# Upstream maintenance

Marmot Go checks Omni’s latest stable GitHub release on Mondays at 03:23 UTC. The check skips work if the upstream release is already integrated. A compatible merge runs on hosted Apple-silicon macOS, uses separately pinned packages and the previous release's verified compiled resources, runs model-free regression tests and validates a mounted DMG. Only then can the publish job upload the assets, commit the independent version and publish the release. The weekly job has no access to anyone’s Mac, files, index or model directory. It produces an ad-hoc signed DMG. Developer ID signing and notarization use the separate release script when credentials are available.

If a merge needs review, start a branch named `review/upstream-vX.Y.Z` at current `main`, merge the exact upstream stable tag, resolve and review the differences, then dispatch **Marmot Go upstream updates** with **reviewed** enabled. Changes to compiled assets, model or index compatibility, or the release pipeline require separate maintenance. A failure reports the workflow link in an assigned GitHub issue. Notifications follow the owner's GitHub issue preferences.

## Recovery

- Before a successful Git push, a failed draft may be deleted from GitHub Releases and the workflow rerun.
- If the push succeeded and the draft remains, confirm the tag points to the tested candidate and both asset digests match the workflow before publishing that draft. The stable download remains available during recovery.
- To withdraw a published version from the in-app feed, mark it as a pre-release and promote the previous release as latest. Users who already installed it can quit Marmot Go and replace the application bundle with the preceding DMG. Leave Application Support and preferences in place. If a separately reviewed release introduced a data migration, restore a compatible backup before downgrading.
- Revert a faulty integration with a new commit on `main`. Preserve public tags and history. For a corrected public build, publish a higher Marmot Go version.

GitHub can disable scheduled workflows after 60 days without public repository activity. Re-enable the workflow in Actions if it is disabled due to inactivity.
