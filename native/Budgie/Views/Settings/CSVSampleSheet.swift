import BudgieCore
import SwiftUI
import UniformTypeIdentifiers

/// The example has no dependency on the user's ledger or currency settings.
struct CSVSample: Transferable {
    static let header = "date,type,category,description,amount"
    static let data = header + "\n2026-04-09,expense,Groceries,Market,24.50\n2026-04-10,income,Salary,Pay,1250.00\n"

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { _ in Data(data.utf8) }
            .suggestedFileName("Budgie-example.csv")
    }

    /// Use the parser's record numbers and reasons. Values quoted in an
    /// error can contain financial information or an entire multi-line cell.
    static func issues(_ errors: [String]) -> String? {
        guard !errors.isEmpty else { return nil }
        var rows = errors.prefix(3).map { error in
            String(error.prefix { $0 != "\"" }).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if errors.count > rows.count { rows.append("And \(errors.count - rows.count) more") }
        return rows.joined(separator: "\n")
    }
}

struct CSVSampleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sample: some View {
        Text(CSVSample.data.trimmingCharacters(in: .newlines))
            .textStyle(.sheetRowValue)
            .fixedSize()
            .textSelection(.enabled)
            .accessibilityLabel("Sample CSV with two transactions")
            .accessibilityValue("April 9, 2026. Expense, Groceries, Market, 24.50. April 10, 2026. Income, Salary, Pay, 1250.00.")
            .accessibilityAction(named: "Copy sample CSV") { UIPasteboard.general.string = CSVSample.data }
            .accessibilityIdentifier("csv.sample.text")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.spacingM) {
                    Text("Start with five columns in order. Use date, type, category, description and amount as the header row.")
                        .textStyle(.bodyMedium)
                    GlowCard {
                        // Preserve real line breaks and copyable CSV, even at
                        // the largest font sizes. Each line is one record.
                        ViewThatFits(in: .horizontal) {
                            sample
                            VStack(alignment: .leading, spacing: Metrics.spacingS) {
                                ScrollView(.horizontal) {
                                    sample.padding(.bottom, Metrics.spacingS)
                                }
                                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                                .scrollIndicatorsFlash(onAppear: !reduceMotion)
                                Label("Scroll for all columns", systemImage: "arrow.left.and.right")
                                    .textStyle(.note)
                                    .foregroundStyle(BudgieColor.textSecondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    Text("Use YYYY-MM-DD for dates and income or expense for the type. Include a category. A description can be blank.")
                        .textStyle(.bodyMedium)
                    Text("Use a nonnegative amount with a decimal point. The type determines whether it adds to or subtracts from your balance.")
                        .textStyle(.bodyMedium)
                    Text("Import adds new transactions. You’ll see the counts for duplicates and invalid rows before saving.")
                        .textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                    ShareLink(item: CSVSample(), preview: SharePreview("Budgie-example.csv")) {
                        HStack(spacing: Metrics.spacingS) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 18, weight: .semibold)).accessibilityHidden(true)
                            Text("Save CSV").textStyle(.textLink)
                        }
                        .foregroundStyle(BudgieColor.onAccent)
                        .padding(.vertical, Metrics.spacingS)
                        .padding(.horizontal)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(BudgieColor.accent, in: Capsule())
                    }
                    .accessibilityLabel("Save sample CSV")
                    .accessibilityIdentifier("csv.sample.save")
                }
                .foregroundStyle(BudgieColor.textPrimary)
                .padding(Metrics.pageHorizontal)
            }
            .budgiePageBackground()
            .navigationTitle("CSV sample")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
