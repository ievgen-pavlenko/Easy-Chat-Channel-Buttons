# Ideas for Easy Chat Channel Buttons

Feature backlog based on the current README and changelog. Roadmap items are proposals, not commitments for a specific release. See `CHANGELOG.md` for release history and unreleased fixes.

## Completed in 1.1.0

- Account-wide Favorites for numbered zone and player-created channels.
- A `Custom Channels` manager for adding and removing Favorites.
- Automatic first-time setup using the channels available to the player.
- Numbered-channel buttons that follow channel-number changes and return when a Favorite becomes available again.
- Separate visual groups for built-in chats, numbered-channel Favorites, and Prepared Phrases.
- Optional labels for built-in chats, numbered channels, and Prepared Phrases.
- Optional larger click areas for small bubbles.
- Consistent empty-state guidance, tooltips, and window controls across the settings interface.

## Completed in 1.2.0

- A `Button Group Order` setting for arranging the Built-ins, Numbered Channels, and Prepared Phrases groups.
- A `Duplicate` control for quickly copying an existing Prepared Phrase.
- A preferred `Channel` for each Prepared Phrase, with `Current` as the default and configurable handling for existing chat drafts.
- Arrow controls for arranging individual Prepared Phrases in the settings editor.
- Phrase export/import preserves preferred channels and draft handling while accepting older exports.

## Completed in 1.3.0

- An optional per-phrase `Send on click` setting for immediate sending or slash-command execution, while preserving the existing chat draft.
- Insertion remains the default; sending or execution requires an explicit player click and is subject to client restrictions.

## Design Constraints for New Features

- Support Retail/Midnight and Forever; verify client APIs and restrictions separately before implementation.
- Preserve saved settings, migrations, phrase order, and compatibility with older phrase exports.
- Preserve cursor insertion, preferred-channel fallback, draft policies, and the standard slash-command path with stock UI and ElvUI.
- Keep `Send on click` off by default. Imports, login, profile changes, and other automatic events must never send phrases or execute commands.
- Keep protected click targets synchronized with visible buttons, including layout changes and hiding; respect combat restrictions.
- Channel discovery, Favorites, and switching must never join or leave channels. Unavailable Favorites remain saved under stable identities.

## Prioritization Basis

This is a maintainer assessment, not a user-demand ranking: no usage metrics or player survey informed it. Favor improvements to existing channel and phrase workflows, small independently useful changes, and limited settings complexity. Effort is relative, not a delivery estimate. Risk includes saved-data changes, protected click targets, and client-specific behavior; API feasibility remains unverified for proposed features.

Before extending the addon, validate the current unreleased fixes on Retail/Midnight and Forever, with stock UI and ElvUI where available. Cover old and new saved data, v1/v2/v3 phrase imports, draft preservation, unavailable channels, and protected targets when moving or hiding the bar. This is a validation gate, not a new feature or a claim that game tests have passed.

## P1 — Improve Everyday Use

| Order | Candidate | Expected benefit | Effort / risk | Smallest useful scope |
| --- | --- | --- | --- | --- |
| 1 | Explicit short phrase labels | Distinguish phrases without changing their tooltips or relying on color | Small–medium / medium | Optional label per phrase; preserve the existing tooltip-initial fallback and old exports |
| 2 | Individual channel ordering | Put frequently used channels where the player expects them | Medium / medium | Up/down controls for built-ins and Favorites; reset order only; persist unavailable Favorites by stable identity |
| 3 | Multiple rows or columns | Keep a growing button collection within a usable screen area | Medium–large / high | A maximum buttons-per-row/column setting; preserve the current linear layout by default |

### Scope and Acceptance

- **Labels:** keep existing labels unchanged until a custom label is set. Verify readable non-English text, clipping, and import/export round trips. Separate font-size and contrast improvements from an icon picker.
- **Ordering:** reuse the interaction pattern already used for Prepared Phrases. Group order and phrase order already exist. Drag-and-drop is optional later polish; channel renumbering or temporary unavailability must not erase the saved order.
- **Wrapping:** start with the existing horizontal/vertical orientations. Defer additional growth directions. Check group gaps, empty groups, saved position, comfortable click areas, and protected phrase targets before expanding the layout options.

Imports currently allow up to 200 phrases, but that limit does not establish demand for displaying all of them at once. Wrapping addresses available screen space; phrase sets below address which buttons need to be visible.

## P2 — Focused Extensions

| Candidate | Expected benefit | Effort / risk | Decision and boundary |
| --- | --- | --- | --- |
| Manual phrase sets | Reduce clutter for players with different activities | Large / high | First support manually selected named sets; define migration and export behavior before implementation; defer automatic switching |
| Readability controls | Make small buttons and labels easier to identify | Medium / medium | Evaluate label size and high-contrast treatment with real UI examples; keep labels useful without color alone |
| Localization foundation | Allow translations without changing core logic | Medium–large / medium | Extract strings incrementally with an English fallback; choose initial translations based on available reviewers, not a promised language list |
| Raid Warning and Reply buttons | Shorten two common chat actions | Small–medium / medium, pending API review | Evaluate separately; require correct permissions, recipient handling, and draft behavior on both targets |
| Basic key bindings | Provide keyboard access to existing actions | Medium / medium, pending API review | Begin with bar visibility and channel selection; define focus behavior; assess phrase bindings separately |
| Selected chat-window anchor | Improve placement for multi-window chat layouts | Medium / medium | Define behavior when the chosen window disappears and how manual positioning takes precedence; verify ElvUI |

P2 items can move ahead of wrapping when player feedback identifies a clearer need. Do not bundle them into a single release merely because they share a priority tier.

## P3 — Defer Until There Is a Clear Use Case

| Candidate | Reason to defer | Evidence or prerequisite needed |
| --- | --- | --- |
| Phrase placeholders: `{target}`, `{player}`, `{zone}` | Adds substitution rules and client restrictions to both insertion and sending | Confirm permitted data access per client; define missing/restricted-value behavior and expansion timing without altering drafts |
| Character and shared profiles | Expands saved-data, defaults, and migration complexity across the addon | Concrete need that manual phrase sets cannot meet; explicit inheritance and switching rules |
| Automatic Solo/Dungeon/Raid/PvP switching | May unexpectedly change visible buttons and protected click targets | Stable manual sets/profiles, clear user opt-in, and a combat-safe transition design |
| Complete settings export/import | Broad replacement scope and more migration cases than phrase-only transfers | Stable settings schema, replacement preview/confirmation, and explicit treatment of character-specific positions and unavailable channels |
| Icons and extensive visual customization | Adds selection UI and maintenance before basic identification is improved | Feedback showing short labels and readability controls are insufficient |
| Opacity, hover fading, chat-open-only visibility, combat hiding | Adds visibility states that must agree with interactive targets | A concrete readability/clutter need and verified behavior for hidden protected buttons; assess each option independently |
| Additional growth directions | Multiplies layout and anchor combinations | Working basic wrapping and a demonstrated placement limitation |
| Drag-and-drop ordering | More interaction complexity than arrow controls for the same outcome | Feedback showing arrow controls are inadequate |
| Whisper current target / previous-channel button | Ambiguous or stale destinations need rules | Defined behavior for missing targets, non-player targets, unavailable channels, and draft preservation |
| Prepared phrase key bindings | Positional bindings can change meaning after reordering or switching sets | Stable phrase identity, explicit insertion/send semantics, and client restriction review |
| Communities channels | Requires a distinct channel model and client-specific feasibility work | Verified supported APIs on each target and explicit scope; never join or leave channels automatically |

Deferred ideas remain candidates, not rejected features. None should bypass client restrictions or expand the supported client list implicitly.

## Suggested Delivery Sequence

1. Validate the unreleased fixes and record any remaining in-game gaps.
2. Deliver explicit short phrase labels as one focused change, including data compatibility.
3. Add arrow-based channel ordering with stable Favorite identities.
4. Choose basic wrapping or manual phrase sets based on whether players report space problems or activity-specific clutter. The default recommendation is wrapping because it does not introduce a new set-selection workflow.
5. Reassess the remaining candidates using player feedback and implementation findings before assigning versions.

Keep each step independently reviewable. This sequence proposes work; it does not authorize a release, version bump, or publication.
