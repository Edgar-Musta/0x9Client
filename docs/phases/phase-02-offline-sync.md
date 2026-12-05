# Phase 2 — Offline-first cloud sync

**Status: complete (code written; verify on Codespaces).**

> **Two repositories.** `0x9Server` owns the Go API, PostgreSQL migrations and
> this document's server half; `0x9Client` owns the Flutter/Drift app. Paths are
> workspace-relative. If you cloned only one repository, treat the other as a
> sibling checkout (`../0x9Server` or `../0x9Client`). The document is mirrored
> in both repositories and is kept identical.

| Area | Status |
| --- | --- |
| PostgreSQL migration & sync contract | Complete |
| Go push/pull engine | Complete |
| Device enrollment & device tokens | Complete |
| Go tests (`syncengine`, `api`, `device`) | Complete and green |
| Flutter schema v2, triggers & registry | Complete |
| Flutter sync worker, backoff & UI | Complete |
| End-to-end verification on Codespaces | Pending hardware/SDK run |

This document is the resume artifact. §8 describes the implemented client,
§10 holds the exact commands, and §11 is the final checklist.

## 1. Goal

A business keeps working with no network. Every local write commits to SQLite
first and is marked pending. When a connection appears, a background worker:

1. pushes pending rows in parent-first order in batches of ≤ 500,
2. pulls every row changed since the last cursor, per table, gzip-compressed,
3. reconciles conflicts deterministically and records new cursors,
4. repeats until both directions are quiet.

No screen may wait on the network for a local business action.

## 2. Sync contract added to every table

Migration `0x9Server/migrations/0002_phase2_sync.up.sql` adds, to all 35
syncable tables:

| Column | Type | Meaning |
| --- | --- | --- |
| `sync_status` | `text NOT NULL DEFAULT 'synced'` | `pending` on the device until the server acknowledges; `conflict` when reconciliation needs attention; always `synced` on the server |
| `revision` | `bigint NOT NULL DEFAULT 1` | Client-authored logical clock. The device increments it on every local write. Higher revision wins on push. |

Also added:

- `idx_<table>_sync ON <table> (tenant_id, updated_at, id)` — the delta index.
- `set_revision()` and a per-table `BEFORE UPDATE ... WHEN (NEW.revision =
  OLD.revision)` trigger, so **server-authored** writes (API PATCH, stock
  derivation) advance the clock but a sync push that explicitly sets a higher
  revision is not bumped.
- `sync_devices` — `id`, `tenant_id`, `user_id`, `branch_id`, `name` (1–80),
  `platform` enum, `token_hash` unique, `last_seen_at`, `revoked_at`, timestamps,
  `deleted_at`. It is server-only and not part of the sync registry.

`updated_at` remains the **server receipt clock** and the pull key. It is never
used to order conflicts: device clocks drift and a phone set two hours ahead
would otherwise win every write.

## 3. HTTP endpoints

All are under `/api/v1`, accept `Authorization: Bearer <jwt>` **or**
`X-Device-Token: 0x9d_...`, and are tenant-scoped from the principal.

**Scope exception.** `tenants` is the only syncable table without a
`tenant_id` column — its primary key *is* the tenant. `syncengine.Table.Global`
marks it, and every query scopes it with `id = principal.tenant`. A push whose
record id differs from the authenticated tenant is rejected as `invalid`. Every
other table is scoped with `tenant_id = principal.tenant`.

| Method & path | Purpose |
| --- | --- |
| `GET /sync/status` | Server clock, table capabilities, batch limits |
| `POST /sync/push` | Apply a batch of local commits |
| `GET /sync/pull?cursors=...&tables=...&limit=...` | Delta pull, gzip when `Accept-Encoding: gzip` |

### Push

```json
{
  "device_id": "0193...",
  "records": [
    {
      "table": "products",
      "id": "0193...",
      "revision": 4,
      "data": {
        "name": "Paracetamol 500mg",
        "sku": "PCM-500",
        "base_unit": "tablet",
        "cost_price": 120,
        "default_price": 300,
        "track_inventory": true,
        "created_at": "2026-12-05T09:00:00.000Z",
        "deleted_at": null
      }
    }
  ]
}
```

Rules:

- Body ≤ 8 MiB, ≤ 500 records. `data` is the row's snake_case columns; `id`,
  `tenant_id`, `updated_at`, `sync_status` and `revision` are ignored if sent.
- Numbers are decoded with `json.Number` and cast explicitly (`::bigint`,
  `::numeric`, …), so no money passes through a float.
- Each record runs in its own **savepoint**. One bad row cannot reject the batch.
- Table/column names must exist in `syncengine.Tables`; unknown names are
  rejected per record.
- Records are applied in the order given. The device must push parent tables
  first (the registry order is already parent-first).

Response:

```json
{
  "server_time": "2026-12-05T09:01:00Z",
  "results": [
    {
      "table": "products",
      "id": "0193...",
      "status": "applied",
      "revision": 4
    }
  ],
  "applied": 1,
  "duplicates": 0,
  "stale": 0,
  "rejected": 0
}
```

`status` is one of:

| Status | Meaning | Canonical row included? |
| --- | --- | --- |
| `applied` | Inserted or updated | no |
| `duplicate` | `incoming.revision == stored.revision` | yes |
| `stale` | `incoming.revision < stored.revision` | yes |
| `invalid` | Bad table/column/value/SQL error | no |

`invalid` results use friendly messages derived from the PostgreSQL error class
(`23505` conflict, `23503` missing dependency, `23502`/`23514` required field,
`22P02`/`22003`/`22007`/`22008` format). The device marks those rows `conflict`
rather than retrying forever.

### Pull

`cursors` is a URL-encoded JSON object keyed by table:

```
GET /api/v1/sync/pull?cursors={"products":{"updated_at":"2026-12-05T09:00:00Z","id":"0193..."}}&limit=300
```

- Keyset paging: `(updated_at, id) > (cursor.updated_at, cursor.id)`, ordered by
  `(updated_at, id)`, `LIMIT limit+1` to detect `has_more`.
- A missing/empty cursor means “from the beginning”; a missing `tables` list
  means every pullable table.
- Default limit 300, maximum 2000.
- Rows are `to_jsonb(t) - 'password_hash' - 'pin_hash'` where relevant.
- Soft-deleted rows are included, with `deleted_at` set; the device must delete
  them locally (or keep them hidden), never resurrect them.
- The client repeats until `has_more` is false for every table, persisting the
  returned cursor only after the page has been applied locally.

Response:

```json
{
  "server_time": "2026-12-05T09:01:00Z",
  "cursors": { "products": { "updated_at": "...", "id": "..." } },
  "changes": { "products": [ { "id": "...", "revision": 7, "...": "..." } ] },
  "has_more": false,
  "count": 1
}
```

## 4. Conflict resolution

Last-writer-wins keyed by `revision`, not wall-clock time:

- `incoming.revision > stored.revision` → update.
- `incoming.revision == stored.revision` → `duplicate`; return canonical row.
- `incoming.revision < stored.revision` → `stale`; return canonical row so the
  device overwrites its stale copy in place.
- The server never decrements or rewrites a client revision during a push.

The device uses the returned canonical row to repair its local copy and sets
that row to `synced` (for duplicate/stale) or `conflict` (for invalid).

## 5. Atomic stock derivation

Only `stock_movements` is pushed; `stock_balances` is **pull-only** and is
derived. For each applied movement:

1. Load the movement's previous effect (if it already existed).
2. Insert/update the movement in the savepoint.
3. Load its new effect.
4. Apply `-oldEffect` and `+newEffect` to the balance bucket.

Signed effect by `movement_type`:

| Movement type | Effect on balance |
| --- | --- |
| `opening_stock`, `purchase_receipt`, `sale_return`, `transfer_in`, `production_in` | `+abs(quantity)` |
| `sale`, `transfer_out`, `wastage`, `production_out` | `-abs(quantity)` |
| `adjustment` | `quantity` as entered (may be negative) |

Bucket key: `(tenant_id, branch_id, product_id, variant_id?, batch_id?, location)`.
Before touching it, the transaction takes
`pg_advisory_xact_lock(hashtextextended(bucketKey, 0))`, then matches the balance
using `COALESCE(variant_id, zeroUUID) = COALESCE($n::uuid, zeroUUID)` (same for
batch) because PostgreSQL unique indexes treat NULLs as distinct. Quantities are
exact rationals (`big.Rat`) written with `FloatString(4)`; no floats.

Because the old effect is subtracted first, edits and soft deletes of a movement
are reversible and idempotent.

## 6. Device enrollment

`POST /api/v1/auth/device-enroll` (rate-limited 10/hour per IP) is how an
offline-created business gets its first cloud identity without giving up its
locally generated UUIDs.

```json
{
  "device_name": "Counter tablet",
  "platform": "android",
  "tenant_id": "...", "branch_id": "...", "user_id": "...", "subscription_id": "...",
  "business_name": "...", "category": "pharmacy",
  "owner_name": "...", "owner_email": "...", "owner_password": "...", "owner_pin": "...",
  "branch_name": "Main Branch", "phone": "...", "address": "...", "tin": "..."
}
```

Decision table:

| Server state | Action |
| --- | --- |
| Tenant id unknown | `onboarding.Enroll` creates tenant/branch/owner/subscription with the supplied UUIDs and **does not seed** configuration, because the device already owns those rows and will push them |
| Tenant id known | Verify the owner password with bcrypt; refuse if local `user_id` or `branch_id` disagrees with the canonical account (`409 identity_conflict`) |
| No tenant id | Look up the account by email; it must already exist |

On success the response is `201` with:

```json
{
  "session": { "token": "<jwt>", "user": {...}, "tenant": {...}, "branch": {...} },
  "device": { "id": "...", "token": "0x9d_<base64url>", "platform": "android", ... }
}
```

- Token is 256 bits from `crypto/rand`, prefixed `0x9d_`; only its SHA-256 hash
  is stored in `sync_devices.token_hash`.
- `X-Device-Token` is accepted by `AuthenticateFlexible` alongside JWT.
- Revoked/deleted devices, inactive users and inactive tenants are rejected.
- `last_seen_at` is written at most once per 5 minutes.

The password is only used to **authorise enrollment**. Local PBKDF2 hashes stay
local; the server hashes the same plaintext with bcrypt once. Plaintext is never
stored on either side.

## 7. Go file map — `0x9Server` (complete)

| File | Responsibility |
| --- | --- |
| `migrations/0002_phase2_sync.up/down.sql` | Columns, indexes, revision trigger, `sync_devices` |
| `internal/syncengine/schema.go` | Registry of 35 tables: ordered parent-first, writable columns + SQL kinds, pushable/pullable, hidden credentials, `StockLedger` |
| `internal/syncengine/types.go` | Push/pull/result/cursor wire types |
| `internal/syncengine/service.go` | Push (savepoints, LWW, stock), Pull (keyset, hidden columns), validation/normalisation, error classification |
| `internal/device/device.go` | Token issue/authenticate (`0x9d_`, SHA-256) |
| `internal/api/sync_handlers.go` | `syncPush`, `syncPull`, `syncStatus`, cursor parsing, `json.Number` decoding |
| `internal/api/device_handlers.go` | Enrollment decision table above |
| `internal/middleware/middleware.go` | `AuthenticateFlexible`, `X-Device-Token` CORS |
| `internal/api/handler.go`, `cmd/api/main.go` | Wiring, rate limits, gzip route group |

## 8. Flutter implementation — `0x9Client` (complete)

### File map

| File | Responsibility |
| --- | --- |
| `lib/core/db/app_database.dart` | Schema v2, migration from v1, index + trigger installation, guard reset at open |
| `lib/core/db/tables/sync_tables.dart` | `SyncState` (KV: token, cursors, last sync, conflict messages) and `SyncGuard` (one row) |
| `lib/core/sync/sync_registry.dart` | Exact Dart mirror of `syncengine/schema.go`: 35 tables, column kinds, pushable/pullable/hidden/stock-ledger |
| `lib/core/sync/sync_models.dart` | Wire types: push results, pull outcome, cursor, enrollment, run totals, `SyncStatus` |
| `lib/core/sync/sync_values.dart` | ISO-8601 ↔ Drift epoch seconds, bool ↔ 0/1, JSONB, money/qty conversion |
| `lib/core/sync/sync_api.dart` | HTTP client for enroll/push/pull, error-envelope parsing, 30 s timeout, UTF-8 |
| `lib/core/sync/sync_engine.dart` | Push/pull loops, conflict bookkeeping, remote apply, enrollment payload |
| `lib/core/sync/sync_controller.dart` | Riverpod providers, connectivity/lifecycle/heartbeat triggers, backoff, single-flight |
| `lib/features/settings/sync/ui/cloud_sync_screen.dart` | Cloud sync screen and live `SyncBadge` |
| `test/sync_protocol_test.dart` | Registry invariants and pure value/record/cursor tests |

Dependencies added: `http: 1.2.2`, `connectivity_plus: 6.0.5`.

### Schema v2 and triggers

- All 35 tables carry `syncStatus` (default `pending`) and `revision` (default
  `1`) in Drift. Existing databases are upgraded with `ALTER TABLE`, and the
  two bookkeeping tables are created.
- `_installSyncSchema` adds a partial index on pending rows and an
  `AFTER UPDATE` trigger per table:

```sql
CREATE TRIGGER trg_<t>_sync_update
AFTER UPDATE ON <t> FOR EACH ROW
WHEN (SELECT remote_apply FROM sync_guard WHERE id = 1) = 0
  AND NEW.revision = OLD.revision
BEGIN
  UPDATE <t> SET revision = OLD.revision + 1, sync_status = 'pending'
  WHERE id = NEW.id;
END
```

- Inserts need no trigger: the column defaults are already `pending` / `1`.
- The trigger only fires when `revision` did not change, so its own recursive
  update terminates even with `recursive_triggers` enabled.
- `beforeOpen` re-enables foreign keys and forces `remote_apply = 0`, so a crash
  mid-sync can never leave triggers suppressed.

### Worker mechanics

**Push.** Pending rows are read per table in registry (parent-first) order,
`ORDER BY created_at, id`, until the batch reaches 500. Each result is handled
inside one guarded transaction:

| Result | Local action |
| --- | --- |
| `applied` | `sync_status='synced'` where `revision <= acknowledged revision` |
| `duplicate` / `stale` | Write the canonical row back if its revision is ≥ the local one, then mark synced |
| `invalid` | `sync_status='conflict'` and store the message under `conflict:<table>:<id>` |

If the user edited the row while the request was in flight, its revision is now
higher than the acknowledgement, so it stays pending and is pushed again.
`retryConflicts` resets conflict rows to pending **under the guard** (no revision
bump) and clears the messages.

**Pull.** One transaction per page:

1. Set `remote_apply = 1`.
2. Walk tables parent-first. Each row write runs in a `SAVEPOINT sync_row`.
3. On success, `RELEASE`; on failure (usually a missing parent), `ROLLBACK TO`
   and count the row as deferred.
4. Advance a table's cursor only when every row for that table applied. If any
   row deferred, the previous cursor is kept and the page is retried next run.
5. Cursor writes and row writes commit together.

A pulled row is written only when `incoming.revision >= local.revision`; a local
row with newer unsynced edits is left pending. `updated_at` is stored from the
server row because it is the server receipt clock.

**Stock balance identity.** `stock_balances` rows are created server-side with
server UUIDs. If a pulled balance matches the same bucket
(`tenant, branch, product, variant?, batch?, location`) as an existing local row
with a different id, the local row adopts the server id inside the savepoint
before the values are applied. Without this the unique bucket index would block
every balance pull.

### Enrollment from the app

`SyncEngine.enroll` reads the local tenant, main branch, owner user and
subscription, then posts their UUIDs plus business/owner fields to
`/auth/device-enroll`. The server either attaches to an existing account or
creates the offline business without reseeding it. Only the returned device
token is stored in `sync_state`; pull cursors are cleared so the first sync is a
full pull.

### Controller and UI

- `syncControllerProvider` starts once, watches connectivity, app resume and a
  45-second heartbeat, and exposes `SyncStatus`.
- Failures back off `4s, 8s, …` capped at 5 minutes plus up to 25 % jitter.
  Success with rows still pending schedules a drain 3 seconds later.
- Runs are single-flight: a timer, a manual tap and a resume event share one
  in-flight future.
- The settings AppBar shows a live badge (synced / pending / syncing / offline /
  conflicts / cloud off). The Cloud sync screen handles enrollment, status,
  manual sync, conflict retry and disconnect.

## 9. Decisions that are easy to break

- **Revision, not time.** Never order conflicts by `updated_at`.
- **`tenants` is global.** It has no `tenant_id`; scope it with `id = tenant`.
  The registry's `Global` flag is the only place that exception lives.
- **`updated_at` is server-authored.** A client push must not send it.
- **The local trigger is UPDATE-only.** Inserts rely on column defaults; adding
  an insert trigger would double-increment revisions.
- **`stock_balances` is never pushed.** Balances are derived server-side; pushing
  them would double-count. Pending counts exclude pull-only tables.
- **Balance ids are adopted on pull.** The server creates balance rows, so the
  client may need to rename its local bucket row to the server id.
- **Acknowledgements are conditional.** A row is marked synced only when the
  local revision is not newer than the acknowledged/canonical revision.
- **Deferred rows hold the whole table cursor.** Never advance past a row that
  could not be written.
- **Enrollment must not seed.** The device already has those rows and will push
  them; seeding would create duplicates with different UUIDs.
- **Push must stay parent-first** (tenant → branch/user → catalog → stock →
  orders → ledger) or foreign keys fail.
- **Server PATCH bumps revision via trigger.** Do not bump it in application code
  as well, or clients will see gaps.
- **Pull cursors advance only after the page is applied.** Advancing first can
  lose rows if the app dies mid-page.
- **Hidden columns must stay hidden.** `users.password_hash` and `pin_hash` are
  subtracted in both pull and canonical push responses.
- **Token is shown once.** Only the SHA-256 hash is stored; there is no “show
  token again” endpoint.

## 10. Verification

Server repository:

```bash
cd 0x9Server
gofmt -l .            # must print nothing
go build ./...
go vet ./...
go test ./...

# with PostgreSQL up (docker compose up -d db)
go run ./cmd/api

curl -s localhost:8080/healthz
curl -s localhost:8080/readyz
curl -s localhost:8080/api/v1/sync/status   # 401 without a token, by design
```

Manual smoke test (after the Flutter side exists, or with curl):

1. `POST /api/v1/auth/device-enroll` with a fresh tenant id and valid payload →
   `201`, capture `device.token`.
2. `POST /api/v1/sync/push` with `X-Device-Token` and one `categories` row →
   `applied: 1`.
3. Repeat the same push → `duplicates: 1`.
4. Lower the revision → `stale: 1`.
5. `GET /api/v1/sync/pull` with no cursors → the row appears; cursor returned.
6. Push a `sale` movement and check `stock_balances` decreased by the quantity
   via `GET /sync/pull?tables=stock_balances`.

Client repository:

```bash
cd ../0x9Client
bash scripts/check_blueprints.sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
flutter test test/sync_protocol_test.dart
```

The registry mirror was checked mechanically against
`0x9Server/internal/syncengine/schema.go` while both files were written: 35
tables, identical names, column order and column kinds. Re-run that comparison
whenever either registry changes.

Full end-to-end (Codespaces, backend running, Android emulator or Chrome):

1. Fresh install → onboarding wizard → create a business.
2. Settings → Cloud sync → connect with the owner email/password.
3. Watch the badge move from `Cloud off` → `Syncing` → `Synced`.
4. Edit the business profile twice; pending count returns and drains.
5. Stop the backend; edit again. Badge shows `Offline`; no write is lost.
6. Restart the backend. The heartbeat/connectivity trigger drains the queue.
7. In a second client (or curl with the same device token), push a row with a
   higher revision; the first device pulls it and reconciles.

## 11. Resume checklist

Backend:

- [x] Migration 0002 (columns, indexes, triggers, `sync_devices`)
- [x] Sync registry (including the global `tenants` case), push/pull types and service
- [x] Device token service
- [x] Enrollment handler + flexible auth middleware
- [x] Sync HTTP handlers and router wiring
- [x] Go unit tests (`syncengine` registry/validation/effect/global, `api` cursor parsing, `device` tokens)
- [x] `gofmt`, `go build`, `go vet`, `go test` green

Flutter:

- [x] Add `connectivity_plus` + `http` pins
- [x] Drift schema v2 columns, `sync_state`, `sync_guard`
- [x] Local pending/revision triggers and migration for existing DBs
- [x] Dart sync registry mirroring `schema.go`
- [x] Push/pull client (ISO-8601 ↔ Drift epoch seconds, exact numeric handling)
- [x] Remote apply transaction with `remote_apply` guard and per-row savepoints
- [x] Sync controller: connectivity, backoff, single-flight, status snapshot
- [x] Enrollment flow from the app (business + credentials → device token)
- [x] Sync badge + Cloud sync settings screen
- [x] Pure-helper tests (`test/sync_protocol_test.dart`)
- [ ] `flutter pub get`, `build_runner`, `flutter analyze`, `flutter test` on Codespaces
- [ ] End-to-end smoke test with the running Go API
- [x] Mark this document complete (code-level) and issue the Phase 2 checkpoint report
