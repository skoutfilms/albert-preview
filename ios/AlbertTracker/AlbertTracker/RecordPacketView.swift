import AlbertCore
import SwiftData
import SwiftUI
import UIKit

// "Prepare a record packet": the person's confirmed record for a period, as
// a calm document to hand to a clinician or keep. Built on this iPhone from
// what is already in the record; nothing is read from files here, and only
// confirmed values exist in the record to begin with.

/// Step 1: what to include.
struct RecordPacketView: View {
    @Environment(AppClock.self) private var clock
    @Query private var logs: [LogEvent]
    @Query private var revisions: [LogRevision]
    @Query private var weights: [WeightEntry]
    @Query private var sources: [WeightSource]
    @Query private var measurements: [BodyMeasurement]
    @Query private var supplements: [SupplementLog]
    @Query private var checkIns: [CheckIn]
    @Query private var attachments: [RecordAttachment]
    @Query private var labValues: [LabValue]

    @State private var period: PacketPeriod = .days90
    @State private var customFrom = Calendar.current.date(byAdding: .day, value: -89, to: Date()) ?? Date()
    @State private var customTo = Date()
    @State private var chosen: Set<PacketCategory> = PacketCategory.defaults
    @State private var previewing = false

    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var custom: (LocalDay, LocalDay) { (LocalDay(customFrom, in: .current), LocalDay(customTo, in: .current)) }

    private var record: [RecordItem] {
        RecordBuilder.items(logs: logs, revisions: revisions, weights: weights, sources: sources,
                            measurements: measurements, supplements: supplements, checkIns: checkIns,
                            attachments: attachments, labValues: labValues)
    }

    var body: some View {
        let all = record
        let counts = PacketBuilder.preview(all, period: period, custom: custom, today: today, zone: .current)
        let packet = PacketBuilder.build(all, period: period, custom: custom, categories: chosen, today: today, zone: .current)
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your confirmed record, ready to share").font(Theme.display(.title3))
                    Text("A clean document of what you've logged and confirmed, each value with its date and where it came from. Nothing is interpreted, and it's made on this iPhone.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("Period") {
                Picker("Period", selection: $period) {
                    ForEach(PacketPeriod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                if period == .custom {
                    DatePicker("From", selection: $customFrom, in: ...clock.now, displayedComponents: .date)
                    DatePicker("Through", selection: $customTo, in: ...clock.now, displayedComponents: .date)
                }
            }

            Section {
                ForEach(PacketCategory.allCases) { c in
                    let summary = counts[c] ?? ""
                    let empty = summary.hasPrefix("Nothing")
                    Toggle(isOn: Binding(get: { chosen.contains(c) },
                                         set: { on in if on { chosen.insert(c) } else { chosen.remove(c) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title)
                            Text(summary).font(.caption)
                                .foregroundStyle(empty ? Theme.due : Theme.secondaryText)
                        }
                    }
                    .tint(Theme.accent)
                    .accessibilityValue(summary)
                }
            } header: {
                Text("Include")
            } footer: {
                Text("Only values in your record are included: what you logged, and what you confirmed from documents. A category with nothing in this period is shown as empty, never filled in.")
            }
        }
        .albertList()
        .navigationTitle("Record packet")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button { previewing = true } label: {
                    Text("Preview Packet").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryCapsule())
                .disabled(chosen.isEmpty)
                .opacity(chosen.isEmpty ? 0.4 : 1)
                Text(packet.counts.isEmpty ? "Choose what to include." : packet.counts.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
        }
        .navigationDestination(isPresented: $previewing) { PacketPreviewView(packet: packet) }
    }
}

/// Step 2: the document, as it will be shared.
struct PacketPreviewView: View {
    let packet: RecordPacket
    @AppStorage(Profile.nameKey) private var profileName = ""
    @Environment(AppClock.self) private var clock
    @State private var pdf: URL?
    @State private var csv: URL?

    var body: some View {
        ScrollView {
            PacketDocument(packet: packet, name: profileName, preparedOn: clock.now)
                .padding(20)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .padding(.horizontal, 12).padding(.vertical, 12)
        }
        .background(Theme.canvas)
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let pdf {
                    ShareLink(item: pdf) { Label("Share PDF", systemImage: "square.and.arrow.up") }
                } else {
                    ProgressView()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let pdf {
                VStack(spacing: 8) {
                    ShareLink(item: pdf) { Text("Share PDF").frame(maxWidth: .infinity) }
                        .buttonStyle(PrimaryCapsule())
                    if let csv {
                        ShareLink(item: csv) { Text("Share the values as a spreadsheet (CSV)").font(.footnote.weight(.semibold)) }
                            .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.bar)
            }
        }
        .task {
            pdf = PacketPDF.make(packet, name: profileName, preparedOn: clock.now)
            csv = PacketPDF.csv(packet, preparedOn: clock.now)
        }
        .sensoryFeedback(.success, trigger: pdf != nil)
    }

}

/// The packet itself. On screen it follows light or dark mode; in the PDF it
/// is always the light, paper version.
struct PacketDocument: View {
    let packet: RecordPacket
    let name: String
    let preparedOn: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PacketHeader(packet: packet, name: name, preparedOn: preparedOn)
            ForEach(packet.sections) { section in
                VStack(alignment: .leading, spacing: 10) {
                    PacketSectionTitle(section: section)
                    if section.isEmpty {
                        Text("Nothing confirmed in this period.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(section.groups) { group in
                        if !group.rows.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                if !group.heading.isEmpty { PacketGroupHeading(text: group.heading) }
                                ForEach(group.rows) { row in PacketRowView(row: row, showSource: group.heading.isEmpty) }
                            }
                        }
                    }
                }
            }
            PacketFooter()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PacketHeader: View {
    let packet: RecordPacket
    let name: String
    let preparedOn: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MY RECORD").font(.caption.weight(.semibold)).tracking(1.5).foregroundStyle(Theme.accent)
            Text(name.isEmpty ? "Personal record" : name).font(Theme.display(.largeTitle, weight: .bold))
            Text(packet.periodText).font(Theme.display(.title3, weight: .regular))
            Text("Prepared \(preparedOn.formatted(date: .long, time: .omitted))"
                 + (packet.counts.isEmpty ? "" : " · " + packet.counts.joined(separator: " · ")))
                .font(.footnote).foregroundStyle(.secondary)
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.top, 8)
        }
    }
}

struct PacketSectionTitle: View {
    let section: PacketSection
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(section.title).font(Theme.display(.title2))
            if let note = section.note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.top, 4)
    }
}

struct PacketGroupHeading: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold))
            .padding(.top, 8).padding(.bottom, 4)
    }
}

struct PacketRowView: View {
    let row: PacketRow
    var showSource = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Name and value side by side when they fit; a long value goes under the name.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.name).font(.subheadline).fixedSize()
                    Spacer(minLength: 12)
                    Text(row.value).font(.subheadline.weight(.semibold).monospacedDigit()).fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).font(.subheadline)
                    Text(row.value).font(.subheadline.weight(.semibold).monospacedDigit())
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // The date, and the source when it isn't simply logged in the app.
            let source = showSource && row.source != PacketRow.loggedHere ? row.source : ""
            let meta = [row.date.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "", source]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            if !meta.isEmpty {
                Text(meta).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
        .accessibilityElement(children: .combine)
    }
}

struct PacketFooter: View {
    var body: some View {
        Text(RecordPacket.footer)
            .font(.caption2).foregroundStyle(.secondary)
            .padding(.top, 6)
    }
}

/// The packet as a PDF: US Letter, the light paper version, page breaks only
/// between rows so a value is never split.
@MainActor
enum PacketPDF {
    static let page = CGSize(width: 612, height: 792)
    static let margin: CGFloat = 44
    static var width: CGFloat { page.width - margin * 2 }

    static func make(_ packet: RecordPacket, name: String, preparedOn: Date) -> URL? {
        var blocks: [AnyView] = [AnyView(PacketHeader(packet: packet, name: name, preparedOn: preparedOn).padding(.bottom, 10))]
        for section in packet.sections {
            blocks.append(AnyView(PacketSectionTitle(section: section).padding(.top, 14).padding(.bottom, 4)))
            if section.isEmpty {
                blocks.append(AnyView(Text("Nothing confirmed in this period.").font(.subheadline).foregroundStyle(.secondary)))
            }
            for group in section.groups where !group.rows.isEmpty {
                if !group.heading.isEmpty { blocks.append(AnyView(PacketGroupHeading(text: group.heading))) }
                for row in group.rows { blocks.append(AnyView(PacketRowView(row: row, showSource: group.heading.isEmpty))) }
            }
        }
        blocks.append(AnyView(PacketFooter().padding(.top, 16)))

        let day = LocalDay(preparedOn, in: .current)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("My record \(day).pdf")
        var box = CGRect(origin: .zero, size: page)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box,
                                  [kCGPDFContextTitle: "My record" as CFString, kCGPDFContextCreator: "ALBERT" as CFString] as CFDictionary)
        else { return nil }
        var y = margin
        var pageNumber = 0
        func newPage() {
            if pageNumber > 0 { pageFooter(ctx, pageNumber); ctx.endPDFPage() }
            ctx.beginPDFPage(nil)
            pageNumber += 1
            y = margin
        }
        newPage()
        for block in blocks {
            let renderer = ImageRenderer(content: block
                .frame(width: width, alignment: .leading)
                .foregroundStyle(Theme.primaryText, Theme.secondaryText)
                .environment(\.colorScheme, .light))
            renderer.proposedSize = ProposedViewSize(width: width, height: nil)
            renderer.render { size, draw in
                if y + size.height > page.height - margin - 18 { newPage() }
                ctx.saveGState()
                // PDF space starts at the bottom left; SwiftUI draws from the top.
                ctx.translateBy(x: margin, y: page.height - y - size.height)
                draw(ctx)
                ctx.restoreGState()
                y += size.height
            }
        }
        pageFooter(ctx, pageNumber)
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    private static func pageFooter(_ ctx: CGContext, _ n: Int) {
        let renderer = ImageRenderer(content: Text("My record · page \(n)").font(.caption2).foregroundStyle(Color(white: 0.45))
            .environment(\.colorScheme, .light))
        renderer.render { size, draw in
            ctx.saveGState()
            ctx.translateBy(x: page.width - margin - size.width, y: margin / 2)
            draw(ctx)
            ctx.restoreGState()
        }
    }

    /// The same rows as a table, for anyone who wants the numbers.
    static func csv(_ packet: RecordPacket, preparedOn: Date) -> URL? {
        func cell(_ s: String) -> String {
            var t = s
            if let f = t.first, "=+-@\t\r".contains(f) { t = "'" + t }
            return t.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : t
        }
        var lines = ["# My record, \(packet.periodText). Values as recorded; not interpreted.", "Section,Group,Date,Name,Value,Source"]
        for s in packet.sections {
            for g in s.groups {
                for r in g.rows {
                    let date = r.date.map { $0.formatted(.iso8601.year().month().day()) } ?? ""
                    lines.append([s.title, g.heading, date, r.name, r.value, r.source].map(cell).joined(separator: ","))
                }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("My record \(LocalDay(preparedOn, in: .current)).csv")
        do { try Data(lines.joined(separator: "\n").utf8).write(to: url, options: .atomic) } catch { return nil }
        return url
    }
}
