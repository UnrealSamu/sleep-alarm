import SwiftUI

struct ContentView: View {
    @Bindable var service: AlarmService
    @State private var manualDate = Date.now.addingTimeInterval(8 * 3600)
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
                Section("Prove") {
                    Button("Sveglia di prova tra 2 minuti") { service.testAlarm() }
                    Button("Cancella le sveglie dell'app", role: .destructive) { service.cancelAll() }
                    NavigationLink("Registro") {
                        List(service.log.indices, id: \.self) { i in
                            Text(service.log[i]).font(.caption.monospaced())
                        }
                        .navigationTitle("Registro")
                        .toolbar { ShareLink(item: service.log.joined(separator: "\n")) }
                    }
                }
            }
            .navigationTitle("Sleep Alarm")
            .onChange(of: scenePhase) { service.refreshAuthorization() }
        }
    }

    private func format(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value)
    }
}
