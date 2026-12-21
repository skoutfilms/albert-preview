import AlbertCore
import SwiftData
import SwiftUI

/// Add or edit one entry and its plan. Saving an edit adds a plan revision;
/// it never changes logs that already exist.
struct PlanEditor: View {
    let compound: Compound?
    /// The kind a new entry opens on. The person can change it in the form.
    var initialKind: EntryKind = .peptide
    /// Starting values when an item moves here from Supplements & Medications.
    struct Prefill { var name: String; var amount: String; var unit: String }
    var prefill: Prefill? = nil
    /// Called once a new entry is saved.
    var onAdded: ((Compound) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var allCompounds: [Compound]
    @Query private var kindTags: [EntryKindTag]
    @State private var entryKind: EntryKind = .peptide
    /// Once the person picks a kind, typing a name never changes it.
    @State private var kindChosen = false

    enum Kind: String, CaseIterable, Identifiable {
        case weekly = "Weekly", everyN = "Every N days", weekdays = "Selected weekdays"
        case onOff = "On / off blocks", asNeeded = "As needed"
        var id: String { rawValue }
    }

    @State private var name = ""
    @State private var amountText = ""
    @State private var unit = "mg"
    @State private var startDate = Date()
    @State private var kind: Kind = .weekly
    @State private var everyN = 2
    @State private var weekdays: Set<Int> = [2]
    @State private var onDays = 5
    @State private var offDays = 2
    @State private var endDate = Date()
    @State private var components: [BlendComponent] = []
    @State private var pauses: [Pause] = []
    @State private var zoneID = TimeZone.current.identifier
    @State private var remind = false
    @State private var reminderTime = Date()
    @State private var loaded = false
    @State private var length: Length = .ongoing
    @State private var weeks = 8
    @State private var isBlend = false
    /// Names added in this sitting with "Add and start another".
    @State private var added: [String] = []
    @FocusState private var nameFocused: Bool
    @FocusState private var amountFocused: Bool
    @State private var when: When = .today
    @State private var confirmDone = false

    enum When: String, CaseIterable, Identifiable {
        case today = "Today", earlier = "Earlier", later = "Later"
        var id: String { rawValue }
    }

    private var yesterday: Date { Calendar.current.date(byAdding: .day, value: -1, to: clock.now) ?? clock.now }
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: clock.now) ?? clock.now }

    /// How long a plan runs, in the words people use for cycles.
    enum Length: String, CaseIterable, Identifiable {
        case ongoing = "Ongoing", weeks = "For a number of weeks", date = "Until a date"
        var id: String { rawValue }
    }

    private var isNew: Bool { compound == nil }
    @State private var previewID = UUID()
    @Environment(\.dynamicTypeSize) private var typeSize
    /// At accessibility text sizes a pinned bar would cover most of the
    /// screen, so the add controls become the form's last section instead.
    private var addInline: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Form {
            if !added.isEmpty {
                Section {
                    Label("Added: \(added.joined(separator: ", "))", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.accent)
                        .font(.subheadline.weight(.semibold))
                } footer: {
                    Text("Each keeps its own schedule. Add the next one, or tap Done.")
                }
            }

            Section {
                Picker("Type", selection: Binding(get: { entryKind }, set: { entryKind = $0; kindChosen = true })) {
                    ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityHint("Peptides and hormones get the same schedule, sites and reminders")
                TextField("Name, as you call it", text: $name)
                    .focused($nameFocused)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.next)
                    .onSubmit { amountFocused = true }
                    .onChange(of: name) { _, typed in
                        // A name usually filed as a hormone pre-selects it, until the person chooses.
                        if isNew && !kindChosen && initialKind == .peptide { entryKind = EntryKind.suggested(for: typed) }
                    }
                Group {
                    // Label above the field at large text sizes, so neither
                    // the words nor the unit break mid-word.
                    if addInline {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Usual amount")
                            HStack(spacing: 12) {
                                amountField(trailing: false)
                                unitMenu
                            }
                        }
                    } else {
                        HStack(spacing: 12) {
                            Text("Usual amount")
                            Spacer()
                            amountField(trailing: true).frame(maxWidth: 100)
                            unitMenu
                        }
                    }
                }
                // The whole row is the target, not just the digits.
                .contentShape(Rectangle())
                .onTapGesture { amountFocused = true }
            } header: {
                Text(isNew ? "What you take" : entryKind.title)
            } footer: {
                if isNew {
                    Text("Peptides and hormones work the same way here: schedule, injection sites, reminders and history. The type only changes how it's labelled.")
                }
            }

            Section {
                choiceRow("Repeats", selection: $kind)
                switch kind {
                case .everyN:
                    Stepper("Every \(everyN) days", value: $everyN, in: 1...60)
                case .weekdays:
                    WeekdayPicker(selection: $weekdays)
                case .onOff:
                    Stepper("\(onDays) days on", value: $onDays, in: 1...60)
                    Stepper("\(offDays) days off", value: $offDays, in: 1...60)
                case .weekly, .asNeeded:
                    EmptyView()
                }
            } header: {
                Text("Schedule")
            }

            if kind != .asNeeded {
                // Mid-cycle is the normal case, not an advanced one: say so
                // in the control itself. Inline calendars, never a pop-up.
                Section {
                    Picker("Started", selection: $when) {
                        ForEach(When.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    if when != .today {
                        DatePicker("Start date", selection: $startDate,
                                   in: when == .earlier ? Date.distantPast...yesterday : tomorrow...Date.distantFuture,
                                   displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .tint(Theme.accent)
                    }
                } header: {
                    Text(isNew ? "When it started" : "Original start date")
                } footer: {
                    switch when {
                    case .today: Text("Already partway through? Choose Earlier and pick the day you really started. ALBERT works out where you are today.")
                    case .earlier: Text("Started \(startDate.formatted(date: .abbreviated, time: .omitted)). No past doses are created; your record starts with what you log.")
                    case .later: Text("Starts \(startDate.formatted(date: .abbreviated, time: .omitted)). Nothing is due until then.")
                    }
                }
            }

            if kind != .asNeeded {
                Section {
                    choiceRow("Runs", selection: $length)
                    switch length {
                    case .weeks:
                        Stepper("\(weeks) weeks", value: $weeks, in: 1...104)
                        if let end = endDay {
                            LabeledContent("Last day", value: end.shortDisplay)
                        }
                    case .date:
                        DatePicker("Last day", selection: $endDate, in: startDate..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(Theme.accent)
                        if let end = endDay { LabeledContent("Last day", value: end.shortDisplay) }
                    case .ongoing:
                        EmptyView()
                    }
                } header: {
                    Text("Length")
                }
            }

            if !isNew {
                Section {
                    PlanTodayPreview(plan: draftPlan(id: compound?.id ?? previewID), kind: kind, now: clock.now)
                } header: {
                    Text("Today with these changes")
                }
            }

            if kind != .asNeeded {
                Section {
                    Toggle("Usual time", isOn: $remind)
                    if remind {
                        DatePicker("Time", selection: $reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Optional. Shown as the due time and used for reminders, which you set in Data › Reminders.")
                }
            }

            if !isNew, kind != .asNeeded {
                let today = LocalDay(clock.now, in: TimeZone(identifier: zoneID) ?? .current)
                Section {
                    if let active = activePause(on: today) {
                        LabeledContent("Paused since", value: active.start.display)
                        Button("Resume from today") { resume(on: today) }
                    } else {
                        Button("Pause from today") { pauses.append(Pause(start: today)) }
                    }
                } header: {
                    Text("Pause")
                } footer: {
                    Text("While paused, nothing is due and no reminders are sent. Your history and plan are kept. On/off blocks keep their original dates. Tap Save to apply.")
                }

                Section {
                    LabeledContent("Time zone", value: zoneID.replacingOccurrences(of: "_", with: " "))
                    if zoneID != TimeZone.current.identifier {
                        Button("Use this phone's time zone from today") {
                            zoneID = TimeZone.current.identifier
                        }
                    }
                } footer: {
                    Text("This peptide's days and reminders follow this time zone. It changes only when you change it here, so travel never moves a day by itself.")
                }
            }

            // Advanced and rare: last, and closed until asked for.
            Section {
                Toggle("This is a blend", isOn: $isBlend.animation())
                if isBlend {
                    ForEach($components) { $part in
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Component name", text: $part.name)
                            HStack {
                                TextField("Amount", text: $part.amount)
                                    .keyboardType(.decimalPad)
                                Picker("Unit", selection: $part.unit) {
                                    ForEach(Units.all, id: \.self) { Text($0) }
                                }
                                .labelsHidden()
                            }
                        }
                    }
                    .onDelete { components.remove(atOffsets: $0) }
                    Button("Add component") {
                        components.append(BlendComponent(name: "", amount: "", unit: "mg"))
                    }
                }
            } footer: {
                if isBlend {
                    Text("A blend is logged once, at one site. ALBERT records what you enter and does not calculate amounts.")
                }
            }

            if isNew && addInline {
                Section { addControls }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
        }
        .albertList()
        .navigationTitle(isNew ? "Add a \(entryKind.noun)" : "Edit \(entryKind.noun)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button(added.isEmpty ? "Cancel" : "Done") {
                        if !added.isEmpty && !name.trimmingCharacters(in: .whitespaces).isEmpty { confirmDone = true } else { dismiss() }
                    }
                }
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(another: false) }.sheetPrimaryAction().disabled(!isValid)
                }
            }
        }
        // While typing, a slim bar sits on the keyboard with Next / Done;
        // the add bar returns the moment typing ends, so the form is never
        // squeezed between the two.
        .safeAreaInset(edge: .bottom) {
            if nameFocused || amountFocused {
                typingBar
            } else if isNew && !addInline {
                addBar
            }
        }
        .onChange(of: when) { _, w in
            switch w {
            case .today: startDate = clock.now
            case .earlier: if startDate >= Calendar.current.startOfDay(for: clock.now) { startDate = Calendar.current.date(byAdding: .day, value: -7, to: clock.now) ?? clock.now }
            case .later: if startDate < tomorrow { startDate = tomorrow }
            }
        }
        // Done never silently drops an entry that was typed but not added.
        .confirmationDialog("Add \(name.trimmingCharacters(in: .whitespaces)) first?", isPresented: $confirmDone, titleVisibility: .visible) {
            if isValid { Button("Add it and finish") { save(another: false) } }
            Button("Discard it", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text(isValid ? "It has not been added yet." : "It is not complete, so it has not been added.")
        }
        .onAppear {
            load()
            if isNew && name.isEmpty { nameFocused = true }
        }
    }

    private var typingBar: some View {
        HStack {
            if nameFocused {
                Button("Next") { amountFocused = true }
            }
            Spacer()
            Button("Done") { nameFocused = false; amountFocused = false }
                .fontWeight(.semibold)
        }
        .font(.body)
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 20)
        .frame(minHeight: 44)
        .background(.bar)
    }

    /// A label and a menu of choices whose current value wraps rather than
    /// truncating ("Sele…kdays") at large text sizes; label above at the
    /// largest sizes.
    @ViewBuilder
    private func choiceRow<T>(_ label: String, selection: Binding<T>) -> some View
    where T: CaseIterable & Identifiable & Hashable & RawRepresentable, T.RawValue == String, T.AllCases: RandomAccessCollection {
        let menu = Menu {
            Picker(label, selection: selection) {
                ForEach(T.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selection.wrappedValue.rawValue)
                    .multilineTextAlignment(addInline ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .foregroundStyle(Theme.accent)
        }
        .accessibilityLabel("\(label), \(selection.wrappedValue.rawValue)")
        if addInline {
            VStack(alignment: .leading, spacing: 6) { Text(label); menu }
        } else {
            HStack { Text(label); Spacer(minLength: 12); menu }
        }
    }

    private func amountField(trailing: Bool) -> some View {
        TextField("Amount", text: $amountText)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(trailing ? .trailing : .leading)
            .focused($amountFocused)
    }

    private var unitMenu: some View {
        Menu {
            Picker("Unit", selection: $unit) {
                ForEach(Units.all, id: \.self) { Text($0) }
            }
        } label: {
            HStack(spacing: 2) {
                Text(unit)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .fixedSize()
            .foregroundStyle(Theme.accent)
        }
        .accessibilityLabel("Unit, \(unit)")
    }

    /// Add, or add and keep going: a whole stack in one sitting.
    private var addBar: some View {
        addControls
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .background(.bar)
    }

    private var addControls: some View {
        VStack(spacing: 8) {
            // The moment of "it gets it": the plan read back for today, in
            // view the whole time, before anything is saved.
            PlanTodayPreview(plan: draftPlan(id: previewID), kind: kind, now: clock.now)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { save(another: false) } label: {
                Text(added.isEmpty ? "Add to my plan" : "Add and finish")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent.opacity(isValid ? 1 : 0.4), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!isValid)
            Button("Add and start another") { save(another: true) }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent.opacity(isValid ? 1 : 0.4))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .disabled(!isValid)
        }
    }

    private var endDay: LocalDay? {
        let zone = compound?.currentPlan?.timeZone ?? TimeZone.current
        switch length {
        case .ongoing: return nil
        case .weeks: return Plan.endDay(start: LocalDay(startDate, in: zone), weeks: weeks)
        case .date: return LocalDay(endDate, in: zone)
        }
    }

    /// The plan exactly as Save would store it.
    private func draftPlan(id: UUID) -> Plan {
        let zone = compound?.currentPlan?.timeZone ?? TimeZone.current
        return Plan(id: id, name: name, start: LocalDay(startDate, in: zone),
                    end: kind == .asNeeded ? nil : endDay, cadence: cadence,
                    timeZoneID: zoneID, reminder: reminderValue, pauses: pauses)
    }

    private var parsedAmount: Decimal? {
        let d = try? Decimal(amountText, format: .number)
        return (d ?? 0) > 0 ? d : nil
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && parsedAmount != nil
            && (kind != .weekdays || !weekdays.isEmpty)
            && (!isBlend || components.allSatisfy {
                !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && ($0.decimal ?? 0) > 0
            })
    }

    private var cadence: Cadence {
        switch kind {
        case .weekly: return .everyNDays(7)
        case .everyN: return .everyNDays(everyN)
        case .weekdays: return .weekdays(weekdays)
        case .onOff: return .onOff(on: onDays, off: offDays)
        case .asNeeded: return .asNeeded
        }
    }

    private func activePause(on day: LocalDay) -> Pause? {
        pauses.first { $0.start <= day && ($0.end.map { day <= $0 } ?? true) }
    }

    /// Ends the active pause yesterday, or removes it if it only began today.
    private func resume(on day: LocalDay) {
        guard let active = activePause(on: day), let i = pauses.firstIndex(of: active) else { return }
        if active.start >= day {
            pauses.remove(at: i)
        } else {
            pauses[i].end = day.adding(days: -1)
        }
    }

    private var reminderValue: ReminderTime? {
        guard remind, kind != .asNeeded else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        return ReminderTime(hour: c.hour ?? 8, minute: c.minute ?? 0)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        startDate = clock.now
        endDate = clock.now
        reminderTime = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: clock.now) ?? clock.now
        entryKind = initialKind
        if let prefill, compound == nil {
            name = prefill.name
            amountText = prefill.amount
            // Only units a plan can hold carry over; anything else is chosen here.
            if let u = Units.all.first(where: { $0.caseInsensitiveCompare(UnitText.display(prefill.unit)) == .orderedSame }) { unit = u }
            kindChosen = true
        }
        guard let compound else { return }
        entryKind = kindTags.kind(of: compound)
        name = compound.name
        components = compound.components
        amountText = compound.usualAmount.plain
        unit = compound.unit
        guard let plan = compound.currentPlan else { return }
        let zone = plan.timeZone
        zoneID = plan.timeZoneID
        pauses = plan.pauses
        startDate = plan.start.date(hour: 12, minute: 0, in: zone) ?? clock.now
        let today = LocalDay(clock.now, in: zone)
        when = plan.start < today ? .earlier : (plan.start > today ? .later : .today)
        if let end = plan.end {
            endDate = end.date(hour: 12, minute: 0, in: zone) ?? clock.now
            let days = end.days(since: plan.start) + 1
            if days % 7 == 0 { length = .weeks; weeks = days / 7 } else { length = .date }
        }
        isBlend = !compound.components.isEmpty
        if let r = plan.reminder {
            remind = true
            reminderTime = Calendar.current.date(bySettingHour: r.hour, minute: r.minute, second: 0, of: clock.now) ?? clock.now
        }
        switch plan.cadence {
        case .everyNDays(7): kind = .weekly
        case .everyNDays(let n): kind = .everyN; everyN = n
        case .weekdays(let set): kind = .weekdays; weekdays = set
        case .onOff(let on, let off): kind = .onOff; onDays = on; offDays = off
        case .asNeeded: kind = .asNeeded
        }
    }

    private func save(another: Bool) {
        guard let amount = parsedAmount else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let target: Compound
        if let compound {
            target = compound
            target.name = trimmed
            target.usualAmount = amount
            target.unit = unit
        } else {
            target = Compound(name: trimmed, unit: unit, usualAmount: amount,
                              colorIndex: allCompounds.count, createdAt: Date())
            context.insert(target)
        }

        target.components = isBlend ? components.map {
            var part = $0
            part.name = part.name.trimmingCharacters(in: .whitespaces)
            return part
        } : []

        var plan = draftPlan(id: target.id)
        plan.name = trimmed
        // The amount is part of the revision, so a step-up keeps its history.
        plan.usualAmount = amount
        plan.unit = unit
        let version = PlanVersion(effectiveFrom: Date(), plan: plan)
        context.insert(version)
        version.compound = target
        EntryKindTag.set(entryKind, for: target.id, in: context)
        // Save now: a change must survive the app being closed a moment later.
        try? context.save()
        if compound == nil { onAdded?(target) }

        guard another else { dismiss(); return }
        // Fresh form for the next one; the start date and time zone stay
        // ordinary defaults, never copied from the last entry by surprise.
        added.append(trimmed)
        name = ""; amountText = ""; unit = "mg"; kind = .weekly; everyN = 2; weekdays = [2]
        onDays = 5; offDays = 2; length = .ongoing; weeks = 8; isBlend = false; components = []
        remind = false; when = .today; startDate = clock.now; endDate = clock.now
        kindChosen = false; entryKind = initialKind
        nameFocused = true
    }
}

private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    private let symbols = Calendar(identifier: .gregorian).veryShortWeekdaySymbols
    private let names = Calendar(identifier: .gregorian).weekdaySymbols

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if on { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    // 44 pt tall and the full cell tappable: these get hit
                    // with a thumb, often early in the morning.
                    Text(symbols[day - 1])
                        .font(.subheadline.weight(.semibold))
                        // Seven cells share the width; past this size the
                        // letters would touch the edges. VoiceOver reads
                        // the full day name either way.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Theme.accent : Theme.secondaryText.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(on ? Theme.onAccent : Theme.primaryText)
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(names[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// The plan read back for today in plain words: "Due today", "Day off · back
/// Tue, Nov 24", with where the cycle stands. Updates as the form changes.
struct PlanTodayPreview: View {
    let plan: Plan
    let kind: PlanEditor.Kind
    let now: Date

    private var today: LocalDay { LocalDay(now, in: plan.timeZone) }

    var body: some View {
        let state = PlanToday.on(today, plan: plan)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon(state))
                .font(.title3)
                .foregroundStyle(state == .dueToday ? Theme.due : Theme.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(headline(state)).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = detail(state) {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .animation(.snappy(duration: 0.25), value: headline(state))
    }

    private func headline(_ s: PlanToday) -> String {
        switch s {
        case .dueToday: "Due today"
        case .dayOff(let next): "Day off today" + (next.map { " · back \($0.shortDisplay)" } ?? "")
        case .notADoseDay(let next): next.map { "Next dose \($0.shortDisplay)" } ?? "Nothing scheduled"
        case .startsLater(let d): "Starts \(d.shortDisplay)"
        case .paused(let next): "Paused" + (next.map { " · resumes \($0.shortDisplay)" } ?? "")
        case .ended(let d): "Ended \(d.shortDisplay) · nothing due"
        case .asNeeded: "As needed"
        }
    }

    /// Where the cycle stands, and for weekly plans which day it falls on.
    private func detail(_ s: PlanToday) -> String? {
        if s == .asNeeded { return "Nothing is scheduled. Log it whenever you take it." }
        var parts: [String] = []
        if kind == .weekly {
            let weekday = (plan.start.date(hour: 12, minute: 0, in: plan.timeZone) ?? now).formatted(.dateTime.weekday(.wide))
            parts.append("Every \(weekday)")
        }
        switch s {
        case .startsLater, .ended: break
        default: if let p = plan.position(on: today) { parts.append(p.label) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func icon(_ s: PlanToday) -> String {
        switch s {
        case .dueToday: "syringe"
        case .dayOff: "moon"
        case .notADoseDay, .startsLater: "calendar"
        case .paused: "pause.circle"
        case .ended: "flag.checkered"
        case .asNeeded: "hand.tap"
        }
    }
}
