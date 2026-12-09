# Repository and release protections

## Current baseline (Block E qualification)

The following active repository-level rulesets were verified through the
repository ruleset API after the maintainer's administrative changes:

- Protect main (27809193): requires a pull request and the Analyze and test
  status check, requires the branch to be up to date before merging, prohibits
  deletion and non-fast-forward updates, and has no bypass actor.
- Require PR approval (28356660): one approving review, dismissal of stale
  approvals on new pushes, and approval of the most recent reviewable push.
  The repository owner retains a pull-request-only bypass for solo maintenance.
  This strengthens contributor review gates but cannot remove the owner's bypass.
- Protect Android build counter (28981264): prohibits deletion and
  non-fast-forward updates to build-state/android, without bypass actors.
  Normal fast-forward build number reservations remain permitted.

The signing and production deployment environments both use custom deployment
branch policies allowing only main, and require the repository owner's review.
Self-review remains permitted because the owner is the only configured reviewer.
The maintainer's secret-name listings confirm that the four signing secrets
are scoped exclusively to android-signing; neither the repository nor
android-production contains repository/environment secrets. Secret values were
not accessed. Environment administrator bypass settings were not established
by the returned API data; verify these in the environment settings before
claiming a no-bypass guarantee.

These settings are repository administration, not versioned files; this
document records the verified configuration and does not enforce it.

## Maintenance policy

1. Preserve the existing strict Analyze and test gate, PR requirement, and
   no bypass on Protect main.
2. Preserve stale-review dismissal and last-push approval. Review the owner
   bypass if a separate maintainer/reviewer arrangement is established.
3. Leave the counter ruleset unchanged. Do not prohibit normal fast-forward
   build number reservations.
4. Keep android-signing and android-production restricted to main. Preserve
   environment approval and scope signing credentials only to android-signing.
   Consider disabling administrative bypass if the deployment remains
   operable with the available reviewers. Do not require an independent
   reviewer when none is available.
5. Native iOS PR CI uses path filters, so do not mark its job as an unconditional
   required check: unrelated PRs could be blocked by a missing check. For native
   changes, confirm the matching head revision has passed native CI before
   merging. If making this mandatory later, use an always-reported gate with
   explicit change detection and fail-closed handling of native jobs.

Ruleset edits and environment restrictions require an authorized administrator.
No secrets, production signing, build-counter increments, tags or releases
are needed for these checks.

References: [GitHub rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
and [deployment environments](https://docs.github.com/en/actions/deployment/targeting-different-environments/managing-environments-for-deployment).
