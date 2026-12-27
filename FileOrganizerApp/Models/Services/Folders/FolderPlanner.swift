import Foundation

/// A folder, or a numbered set of folders, that moves as one item.
struct FolderBundle {
    /// One folder, or every member of a numbered set.
    let members: [FolderNode]
    let name: String
    let theme: ThemeResult
    /// Why the bundle must wait for the user. Nil when it may move.
    let hold: String?
    /// Folder to create around the members, for names like "Disc 1" that mean nothing alone.
    let wrapper: String?
    let intent: String?
    /// The user's saved decision, when there is one.
    let decision: FolderDecision?

    var isSet: Bool { members.count > 1 }
    var fileCount: Int { members.reduce(0) { $0 + $1.fileCount } }
}

struct FolderPlan {
    var bundles: [FolderBundle] = []
    var looseFiles: [URL] = []
    /// Folders with different themes, whose contents are planned separately.
    var opened: [(node: FolderNode, theme: ThemeResult)] = []
    /// Folders that stay put because the user said so or they cannot be read.
    var leftInPlace: [(node: FolderNode, reason: String)] = []
}

/// Decides which folders stay whole. Works on a tree already read from disk.
struct FolderPlanner {
    let judge: ThemeJudge
    var decisions: [String: FolderDecision] = [:]

    private struct Tested {
        let node: FolderNode
        let theme: ThemeResult
        let items: [ThemeItem]
        let children: [Tested]
        let blocker: String?

        var intent: String? {
            guard let first = items.first?.intent, items.allSatisfy({ $0.intent == first }) else { return nil }
            return first
        }
    }

    func plan(_ root: FolderNode) async -> FolderPlan {
        var plan = FolderPlan()
        await open(root, into: &plan)
        return plan
    }

    // MARK: - Going down: pick what moves

    /// Containers are never tested themselves; the folders directly inside them are.
    private func open(_ container: FolderNode, into plan: inout FolderPlan) async {
        plan.looseFiles += container.files
        var tested: [Tested] = []
        for child in container.folders {
            switch child.kind {
            case .container: await open(child, into: &plan)
            case .protected, .filed: break
            case .unreadable: plan.leftInPlace.append((child, "could not be read"))
            case .ordinary:
                if !child.isEmpty { tested.append(await test(child, parents: container.path.split(separator: "/").map(String.init))) }
            }
        }
        place(tested, parentName: nil, into: &plan)
    }

    private func place(_ folders: [Tested], parentName: String?, into plan: inout FolderPlan) {
        for group in grouped(folders) {
            let first = group[0]
            if group.count == 1 {
                if decisions[first.node.path]?.choice == .leaveInPlace {
                    plan.leftInPlace.append((first.node, "you chose to leave it in place"))
                    continue
                }
                if first.theme.verdict == .differentThemes {
                    plan.opened.append((first.node, first.theme))
                    plan.looseFiles += first.node.files
                    for child in first.node.folders where child.kind == .unreadable {
                        plan.leftInPlace.append((child, "could not be read"))
                    }
                    place(first.children, parentName: first.node.name, into: &plan)
                    continue
                }
            }
            plan.bundles.append(bundle(group, parentName: parentName))
        }
    }

    private func bundle(_ group: [Tested], parentName: String?) -> FolderBundle {
        let first = group[0]
        let saved = group.compactMap { decisions[$0.node.path] }.filter { $0.choice == .keepTogether }
        let decision = saved.count == group.count ? saved[0] : nil
        let number = NumberedName(first.node.name)
        let unsure = group.first { $0.theme.verdict == .unsure }
        let hold = decision != nil ? nil
            : group.compactMap(\.blocker).first ?? unsure.map { "Kept together: \($0.theme.reason)" }
        let parts = group.map(\.node.name).joined(separator: ", ")
        return FolderBundle(
            members: group.map(\.node),
            name: group.count > 1 ? parts : first.node.name,
            theme: group.count > 1 && unsure == nil
                ? ThemeResult(verdict: .oneTheme, themes: first.theme.themes, reason: "numbered set: \(parts)")
                : (unsure ?? first).theme,
            hold: hold,
            wrapper: number?.isBare == true ? parentName : nil,
            intent: group.allSatisfy { $0.intent == first.intent } ? first.intent : nil,
            decision: decision
        )
    }

    /// Numbered siblings together, everything else alone, in the original order.
    private func grouped(_ folders: [Tested]) -> [[Tested]] {
        var order: [String] = []
        var groups: [String: [Tested]] = [:]
        for folder in folders {
            let path = folder.node.path
            var key = "/" + path   // never equals a stem key
            if folder.theme.verdict != .differentThemes, decisions[path]?.separate != true,
               decisions[path]?.choice != .leaveInPlace, folder.blocker == nil,
               let number = NumberedName(folder.node.name) {
                key = "set:" + number.stem
            }
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(folder)
        }
        return order.compactMap { groups[$0] }
    }

    // MARK: - Going up: test each folder

    private func test(_ node: FolderNode, parents: [String]) async -> Tested {
        var children: [Tested] = []
        var items = node.files.map { url in
            ThemeItem(name: url.lastPathComponent,
                      intent: FileMetadata.detectIntent(in: url.lastPathComponent, treatAsFilename: true))
        }
        items += node.otherNames.map { ThemeItem(name: $0) }
        var blocker: String?

        for child in node.folders {
            guard child.canBeTested else {
                items.append(ThemeItem(name: child.name, isFolder: true))
                blocker = blocker ?? (child.kind == .protected ? "Contains the code project \"\(child.name)\""
                                      : "Contains \"\(child.name)\", which could not be read")
                continue
            }
            if child.isEmpty { continue }
            let tested = await test(child, parents: parents + [node.name])
            children.append(tested)
            blocker = blocker ?? tested.blocker
            if decisions[child.path]?.choice == .leaveInPlace {
                blocker = blocker ?? "Contains \"\(child.name)\", which you chose to leave in place"
            }
        }
        for group in grouped(children) {
            // A mixed subfolder does not decide for its parent; its contents are weighed there.
            if group.count == 1, group[0].theme.verdict == .differentThemes {
                items += group[0].items
            } else {
                items.append(ThemeItem(name: group[0].node.name, isFolder: true, intent: group[0].intent))
            }
        }

        let theme: ThemeResult
        switch decisions[node.path]?.choice {
        case .keepTogether: theme = ThemeResult(verdict: .oneTheme, themes: [node.name], reason: "you chose to keep it together")
        case .sortIndividually: theme = ThemeResult(verdict: .differentThemes, reason: "you chose to sort it")
        default:
            if node.files.isEmpty, node.otherNames.isEmpty, node.folders.count == 1, let only = children.first {
                theme = only.theme
            } else {
                theme = await judge.judge(ThemeQuestion(folderName: node.name, parentNames: parents, items: items))
            }
        }
        return Tested(node: node, theme: theme, items: items, children: children, blocker: blocker)
    }
}
