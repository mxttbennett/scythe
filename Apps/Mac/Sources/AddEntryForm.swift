import ScytheCore
import SwiftUI

struct MenuBarPickerPopoverTrackingKey: EnvironmentKey {
    static let defaultValue: @MainActor (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    var menuBarPickerPopoverTracking: @MainActor (Bool) -> Void {
        get { self[MenuBarPickerPopoverTrackingKey.self] }
        set { self[MenuBarPickerPopoverTrackingKey.self] = newValue }
    }
}

/// Takes the submit action as a closure, so the panel and the window each store a draft their own way.
struct AddEntryForm: View {
    @Environment(TimeTracker.self) private var tracker
    @Environment(\.uiScale) private var uiScale

    let onSubmit: (EntryDraft) async -> Void
    let onCancel: () -> Void

    @State private var projectID: Int?
    @State private var taskID: Int?
    @State private var date: Date
    @State private var hoursText = ""
    @State private var notes = ""
    @State private var isSaving = false
    @State private var isChoosingProject = false
    @State private var isChoosingTask = false
    @FocusState private var isHoursFocused: Bool

    init(
        initialDate: CalendarDate,
        onSubmit: @escaping (EntryDraft) async -> Void,
        onCancel: @escaping () -> Void
    ) {
        _date = State(initialValue: initialDate.startOfDay())
        self.onSubmit = onSubmit
        self.onCancel = onCancel
    }

    private var projects: [ProjectTargets] { tracker.orderedProjects }
    private var selectedProject: ProjectTargets? { projects.first { $0.id == projectID } ?? projects.first }
    private var selectedTask: Reference? {
        selectedProject?.tasks.first { $0.id == taskID } ?? selectedProject?.tasks.first
    }
    private var chosenDate: CalendarDate { CalendarDate(date) }
    private var action: EntryAction? { EntryDraft.action(hoursText: hoursText, date: chosenDate) }
    private var canSubmit: Bool { action != nil && selectedTask != nil && !isSaving }

    private var primaryTitle: String {
        if case .startTimer = action { return "Start Timer" }
        return "Add Entry"
    }

    private var hint: String {
        let blank = hoursText.trimmingCharacters(in: .whitespaces).isEmpty
        guard blank else { return "Hours as 1:30 or 1.5." }
        return chosenDate == .today() ? "Leave hours empty to start a timer now." : "Enter the hours worked on this day."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * uiScale) {
            Text("Add time entry")
                .uiFont(.headline)

            SearchableChoiceMenu(
                title: "Project",
                current: selectedProject.map(Self.label) ?? "No projects",
                items: projects,
                selectedID: selectedProject?.id,
                searchPrompt: "Search projects",
                emptyMessage: "No projects available.",
                isPresented: $isChoosingProject,
                label: Self.label,
                searchText: Self.label
            ) { project in
                projectID = project.id
                taskID = nil
                isChoosingTask = true
            }

            SearchableChoiceMenu(
                title: "Task",
                current: selectedTask?.name ?? "",
                items: selectedProject?.tasks ?? [],
                selectedID: selectedTask?.id,
                searchPrompt: "Search tasks",
                emptyMessage: "No tasks available for this project.",
                isPresented: $isChoosingTask,
                label: \.name,
                searchText: \.name
            ) { task in
                taskID = task.id
                Task { @MainActor in
                    await Task.yield()
                    isHoursFocused = true
                }
            }

            row("Date") {
                DatePicker("", selection: $date, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Spacer(minLength: 0)
            }

            row("Hours") {
                TextField("1:30", text: $hoursText)
                    .textFieldStyle(.roundedBorder)
                    .uiFont(.callout, monospacedDigit: true)
                    .focused($isHoursFocused)
                    .onSubmit(submit)
            }

            row("Notes") {
                TextField("Optional", text: $notes, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .uiFont(.callout)
                    .lineLimit(1...3)
            }

            Text(hint)
                .uiFont(.caption)
                .foregroundStyle(GlassInk.secondary)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(action: submit) {
                    HStack(spacing: 6 * uiScale) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(isSaving ? "Saving…" : primaryTitle)
                    }
                }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                    .accessibilityLabel(isSaving ? "Saving entry" : primaryTitle)
                    .disabled(!canSubmit)
            }
            .uiFont(.callout)
        }
        .onAppear { isHoursFocused = true }
    }

    private static func label(_ project: ProjectTargets) -> String {
        guard let client = project.client, !client.name.isEmpty else { return project.project.name }
        return "\(client.name) · \(project.project.name)"
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8 * uiScale) {
            Text(title)
                .uiFont(.callout)
                .foregroundStyle(GlassInk.secondary)
                .uiFrame(width: 56, alignment: .leading)
            content()
        }
    }

    private func submit() {
        guard !isSaving, let action, let project = selectedProject, let task = selectedTask else { return }
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = EntryDraft(
            target: project.target(task: task),
            date: chosenDate,
            action: action,
            notes: trimmedNotes.isEmpty ? nil : trimmedNotes
        )
        isSaving = true
        Task {
            await onSubmit(draft)
            isSaving = false
        }
    }
}

struct SearchableChoiceMenu<Item: Identifiable>: View where Item.ID: Hashable {
    @Environment(\.uiScale) private var uiScale
    @Environment(\.menuBarPickerPopoverTracking) private var trackPopover

    let title: String
    let current: String
    let items: [Item]
    let selectedID: Item.ID?
    let searchPrompt: String
    let emptyMessage: String
    @Binding var isPresented: Bool
    var showsTitle = true
    var anchorSystemImage: String? = nil
    var usesButtonBackground = true
    var fillsAvailableWidth = true
    var indicatorSystemImage: String? = "chevron.up.chevron.down"
    let label: (Item) -> String
    let searchText: (Item) -> String
    var detail: ((Item) -> String)? = nil
    let choose: (Item) -> Void

    var body: some View {
        HStack(spacing: 8 * uiScale) {
            if showsTitle {
                Text(title)
                    .uiFont(.callout)
                    .foregroundStyle(GlassInk.secondary)
                    .uiFrame(width: 56, alignment: .leading)
            }
            Button {
                isPresented = true
            } label: {
                HStack(spacing: 4 * uiScale) {
                    if let anchorSystemImage {
                        Image(systemName: anchorSystemImage)
                            .accessibilityHidden(true)
                    }
                    Text(current)
                        .uiFont(.callout)
                        .lineLimit(1)
                    if fillsAvailableWidth {
                        Spacer(minLength: 4)
                    }
                    if let indicatorSystemImage {
                        Image(systemName: indicatorSystemImage)
                            .uiFont(.caption2)
                            .fontWeight(.semibold)
                            .opacity(0.6)
                            .accessibilityHidden(true)
                    }
                }
                .uiPadding(.horizontal, 8)
                .uiPadding(.vertical, 4)
                .frame(maxWidth: fillsAvailableWidth ? .infinity : nil, alignment: .leading)
                .background {
                    if usesButtonBackground {
                        RoundedRectangle(cornerRadius: 6 * uiScale)
                            .fill(.quaternary.opacity(0.6))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(current)
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                SearchableChoiceList(
                    items: items,
                    selectedIDs: selectedID.map { [$0] } ?? [],
                    searchPrompt: searchPrompt,
                    emptyMessage: emptyMessage,
                    label: label,
                    searchText: searchText,
                    detail: detail,
                    activate: { item in
                        isPresented = false
                        choose(item)
                    },
                    dismiss: { isPresented = false }
                )
            }
            .onChange(of: isPresented) { _, presented in trackPopover(presented) }
        }
    }
}
