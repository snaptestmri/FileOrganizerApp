import SwiftUI

struct SettingsView: View {
    @State private var openAIKey: String = ""
    @State private var anthropicKey: String = ""
    @State private var showOpenAIKey: Bool = false
    @State private var showAnthropicKey: Bool = false
    @State private var hasExistingOpenAIKey: Bool = false
    @State private var hasExistingAnthropicKey: Bool = false
    @State private var openAISaved: Bool = false
    @State private var anthropicSaved: Bool = false
    @State private var openAITesting: Bool = false
    @State private var anthropicTesting: Bool = false
    @State private var openAITestResult: String? = nil
    @State private var anthropicTestResult: String? = nil
    @State private var showError = false
    @AppStorage(DebugLog.settingKey) private var debugLogging = false
    @State private var errorMessage = ""
    @ObservedObject private var profileStore = ProfileStore.shared
    @State private var aliasesText: String = ""
    @State private var employersText: String = ""
    @State private var newPersonName: String = ""
    @State private var newPersonTokens: String = ""
    @State private var profileSavedMessage: String?
    @State private var savedAnswerCount = 0
    @State private var confirmsClearingAnswers = false
    /// Nil until the first check is done.
    @State private var ollamaStatus: OllamaStatus?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection
                
                Divider()

                profileSection

                Divider()
                
                openAISection
                
                Divider()
                
                anthropicSection
                
                Divider()
                
                ollamaSection
                
                Divider()

                savedAnswersSection

                Divider()
                
                infoSection
            }
            .padding(24)
            .frame(maxWidth: 700)
        }
        .frame(minWidth: 600, minHeight: 500)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            loadAPIKeys()
            loadProfileFields()
            savedAnswerCount = LabelStore.shared.labels().count
            AppActivation.activate()
        }
        .task { ollamaStatus = await OllamaStatus.check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { ollamaStatus = await OllamaStatus.check() }
        }
        .onTapGesture {
            AppActivation.activate()
        }
        .alert("Error", isPresented: $showError) {
            Button("OK") { }
        } message: {
            Text(errorMessage)
        }
    }
    
    // MARK: - Header Section
    
    private var headerSection: some View {
        SettingsPageHeader(
            title: "Settings",
            subtitle: "Your profile and AI service configuration."
        )
    }

    // MARK: - Profile Section

    private var profileSection: some View {
        SettingsSection(
            icon: "person.crop.circle",
            iconColor: .purple,
            title: "About Me",
            subtitle: "Subject-aware filing: your files vs other people; region only when not default"
        ) {
            MacTextField(
                text: profileBinding(\.fullName),
                placeholder: "Full name",
                focusOnAppear: profileStore.profile.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .frame(height: 24)

            MacTextField(text: $aliasesText, placeholder: "Also called (comma-separated aliases)")
                .frame(height: 24)

            MacTextField(text: profileOptionalStringBinding(\.homeRegion), placeholder: "Default region (e.g. California)")
                .frame(height: 24)

            Text("Only non-default regions become folder names (e.g. New-York/Finance/…). Default region is not prefixed on every file.")
                .font(.caption)
                .foregroundColor(.secondary)

            MacTextField(text: $employersText, placeholder: "Employers (optional, comma-separated)")
                .frame(height: 24)

            Toggle("File other people's documents under Others/", isOn: profileBinding(\.enableSubjectFolders))

            HStack {
                Text("Others folder name")
                MacTextField(text: profileBinding(\.othersRootFolderName), placeholder: "Others")
                    .frame(width: 140, height: 24)
            }

            Divider()

            Text("Known other people (optional)")
                .font(.subheadline)
                .fontWeight(.medium)

            HStack {
                MacTextField(text: $newPersonName, placeholder: "Display name")
                    .frame(height: 24)
                MacTextField(text: $newPersonTokens, placeholder: "Match tokens (comma-separated)")
                    .frame(height: 24)
                Button("Add") {
                    profileStore.addKnownPerson(
                        displayName: newPersonName,
                        matchTokens: newPersonTokens
                    )
                    newPersonName = ""
                    newPersonTokens = ""
                }
                .disabled(newPersonName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if profileStore.knownPeople.isEmpty {
                Text("Example: Jon Richardson — richardson, jon-paul, jon_paul")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                List {
                    ForEach(profileStore.knownPeople) { person in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.displayName)
                                .fontWeight(.medium)
                            Text(person.matchTokens.joined(separator: ", "))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .onDelete { profileStore.removeKnownPerson(at: $0) }
                }
                .frame(minHeight: 80, maxHeight: 160)
            }

            if let problem = profileStore.problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .textSelection(.enabled)
            }

            HStack {
                Button("Save Profile") {
                    saveProfileFields()
                }
                .buttonStyle(.borderedProminent)

                if let msg = profileSavedMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
        }
    }

    private func loadProfileFields() {
        aliasesText = profileStore.profile.nameAliases.joined(separator: ", ")
        employersText = profileStore.profile.employers.joined(separator: ", ")
    }

    private func profileBinding(_ keyPath: WritableKeyPath<UserProfile, String>) -> Binding<String> {
        Binding(
            get: { profileStore.profile[keyPath: keyPath] },
            set: { newValue in profileStore.updateProfile { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func profileBinding(_ keyPath: WritableKeyPath<UserProfile, Bool>) -> Binding<Bool> {
        Binding(
            get: { profileStore.profile[keyPath: keyPath] },
            set: { newValue in profileStore.updateProfile { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func profileOptionalStringBinding(_ keyPath: WritableKeyPath<UserProfile, String?>) -> Binding<String> {
        Binding(
            get: { profileStore.profile[keyPath: keyPath] ?? "" },
            set: { newValue in
                profileStore.updateProfile { $0[keyPath: keyPath] = newValue.isEmpty ? nil : newValue }
            }
        )
    }

    private func saveProfileFields() {
        profileStore.updateProfile { profile in
            profile.nameAliases = aliasesText
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            profile.employers = employersText
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        guard profileStore.save() else { return }   // the reason is shown above the button
        profileSavedMessage = "Saved"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            profileSavedMessage = nil
        }
    }

    // MARK: - OpenAI Section
    
    private var openAISection: some View {
        SettingsSection(
            icon: "brain",
            iconColor: .green,
            title: "OpenAI (ChatGPT)",
            subtitle: "Uses \(OpenAILLMService.defaultModel)",
            trailing: {
                statusBadge(isConfigured: hasExistingOpenAIKey, isTesting: openAITesting, testResult: openAITestResult)
            }
        ) {
            openAIKeyContent
        }
    }

    @ViewBuilder
    private var openAIKeyContent: some View {
        apiKeyEditor(
            key: $openAIKey,
            showKey: $showOpenAIKey,
            hasExisting: hasExistingOpenAIKey,
            placeholder: "sk-...",
            onClear: {
                openAIKey = ""
                hasExistingOpenAIKey = !removeKey(.openAI)
            },
            onSave: saveOpenAIKey,
            onTest: testOpenAIKey,
            isSaved: openAISaved,
            isTesting: openAITesting,
            testResult: openAITestResult,
            keyURL: URL(string: "https://platform.openai.com/api-keys")!
        )
    }
    
    // MARK: - Anthropic Section
    
    private var anthropicSection: some View {
        SettingsSection(
            icon: "sparkles",
            iconColor: .purple,
            title: "Anthropic (Claude)",
            subtitle: "Uses \(AnthropicLLMService.defaultModel)",
            trailing: {
                statusBadge(isConfigured: hasExistingAnthropicKey, isTesting: anthropicTesting, testResult: anthropicTestResult)
            }
        ) {
            apiKeyEditor(
                key: $anthropicKey,
                showKey: $showAnthropicKey,
                hasExisting: hasExistingAnthropicKey,
                placeholder: "sk-ant-...",
                onClear: {
                    anthropicKey = ""
                    hasExistingAnthropicKey = !removeKey(.anthropic)
                },
                onSave: saveAnthropicKey,
                onTest: testAnthropicKey,
                isSaved: anthropicSaved,
                isTesting: anthropicTesting,
                testResult: anthropicTestResult,
                keyURL: URL(string: "https://console.anthropic.com/")!
            )
        }
    }
    
    // MARK: - Ollama Section
    
    private var ollamaSection: some View {
        SettingsSection(
            icon: "server.rack",
            iconColor: .blue,
            title: "Ollama (Local AI)",
            subtitle: "Runs locally, no API key needed",
            trailing: { ollamaStatusBadge }
        ) {
            Text("Ollama runs on your local machine. No API key required.")
                .font(.caption)
                .foregroundColor(.secondary)

            if case .modelMissing? = ollamaStatus, let problem = ollamaStatus?.problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .textSelection(.enabled)
            }

            Link("Install Ollama", destination: URL(string: "https://ollama.ai")!)
                .font(.caption)
        }
    }

    @ViewBuilder
    private var ollamaStatusBadge: some View {
        if ollamaStatus == nil {
            Text("Checking…").font(.caption).foregroundColor(.secondary)
        } else if ollamaStatus == .ready {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("Available")
                    .font(.caption)
                    .foregroundColor(.green)
            }
        } else {
            HStack(spacing: 4) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.orange)
                Text(ollamaStatus == .notRunning ? "Not Running" : "Model Missing")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
    }
    
    // MARK: - Saved Answers Section

    private var savedAnswersSection: some View {
        SettingsSection(
            icon: "checkmark.bubble",
            iconColor: .green,
            title: "Saved Answers",
            subtitle: "What you corrected or confirmed in a dry run"
        ) {
            Text("\(savedAnswerCount) saved. Each holds the file's name, its folder and your answer, not its text. They stay on this Mac.")
                .font(.caption)
                .foregroundColor(.secondary)

            Button("Clear Saved Answers…", role: .destructive) { confirmsClearingAnswers = true }
                .disabled(savedAnswerCount == 0)
                .confirmationDialog("Clear all saved answers?", isPresented: $confirmsClearingAnswers) {
                    Button("Clear \(savedAnswerCount) Answers", role: .destructive, action: clearSavedAnswers)
                } message: {
                    Text("The app will no longer remember where you said these files go. No file is moved. This cannot be undone.")
                }
        }
    }

    private func clearSavedAnswers() {
        do {
            try LabelStore.shared.clear()
        } catch {
            errorMessage = "Could not clear the saved answers: \(error.localizedDescription)"
            showError = true
        }
        savedAnswerCount = LabelStore.shared.labels().count
    }

    // MARK: - Info Section
    
    private var infoSection: some View {
        SettingsSection(
            icon: "info.circle",
            iconColor: .secondary,
            title: "Information",
            subtitle: "Security, cost, and privacy notes"
        ) {
            InfoRow(
                icon: "lock.shield",
                title: "Security",
                description: "API keys are kept in the macOS Keychain. macOS may ask you to allow this app to use them, for example after an update."
            )

            InfoRow(
                icon: "dollarsign.circle",
                title: "Costs",
                description: "OpenAI and Anthropic are paid services. Ollama is free and runs locally."
            )

            InfoRow(
                icon: "eye.slash",
                title: "Privacy",
                description: "With Ollama nothing leaves this Mac. OpenAI and Anthropic receive, for each file they classify: its name, type, size and date, its folder's name, up to 5 neighbouring file names, its keywords, the site it was downloaded from, up to 500 characters of its text, and your name, aliases and region. A known person is named only when the file mentions them."
            )

            HStack {
                InfoRow(
                    icon: "exclamationmark.triangle",
                    title: "Logs",
                    description: "Errors are saved on this Mac without file names, contents or keys."
                )
                Spacer()
                Button("Show Logs", action: showLogs)
                    .controlSize(.small)
            }

            HStack {
                InfoRow(
                    icon: "ladybug",
                    title: "Debug Logging",
                    description: "Also saves each step of a run: times, answers, and why items were held or not moved. Files appear only as numbers. Turn it on, then repeat what went wrong."
                )
                Spacer()
                Toggle("Debug Logging", isOn: $debugLogging)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: debugLogging) { _, isOn in
                        if isOn { DebugLog.shared.turnOn(in: ErrorLog.defaultFolder) } else { DebugLog.shared.turnOff() }
                    }
            }
        }
    }

    // MARK: - Helper Views

    @ViewBuilder
    private func apiKeyEditor(
        key: Binding<String>,
        showKey: Binding<Bool>,
        hasExisting: Bool,
        placeholder: String,
        onClear: @escaping () -> Void,
        onSave: @escaping () -> Void,
        onTest: @escaping () -> Void,
        isSaved: Bool,
        isTesting: Bool,
        testResult: String?,
        keyURL: URL
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("API Key")
                .font(.subheadline)
                .fontWeight(.medium)

            HStack {
                Group {
                    if showKey.wrappedValue {
                        TextField(hasExisting ? "API key is set (click to change)" : placeholder, text: key)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField(hasExisting ? "API key is set (click to change)" : placeholder, text: key)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                Button(action: { showKey.wrappedValue.toggle() }) {
                    Image(systemName: showKey.wrappedValue ? "eye.slash" : "eye")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help(showKey.wrappedValue ? "Hide API key" : "Show API key")

                if !key.wrappedValue.isEmpty {
                    Button(action: { key.wrappedValue = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear what you typed")
                }
            }

            HStack(spacing: 12) {
                Button("Save", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .disabled(key.wrappedValue.isEmpty)

                Button("Test", action: onTest)
                    .buttonStyle(.bordered)
                    .disabled((key.wrappedValue.isEmpty && !hasExisting) || isTesting)

                if hasExisting {
                    Button("Remove Key", role: .destructive, action: onClear)
                        .buttonStyle(.bordered)
                }

                if isSaved {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("Saved")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }

                if isTesting {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text("Testing...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let result = testResult {
                    HStack(spacing: 4) {
                        Image(systemName: result.contains("Success") ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundColor(result.contains("Success") ? .green : .red)
                        Text(result)
                            .font(.caption)
                            .foregroundColor(result.contains("Success") ? .green : .red)
                    }
                }
            }

            if !key.wrappedValue.isEmpty {
                Link("Get API Key", destination: keyURL)
                    .font(.caption)
            }
        }
    }

    private func statusBadge(isConfigured: Bool, isTesting: Bool, testResult: String?) -> some View {
        Group {
            if isTesting {
                ProgressView()
                    .scaleEffect(0.7)
            } else if let result = testResult {
                if result.contains("Success") {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("Valid")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.red)
                        Text("Invalid")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            } else if isConfigured {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Configured")
                        .font(.caption)
                        .foregroundColor(.green)
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundColor(.orange)
                    Text("Not Set")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
    }
    
    // MARK: - Methods
    
    private func loadAPIKeys() {
        // Check if keys exist (but don't load them for security)
        hasExistingOpenAIKey = APIKeyStore.shared.has(.openAI)
        hasExistingAnthropicKey = APIKeyStore.shared.has(.anthropic)
        
        // Keep fields empty - don't set placeholder as actual value
        // This allows text to display properly when user types/pastes
        openAIKey = ""
        anthropicKey = ""
    }
    
    private func savedKey(_ key: APIKey) -> String? {
        do {
            return try APIKeyStore.shared.read(key)
        } catch {
            ErrorLog.shared.record("Reading a key", error)
            return nil
        }
    }

    /// False when it failed; the user is told why.
    private func saveKey(_ value: String, for key: APIKey) -> Bool {
        changeKeychain("The key could not be saved") { try APIKeyStore.shared.save(value, for: key) }
    }

    private func removeKey(_ key: APIKey) -> Bool {
        changeKeychain("The key could not be removed") { try APIKeyStore.shared.remove(key) }
    }

    private func changeKeychain(_ failure: String, _ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch {
            ErrorLog.shared.record("Changing a key", error)
            showError(message: "\(failure): \(error.localizedDescription)")
            return false
        }
    }

    private func showLogs() {
        let files = ["debug.log", "errors.log"].map { ErrorLog.defaultFolder.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !files.isEmpty else {
            showError(message: "Nothing has been logged.")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    private func saveOpenAIKey() {
        guard !openAIKey.isEmpty else {
            showError(message: "Please enter an API key to save")
            return
        }
        
        guard openAIKey.hasPrefix("sk-") else {
            showError(message: "Invalid OpenAI API key format. Should start with 'sk-'")
            return
        }
        
        guard saveKey(openAIKey, for: .openAI) else { return }
        hasExistingOpenAIKey = true
        openAISaved = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            openAISaved = false
        }
    }
    
    private func saveAnthropicKey() {
        guard !anthropicKey.isEmpty else {
            showError(message: "Please enter an API key to save")
            return
        }
        
        guard anthropicKey.hasPrefix("sk-ant-") else {
            showError(message: "Invalid Anthropic API key format. Should start with 'sk-ant-'")
            return
        }
        
        guard saveKey(anthropicKey, for: .anthropic) else { return }
        hasExistingAnthropicKey = true
        anthropicSaved = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            anthropicSaved = false
        }
    }
    
    private func testOpenAIKey() {
        // An empty field means the saved key
        let keyToTest: String
        if openAIKey.isEmpty {
            if let existingKey = savedKey(.openAI) {
                keyToTest = existingKey
            } else {
                showError(message: "Please enter a valid API key to test")
                return
            }
        } else {
            keyToTest = openAIKey
        }
        
        guard !keyToTest.isEmpty else {
            showError(message: "Please enter a valid API key to test")
            return
        }
        
        openAITesting = true
        openAITestResult = nil
        
        Task {
            do {
                // Same model as for filing, so success means filing works too.
                let service = OpenAILLMService(apiKey: keyToTest)
                _ = try await service.generateCompletion(prompt: "Reply with OK.")
                await MainActor.run {
                    openAITesting = false
                    openAITestResult = "Success: API key is valid"
                }
            } catch {
                await MainActor.run {
                    openAITesting = false
                    openAITestResult = "Error: \(error.localizedDescription)"
                }
            }
        }
    }
    
    private func testAnthropicKey() {
        // An empty field means the saved key
        let keyToTest: String
        if anthropicKey.isEmpty {
            if let existingKey = savedKey(.anthropic) {
                keyToTest = existingKey
            } else {
                showError(message: "Please enter a valid API key to test")
                return
            }
        } else {
            keyToTest = anthropicKey
        }
        
        guard !keyToTest.isEmpty else {
            showError(message: "Please enter a valid API key to test")
            return
        }
        
        anthropicTesting = true
        anthropicTestResult = nil
        
        Task {
            do {
                // Same model as for filing, so success means filing works too.
                let service = AnthropicLLMService(apiKey: keyToTest)
                _ = try await service.generateCompletion(prompt: "Reply with OK.")
                await MainActor.run {
                    anthropicTesting = false
                    anthropicTestResult = "Success: API key is valid"
                }
            } catch {
                await MainActor.run {
                    anthropicTesting = false
                    anthropicTestResult = "Error: \(error.localizedDescription)"
                }
            }
        }
    }
    
    private func showError(message: String) {
        errorMessage = message
        showError = true
    }
}

// MARK: - Info Row Component

struct InfoRow: View {
    let icon: String
    let title: String
    let description: String
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(.secondary)
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

