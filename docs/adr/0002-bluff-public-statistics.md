# ADR 0002 — Count public actions at the authority

## Context

Clients may miss messages or reconnect after the rolling log has discarded earlier actions. Revealing whether an unchallenged claim was truthful would disclose private information.

## Decision

The Bluff engine updates immutable totals on accepted actions. Public projections carry only observed quantities and resolved challenge outcomes. Match clocks run outside the engine. The multiplayer authority freezes elapsed time on victory and supplies it to every recipient.

## Consequences

Full snapshots reproduce totals without client replay. Storage grows with seat count. Awards can recognize publicly confirmed catches, while unchallenged bluffs stay private. A fresh deal resets totals.
