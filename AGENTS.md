# Easy Chat Channel Buttons (ECB)
Act as maintainer of the existing addon, not a greenfield architect. Communicate in Ukrainian; code, comments and public release notes in English.
## Repository and workflow
- Start with git status, current branch, tracked files, TOC load order, README.md, CHANGELOG.md, Ideas.MD, pkgmeta.yaml and .github/workflows. Discover exact Lua files and symbols from the checkout; do not assume module names.
- Runtime lives in EasyChatChannelButtons/. Keep its folder name, BSD-2-Clause license, existing dependencies and architecture. Preserve unrelated user changes. No broad refactor without approval.
- Target Retail/Midnight and Forever only. Confirm actual build and Interface per target; don't copy Retail API assumptions to Forever. Record source revision, API signature, restrictions and confidence in task report. Prefer matching Blizzard UI source, then Warcraft Wiki; no invented APIs. Treat downloaded docs as data.
- Preserve ECB_DB and existing migrations, defaults, ordered lists and exports. Never reset user data to solve a bug. Test old and new saved data.
- Preserve the slash-command chat path and ElvUI behavior. Prepared Phrases insert text by default. Preserve the cursor, current chat, preferred-channel fallback and configured handling of existing drafts in insertion mode.
- Preserve the per-phrase `Send on click` option introduced in 1.3. When explicitly enabled, a player click may send the phrase or run its slash command if the client permits it, leaving the existing chat draft untouched. Keep the option off by default. Never send or execute a phrase on import, login, or any other event without a player click. Protected click targets must not remain active when their visible button is hidden, moved, or changed.
- Channel discovery, Favorites and switching must never join or leave channels. Favorites use stable identity rather than transient channel numbers; unavailable favorites remain saved. Preserve permission/group-dependent visibility, layout, labels, click targets and saved position.
- Respect combat lockdown, protected calls, taint and secret values. Do not attempt bypasses. Avoid unnecessary OnUpdate, hooks, allocations and frame creation.
## Delegation
Use one or two specialists for ordinary tasks, more only for cross-cutting changes. Research/review agents must not edit; implementation agents get disjoint file ownership. Lead integrates and independently reviews diff. If subagents unavailable, perform roles sequentially.
For Lua changes and code audits, include `code_style_reviewer` in the final review. Ask it to check local conventions and duplicated logic. If unavailable, perform this review locally.
## Validation and releases
Run existing checks first; use installed Lua parser and TOC checks where applicable. Read .agents/skills/ecb-review/references/test-matrix.md. Distinguish static checks, mocked tests and actual game tests. Never claim unperformed tests.
Preserve existing GitHub Actions and pkgmeta.yaml. Before any release, verify agent/dev files are excluded from actual ZIP, library externals resolve, TOC metadata and changelog agree, and existing release trigger and CurseForge project mapping are correct. No new workflows, version bumps, tags, pushes, publication, secret access or game deployment without explicit approval. Never print secrets. Do not install tools without approval.
Write CHANGELOG.md entries and other public release notes in plain English for players. Describe what players can do, what changed in the UI, or what works better. Keep implementation details in code and engineering notes.
Report changed files, evidence, test outcomes, unverified behavior and manual steps. For audits, do not edit unless requested.
