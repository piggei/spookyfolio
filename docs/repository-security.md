# Repository and release protections

## Current baseline (Block E audit)

As verified through the repository ruleset API, the following active
repository-level rulesets protect the project:

- Protect main (27809193): requires a pull request and the Analyze and test
  status check, prohibits deletion and non-fast-forward updates, and has no
  bypass actor.
- Require PR approval (28356660): one approving review; the repository owner
  has a pull-request-only bypass. Stale reviews are not dismissed on new
  pushes, and the most recent reviewable push need not receive a new approval.
- Protect Android build counter (28981264): prohibits deletion and
  non-fast-forward updates to build-state/android, without bypass actors.

The first ruleset currently uses non-strict status checks. These settings are
repository administration, not versioned files; this document does not change
them.

## Recommended administrative hardening

1. In Protect main, enable Require branches to be up to date before merging.
   Keep the existing Analyze and test check, PR requirement, and no bypass.
2. In Require PR approval, enable Dismiss stale pull request approvals when
   new commits are pushed and Require approval of the most recent reviewable
   push. Preserve the existing owner PR-only bypass for solo maintenance,
   unless a separate maintainer/reviewer arrangement is established. This
   improves contributor review gates but cannot remove the owner's bypass.
3. Leave the counter ruleset unchanged. Do not prohibit normal fast-forward
   build number reservations.
4. Review the android-signing and android-production deployment environments.
   Restrict deployments to main. Inspect reviewer and administrator bypass
   policies; choose a reviewer arrangement compatible with legitimate releases.
   Do not add a mandatory independent reviewer if none is available. Signing
   credentials must remain scoped to android-signing, never PR CI.
5. Native iOS PR CI uses path filters, so do not mark its job as an unconditional
   required check: unrelated PRs could be blocked by a missing check. For native
   changes, confirm the matching head revision has passed native CI before
   merging. If making this mandatory later, use an always-reported gate with
   explicit change detection and fail-closed handling of native jobs.

Ruleset edits and environment restrictions require an authorized administrator.
The environment API was not accessible through the audit connector; the
maintainer must verify its actual settings before claiming those protections.
No secrets, production signing, build-counter increments, tags or releases
are needed for these checks.

References: [GitHub rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
and [deployment environments](https://docs.github.com/en/actions/deployment/targeting-different-environments/managing-environments-for-deployment).
