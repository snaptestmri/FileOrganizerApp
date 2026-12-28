import SwiftUI
import CryptoKit

struct DuplicateCheckerView: View {
    /// Several folders can be compared at once, e.g. Documents and Downloads.
    @State private var selectedFolders: [String] = []
    @State private var duplicates: [DuplicateGroup] = []
    @State private var showProgress = false
    
    var body: some View {
        VStack(spacing: 30) {
            // Header
            VStack(spacing: 8) {
                Text("Duplicate Checker")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                Text("Find files with identical content across one or more folders, including subfolders.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 40)
            
            // Folder Selection
            VStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(selectedFolders.count > 1 ? "Selected Folders" : "Selected Folder")
                        .font(.headline)
                        .foregroundColor(.primary)
                    if selectedFolders.isEmpty {
                        Text("No folder selected. You can add more than one, such as Documents and Downloads.")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                            )
                    } else {
                        Text(selectedFolders.joined(separator: "\n"))
                            .font(.body)
                            .foregroundColor(.secondary)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                            )
                    }
                }
                Button(action: selectFolder) {
                    HStack {
                        Image(systemName: "folder")
                        Text(selectedFolders.isEmpty ? "Browse for Folders" : "Add Another Folder")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color.blue)
                    .cornerRadius(10)
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 40)
            
            Spacer()
            
            // Action Button
            VStack(spacing: 16) {
                Button(action: { showProgress = true }) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        Text("Scan for Duplicates")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(selectedFolders.isEmpty ? Color.gray : Color.green)
                    .cornerRadius(10)
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(selectedFolders.isEmpty)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
        }
        .frame(minWidth: 500, minHeight: 400)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
        .sheet(isPresented: $showProgress) {
            DuplicateScanProgressView(folderPaths: selectedFolders) { found in
                self.duplicates = found
            }
            .frame(minWidth: 500, minHeight: 600)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    private func selectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls where !selectedFolders.contains(url.path) {
                selectedFolders.append(url.path)
            }
        }
    }
}

extension Data {
    /// Real SHA-256 digest as lowercase hex. Duplicate detection groups files by this value,
    /// so it must be collision-resistant (the previous djb2-style Int hash was not).
    func sha256() -> String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
} 