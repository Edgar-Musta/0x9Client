# 0x9Client

The Flutter app for **0x9POS** — an offline-first, infinitely configurable point
of sale + ERP for the Ugandan market.

This repository is the client half of a two-repository system:

| Repository | Responsibility |
| --- | --- |
| `0x9Server` | Go API, PostgreSQL schema, push/pull sync engine, canonical industry blueprints |
| **0x9Client** (this one) | Flutter app, Drift/SQLite system of record, background sync worker, settings UI |

The device is the system of record while trading. Every business action commits
to SQLite in one ACID transaction and is marked `pending`; a background worker
pushes it to `0x9Server` and pulls other devices' changes.

---

## Layout

```text
0x9Client/
├── lib/
│   ├── app/                    App shell and design tokens
│   ├── core/
│   │   ├── blueprints/         Dart mirror of the catalog engine
│   │   ├── db/                 Drift tables, DAOs, seeder, sync triggers
│   │   ├── providers/          Reactive vocabulary + engine streams
│   │   ├── security/           PBKDF2 password/PIN hashing
│   │   └── sync/               Registry, HTTP client, worker, controller
│   ├── features/               Onboarding, counter, pipeline, catalog, sales, shifts, settings
│   └── shared/                 Reusable UI and dynamic form renderer
├── assets/blueprints.json      Vendored catalog (canonical copy lives in 0x9Server)
├── test/
├── web/                        Web bootstrap (Codespaces-friendly)
├── docs/phases/                Per-phase resume documents (mirrored from 0x9Server)
└── scripts/                    Blueprint sync/check + Drift web runtime fetch
```

The app contains application code, assets and the web bootstrap, not the
generated `android/`, `ios/` or `linux/` platform folders. Generate them once on
a machine that has Flutter:

```bash
flutter create . --project-name zero9pos --platforms=android,ios,web
```

---

## Quickstart (Codespaces / Linux)

In a fresh Codespace without Flutter:

```bash
git clone https://github.com/flutter/flutter.git -b 3.24.5 --depth 1 "$HOME/flutter"
export PATH="$PATH:$HOME/flutter/bin"
flutter config --no-analytics
flutter precache --web
```

Then, in this repository:

```bash
# Optional: refresh the vendored catalog from the sibling server checkout
bash scripts/sync_blueprints.sh

flutter pub get

# Required once, and after changing Drift tables/DAOs or Riverpod annotations
dart run build_runner build --delete-conflicting-outputs

flutter analyze
flutter test
```

### Run on the web

Drift needs two runtime files at the web root. Fetch versions that match the
resolved `drift` package from the lockfile:

```bash
bash scripts/fetch_drift_web.sh
flutter run -d chrome --web-port 3000 \
  --dart-define=API_BASE_URL=http://localhost:8080
```

`API_BASE_URL` defaults to `http://localhost:8080`; set it to the forwarded URL
of the API when the two run on separate ports. On mobile/desktop, Drift uses
native SQLite and the web files are not needed.

The first build regenerates `lib/**/*.g.dart`; generated files are intentionally
not committed.

---

## Offline and sync behaviour

- **Schema v2** adds `sync_status` and `revision` to all 35 tables. An
  `AFTER UPDATE` trigger marks a row `pending` and bumps its revision in the
  same commit; inserts rely on column defaults.
- **Push** sends pending rows parent-first in batches of ≤ 500.
  `applied` / `duplicate` / `stale` / `invalid` are reconciled locally, with
  canonical rows written back under a guard that suppresses the triggers.
- **Pull** applies a page transactionally and advances a table's cursor only
  when every row on the page was written. Deferred rows hold the cursor.
- **Triggers** watch connectivity, app resume and a 45-second heartbeat;
  failures back off exponentially with jitter. Runs are single-flight.
- **Cloud sync screen** (Settings) handles device enrollment, live status,
  manual sync, conflict retry and disconnect. The AppBar badge shows the state.

The client never authors `updated_at` or `sync_status = synced` directly; the
worker owns those transitions.

---

## Blueprints

Onboarding is fully offline, so the catalog ships in the asset bundle. The
canonical file lives in the server repository at
`0x9Server/internal/blueprints/blueprints.json`. After the server catalog
changes, run:

```bash
bash scripts/sync_blueprints.sh            # default: ../0x9Server
bash scripts/check_blueprints.sh           # fails on drift when the sibling exists
```

---

## Verification

```bash
bash scripts/check_blueprints.sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

With both repositories checked out, the server commands are:

```bash
cd ../0x9Server
gofmt -l .
go build ./...
go vet ./...
go test ./...
```

---

## Documentation

- [`docs/phases/README.md`](docs/phases/README.md) — phase index and resume rules.
- [`docs/phases/phase-01-foundation.md`](docs/phases/phase-01-foundation.md) — schema, blueprints, meta-engines.
- [`docs/phases/phase-02-offline-sync.md`](docs/phases/phase-02-offline-sync.md) — sync contract, push/pull, device enrollment.
- [`docs/phases/phase-03-pos-counter.md`](docs/phases/phase-03-pos-counter.md) — adaptive counter, split payments, pipeline, returns, shifts and documents.

The documents are mirrored from `0x9Server/docs/phases/` and kept identical.
They cover both repositories so an agent working in either one can see how the
pieces connect.

## Checkpoints

Phase 1 (foundation), Phase 2 (offline sync) and Phase 3 (adaptive counter) are
complete. The next phase begins only on the explicit instruction
**“Proceed to Phase 4”**.
