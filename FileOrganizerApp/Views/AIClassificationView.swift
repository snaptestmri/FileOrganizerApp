import SwiftUI
import AppKit

struct AIClassificationView: View {
    let folderPath: String
    @Environment(\.dismiss) private var dismiss
    /// Also ask about files that are already in a Category/Subfolder folder.
    @State private var rechecksFiledFiles = false
    @State private var classificationManager: FileClassificationManager?
    @State private var selectedServiceType: ServiceType = .ollama
    @State private var isRunning = false
    @State private var progress = 0.0
    @State private var currentFile = ""
    @State private var currentClassification: String?
    @State private var processedFiles = 0
    @State private var totalFiles = 0
    @State private var showResults = false
    @State private var results: FileMoveResults?
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var activities: [ActivityLog] = []
    @State private var canDismiss = false
    @ObservedObject private var profileStore = ProfileStore.shared
    @State private var classifications: [(FileMetadata, ClassificationResult, OrganizeDestination)] = []
    @State private var csvExportPath: String? = nil
    @State private var showExportSuccess = false
    /// Moves worked out by the classify step; nothing has moved while this is non-empty and unconfirmed.
    @State private var plannedMoves: [PlannedMove] = []
    /// Dry run of the last classification: every file with its current and proposed location.
    @State private var dryRun: DryRunReport?
    /// Every classified file (including ones already in place); the plan and dry run are rebuilt from this.
    @State private var classifiedFiles: [PlannedMove] = []
    /// Files the user corrected or confirmed in this dry run.
    @State private var labeledPaths: Set<String> = []
    @State private var labelSummary: String?
    @State private var awaitingConfirmation = false
    @State private var activeMover: AIClassifierMover?
    @State private var lastLogURL: URL?
    @State private var undoSummary: String?
    /// Runs in this folder that can still be undone, newest first, from this window or an earlier one.
    @State private var undoableRuns: [MoveLog.Run] = []
    @State private var runTask: Task<Void, Never>?
    @State private var isApplying = false
    /// Nil until the first check is done.
    @State private var ollamaStatus: OllamaStatus?
    @State private var userChoseService = false
    @State private var isCheckingService = false
    /// Why the selected service's key could not be read. Nil when there is no such problem.
    @State private var keyProblem: String?
    /// What waits for the user's yes before it goes to a cloud service.
    @State private var pendingSend: CloudSend?
    @State private var sendAnswer: CheckedContinuation<Bool, Never>?

    var body: some View {
        VStack(spacing: 20) {
            // Header
            HStack {
                VStack(spacing: 8) {
                    Text("AI File Classification")
                        .font(.title)
                        .fontWeight(.bold)
                    
                    Text("Organizing files in: \(folderPath)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                
                Spacer()
                
                Button("✕") {
                    dismiss()
                }
                .font(.title2)
                .foregroundColor(.secondary)
                .buttonStyle(PlainButtonStyle())
                .disabled(isApplying)   // the result and its undo button come in a moment
            }
            .padding(.top, 20)
            
            // Service Selection (before starting)
            if !isRunning && !showResults && !awaitingConfirmation {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Select Classification Service")
                        .font(.headline)
                    
                    VStack(spacing: 8) {
                        ServiceOption(
                            title: "Ollama (Local AI)",
                            description: ollamaStatus?.problem ?? "Works offline, private, free. Requires Ollama installed.",
                            isSelected: selectedServiceType == .ollama,
                            isAvailable: ollamaStatus == nil || ollamaStatus == .ready
                        ) {
                            select(.ollama)
                        }
                        
                        ServiceOption(
                            title: "OpenAI (ChatGPT)",
                            description: "Requires internet and API key. Uses \(OpenAILLMService.defaultModel).",
                            isSelected: selectedServiceType == .openai,
                            isAvailable: checkOpenAIAvailable()
                        ) {
                            select(.openai)
                        }
                        
                        ServiceOption(
                            title: "Anthropic (Claude)",
                            description: "Requires internet and API key. Uses \(AnthropicLLMService.defaultModel).",
                            isSelected: selectedServiceType == .anthropic,
                            isAvailable: checkAnthropicAvailable()
                        ) {
                            select(.anthropic)
                        }
                    }
                }

            }
            
            if !isRunning && !showResults && !awaitingConfirmation {
                Toggle("Check files that are already filed again", isOn: $rechecksFiledFiles)
                    .help("Normally files inside a folder such as Finance/Taxes stay there and are not sent to the AI.")
            }

            // Progress Section
            if isRunning {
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
                    
                    Text("\(processedFiles) of \(totalFiles) files processed")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    if !currentFile.isEmpty {
                        VStack(spacing: 4) {
                            HStack {
                                Image(systemName: "doc")
                                    .foregroundColor(.blue)
                                Text("Current: \(currentFile)")
                                    .font(.caption)
                                    .foregroundColor(.blue)
                            }
                            
                            if let classification = currentClassification {
                                HStack {
                                    Image(systemName: "folder")
                                        .foregroundColor(.green)
                                    Text("→ \(classification)")
                                        .font(.caption)
                                        .foregroundColor(.green)
                                }
                            }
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

            // Review Section: dry run, nothing has moved yet
            if awaitingConfirmation, let dryRun {
                VStack(alignment: .leading, spacing: 8) {
                    DryRunListView(report: dryRun,
                                   onCorrect: { row, category, subfolder in correct(row, category, subfolder) },
                                   onConfirm: { row in confirm(row) },
                                   onChooseFolder: chooseFolder,
                                   onAnswerPerson: { name, isPerson in answerPerson(name, isPerson) },
                                   onAnswerRegion: { row, isRight in answerRegion(row, isRight) },
                                   labeledPaths: labeledPaths)
                        .disabled(isRunning)
                    if let labelSummary {
                        HStack(spacing: 8) {
                            Text(labelSummary)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Button("Show Labels File") {
                                NSWorkspace.shared.activateFileViewerSelecting([LabelStore.shared.fileURL])
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                    if unansweredCount > 0 {
                        HStack(spacing: 8) {
                            Text("The AI did not answer for \(unansweredCount) items.")
                                .font(.caption)
                                .foregroundColor(.orange)
                            Button("Ask Again", action: askAgain)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isRunning)
                                .help("Sends only these items to the AI. Your other answers are kept.")
                        }
                    }
                    if dryRun.reviewCount > 0 {
                        Text("\(dryRun.reviewCount) items need review. They stay where they are until you answer in the Correct Folder column.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    } else if filesToMove == 0 {
                        Text("Nothing to move. Every file is already in place or already has an identical copy filed.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding()
                .background(Color.purple.opacity(0.06))
                .cornerRadius(12)
            }

            if !isRunning && !awaitingConfirmation && !listedRuns.isEmpty { undoList }

            if !isRunning && !awaitingConfirmation && !showResults, let undoSummary {
                Text(undoSummary)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Activities Log
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Activities")
                        .font(.headline)
                    
                    Spacer()
                    
                    if isRunning {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 8, height: 8)
                            Text("Live")
                                .font(.caption)
                                .foregroundColor(.green)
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
                .frame(maxHeight: 300)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
            }
            
            // Results Section
            if showResults, let results = results {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Classification Complete!")
                        .font(.headline)
                        .foregroundColor(.green)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        ResultRow(title: "Items Processed", value: "\(results.processedFiles)")
                        ResultRow(title: "Items Moved", value: "\(results.movedFiles)")
                        ResultRow(title: "Skipped", value: "\(results.skippedFiles)")
                        ResultRow(title: "Already There (identical)", value: "\(results.duplicateFiles)")
                        ResultRow(title: "Errors", value: "\(results.errorFiles)")
                        ResultRow(title: "Time Taken", value: results.timeTaken)
                    }

                    if lastLogURL != nil || undoSummary != nil {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            if lastLogURL != nil {
                                Button(action: undoLastRun) {
                                    HStack {
                                        Image(systemName: "arrow.uturn.backward")
                                        Text("Undo These Moves")
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                            if let undoSummary {
                                Text(undoSummary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Divider()
                    
                    // CSV Export Section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Export Results")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        
                        Button(action: {
                            exportToCSV()
                        }) {
                            HStack {
                                Image(systemName: "square.and.arrow.down")
                                Text("Export to CSV")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(classifications.isEmpty)
                        
                        if showExportSuccess, let csvPath = csvExportPath {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text("Exported to: \(csvPath)")
                                    .font(.caption)
                                    .foregroundColor(.green)
                            }
                        }
                    }
                }
                .padding()
                .background(Color.green.opacity(0.1))
                .cornerRadius(12)
            }
            
            Spacer()
            
            // Action Buttons
            HStack(spacing: 16) {
                if !isRunning && !showResults && !awaitingConfirmation {
                    Button("Dry Run") {
                        checkServiceAndStart()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(classificationManager == nil || isCheckingService)
                }

                if awaitingConfirmation && !isRunning {
                    Button("Cancel") {
                        cancelPlannedMoves()
                    }
                    .buttonStyle(.bordered)

                    if filesToMove > 0 {
                        Button("Move \(dryRun?.moveSummary ?? "\(filesToMove) files")") {
                            applyPlannedMoves()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                
                if isRunning && !isApplying {
                    Button("Stop") {
                        stopClassification()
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
        .alert("Error", isPresented: $showError) {
            Button("OK") { }
        } message: {
            Text(errorMessage)
        }
        .alert(pendingSend?.title ?? "", isPresented: Binding(get: { pendingSend != nil }, set: { _ in }), presenting: pendingSend) { _ in
            Button("Send") { answerSend(true) }
            Button("Cancel", role: .cancel) { answerSend(false) }
        } message: { send in
            Text(send.message)
        }
        .alert("CSV Exported", isPresented: $showExportSuccess) {
            Button("OK") { }
            if let csvPath = csvExportPath {
                Button("Show in Finder") {
                    let url = URL(fileURLWithPath: csvPath)
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        } message: {
            if let csvPath = csvExportPath {
                Text("CSV file exported to:\n\(csvPath)")
            } else {
                Text("CSV file exported successfully")
            }
        }
        .onAppear {
            updateClassificationManager()
            refreshUndoableRuns()
        }
        .task { await chooseService() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // The user may just have started Ollama or installed the model.
            Task { await refreshOllamaStatus() }
        }
        .onDisappear {
            // Closing stops the requests, which may cost money. A move under way is finished, so its log is complete.
            if !isApplying { runTask?.cancel() }
            answerSend(false)
        }
        .interactiveDismissDisabled(isApplying)
    }
    
    /// The results show the button for the run that just finished, so there only interrupted runs are listed.
    private var listedRuns: [MoveLog.Run] {
        showResults ? undoableRuns.filter { $0.wasInterrupted && $0.url.lastPathComponent != lastLogURL?.lastPathComponent } : undoableRuns
    }

    private var undoList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Runs You Can Undo")
                .font(.headline)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(listedRuns) { run in
                        let title = run.date.formatted(date: .abbreviated, time: .shortened)
                        let items = "\(run.itemCount) \(run.itemCount == 1 ? "item" : "items")"
                        HStack {
                            Text("\(title) · \(items)")
                                .font(.caption)
                            if run.wasInterrupted {
                                Text("Interrupted")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                                    .help("The app quit while this run was moving files. You can put back the ones it moved.")
                            }
                            Spacer()
                            Button("Undo") { undo(logAt: run.url) }
                                .controlSize(.small)
                                .help("Puts these items back where they were before the run.")
                                .accessibilityLabel("Undo the run of \(title), \(items)")
                        }
                    }
                }
            }
            .frame(maxHeight: min(CGFloat(listedRuns.count) * 28, 112))
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(12)
    }

    enum ServiceType {
        case ollama
        case openai
        case anthropic
    }
    
    /// Why the selected service cannot be used right now. Nil when it can.
    private func serviceProblem() -> String? {
        switch selectedServiceType {
        case .ollama:
            return ollamaStatus?.problem
        case .openai:
            return checkOpenAIAvailable() ? nil : "Add an OpenAI API key in Settings first."
        case .anthropic:
            return checkAnthropicAvailable() ? nil : "Add an Anthropic API key in Settings first."
        }
    }

    private func refreshOllamaStatus() async {
        ollamaStatus = await OllamaStatus.check()
    }

    /// Select the best available service when the window opens, unless the user was faster.
    private func chooseService() async {
        await refreshOllamaStatus()
        guard !userChoseService, !isRunning, ollamaStatus != .ready else { return }
        if checkOpenAIAvailable() {
            selectedServiceType = .openai
        } else if checkAnthropicAvailable() {
            selectedServiceType = .anthropic
        }
        updateClassificationManager()
    }

    private func select(_ service: ServiceType) {
        userChoseService = true
        selectedServiceType = service
        updateClassificationManager()
    }

    private func checkOpenAIAvailable() -> Bool {
        // Check if OpenAI API key is configured
        return APIKeyStore.shared.has(.openAI)
    }
    
    private func checkAnthropicAvailable() -> Bool {
        // Check if Anthropic API key is configured
        return APIKeyStore.shared.has(.anthropic)
    }
    
    // MARK: - CSV Export
    
    private func exportToCSV() {
        guard !classifications.isEmpty else {
            showError(message: "No classification data to export")
            return
        }
        
        var csvContent = "File Name,Category,Subfolder,Folder Path,Ownership,Subject,Region Segment,Confidence,Method,Reasoning\n"
        for (metadata, result, destination) in classifications {
            csvContent += CSV.line([
                metadata.fileName,
                result.category,
                result.subfolder,
                destination.relativePath(profile: profileStore.profile),
                destination.subject.ownership.rawValue,
                destination.subject.primarySubjectName ?? "",
                destination.location.pathRegionSegment ?? "",
                String(format: "%.2f", result.confidence),
                result.method.rawValue,
                result.reasoning ?? ""
            ])
        }

        // Generate filename with timestamp
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = dateFormatter.string(from: Date())
        let fileName = "FileClassification_\(timestamp).csv"
        
        // Save to Downloads folder
        let fileManager = FileManager.default
        let downloadsURL = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        let csvURL = downloadsURL.appendingPathComponent(fileName)
        
        do {
            try csvContent.write(to: csvURL, atomically: true, encoding: .utf8)
            csvExportPath = csvURL.path
            showExportSuccess = true
            addActivity("CSV exported to: \(fileName)", type: .success)
        } catch {
            showError(message: "Failed to export CSV: \(error.localizedDescription)")
        }
    }
    
    private func updateClassificationManager() {
        let llmService: LLMService
        keyProblem = nil

        switch selectedServiceType {
        case .ollama:
            llmService = OllamaLLMService()
        case .openai:
            llmService = cloudService(.openAI) { OpenAILLMService(apiKey: $0) }
        case .anthropic:
            llmService = cloudService(.anthropic) { AnthropicLLMService(apiKey: $0) }
        }

        let promptBuilder = ClassificationPromptBuilder()
        promptBuilder.userProfile = profileStore.profile
        promptBuilder.knownPeople = profileStore.knownPeople
        // Labels stay on this Mac: only the local model sees them as examples.
        promptBuilder.pastAnswers = PastAnswers(labels: LabelStore.shared.labels(),
                                                shareWithLLM: selectedServiceType == .ollama)

        classificationManager = FileClassificationManager(
            llmService: llmService,
            telemetryService: TelemetryService.shared,
            promptBuilder: promptBuilder
        )
        // Files the AI cannot place wait for review instead of being filed by rules.
        classificationManager?.useFallbackOnFailure = false
    }
    
    private func cloudService(_ key: APIKey, make: (String) -> LLMService) -> LLMService {
        do {
            if let value = try APIKeyStore.shared.read(key) { return make(value) }
            return FailingLLMService(errorMessage: "API key not configured")
        } catch {
            ErrorLog.shared.record("Reading a key", error)
            let problem = "Your API key could not be read from the Keychain: \(error.localizedDescription)"
            keyProblem = problem
            return FailingLLMService(errorMessage: problem)
        }
    }

    /// Name and price of the selected service. Nil when nothing leaves this Mac.
    private var cloudService: (name: String, price: TokenPrice)? {
        switch selectedServiceType {
        case .ollama: return nil
        case .openai: return ("OpenAI", OpenAILLMService.price)
        case .anthropic: return ("Anthropic", AnthropicLLMService.price)
        }
    }

    /// Show what would be sent, and wait for the user's answer.
    @MainActor
    private func askToSend(_ send: CloudSend) async -> Bool {
        guard !Task.isCancelled else { return false }   // the window was closed
        return await withCheckedContinuation { continuation in
            sendAnswer = continuation
            pendingSend = send
        }
    }

    private func answerSend(_ allowed: Bool) {
        pendingSend = nil
        sendAnswer?.resume(returning: allowed)
        sendAnswer = nil
    }

    private func checkServiceAndStart() {
        isCheckingService = true
        runTask = Task {
            if selectedServiceType == .ollama { await refreshOllamaStatus() }
            isCheckingService = false
            guard !Task.isCancelled else { return }   // closed in the meantime
            startClassification()
        }
    }

    private func startClassification() {
        updateClassificationManager()   // picks up labels saved since the last run
        guard let manager = classificationManager else {
            showError(message: "Please select a classification service")
            return
        }
        if let problem = serviceProblem() ?? keyProblem {
            showError(message: problem)
            return
        }
        
        isRunning = true
        progress = 0.0
        processedFiles = 0
        showResults = false
        results = nil
        activities.removeAll()
        classifications.removeAll()
        canDismiss = false
        
        addActivity("Starting AI classification...", type: .info)
        addActivity("Using service: \(selectedServiceType)", type: .info)
        if profileStore.profile.hasIdentity {
            addActivity("Profile: \(profileStore.profile.fullName)", type: .info)
            if let region = profileStore.profile.homeRegion, !region.isEmpty {
                addActivity("Default region: \(region)", type: .info)
            }
        } else {
            addActivity("No profile — set name in Settings for subject-aware paths", type: .warning)
        }

        if let problem = profileStore.problem { addActivity(problem, type: .warning) }

        plannedMoves = []
        dryRun = nil
        classifiedFiles = []
        labeledPaths = []
        labelSummary = nil
        awaitingConfirmation = false
        lastLogURL = nil
        undoSummary = nil

        let sourceFolder = URL(fileURLWithPath: folderPath)
        let mover = AIClassifierMover(
            sourceFolder: sourceFolder,
            classificationManager: manager,
            profile: profileStore.profile,
            knownPeople: profileStore.knownPeople,
            folderDecisions: .shared
        )
        mover.rechecksFiledFiles = rechecksFiledFiles
        if let cloudService {
            mover.confirmSending = { [manager] items in
                await askToSend(CloudSend(service: cloudService.name, itemCount: items.count,
                                          characters: manager.promptCharacters(for: items), price: cloudService.price))
            }
        }
        activeMover = mover

        runTask = Task {
            do {
                // Step 1: classify only. No file is moved until the user confirms.
                let files = try await mover.classifyAll(
                    progressCallback: { current, total, fileName, classification in
                        Task { @MainActor in
                            self.processedFiles = current
                            self.totalFiles = total
                            self.progress = total > 0 ? Double(current) / Double(total) : 0.0
                            self.currentFile = fileName
                            self.currentClassification = classification
                        }
                    },
                    classificationCallback: { metadata, result, destination in
                        Task { @MainActor in
                            self.classifications.append((metadata, result, destination))
                            self.logClassification(metadata, result, destination)
                        }
                    }
                )
                let (plan, report) = mover.buildPlan(from: files)

                await MainActor.run {
                    self.isRunning = false
                    self.canDismiss = true
                    self.plannedMoves = plan
                    self.classifiedFiles = files
                    self.dryRun = report
                    self.awaitingConfirmation = true
                    self.reportStop(of: mover)
                    self.addActivity("Dry run ready: \(report.moveSummary) would move. Review, export, or confirm.", type: .success)
                    if report.reviewCount > 0 {
                        self.addActivity("\(report.reviewCount) items need review: the folder, person or region is not certain, so they stay put until you check them.", type: .warning)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isRunning = false
                    self.canDismiss = true
                }
            } catch {
                await MainActor.run {
                    self.isRunning = false
                    self.canDismiss = true
                    ErrorLog.shared.record("Running the classification", error)
                    self.addActivity("Error: \(error.localizedDescription)", type: .error)
                    self.showError(message: error.localizedDescription)
                }
            }
        }
    }

    /// Step 2: move the reviewed files and keep the log for undo.
    private func applyPlannedMoves() {
        guard let mover = activeMover, !plannedMoves.isEmpty else { return }
        let plan = plannedMoves
        awaitingConfirmation = false
        isRunning = true
        isApplying = true
        canDismiss = false
        progress = 0
        addActivity("Moving \(dryRun?.moveSummary ?? "\(plan.count) items")...", type: .info)

        runTask = Task.detached {
            do {
                let (results, logURL) = try mover.applyMoves(plan) { current, total, fileName in
                    Task { @MainActor in
                        self.processedFiles = current
                        self.totalFiles = total
                        self.progress = total > 0 ? Double(current) / Double(total) : 0
                        self.currentFile = fileName
                        self.currentClassification = nil
                    }
                }
                await MainActor.run {
                    self.isRunning = false
                    self.isApplying = false
                    self.canDismiss = true
                    self.showResults = true
                    self.results = results
                    self.lastLogURL = logURL
                    self.plannedMoves = []
                    self.addActivity("Moved \(results.movedFiles) items", type: .success)
                    if results.skippedFiles > 0 {
                        self.addActivity("Skipped \(results.skippedFiles) items (moved or changed since the dry run)", type: .warning)
                    }
                    if results.duplicateFiles > 0 {
                        self.addActivity("Left \(results.duplicateFiles) items in place: an identical copy is already filed", type: .info)
                    }
                    if results.errorFiles > 0 {
                        self.addActivity("\(results.errorFiles) items had errors", type: .error)
                    }
                    if let logURL {
                        self.addActivity("Move log saved: \(logURL.lastPathComponent)", type: .info)
                    }
                }
            } catch {
                await MainActor.run {
                    self.isRunning = false
                    self.canDismiss = true
                    self.isApplying = false
                    ErrorLog.shared.record("Running the classification", error)
                    self.addActivity("Error: \(error.localizedDescription)", type: .error)
                    self.showError(message: error.localizedDescription)
                }
            }
        }
    }

    private var alreadyFiledCount: Int { plannedMoves.filter { $0.existingCopy != nil }.count }
    private var filesToMove: Int { dryRun?.moveCount ?? (plannedMoves.count - alreadyFiledCount) }

    // MARK: - Corrections

    /// File the row's file under the chosen folder for this run, and save the answer as a label.
    private func correct(_ row: DryRunRow, _ category: String, _ subfolder: String) {
        guard let mover = activeMover,
              let index = classifiedFiles.firstIndex(where: { $0.source.path == row.sourcePath }) else { return }
        let updated = mover.correcting(classifiedFiles[index], category: category, subfolder: subfolder)
        classifiedFiles[index] = updated
        rebuildPlan()
        saveLabel(for: updated, category: category, subfolder: subfolder)
    }

    /// Record that the classifier's answer for this row is right.
    private func confirm(_ row: DryRunRow) {
        guard let mover = activeMover,
              let index = classifiedFiles.firstIndex(where: { $0.source.path == row.sourcePath }) else { return }
        let item = mover.confirming(classifiedFiles[index])
        classifiedFiles[index] = item
        rebuildPlan()
        saveLabel(for: item, category: item.classification.category, subfolder: item.classification.subfolder)
    }

    /// Save the choice, then plan again. Answers already given for other items are kept.
    private func chooseFolder(_ row: DryRunRow, _ choice: FolderChoice, _ category: String?, _ subfolder: String?) {
        guard let mover = activeMover, !isRunning else { return }
        do {
            try mover.choose(choice, for: row, category: category, subfolder: subfolder)
        } catch {
            showError(message: "Could not save your choice: \(error.localizedDescription)")
            return
        }
        addActivity("\(row.fileName): \(choice.title.lowercased())", type: .info)
        planAgain(with: mover, keeping: classifiedFiles)
    }

    private var unansweredCount: Int { classifiedFiles.filter(\.isUnanswered).count }

    /// Ask about the items no service answered for, and only those.
    private func askAgain() {
        guard let mover = activeMover, !isRunning else { return }
        addActivity("Asking again about \(unansweredCount) items", type: .info)
        planAgain(with: mover, keeping: classifiedFiles.filter { !$0.isUnanswered })
    }

    private func reportStop(of mover: AIClassifierMover) {
        guard let reason = mover.stoppedAsking else { return }
        addActivity("The AI stopped answering, so the remaining items were not sent: \(reason)", type: .error)
    }

    /// Plan again without asking about the items in `known`.
    private func planAgain(with mover: AIClassifierMover, keeping known: [PlannedMove]) {
        isRunning = true   // the plan on screen is out of date until this finishes, so it can't be applied
        canDismiss = false
        progress = 0
        runTask = Task {
            do {
                let files = try await mover.classifyAll(
                    reusing: known,
                    progressCallback: { current, total, fileName, classification in
                        Task { @MainActor in
                            self.processedFiles = current
                            self.totalFiles = total
                            self.progress = total > 0 ? Double(current) / Double(total) : 0
                            self.currentFile = fileName
                            self.currentClassification = classification
                        }
                    }
                )
                await MainActor.run {
                    self.classifiedFiles = files
                    self.reportStop(of: mover)
                    self.rebuildPlan()
                    self.awaitingConfirmation = true
                    self.isRunning = false
                    self.canDismiss = true
                }
            } catch {
                await MainActor.run {
                    // The old plan no longer matches the saved choice, so it must not be applied.
                    self.awaitingConfirmation = false
                    self.isRunning = false
                    self.canDismiss = true
                    self.plannedMoves = []
                    self.addActivity("Stopped. Run the classification again to see the new plan.", type: .warning)
                }
            }
        }
    }

    /// Save the answer about a new name and apply it to every file in this dry run.
    private func answerPerson(_ name: String, _ isPerson: Bool) {
        guard let mover = activeMover else { return }
        if isPerson {
            profileStore.addKnownPerson(displayName: name, matchTokens: name)
            addActivity("Added \(name) to Known People", type: .success)
        } else {
            profileStore.ruleOutPerson(name)
            addActivity("Won't ask about \(name) again", type: .info)
        }
        if let problem = profileStore.problem { showError(message: problem) }
        classifiedFiles = mover.updatingPeople(in: classifiedFiles, profile: profileStore.profile,
                                               knownPeople: profileStore.knownPeople)
        rebuildPlan()
    }

    private func answerRegion(_ row: DryRunRow, _ isRight: Bool) {
        guard let mover = activeMover,
              let index = classifiedFiles.firstIndex(where: { $0.source.path == row.sourcePath }) else { return }
        classifiedFiles[index] = mover.answeringRegion(classifiedFiles[index], isRight: isRight)
        rebuildPlan()
    }

    private func rebuildPlan() {
        guard let mover = activeMover else { return }
        let (plan, report) = mover.buildPlan(from: classifiedFiles)
        plannedMoves = plan
        dryRun = report
    }

    private func saveLabel(for item: PlannedMove, category: String, subfolder: String) {
        let label = ClassificationLabel(item: item, correctCategory: category, correctSubfolder: subfolder)
        do {
            try LabelStore.shared.record(label)
            labeledPaths.insert(item.source.path)
            let (right, total) = LabelStore.shared.accuracy()
            labelSummary = "Answer saved on this Mac. The classifier was right on \(right) of the \(total) files you checked."
        } catch {
            showError(message: "Could not save label: \(error.localizedDescription)")
        }
    }

    private func cancelPlannedMoves() {
        let count = plannedMoves.count
        plannedMoves = []
        awaitingConfirmation = false
        addActivity("Cancelled. \(count) planned moves discarded; no files were moved.", type: .warning)
    }

    private func refreshUndoableRuns() {
        let folder = URL(fileURLWithPath: folderPath)
        undoableRuns = MoveLog.runs(in: folder)
    }

    /// "name → folder (85%, llm): why". The same reason is in the dry-run table and its CSV.
    private func logClassification(_ metadata: FileMetadata, _ result: ClassificationResult, _ destination: OrganizeDestination) {
        let folder = destination.relativePath(profile: profileStore.profile)
        let confidence = Int((result.confidence * 100).rounded())
        addActivity("Classified: \(metadata.fileName) → \(folder) (\(confidence)%, \(result.method.rawValue)): \(result.reasoning ?? "no reason given")",
                    type: result.needsReview ? .warning : .processing)
    }

    private func undoLastRun() {
        guard let logURL = lastLogURL else { return }
        undo(logAt: logURL)
        // The button remains for a retry while something can still be put back.
        if !undoableRuns.contains(where: { $0.url.lastPathComponent == logURL.lastPathComponent }) { lastLogURL = nil }
    }

    private func undo(logAt logURL: URL) {
        do {
            let undo = try AIClassifierMover.undo(logAt: logURL)
            var summary = "Restored \(undo.restored) \(undo.restored == 1 ? "item" : "items") to their original location."
            if !undo.skipped.isEmpty { summary += " \(undo.skipped.count) could not go back; Activities names each one." }
            undoSummary = summary
            addActivity(summary, type: undo.skipped.isEmpty ? .success : .warning)
            for item in undo.skipped { addActivity(item.message, type: .warning) }
            refreshUndoableRuns()
        } catch {
            showError(message: "Undo failed: \(error.localizedDescription)")
        }
    }

    private func stopClassification() {
        runTask?.cancel()
        runTask = nil
        awaitingConfirmation = false   // a plan stopped halfway must not be applied
        isRunning = false
        addActivity("Classification stopped by user. No files were moved.", type: .warning)
        canDismiss = true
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
