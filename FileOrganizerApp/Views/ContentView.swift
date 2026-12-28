import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationView {
            List {
                NavigationLink("AI Classification") {
                    FolderSelectionView()
                }
                NavigationLink("Duplicate Checker") {
                    DuplicateCheckerView()
                }
                NavigationLink("iCloud File Browser") {
                    iCloudFileBrowserView()
                }
                NavigationLink("Settings") {
                    SettingsView()
                }
            }
            .listStyle(SidebarListStyle())
            .frame(minWidth: 150)
            .navigationTitle("File Organizer")

            // Default view when nothing is selected
            VStack {
                Image(systemName: "folder.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.secondary)
                Text("Select an option from the sidebar")
                    .font(.title3)
                    .foregroundColor(.secondary)
            }
        }
        .frame(minWidth: 400, minHeight: 500)
    }
}
