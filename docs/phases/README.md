# Phase trail

One document per completed phase. Each document explains **what the phase added,
how its pieces connect, the decisions that are easy to undo by accident, and how
to verify it**. They are written so another agent (or a future session with no
memory of the build) can resume at the next checkpoint without re-reading the
whole repository.

The documents are mirrored between the two repositories:

| Repository | Responsibility |
| --- | --- |
| `0x9Server` | Go API, PostgreSQL migrations, sync engine, canonical blueprint catalog |
| `0x9Client` | Flutter app, Drift schema, sync worker, vendored blueprint asset |

`0x9Server/docs/phases/` and `0x9Client/docs/phases/` are kept identical. Paths
in the documents are workspace-relative (`0x9Server/...`, `0x9Client/...`); when
only one repository is checked out, treat the other as a sibling.

| Phase | Document | Status |
| --- | --- | --- |
| 1 | [Foundation & meta-engines](phase-01-foundation.md) | Complete |
| 2 | [Offline sync](phase-02-offline-sync.md) | Complete (verify on Codespaces) |
| 3 | [Adaptive POS counter, payments & documents](phase-03-pos-counter.md) | Complete |

## Rules that never change

These apply to every phase and every file:

1. **Offline first.** A business action commits to Drift/SQLite in one ACID
   transaction before anything touches the network. Sync replays commits later.
2. **Zero hardcoding.** Nouns, stages, tender types, prices, taxes, receipt
   layouts and form fields live in tenant data seeded from a blueprint. Code
   knows stable keys and structural rules only.
3. **Zero placeholders.** No TODOs, stubs, mock data or unfinished branches.
4. **UUID v7 primary keys**, `deleted_at` soft deletes; syncable rows are never
   hard-deleted.
5. **Money is integer UGX shillings.** Never floating point for currency.
6. **Tenant isolation.** Every tenant-owned syncable row carries `tenant_id`;
   every server query filters on it. `tenants` is the single exception: its
   primary key is the tenant id, so it is scoped by `id` (`syncengine.Table.Global`).
7. **One protocol, two implementations.** The Go registry
   (`0x9Server/internal/syncengine/schema.go`) and the Dart registry
   (`0x9Client/lib/core/sync/sync_registry.dart`) must describe the same 35
   tables in the same order. Change both in the same phase.
8. **Checkpoint discipline.** Finish a phase, list every file, give verification
   commands, stop, and wait for “Proceed to Phase N”.

## How to resume

1. Read this index and the latest phase document, wherever you checked out.
2. Run the verification commands for the repository you are in. If anything is
   red, fix it before adding new work.
3. Read the *Resume checklist* at the bottom of the latest document. It names the
   next files in dependency order.
4. Do not start the next phase until the user asks for it.
