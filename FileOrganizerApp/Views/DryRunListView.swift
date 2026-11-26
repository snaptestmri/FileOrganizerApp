import SwiftUI
import AppKit

/// Dry-run table: file name, current location, proposed location and what would happen.
/// Shared by the keyword and AI organizers. Nothing on disk changes while this is shown.
struct DryRunListView: View {
    let report: DryRunReport
    /// When set, each row gets a "Correct Folder" menu. Called with the row and the chosen pair.
    var onCorrect: ((DryRunRow, String, String) -> Void)? = nil
    /// When set, the menu also offers "Looks right" to confirm the classifier's answer.
    var onConfirm: ((DryRunRow) -> Void)? = nil
    /// Source paths the user has already labelled (corrected or confirmed).
    var labeledPaths: Set<String> = []
    @State private var filter: Filter = .changes
    @State private var exportMessage: String?

    enum Filter: String, CaseIterable, Identifiable {
        case changes = "Will Move"
        case unchanged = "Won't Move"
        case all = "All Files"
        var id: String { rawValue }
    }

    private var visibleRows: [DryRunRow] {
        switch filter {
        case .changes: return report.rows.filter { $0.action.movesFile }
        case .unchanged: return report.rows.filter { !$0.action.movesFile }
        case .all: return report.rows
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Dry Run")
                    .font(.headline)
                Text("Nothing has been moved.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: export) {
                    Label("Export CSV…", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .disabled(report.rows.isEmpty)
            }

            Text(summary)
                .font(.caption)
                .foregroundColor(.secondary)

            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Table(visibleRows) {
                TableColumn("File Name") { row in
                    Text(row.fileName).lineLimit(1).truncationMode(.middle).help(row.fileName)
                }
                .width(min: 140, ideal: 220)
                TableColumn("Current Location") { row in
                    Text(DryRunReport.display(row.currentLocation))
                        .lineLimit(1).truncationMode(.head)
                        .foregroundColor(.secondary)
                        .help(DryRunReport.display(row.currentLocation))
                }
                .width(min: 110, ideal: 170)
                TableColumn("Proposed Location") { row in
                    Text(proposed(row))
                        .lineLimit(1).truncationMode(.head)
                        .foregroundColor(row.action.movesFile ? .purple : .secondary)
                        .help(proposed(row))
                }
                .width(min: 110, ideal: 190)
                TableColumn("Action") { row in
                    Text(row.action.rawValue)
                        .font(.caption)
                        .foregroundColor(color(for: row.action))
                        .help(row.reason ?? "")
                }
                .width(min: 90, ideal: 150)
                TableColumn("Correct Folder") { row in
                    if onCorrect != nil, row.sourcePath != nil {
                        correctionMenu(for: row)
                    }
                }
                .width(min: onCorrect == nil ? 0 : 110, ideal: onCorrect == nil ? 0 : 140, max: onCorrect == nil ? 0 : 220)
            }
            .frame(minHeight: 180, maxHeight: 320)

            if let exportMessage {
                Text(exportMessage)
                    .font(.caption)
                    .foregroundColor(.green)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private func correctionMenu(for row: DryRunRow) -> some View {
        let labeled = row.sourcePath.map(labeledPaths.contains) ?? false
        Menu {
            if let onConfirm, !row.corrected {
                Button("Looks right") { onConfirm(row) }
                Divider()
            }
            ForEach(ClassificationConstants.personalDomainCategories, id: \.self) { category in
                Section(category) {
                    ForEach(ClassificationConstants.personalDomainSubfolders[category] ?? [], id: \.self) { sub in
                        Button {
                            onCorrect?(row, category, sub)
                        } label: {
                            if row.category == category && row.subfolder == sub {
                                Label(sub, systemImage: "checkmark")
                            } else {
                                Text(sub)
                            }
                        }
                    }
                }
            }
        } label: {
            Text(row.corrected ? "Corrected" : (labeled ? "Confirmed" : "Check…"))
                .foregroundColor(row.corrected ? .orange : (labeled ? .green : .accentColor))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Pick the right folder. Your answer is used for this run and saved as a label to improve the classifier.")
    }

    private var summary: String {
        var parts = ["\(report.rows.count) files checked", "\(report.moveCount) would move"]
        let renamed = report.count(.moveRenamed)
        if renamed > 0 { parts.append("\(renamed) of them renamed to avoid a name clash") }
        let dup = report.count(.alreadyThere)
        if dup > 0 { parts.append("\(dup) skipped: identical copy already there") }
        let same = report.count(.noChange) + report.count(.noRule)
        if same > 0 { parts.append("\(same) stay where they are") }
        return parts.joined(separator: " · ")
    }

    private func proposed(_ row: DryRunRow) -> String {
        let folder = DryRunReport.display(row.proposedLocation)
        return row.proposedName == row.fileName ? folder : "\(folder) as \(row.proposedName)"
    }

    private func color(for action: DryRunRow.Action) -> Color {
        switch action {
        case .move: return .primary
        case .moveRenamed: return .orange
        case .alreadyThere: return .orange
        case .noChange, .noRule: return .secondary
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.title = "Export Dry Run"
        panel.nameFieldStringValue = report.suggestedFileName
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try report.write(to: url)
            exportMessage = "Saved \(report.rows.count) rows to \(url.path)"
        } catch {
            exportMessage = "Could not save: \(error.localizedDescription)"
        }
    }
}
