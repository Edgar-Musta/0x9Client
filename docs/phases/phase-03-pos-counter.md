# Phase 3 — Adaptive POS counter, payments & documents

**Status:** complete · **Depends on:** Phase 1 (schema, meta-engines) and Phase 2
(sync) · **Next:** Phase 4 (multi-branch inventory, purchasing and transfers).

Phase 3 turns the configured business into a working till. Every screen reads
tenant data — terminology, workflow, tender types, price tiers, tax rules,
custom fields and document layouts — and none of it assumes retail, food or any
other industry.

## What this phase added

| Area | Delivered |
| --- | --- |
| Counter | Adaptive grid, search, category filter, price-tier selection, USB HID scanner, camera scanner on phones/tablets, weighing-scale capture, line editing with units, batches (FEFO or explicit), serial/IMEI selection and dynamic line fields |
| Basket | Customer picker, tier, order discount, notes, reference, unit-space term and dynamic order fields; hold, resume, discard |
| Payment | Split tender across any configured method (cash, MTN MoMo, Airtel Money, bank card, customer credit, loyalty points), reference capture, loyalty conversion and credit-limit validation |
| Workflow | Visual board driven by `workflow_stages`; move, advance, manager-PIN gates, stage triggers, settle, cancel and kitchen tickets |
| Returns | Line and quantity selection against a sale, prior-return subtraction, serial selection, stock restoration, refund payment in the original branch |
| Shifts | Open/close a register shift, opening float, counted cash and variance, live expected-cash report and history |
| Documents | Template-driven 58 mm/80 mm receipts, A4 invoice/quotation, kitchen ticket, barcode label, share-as-PDF, optional network ESC/POS |
| Catalog | Product editor with variants, units and conversions, tier prices, batches, serials, recipes, stock entries, custom fields and label printing; category and customer management with loyalty adjustments |
| Sales | History, detail, outstanding-balance collection, returns and documents |

No Drift migration was needed. The Phase 1 schema already had every column, and
the Phase 2 sync registry is unchanged at **35 tables**.

## Application shape

`lib/app/app.dart` now boots into `HomeShell` instead of the settings screen.

```
HomeShell (lib/features/home/home_shell.dart)
├── Sell       → CounterScreen            features/counter/pos_screen.dart
├── Pipeline   → PipelineScreen           features/pipeline/pipeline_screen.dart
├── Catalog    → CatalogScreen            features/catalog/catalog_screen.dart
├── Sales      → SalesScreen              features/orders/sales_screen.dart
├── Shifts     → ShiftsScreen             features/shifts/shifts_screen.dart
└── Settings   → SettingsHome             features/settings/ui/settings_home.dart
```

Wide layouts use a `NavigationRail`; narrow ones use a bottom `NavigationBar`.
Settings is still the configuration home and now includes a **Printing & till**
card.

Providers for the whole phase live in
`lib/core/providers/pos_providers.dart`: catalog/sales DAOs, stock, checkout,
pipeline and document services, session, active branch, catalog streams, stock
index, open shift, shift totals, pipeline/held/history queries and the cart
controller.

## Counter and basket

### Pricing

`CartPricing.of` in `lib/core/domain/cart_models.dart` is the single money path
for the UI, the stored order and documents.

- Gross is `round(unitPrice × quantity)`.
- Line discount is clamped to gross.
- An order-level discount is allocated across lines proportionally, with the
  remainder assigned by largest fractional part, so the lines always add up.
- Inclusive tax is extracted from the discounted net; exclusive tax is added.
- Invariant: `subtotal − discountTotal + exclusive tax = total`.

Nothing in the UI recomputes a total independently.

### Scanning and weighing

- **USB HID:** `CounterScreen` owns a root `KeyboardListener`. When the CATALOG
  (not a text field) has focus, characters feed `BarcodeBuffer`
  (`lib/core/domain/barcode_buffer.dart`). Enter yields a code only if it arrived
  as one burst and meets the minimum length.
- **Camera:** only offered on Android/iOS through `mobile_scanner`
  (`camera_scanner.dart`). Desktop always keeps the HID path.
- **Scale:** `ScaleReading.parse` accepts Adam-style frames (`ST,GS, 12.450 kg`),
  comma decimals and g/kg/lb/oz; `valueIn` converts to the product base unit.
  `showScaleDialog` is always available from the line sheet.

Scanned codes resolve through `catalog_dao.findByBarcode` and then
`findSerialByCode`. A simple product is added immediately at quantity 1; a
product with variants, units, batches, serials or required line fields opens the
line sheet pre-filled.

### Line configuration

`showAddLineSheet` (`features/counter/add_line_sheet.dart`) is the only line
editor. It enforces:

- positive price and quantity;
- serial-selected count equals the whole-number quantity;
- available stock unless `allow_negative_stock` is on;
- base-unit conversion for stock (`quantity × conversion_factor`);
- FEFO by default when batches exist; an explicit batch overrides;
- dynamic `order_item` fields from the Custom Fields engine.

### Held baskets

Held sales are ordinary `orders` rows with:

- `custom_data.held = true`;
- `stage_id = NULL`, so `watchPipelineOrders` (`stage_id NOT NULL`) never sees
  them and `watchHeldOrders` does;
- no stock movement and no serial reservation.

`checkout_service.holdCart` inserts the rows. `holds_sheet.dart` rebuilds a cart
with `cartFromOrder`, which restores products, units, tax rules, tiers, serials
and custom data. Resuming loads the cart with `heldOrderId`; charging or
discarding soft-cancels and soft-deletes the held row.

## Checkout and split payments

`showPaymentSheet` builds one card per active `payment_methods` row. It is not
aware of “cash” or “MoMo” as business rules: it reacts to
`method_type`, `requires_reference`, the tenant loyalty value and the selected
customer's credit limit.

`CheckoutService.checkout` runs in one SQLite transaction:

1. Inserts the order at the paid stage with `stock_deducted = true`.
2. Applies non-credit tenders first, capping each at the remaining due; cash
   overpayment becomes change. Loyalty tender converts at
   `tenant.settings.loyalty_point_value`.
3. Applies credit tenders last as `order_payments.status = 'pending'`. They
   count toward coverage but **not** toward `amount_paid`; `balance_due` remains.
   The customer's outstanding credit excludes this order and must stay within
   the limit.
4. Inserts lines and deducts stock once (`StockService.deductForSale`, which
   handles recipes/FEFO), marks serials sold and writes `serial_ids` into the
   line's `custom_data`.
5. Inserts payments, redeems loyalty points and discards a resumed held basket.

`CheckoutResult` carries total, paid, balance, change and whether the initial
stage asked for a ticket or kitchen notification.

Direct checkout uses the initial stage triggers (`print_ticket_on_enter`,
`notify_kitchen`) but always lands at the paid terminal stage.

## Workflow board

`PipelineScreen` renders one column per active stage ordered by `sort_order`.
Cards show order number, unit space, age, total and paid/open. Tapping opens the
order sheet with lines, totals, payments, notes and actions.

`PipelineService.move` enforces:

- only `sale` orders move;
- cancelled and already-completed orders cannot move backwards;
- `require_manager_pin` verifies a PBKDF2 PIN against active owner/manager rows;
- `deduct_stock_on_enter` deducts stock exactly once via
  `custom_data.stock_deducted`;
- `print_ticket_on_enter` and `notify_kitchen` are returned to the caller and
  recorded in `custom_data`;
- a terminal **paid** stage requires coverage ≥ total, then sets `completed_at`;
- a terminal **cancel** stage refuses if a completed payment exists, restores
  stock and serials when `stock_deducted` is true, reverses pending payments and
  sets `cancelled_at`.

Settling a pipeline order uses `CheckoutService.settleOrder`: collect only the
remaining amount, insert payments, move to the paid stage, set `completed_at`,
then deduct stock if it has not already left.

The counter's “Pipeline” button inserts an unpaid order at the chosen stage via
`sendToPipeline`. The initial stage may carry the deduct trigger; later stages
apply theirs when entered.

## Returns and refunds

`ReturnScreen` shows every original line with what is still returnable.
`CheckoutService.returnHistory` subtracts prior returns by
`product_id|variant_id`.

`CheckoutService.refund`:

- accepts positive quantities and produces a positive-valued `order_type =
  'return'` order linked with `custom_data.original_order_id`;
- rejects quantities above the remaining amount and totals above the original
  sale;
- requires one selected serial per returned serialized unit;
- restores stock as `sale_return` and serials to `in_stock`;
- records a positive refund payment with the chosen method and reference;
- refuses credit as a refund method (a refund pays the customer);
- adjusts loyalty points back when the refund method is loyalty.

Return payments reduce the shift's expected cash through the signed
`shiftTotals` query.

## Quotations

The counter can save a quotation instead of charging. It writes
`order_type = 'quotation'`, the initial stage, `custom_data.is_quotation = true`,
no payments, no stock and no serial reservation, and prints through
`quotation_a4`.

## Register shifts

- `ensureOpenShift` finds the current user's open shift at the branch, or asks
  for a register name and opening float and calls `salesDao.openShift`.
- The counter, pipeline sends, holds and refunds all require an open shift.
  Quotations do not.
- `showCloseShiftDialog` computes expected cash (`opening float + completed cash
  sales − completed cash refunds`), accepts counted cash and notes, and stores
  `closing_cash`, `expected_cash` and `variance`.
- `showShiftReport` and the Shifts tab show sales, returns, discounts, tax,
  tenders, cash movement, expected/counted/variance and history.

Only one shift per user per branch may be open; `openShift` enforces it.

## Documents and printing

`DocumentService` resolves a tenant template by `kind` and interpolates order,
tenant, customer and line tokens into the block layout. Missing templates raise
`DocumentIssue`; there is no silent fallback.

Kinds used by the phase: `receipt_58`, `receipt_80`, `invoice_a4`,
`quotation_a4`, `kitchen_ticket`, `barcode_label`.

`PrintService` has two paths, selected in **Settings → Printing & till**:

- `system`: renders a PDF and opens the platform print dialog;
- `network` with a host: streams ESC/POS over TCP 9100 when the document fits the
  raw path; otherwise the system dialog remains the fallback and says so.

The same settings screen stores receipt paper (58/80 mm), label width/height,
loyalty point value and `allow_negative_stock` in the tenant settings document
via `tenancyDao.mergeSettings`.

`document_actions.dart` offers only the documents the tenant has: thermal
receipt, A4 invoice, work ticket, quotation, share PDF. Auto-print is a tenant
setting; labels print from the product editor.

## Catalog and customers

`CatalogScreen` has Products, Categories and Customers.

The product editor (`features/catalog/product_editor_screen.dart`) creates or
updates the product, then manages:

- variants (name, SKU, barcode, price override);
- units with a conversion factor (stock is always kept in base units);
- tier prices written through `saveTierPrices`;
- batches per branch (number, expiry, cost);
- serials per branch (serial/IMEI, in-stock only deletable);
- recipe components deducted instead of the product's own stock;
- opening stock/adjustments through `stockService.recordEntry`, which writes the
  ledger and the balance bucket together;
- dynamic `product` fields and barcode-label printing.

Category dialogs and customer dialogs are tenant data. Customer management
includes loyalty adjustments, credit limit edits and soft deletion.

## Decisions that are easy to break

1. **Held means `stage_id IS NULL`.** Do not give held orders a stage; the
   pipeline query and stock expectations depend on the distinction.
2. **Credit payments stay `pending`.** They cover an order but never increase
   `amount_paid`. `balance_due` is what the customer still owes.
3. **`stock_deducted` is the idempotency flag.** Every path that deducts or
   restores stock for an order must respect it.
4. **Serials reserve only on a real sale.** Holds and quotations do not.
5. **Positive returns.** The server CHECKs require positive quantities, totals
   and payments on `order_type = 'return'`; the sign lives in the order type and
   the stock movement, not in the stored numbers.
6. **Shift cash is signed by query.** Return payments subtract because
   `shiftTotals` negates payments whose order is a return.
7. **The order number suffix is per install.** `order_number` is unique per
   tenant; `OrderNumberService` appends the `sync_state` install suffix.
8. **No document fallback.** A missing template is a configuration error shown
   to the operator.
9. **Pricing is domain code.** Screens display `CartPricing`; they must not
   recompute totals with floating point.
10. **Catalog writes are DAO writes.** Product editors never update Drift tables
    directly; revision triggers then enqueue them for sync.

## Files added or changed in this phase

### Client

- `lib/app/app.dart` — boots into `HomeShell`.
- `lib/core/providers/pos_providers.dart` — session, branch, catalog streams,
  stock index, shifts, shift totals, pipeline, history, cart controller.
- `lib/features/home/home_shell.dart` — adaptive navigation.
- `lib/features/counter/pos_screen.dart` — counter, cart, scan buffer, actions.
- `lib/features/counter/add_line_sheet.dart` — units, batches, serials, scale,
  line fields.
- `lib/features/counter/cart_loader.dart` — rebuild a cart from a held or
  pipeline order.
- `lib/features/counter/payment_sheet.dart` — split payment UI.
- `lib/features/counter/customer_picker.dart`,
  `lib/features/catalog/customer_form.dart` — customer selection and editing.
- `lib/features/counter/holds_sheet.dart` — held baskets.
- `lib/features/counter/scale_dialog.dart` — scale frame entry.
- `lib/features/counter/camera_scanner.dart` — mobile camera scanning.
- `lib/features/counter/user_switch.dart` — PIN user switch.
- `lib/features/shifts/shift_dialogs.dart` — open, close and report.
- `lib/features/shifts/shifts_screen.dart` — register workspace.
- `lib/features/orders/document_actions.dart` — print/share entry points.
- `lib/features/orders/sales_screen.dart` — history, detail, collect balance,
  returns.
- `lib/features/pipeline/pipeline_screen.dart` — board and order sheet.
- `lib/features/catalog/catalog_screen.dart` — products, categories, customers.
- `lib/features/catalog/product_editor_screen.dart` — full product editor.
- `lib/features/settings/printing/printing_settings_screen.dart`.
- `lib/features/settings/ui/settings_home.dart` — printing card and Phase 3
  footer.
- `test/phase3_counter_test.dart` — barcode, scale, pricing, stock signs.

The Phase 3 service and domain layer already existed at the start of the phase
and is unchanged except for the provider additions: `checkout_service.dart`,
`pipeline_service.dart`, `stock_service.dart`, `document_service.dart`,
`print_service.dart`, `cart_models.dart`, `scale_reading.dart`,
`barcode_buffer.dart` and `stock_effect.dart`.

### Server

No server code changed in this phase. The API and sync registry already accept
the rows the client writes. Phase 3 exercises them through the client.

## Verification

From `0x9Client/`:

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

From `0x9Server/`:

```bash
go vet ./...
go test ./...
```

Blueprint sanity (both repositories should report the same catalog):

```bash
python - <<'PY'
import json
for path in ('0x9Server/internal/blueprints/blueprints.json',
             '0x9Client/assets/blueprints.json'):
    with open(path, encoding='utf-8') as fh:
        catalog = json.load(fh)
    bases = catalog['bases']
    print(path, len(bases), sorted(bases))
PY
```

Manual smoke test on one device:

1. Onboard a retail business and confirm the till opens on **Sell**.
2. Open a shift with a float.
3. Add a product, change quantity and price, apply an order discount.
4. Charge with cash above the total; confirm change and a receipt.
5. Charge again with two tenders (for example cash + MTN MoMo reference).
6. Hold a basket, resume it, then discard it; confirm no stock moved.
7. Send an order to the pipeline, advance it, add a payment, settle it and
   confirm stock left once.
8. Return one unit of a completed sale; confirm stock and serial state return.
9. Close the shift and compare counted cash with expected cash.
10. Create a product with a variant, a unit, a tier price, a batch and a serial;
    print a barcode label.
11. Disable the receipt template and confirm the operator sees a configuration
    error rather than a blank receipt.

## Resume checklist for Phase 4

1. Read this document and `phase-02-offline-sync.md`.
2. Run the verification commands above.
3. Phase 4 adds purchasing, suppliers, transfers and branch-aware stock. The
   tables (`purchase_orders`, `purchase_order_items`, `stock_transfers`,
   `stock_transfer_items`, `suppliers`) already exist and are in both sync
   registries.
4. Reuse `StockService` for receipts and transfers rather than writing buckets
   directly. Movement types reserved for the phase include `purchase_receipt`,
   `transfer_out` and `transfer_in`.
5. Keep the branch selected in `selectedBranchIdProvider` as the scope for all
   new screens.
6. Do not change the 35-table sync registry order; any new table must be added to
   both registries and both migrations in the same change.
