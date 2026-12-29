import SwiftUI

struct ContentView: View {
    @Bindable var service: AlarmService
    @State private var manualDate = Date.now.addingTimeInterval(8 * 3600)
    @State private var copied = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Form {
                Section("Stanotte") {
                    row("Addormentamento stimato", service.onset.map(format) ?? "—")
                    row("Sveglia", service.alarmDate.map(format) ?? "non impostata")
                    if let date = service.alarmDate, date > .now {
                        HStack {
                            Text("Tempo rimanente")
                            Spacer()
                            Text(date, style: .timer).monospacedDigit()
                        }
                    }
                    if service.isManual { Text("Sveglia manuale: l'automatismo non la modifica") }
                    row("Ultimo segnale dal Watch", service.lastSync.map(format) ?? "mai")
                }
                Section("Impostazioni") {
                    Toggle("Sveglia automatica", isOn: $service.enabled)
                    Stepper("Durata: \(service.minutes / 60) h \(service.minutes % 60) min",
                            value: $service.minutes, in: 240...720, step: 15)
                    row("Permesso sveglie", service.authorization)
                    Button("Chiedi il permesso") { service.requestAuthorization() }
                }
                Section("Sveglia manuale") {
                    DatePicker("Orario", selection: $manualDate, in: Date.now...)
                    Button("Imposta") { service.setManual(manualDate) }
                }
                Section {
                    Toggle("Modalità di prova", isOn: $service.testMode)
                    Button("Chiama il Watch adesso") { AppCore.shared.pulse.call() }
                } footer: {
                    Text("Una notifica a ogni passaggio tra iPhone e Watch. Si spegne da sola dopo 2 ore.")
                }
                Section("Prove") {
                    Button("Sveglia di prova tra 2 minuti") { service.testAlarm() }
                    Button("Cancella le sveglie dell'app", role: .destructive) { service.cancelAll() }
                    Button(copied ? "Copiato" : "Copia diario e registro") {
                        UIPasteboard.general.string = service.fullReport
                        copied = true
                    }
                    lines("Diario del Watch", service.watchDiary)
                    lines("Registro", service.log)
                }
            }
            .navigationTitle("Sleep Alarm")
            .onChange(of: scenePhase) {
                service.refreshAuthorization()
                copied = false
            }
        }
    }

    private func lines(_ title: String, _ lines: [String]) -> some View {
        NavigationLink(title) {
            List(lines.indices, id: \.self) { i in
                Text(lines[i]).font(.caption.monospaced())
            }
            .navigationTitle(title)
            .toolbar { ShareLink(item: service.fullReport) }
        }
    }

    private func format(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value)
    }
}
