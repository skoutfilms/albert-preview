import AlbertCore
import SwiftUI

/// The greeting choice, stored on this device as one small JSON value.
enum GreetingStore {
    static let key = "greeting.prefs"

    static func decode(_ raw: String) -> GreetingPrefs {
        guard !raw.isEmpty, let prefs = try? JSONDecoder().decode(GreetingPrefs.self, from: Data(raw.utf8)) else {
            // Nothing saved yet: the greeting ALBERT has always shown.
            return GreetingPrefs()
        }
        return prefs
    }

    static func encode(_ prefs: GreetingPrefs) -> String {
        (try? JSONEncoder().encode(prefs)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// A short description for the Data row: what Home will show and how long.
    static func summary(_ prefs: GreetingPrefs, name: String, now: Date) -> String {
        let day = LocalDay(now, in: .current)
        let hour = Calendar.current.component(.hour, from: now)
        func describe(_ mode: GreetingMode) -> String {
            switch mode {
            case .hidden: "Hidden"
            case .rotate(let style): "\(style.title), rotating daily"
            case .timeOfDay: "Time of day"
            default: Greeting.text(for: mode, name: name, day: day, hour: hour) ?? "Hidden"
            }
        }
        if let today = prefs.today, today.day == day {
            return "\(describe(today.mode)) today"
        }
        return describe(prefs.standing) + (prefs.adapt && prefs.standing != .hidden ? " · adapts" : "")
    }
}

/// Data → Profile → Home Greeting, and the sheet opened by tapping the
/// greeting on Home. Nothing changes until Save Greeting.
struct GreetingEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Profile.nameKey) private var profileName = ""
    @AppStorage(GreetingStore.key) private var raw = ""

    enum Choice: Hashable {
        case style(GreetingStyle), timeOfDay, custom, hidden
        var title: String {
            switch self {
            case .style(let s): s.title
            case .timeOfDay: "Time of day"
            case .custom: "Write my own"
            case .hidden: "Hide greeting"
            }
        }
    }

    enum Duration: Hashable { case today, keep, rotate }

    @State private var choice: Choice = .style(.confident)
    @State private var lineID: String? = "confident.hey"
    @State private var customText = ""
    @State private var duration: Duration = .keep
    @State private var adapt = false
    @State private var loaded = false
    /// True until the person changes anything, so opening and saving the
    /// editor keeps the original greeting exactly ("Hey, Alex", no full stop).
    @State private var keepClassic = false
    @FocusState private var typing: Bool

    private static let choices: [Choice] = GreetingStyle.allCases.map { .style($0) } + [.timeOfDay, .custom, .hidden]

    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var nameOrYou: String {
        let n = profileName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "you" : n
    }
    private var hour: Int { Calendar.current.component(.hour, from: clock.now) }

    /// The choice as it would be saved, or nil when it is not complete yet.
    private var mode: GreetingMode? {
        if keepClassic { return .classic }
        switch choice {
        case .hidden: return .hidden
        case .timeOfDay: return .timeOfDay
        case .custom:
            let text = customText.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .custom(customText)
        case .style(let style):
            if duration == .rotate { return .rotate(style) }
            return lineID.flatMap { GreetingLibrary.line($0)?.style == style ? .fixed($0) : nil }
        }
    }

    private var canRotate: Bool { if case .style = choice { return true } else { return false } }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Choose how ALBERT greets you when you open the app.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    preview
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }

            Section("Style") {
                chips
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            }

            // How long sits above the lines, so the common change is short.
            Section {
                durationRow(.today, "Just for today", "Back to your everyday greeting tomorrow.")
                durationRow(.keep, "Keep this greeting", "Every day until you change it.")
                if canRotate {
                    durationRow(.rotate, "Rotate daily", "A different \(choice.title) line each day.")
                }
            } header: {
                Text("How long")
            }

            content

            Section {
                Toggle("Adapt to my day", isOn: $adapt)
            } footer: {
                Text("When on, a dose logged in the last two hours or something still on today’s plan briefly takes over: “One down, \(nameOrYou).” or “One on today’s plan, \(nameOrYou).” Otherwise your greeting above shows. A “Just for today” choice always wins.")
            }
        }
        .albertList()
        .navigationTitle("Home Greeting")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .safeAreaInset(edge: .bottom) {
            Button { save() } label: {
                Text("Save Greeting").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryCapsule())
            .disabled(mode == nil)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .onAppear(perform: load)
        .onChange(of: choice) { _, new in
            // Rotation only applies to a style; fall back to keeping it.
            if duration == .rotate, case .style = new {} else if duration == .rotate { duration = .keep }
            if case .style(let style) = new, GreetingLibrary.line(lineID ?? "")?.style != style {
                lineID = GreetingLibrary.lines(style).first?.id
            }
            if new == .custom { typing = true }
        }
    }

    // MARK: Preview

    private var preview: some View {
        let text = mode.flatMap { Greeting.text(for: $0, name: profileName, day: today, hour: hour) }
        return VStack(alignment: .leading, spacing: 6) {
            Text(clock.now.formatted(.dateTime.weekday(.wide).month(.wide).day())).eyebrow()
            if let text {
                Text(text)
                    .font(Theme.display(.largeTitle, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            } else {
                Text(choice == .hidden ? "No greeting. The date and your plan stay." : "Type your greeting to see it here.")
                    .font(.headline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview: \(text ?? "no greeting")")
    }

    // MARK: Style chips

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.choices, id: \.self) { item in
                    let on = item == choice
                    Button { keepClassic = false; choice = item } label: {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .foregroundStyle(on ? Theme.onAccent : Theme.accent)
                            .background(on ? Theme.accent : Theme.well, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Lines, custom text, time of day, rotation preview

    @ViewBuilder private var content: some View {
        switch choice {
        case .style(let style):
            if duration == .rotate {
                Section {
                    // Previewing reads future days only; nothing is used up.
                    ForEach(0..<5, id: \.self) { offset in
                        let day = today.adding(days: offset)
                        LabeledContent {
                            Text(Greeting.text(for: .rotate(style), name: profileName, day: day, hour: hour) ?? "")
                                .multilineTextAlignment(.trailing)
                        } label: {
                            Text(offset == 0 ? "Today" : offset == 1 ? "Tomorrow" : day.shortDisplay)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Coming up")
                } footer: {
                    Text("Each line shows once before any repeats, and never two days running. Lines that sound like a dosing instruction stay out of rotation; you can still pick them. No line judges your record.")
                }
            } else {
                Section {
                    ForEach(GreetingLibrary.lines(style)) { line in
                        let on = line.id == lineID
                        Button { keepClassic = false; lineID = line.id } label: {
                            HStack {
                                Text(Greeting.fill(line.template, name: profileName))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                } header: {
                    Text(style.title)
                }
            }
        case .custom:
            Section {
                TextField("Type your greeting…", text: Binding(get: { customText },
                                                              set: { keepClassic = false; customText = $0 }),
                          axis: .vertical)
                    .focused($typing)
                    .lineLimit(1...3)
                    .submitLabel(.done)
            } footer: {
                Text("Use {name} to insert your profile name.")
            }
        case .timeOfDay:
            Section {
                ForEach([(8, "Morning"), (14, "Afternoon"), (20, "Evening")], id: \.0) { h, label in
                    LabeledContent(label, value: Greeting.text(for: .timeOfDay, name: profileName, day: today, hour: h) ?? "")
                }
            } footer: {
                Text("Changes with your local time: morning from 5:00, afternoon from 12:00, evening from 18:00.")
            }
        case .hidden:
            EmptyView()
        }
    }

    private func durationRow(_ value: Duration, _ title: String, _ detail: String) -> some View {
        Button { keepClassic = false; duration = value } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if duration == value { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(duration == value ? .isSelected : [])
    }

    // MARK: Load and save

    private func load() {
        guard !loaded else { return }
        loaded = true
        let prefs = GreetingStore.decode(raw)
        adapt = prefs.adapt
        let current = prefs.mode(on: today)
        let isOverride = prefs.today?.day == today
        switch current {
        case .classic:
            choice = .style(.confident); lineID = "confident.hey"; duration = .keep
            keepClassic = true
        case .fixed(let id):
            choice = .style(GreetingLibrary.line(id)?.style ?? .confident); lineID = id
            duration = isOverride ? .today : .keep
        case .rotate(let style):
            choice = .style(style); lineID = GreetingLibrary.lines(style).first?.id
            duration = isOverride ? .today : .rotate
        case .custom(let text):
            choice = .custom; customText = text; duration = isOverride ? .today : .keep
        case .timeOfDay:
            choice = .timeOfDay; duration = isOverride ? .today : .keep
        case .hidden:
            choice = .hidden; duration = isOverride ? .today : .keep
        }
    }

    private func save() {
        guard let mode else { return }
        var prefs = GreetingStore.decode(raw)
        switch duration {
        case .today: prefs.justForToday(mode, day: today)
        case .keep, .rotate: prefs.keep(mode)
        }
        prefs.adapt = adapt
        raw = GreetingStore.encode(prefs)
        dismiss()
    }
}
