import Charts
import SleepCore
import SwiftUI

/// One line of a diary, split into its parts. The stored text stays as it is.
private struct LogEntry: Identifiable {
    enum Kind { case problem, alarm, wake, answer, normal, minor }

    let id: Int
    let day: String
    let time: String
    let title: String
    let details: String
    let kind: Kind

    init(id: Int, line: String) {
        self.id = id
        var text = line
        var stamp = ""
        if let gap = line.range(of: "  ") {
            stamp = String(line[..<gap.lowerBound])
            text = String(line[gap.upperBound...])
        }
        let parts = stamp.split(separator: " ")
        time = parts.last.map(String.init) ?? ""
        day = parts.dropLast().joined(separator: " ").trimmingCharacters(in: [","])
        kind = Self.kind(of: text)

        // The technical part: after " | " and between the final brackets.
        var extra: [String] = []
        if text.hasSuffix("]"), let bracket = text.range(of: " [", options: .backwards) {
            extra.append(String(text[bracket.upperBound...].dropLast()))
            text = String(text[..<bracket.lowerBound])
        }
        let pieces = text.components(separatedBy: " | ")
        details = (pieces.dropFirst() + extra).joined(separator: "\n")

        var title = pieces[0]
        for word in ["AVVIO AUTOMATICO", "RISVEGLIO", "CONSEGNATA", "NON", "ERRORE", "FERMO"] {
            title = title.replacingOccurrences(of: word, with: word.lowercased())
        }
        self.title = title.prefix(1).uppercased() + String(title.dropFirst())
    }

    private static func kind(of text: String) -> Kind {
        func has(_ words: String...) -> Bool { words.contains { text.localizedCaseInsensitiveContains($0) } }
        if has("errore", "non ancora consegnata", "non riuscit", "negato", "senza permesso", "troppo tardi",
               "nessuna risposta", "non resta sveglio", "non permess") { return .problem }
        if has("sveglia impostata", "sveglia cancellata", "sveglie dell'app cancellate", "sveglia di prova") { return .alarm }
        if has("risveglio chiesto", "non era ancora arrivato", "ignorato") || text.hasPrefix("icona") { return .minor }
        if has("risveglio da", "risveglio dall", "avvio automatico", "chiamata") { return .wake }
        if has("consegnata", "risposta", "Watch:") { return .answer }
        return .normal
    }

    var symbol: String {
        switch kind {
        case .problem: "exclamationmark.triangle.fill"
        case .alarm: "alarm.fill"
        case .wake: "bolt.fill"
        case .answer: "arrow.left.arrow.right"
        case .normal, .minor: "circle.fill"
        }
    }

    var color: Color {
        switch kind {
        case .problem: .orange
        case .alarm: .moon
        case .wake, .answer: .indigo
        case .normal, .minor: .gray
        }
    }
}

struct LogView: View {
    let title: String
    let lines: [String]
    @State private var showAll = false

    init(title: String, lines: [String]) {
        self.title = title
        self.lines = lines
    }

    private var days: [(name: String, entries: [LogEntry])] {
        var days: [(name: String, entries: [LogEntry])] = []
        for (index, line) in lines.enumerated() {
            let entry = LogEntry(id: index, line: line)
            guard showAll || entry.kind != .minor else { continue }
            if let last = days.indices.last, days[last].name == entry.day {
                days[last].entries.append(entry)
            } else {
                days.append((entry.day, [entry]))
            }
        }
        return days
    }

    var body: some View {
        List {
            Picker("Eventi", selection: $showAll) {
                Text("Principali").tag(false)
                Text("Tutto").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            let groups = days
            ForEach(groups.indices, id: \.self) { index in
                Section(groups[index].name) {
                    ForEach(groups[index].entries) { entry in row(entry) }
                }
            }
        }
        .overlay {
            if lines.isEmpty { ContentUnavailableView("Nessun evento", systemImage: "list.bullet") }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ entry: LogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(entry.time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Image(systemName: entry.symbol).font(.caption2).foregroundStyle(entry.color).frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.subheadline)
                if !entry.details.isEmpty {
                    Text(entry.details).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .textSelection(.enabled)
    }
}

struct HeartView: View {
    let heart: HeartLog

    var body: some View {
        List {
            if let problem = heart.problem {
                Text(problem)
            } else {
                if let night = heart.nights.first(where: { $0.id == heart.current }) {
                    analysis(night)
                } else {
                    Section { Text("L'analisi compare dopo la sveglia.").foregroundStyle(.secondary) }
                }
                Section("Battiti al minuto") {
                    Chart {
                        ForEach(heart.points) { point in
                            LineMark(x: .value("Ora", point.date), y: .value("Battito", point.value))
                                .foregroundStyle(.pink)
                        }
                        if let onset = heart.onset {
                            RuleMark(x: .value("Addormentato", onset))
                                .foregroundStyle(Color.moon)
                                .annotation(position: .top) { Text("addormentato").font(.caption2) }
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 200)
                    .padding(.vertical, 8)
                }
                Section("Riepilogo") {
                    ForEach(heart.facts) { fact in LabeledContent(fact.name, value: fact.value) }
                }
                Section("Ogni 5 minuti") {
                    ForEach(heart.slots) { slot in LabeledContent(slot.name, value: slot.value) }
                }
            }
            if !heart.nights.isEmpty {
                Section {
                    ForEach(heart.nights) { night in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(night.id)  \(heart.verdict(night))").font(.subheadline)
                            Text(heart.comparison(night)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Notti a confronto")
                } footer: {
                    Text(heart.conclusion)
                }
            }
        }
        .navigationTitle("Battito")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func analysis(_ night: HeartNight) -> some View {
        Section {
            Text(heart.verdict(night)).font(.headline)
            Text(heart.comparison(night)).font(.subheadline).foregroundStyle(.secondary)
        } header: {
            Text("Il battito avrebbe aiutato?")
        } footer: {
            Text("Confronto con l'orario di Apple, che è anche lui una stima: conta il risultato su più notti.")
        }
    }
}

struct WakesView: View {
    let wakes: HeartWakes
    let onset: Date?
    let alarm: Date?

    var body: some View {
        List {
            Section {
                LabeledContent("Prova", value: wakes.status)
                Text(wakes.summary(onset: onset, alarm: alarm)).font(.subheadline)
            } footer: {
                Text("Contano i risvegli senza audio: con l'audio attivo l'app era già in funzione.")
            }
            Section("Risvegli") {
                ForEach(Array(wakes.wakes.reversed().enumerated()), id: \.offset) { _, wake in
                    Text(wakes.line(wake)).font(.subheadline)
                }
            }
        }
        .navigationTitle("Risvegli dal battito")
        .navigationBarTitleDisplayMode(.inline)
    }
}
