import SwiftUI
import AppKit
import Foundation

struct DuplicateScanProgressView: View {
    let folderPaths: [String]
    let onComplete: (([DuplicateGroup]) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var isScanning = true
    @State private var progress = 0.0
    @State private var currentFile = ""
    @State private var processedFiles = 0
    @State private var totalFiles = 0
    @State private var activities: [ActivityLog] = []
    @State private var duplicates: [DuplicateGroup] = []
    @State private var cancel = CancelFlag()
    @State private var canDismiss = false
    @State private var showResults = false
    /// The copy being moved to the Trash. One at a time, so two copies cannot go at once.
    @State private var trashing: URL?
    @State private var trashedCount = 0
    @State private var showError = false
    @State private var errorMessage = ""
    
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Duplicate Scan Progress")
                        .font(.title)
                        .fontWeight(.bold)
                    Text("Scanning: \(folderPaths.joined(separator: ", "))")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Button("✕") { dismiss() }
                    .font(.title2)
                    .foregroundColor(.secondary)
                    .buttonStyle(PlainButtonStyle())
            }
            .padding(.top, 20)
            
            if isScanning {
                VStack(spacing: 16) {
                    HStack {
                        ProgressView(value: progress)
                            .progressViewStyle(LinearProgressViewStyle())
                            .scaleEffect(y: 2)
                        Text("\(Int(progress * 100))%")
                            .font(.headline)
                            .fontWeight(.bold)
                            .foregroundColor(.blue)
                    }
                    Text("\(processedFiles) of \(totalFiles) files scanned")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    if !currentFile.isEmpty {
                        HStack {
                            Image(systemName: "doc")
                                .foregroundColor(.blue)
                            Text("Current: \(currentFile)")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(8)
                    }
                }
                .padding()
                .background(Color.blue.opacity(0.05))
                .cornerRadius(12)
            }
            
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Activities")
                        .font(.headline)
                    Spacer()
                    if isScanning {
                        HStack(spacing: 4) {
                            Circle().fill(Color.green).frame(width: 8, height: 8)
                            Text("Live").font(.caption).foregroundColor(.green)
                        }
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(activities) { activity in
                            ActivityRow(activity: activity)
                        }
                    }
                }
                .frame(maxHeight: 200)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                )
            }
            
            if showResults {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Scan Complete!")
                        .font(.headline)
                        .foregroundColor(.green)
                    Text(duplicates.isEmpty ? (trashedCount > 0 ? "No duplicates left." : "No duplicates found.") : "Found \(duplicates.count) groups of identical files (\(ByteCountFormatter.string(fromByteCount: wastedBytes, countStyle: .file)) in extra copies).")
                        .font(.subheadline)
                        .foregroundColor(.primary)
                    if trashedCount > 0 {
                        Text("\(trashedCount) \(trashedCount == 1 ? "copy" : "copies") moved to the Trash. You can put them back from there.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if !duplicates.isEmpty {
                        ScrollView {
                            LazyVStack(alignment: .leading) {
                            ForEach(duplicates) { group in
                                VStack(alignment: .leading) {
                                    Text("\(group.files.first?.lastPathComponent ?? "") · \(group.files.count) copies · \(ByteCountFormatter.string(fromByteCount: group.size, countStyle: .file)) each")
                                        .font(.headline)
                                    ForEach(group.files, id: \.self) { url in
                                        copyRow(url, in: group)
                                    }
                                }
                                .padding(.bottom, 8)
                            }
                            }
                        }
                        .frame(maxHeight: 320)
                    }
                }
                .padding()
                .background(Color.green.opacity(0.1))
                .cornerRadius(12)
            }
            
            Spacer()
            
            HStack(spacing: 16) {
                if isScanning {
                    Button("Stop") {
                        cancel.value = true
                        isScanning = false
                        addActivity("Scan stopped by user", type: .warning)
                        canDismiss = true
                    }
                    .buttonStyle(.bordered)
                }
                if showResults || canDismiss {
                    Button("Close") {
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.bottom, 20)
        }
        .frame(minWidth: 500, minHeight: 600)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear(perform: startScan)
        .alert("Error", isPresented: $showError) {
            Button("OK") { }
        } message: {
            Text(errorMessage)
        }
    }
    
    private func copyRow(_ url: URL, in group: DuplicateGroup) -> some View {
        HStack {
            Text(url.path)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(url.path)
            Spacer()
            if trashing == url { ProgressView().controlSize(.small) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .accessibilityLabel("Show \(url.path) in Finder")
            Button("Move to Trash", role: .destructive) { trash(url, in: group) }
                .disabled(trashing != nil)
                .accessibilityLabel("Move \(url.path) to the Trash")
        }
        .controlSize(.small)
    }

    private func trash(_ url: URL, in group: DuplicateGroup) {
        guard trashing == nil else { return }
        trashing = url
        // Checking the copies again can take a while for large files.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DuplicateTrash.trash(url, in: group) }
            DispatchQueue.main.async {
                trashing = nil
                switch result {
                case .success:
                    duplicates = duplicates.removing(url)
                    trashedCount += 1
                    addActivity("Moved to the Trash: \(url.path)", type: .success)
                    onComplete?(duplicates)
                case .failure(let error):
                    showError(message: "\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
    }

    private var wastedBytes: Int64 {
        duplicates.reduce(0) { $0 + $1.size * Int64($1.files.count - 1) }
    }

    private func startScan() {
        let roots = folderPaths.map { URL(fileURLWithPath: $0) }
        let flag = cancel
        addActivity("Scanning \(roots.count) folder(s) and their subfolders. Skipping apps and code projects.", type: .info)
        DispatchQueue.global(qos: .userInitiated).async {
            let found = DuplicateFinder.findDuplicates(
                in: roots,
                progress: { done, total, url in
                    DispatchQueue.main.async {
                        self.processedFiles = done
                        self.totalFiles = total
                        self.progress = total > 0 ? Double(done) / Double(total) : 0
                        self.currentFile = url.lastPathComponent
                    }
                },
                isCancelled: { flag.value }
            )
            DispatchQueue.main.async {
                self.duplicates = found
                self.isScanning = false
                self.showResults = true
                self.canDismiss = true
                self.addActivity(flag.value
                    ? "Scan stopped. Showing \(found.count) groups found so far."
                    : "Scan complete. Found \(found.count) groups of identical files.", type: .success)
                self.onComplete?(found)
            }
        }
    }

    private func addActivity(_ message: String, type: ActivityType) {
        let activity = ActivityLog(message: message, type: type, timestamp: Date())
        activities.append(activity)
    }
    
    private func showError(message: String) {
        errorMessage = message
        showError = true
    }
} 
/// Shared stop signal read from the background scan.
final class CancelFlag {
    var value = false
}
