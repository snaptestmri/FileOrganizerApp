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
    /// When set, folder rows get the "Keep together / Sort individually / Leave in place" menu.
    /// The category and subfolder are those the folder should go to, if known.
    var onChooseFolder: ((DryRunRow, FolderChoice, String?, String?) -> Void)? = nil
    /// When set, a row with an unknown name asks about it. Called with the name and the user's answer.
    var onAnswerPerson: ((String, Bool) -> Void)? = nil
    /// When set, a row with a region found only in its text asks about it. Called with the row and the answer.
    var onAnswerRegion: ((DryRunRow, Bool) -> Void)? = nil
    /// Source paths the user has already labelled (corrected or confirmed).
    var labeledPaths: Set<String> = []
    @State private var filter: Filter = .changes
    @State private var exportMessage: String?

    enum Filter: String, CaseIterable, Identifiable {
        case changes = "Will Move"
        case review = "Needs Review"
        case unchanged = "Won't Move"
        case all = "All Files"
        var id: String { rawValue }
    }

    private var visibleRows: [DryRunRow] {
        switch filter {
        case .changes: return report.rows.filter { $0.action.movesFile }
        case .review: return report.rows.filter { $0.action.isHeld }
        case .unchanged: return report.rows.filter { !$0.action.movesFile && !$0.action.isHeld }
        case .all: return report.rows
        }
    }

    /// Only the AI organizer can check a folder, so only it gets the review tab.
    private var filters: [Filter] {
        Filter.allCases.filter { $0 != .review || onCorrect != nil }
    }

    private func title(_ filter: Filter) -> String {
        filter == .review ? "\(filter.rawValue) (\(report.reviewCount))" : filter.rawValue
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
                ForEach(filters) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Table(visibleRows) {
                TableColumn("File Name") { row in
                    Label(row.title, systemImage: row.kind == .file ? "doc" : "folder")
                        .lineLimit(1).truncationMode(.middle).help(row.title)
                }
                .width(min: 120, ideal: 170)
                TableColumn("Current Location") { row in
                    Text(DryRunReport.display(row.currentLocation))
                        .lineLimit(1).truncationMode(.head)
                        .foregroundColor(.secondary)
                        .help(DryRunReport.display(row.currentLocation))
                }
                .width(min: 90, ideal: 120)
                TableColumn("Proposed Location") { row in
                    Text(proposed(row))
                        .lineLimit(1).truncationMode(.head)
                        .foregroundColor(row.action.movesFile ? .purple : .secondary)
                        .help(proposed(row))
                }
                .width(min: 110, ideal: 150)
                TableColumn("Action") { row in
                    Text(row.action.rawValue)
                        .font(.caption)
                        .foregroundColor(color(for: row.action))
                        .help(row.reason ?? "")
                }
                .width(min: 90, ideal: 150)
                TableColumn("Correct Folder") { row in
                    if row.kind != .file {
                        if onChooseFolder != nil { folderMenu(for: row) }
                    } else if onCorrect != nil, row.sourcePath != nil {
                        correctionMenu(for: row)
                    }
                }
                .width(min: onCorrect == nil ? 0 : 90, ideal: onCorrect == nil ? 0 : 110, max: onCorrect == nil ? 0 : 220)
                TableColumn("Reason") { row in
                    Text(reason(row))
                        .font(.caption)
                        .lineLimit(1).truncationMode(.tail)
                        .foregroundColor(.secondary)
                        .help(reason(row))
                }
                .width(min: 120, ideal: 240)
            }
            .frame(minHeight: 180, maxHeight: 320)
            .onAppear {
                if report.moveCount == 0 && report.reviewCount > 0 { filter = .review }
            }

            if let exportMessage {
                Text(exportMessage)
                    .font(.caption)
                    .foregroundColor(.green)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private func personQuestion(for row: DryRunRow) -> some View {
        if let onAnswerPerson, let name = row.suggestedName {
            Section("Is this about \(name)?") {
                Button("Yes, file under \(name)") { onAnswerPerson(name, true) }
                Button("No, not another person") { onAnswerPerson(name, false) }
            }
            Divider()
        }
    }

    @ViewBuilder
    private func regionQuestion(for row: DryRunRow) -> some View {
        if let onAnswerRegion, let region = row.suggestedRegion {
            Section("Its text mentions \(region). Is it a \(region) document?") {
                Button("Yes, file under \(region)") { onAnswerRegion(row, true) }
                Button("No, leave the region out") { onAnswerRegion(row, false) }
            }
            Divider()
        }
    }

    private func folderMenu(for row: DryRunRow) -> some View {
        Menu {
            personQuestion(for: row)
            ForEach(FolderChoice.allCases, id: \.self) { choice in
                Button(choice.title) { onChooseFolder?(row, choice, row.category, row.subfolder) }
            }
            Divider()
            Menu("Keep together in…") {
                ForEach(ClassificationConstants.personalDomainCategories, id: \.self) { category in
                    Section(category) {
                        ForEach(ClassificationConstants.personalDomainSubfolders[category] ?? [], id: \.self) { sub in
                            Button(sub) { onChooseFolder?(row, .keepTogether, category, sub) }
                        }
                    }
                }
            }
        } label: {
            Text(row.suggestedName != nil ? "Answer…" : "Folder…").foregroundColor(.accentColor)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Choose what happens to this folder. Your choice is remembered for later runs.")
    }

    @ViewBuilder
    private func correctionMenu(for row: DryRunRow) -> some View {
        let labeled = row.sourcePath.map(labeledPaths.contains) ?? false
        Menu {
            personQuestion(for: row)
            regionQuestion(for: row)
            if let onConfirm, row.method != ClassificationMethod.user.rawValue {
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
            Text(asks(row) ? "Answer…" : row.corrected ? "Corrected" : (labeled ? "Confirmed" : "Check…"))
                .foregroundColor(asks(row) ? .accentColor : row.corrected ? .orange : (labeled ? .green : .accentColor))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Pick the right folder. Your answer is used for this run and saved as a label to improve the classifier.")
    }

    private func asks(_ row: DryRunRow) -> Bool { row.suggestedName != nil || row.suggestedRegion != nil }

    private var summary: String {
        var parts = ["\(report.rows.count - report.count(.opened)) items checked", "\(report.moveSummary) would move"]
        if report.reviewCount > 0 { parts.append("\(report.reviewCount) need review") }
        let renamed = report.count(.moveRenamed)
        if renamed > 0 { parts.append("\(renamed) of them renamed to avoid a name clash") }
        let dup = report.count(.alreadyThere)
        if dup > 0 { parts.append("\(dup) skipped: identical copy already there") }
        let same = report.count(.noChange) + report.count(.leftInPlace)
        if same > 0 { parts.append("\(same) stay where they are") }
        return parts.joined(separator: " · ")
    }

    private func proposed(_ row: DryRunRow) -> String {
        let folder = DryRunReport.display(row.proposedLocation)
        return row.kind == .set || row.proposedName == row.fileName ? folder : "\(folder) as \(row.proposedName)"
    }

    /// Confidence, then why the file was given this folder.
    private func reason(_ row: DryRunRow) -> String {
        [row.suggestedName.map { "Is this about \($0)?" }, row.suggestedRegion.map { "Is this a \($0) document?" },
         row.confidence.map { "\(Int(($0 * 100).rounded()))%" }, row.reason]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func color(for action: DryRunRow.Action) -> Color {
        switch action {
        case .move: return .primary
        case .moveRenamed: return .orange
        case .alreadyThere, .needsReview, .needsPerson, .needsRegion: return .orange
        case .noChange, .opened, .leftInPlace: return .secondary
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
