import BudgieCore
import SwiftUI

/// One card of rows with a hairline between them, each swiping to delete. The
/// swipe slides a row (on the card fill) over the delete background; the card
/// clips it at its edge.
struct DeletableRowsCard<Row: View>: View {
    let rows: [LedgerRow]
    @Binding var pendingDelete: TransactionRecord?
    @ViewBuilder let content: (LedgerRow) -> Row

    var body: some View {
        GlowCard(padding: Metrics.listCardPadding) {
            CardRowStack(count: rows.count) {
                ForEach(rows) { row in
                    // One child per record lets the lazy stack defer offscreen rows,
                    // including each row's optional divider.
                    VStack(spacing: 0) {
                        if row.id != rows.first?.id { Hairline().padding(.horizontal, Metrics.hairlineInset) }
                        SwipeToDeleteRow {
                            pendingDelete = row.record
                        } content: {
                            content(row).background(BudgieColor.card)
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}

/// A plain reference for a value recomputed only when its key changes, held in
/// `@State` so reading it in `body` is not an observed change.
final class SingleSlotCache<Key: Equatable, Value> {
    private var slot: (key: Key, value: Value)?

    func value(for key: Key, _ compute: () -> Value) -> Value {
        if let slot, slot.key == key { return slot.value }
        let value = compute()
        slot = (key, value)
        return value
    }
}
