/// Movement types accepted by the server registry. The client stores the
/// operator's positive quantity and derives the sign with the exact same rules
/// `0x9Server/internal/syncengine/service.go` applies when it derives
/// `stock_balances` from the movement ledger.
const Set<String> kInboundMovements = <String>{
  'opening_stock',
  'purchase_receipt',
  'sale_return',
  'transfer_in',
  'production_in',
};

const Set<String> kOutboundMovements = <String>{
  'sale',
  'transfer_out',
  'wastage',
  'production_out',
};

/// The movement types available to the POS and catalog screens. Purchasing and
/// transfers are intentionally absent until Phase 4.
const List<String> kPhase3MovementTypes = <String>[
  'opening_stock',
  'adjustment',
  'sale',
  'sale_return',
];

/// Signed effect of [quantity] on the stock bucket. Adjustments keep the sign
/// the operator entered; every other type is normalised by direction.
double stockEffect(String movementType, double quantity) {
  if (kInboundMovements.contains(movementType)) return quantity.abs();
  if (kOutboundMovements.contains(movementType)) return -quantity.abs();
  return quantity;
}

bool isInboundMovement(String movementType) =>
    kInboundMovements.contains(movementType);

bool isOutboundMovement(String movementType) =>
    kOutboundMovements.contains(movementType);
