# Phase 1 — Foundation, blueprints and the five meta-engines

**Status: complete.** Verified with `go build`, `go vet`, `go test`,
`flutter analyze` and `flutter test` as described at the bottom.

> **Two repositories.** The system lives in `0x9Server` (Go API, PostgreSQL,
> migrations) and `0x9Client` (Flutter/Drift app). Paths in this document are
> workspace-relative. If you cloned only one repository, treat the other as a
> sibling checkout (`../0x9Server` or `../0x9Client`). The document is mirrored
> in both repositories and is kept identical.

## 1. What this phase delivers

A business can be created **without a network connection**, entirely on the
device, and is structurally identical to one created through the API:

- 35 PostgreSQL tables and a matching Drift database (UUID v7 keys, soft deletes,
  branch scoping, integer-shilling money).
- A shared 16-category blueprint catalog
  (`0x9Server/internal/blueprints/blueprints.json`) consumed by a Go merge
  engine and a Dart mirror of the same engine.
- Offline onboarding in one SQLite transaction: tenant, trial subscription, main
  branch, owner credentials, chart of accounts and every meta-engine seed.
- Server onboarding in one PostgreSQL transaction with the same result.
- The five meta-engines below, each with a settings UI and reactive readers.
- JWT login (email/password and staff PIN), tenant profile and staff CRUD.

## 2. The five meta-engines

| # | Engine | Tables | What it drives |
| --- | --- | --- | --- |
| 1 | Custom fields | `custom_field_definitions` | Dynamic forms for products, categories, customers, orders, order items, suppliers; visibility on POS grid, receipt, invoice and reports |
| 2 | Terminology | `terminology_overrides` | Every user-facing noun, read reactively (`termProvider('unit_space')` → “Table” vs “Counter”) |
| 3 | Order pipeline | `workflow_stages` | Stages, colours, ordering, start/paid invariants, triggers (stock deduction, printing, manager PIN, kitchen notify, editable, terminal) |
| 4 | Document templates | `document_templates` | Receipt/invoice/report layouts as ordered blocks with `{{token}}` interpolation and a paper-shaped preview |
| 5 | Payments, pricing and tax | `payment_methods`, `price_tiers`, `tax_rules` | Tender types mapped to ledger accounts, mobile-money references, EFRIS codes, price tiers, inclusive/exclusive tax |

`chart_of_accounts` provides the 22 default ledger accounts these engines point
at. The engines store **configuration**, not compiled behaviour.

## 3. Data model (35 tables)

| Group | Tables |
| --- | --- |
| Tenancy & identity | `tenants`, `subscriptions`, `branches`, `users` |
| Meta-engines & ledger config | `chart_of_accounts`, `custom_field_definitions`, `terminology_overrides`, `workflow_stages`, `document_templates`, `payment_methods`, `price_tiers`, `tax_rules` |
| Catalog | `categories`, `products`, `product_variants`, `product_units`, `product_batches`, `product_serials`, `product_recipes`, `product_prices` |
| Stock | `stock_balances`, `stock_movements`, `stock_transfers`, `stock_transfer_items` |
| POS, CRM & purchasing | `register_shifts`, `customers`, `suppliers`, `purchase_orders`, `purchase_order_items`, `orders`, `order_items`, `order_payments`, `expenses` |
| Accounting | `journal_entries`, `journal_entry_lines` |

Conventions across every syncable table:

- `id uuid` — UUID v7 generated on the device (server-generated only where a
  row originates server-side, e.g. the ledger seed).
- `tenant_id uuid` — present on every row, including child rows.
- `created_at`, `updated_at timestamptz` — `updated_at` is maintained by the
  `set_updated_at()` trigger.
- `deleted_at timestamptz` — soft delete; a deleted row still syncs so the
  deletion propagates.
- Money columns are `BIGINT` (whole shillings) or `NUMERIC(18,2)`; quantities are
  `NUMERIC(18,4)`.

## 4. How the pieces connect

```mermaid
flowchart LR
    B[0x9Server/internal/blueprints/blueprints.json] --> G[Go blueprint engine]
    B --> D[0x9Client/assets/blueprints.json]
    G -->|POST /auth/onboarding| P[(PostgreSQL)]
    D -->|one SQLite tx| S[(Drift / SQLite)]
    S -->|Phase 2 push| P
    P -->|Phase 2 pull| S
    P --> API[Go API :8080]
    S --> UI[Flutter screens]
    UI -->|reactive providers| S
```

The server's embedded copy is canonical. It is vendored to the client as
`0x9Client/assets/blueprints.json` by `0x9Client/scripts/sync_blueprints.sh`
(default source: the sibling `0x9Server` checkout). `0x9Server/scripts/check_blueprints.sh`
validates the canonical file and `0x9Client/scripts/check_blueprints.sh` fails
when the vendored copy drifts. Both merge engines apply tenant overrides on top
of the blueprint definition, which is why no screen contains industry
vocabulary.

Offline provisioning order (one transaction): `tenants` → `subscriptions` →
`branches` → `users` → `chart_of_accounts` → terminology → workflow stages →
payment methods → tax rules → price tiers → custom fields → document templates.

## 5. HTTP surface at the end of Phase 1

| Method & path | Auth | Purpose |
| --- | --- | --- |
| `GET /healthz`, `GET /readyz` | none | Liveness / database readiness |
| `GET /api/v1/blueprints` | none | Catalog summaries |
| `GET /api/v1/blueprints/{key}` | none | Full category definition |
| `POST /api/v1/auth/login` | none, rate-limited | Email + password session |
| `POST /api/v1/auth/pin-login` | none, rate-limited | Staff PIN session |
| `POST /api/v1/auth/onboarding` | none, rate-limited | Create tenant + seed config |
| `GET /api/v1/auth/me`, `POST /api/v1/auth/refresh` | JWT | Session |
| `GET/PATCH /api/v1/tenant` | JWT | Business profile |
| `GET/POST /api/v1/users`, `GET/PATCH/DELETE /api/v1/users/{id}` | JWT | Staff |
| `.../custom-fields`, `.../terminology`, `.../workflow-stages`, `.../document-templates`, `.../payment-methods`, `.../price-tiers`, `.../tax-rules`, `.../branches` | JWT | Generic CRUD per meta-engine |

Every protected query filters by the principal's `tenant_id` taken from the JWT;
the tenant id is never accepted from the request body.

## 6. Key files

Backend — the `0x9Server` repository:

- `0x9Server/migrations/0001_phase1.up.sql` — all DDL, `set_updated_at()`, trigger loop.
- `0x9Server/internal/blueprints/` — embedded catalog, merge and validation engine.
- `0x9Server/internal/onboarding/service.go` — transactional provisioning.
- `0x9Server/internal/auth/auth.go` — JWT, bcrypt password/PIN, timing equaliser.
- `0x9Server/internal/api/` — router, auth, tenant, users, generic CRUD.
- `0x9Server/internal/middleware/` — logger, CORS, security headers, rate limit.

Flutter — the `0x9Client` repository:

- `0x9Client/lib/core/db/tables/` — Drift table definitions
  (`tenancy_tables.dart`, `meta_tables.dart`, `catalog_tables.dart`,
  `operations_tables.dart`).
- `0x9Client/lib/core/db/app_database.dart` — schema, indexes, web options.
- `0x9Client/lib/core/db/seed/blueprint_seeder.dart` — offline seeding.
- `0x9Client/lib/core/blueprints/blueprint_models.dart` — Dart mirror.
- `0x9Client/lib/features/onboarding/` — wizard, controller, service.
- `0x9Client/lib/features/settings/` — one screen per meta-engine.
- `0x9Client/lib/core/security/local_credentials.dart` — PBKDF2 hashes.

## 7. Decisions that are easy to break

- **The blueprint catalog is embedded and copied, never fetched at runtime.**
  Onboarding must work with no network.
- **IDs are generated on the device.** Server code preserves them; do not
  reassign IDs during sync or offline rows lose their foreign keys.
- **`updated_at` is server-maintained.** Phase 2 reuses it as the pull clock, so
  clients must never author it.
- **Seeding is idempotent by construction** (new tenant, empty tables). Phase 2
  enrollment deliberately does *not* seed, because the device already owns those
  rows and will push them.
- **No sales or stock logic exists yet.** Phase 1 tables exist; behaviour arrives
  in later phases.

## 8. Verification

```bash
# Both repositories checked out side by side; run from the workspace root.

cd 0x9Server
bash scripts/check_blueprints.sh
gofmt -l .          # must print nothing
go build ./...
go vet ./...
go test ./...

cd ../0x9Client
bash scripts/check_blueprints.sh   # compares against the sibling server copy
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

The Flutter generated files (`*.g.dart`) are not committed; run
`build_runner` after changing tables, DAOs or Riverpod annotations.

## 9. What Phase 2 adds on top

Phase 2 does not change Phase 1's schema shape; it adds two columns to every
syncable table (`sync_status`, `revision`), a `sync_devices` table, device
enrollment, and the push/pull protocol. See
[phase-02-offline-sync.md](phase-02-offline-sync.md).
