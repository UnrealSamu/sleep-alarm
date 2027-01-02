import SwiftUI

struct ContentView: View {
    @Bindable var service: AlarmService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var day = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 38.0
    @ScaledMetric(relativeTo: .largeTitle) private var alarmSize = 64.0

    var body: some View {
        NavigationStack {
            ScrollView {
                // Redrawn every minute: what is shown depends on the time.
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 16) {
                        hero(now: context.date)
                        if let warning = service.warning(now: context.date) { warningCard(warning) }
                        if service.isDenied {
                            mainButton("Apri Impostazioni") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                        } else if !service.isAuthorized {
                            mainButton("Consenti le sveglie") { service.requestAuthorization() }
                        }
                        settings
                        if let onset = service.onset, let alarm = service.alarmDate,
                           onset < alarm, alarm <= context.date, !isMorning(alarm, context.date),
                           context.date.timeIntervalSince(alarm) < 24 * 3600 {
                            lastNight(onset: onset, alarm: alarm)
                        }
                    }
                    .padding()
                }
            }
            .background { NightSky(stars: true, day: day) }
            .navigationTitle("Sonno Pieno")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                NavigationLink("Dettagli") { DetailsView(service: service) }
                    .tint(day ? Color.white : Color.moon)
            }
        }
        .tint(Color.moon)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase, initial: true) {
            service.refreshAuthorization()
            guard scenePhase == .active else { return }
            Task { await AppCore.shared.pulse.appOpened() }
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private func hero(now: Date) -> some View {
        if service.enabled && !service.isAuthorized {
            scene(0, .away, "Manca il permesso", "Senza, la sveglia non può suonare.")
        } else if let alarm = service.alarmDate, alarm > now {
            let onset = service.onset ?? alarm.addingTimeInterval(-Double(service.minutes) * 60)
            alarmSet(onset: onset, alarm: alarm, now: now)
        } else if let onset = service.onset, let alarm = service.alarmDate,
                  onset < alarm, isMorning(alarm, now) {
            scene(1, .morning, "Buongiorno",
                  "Le tue \(sleepText(minutes: Int((alarm.timeIntervalSince(onset) / 60).rounded()))) sono complete.")
            times(onset: onset, alarm: alarm)
        } else if service.enabled && service.isCancelled(now: now) {
            scene(0, .away, "Sveglia cancellata", "Non suonerà. Per rimetterla,\nspegni e riaccendi Sveglia automatica.")
        } else if service.enabled {
            scene(MoonView.evening, .awake, "\(sleepText(minutes: service.minutes)) di sonno",
                  service.warning(now: now) == nil
                      ? "Addormentati quando vuoi,\nla sveglia si regola da sola."
                      : "Leggi l'avviso qui sotto.")
        } else {
            scene(0, .away, "Sveglia spenta", "Stanotte non suonerà.")
        }
    }

    /// The time of the alarm comes first: it is what one looks for when half awake.
    private func alarmSet(onset: Date, alarm: Date, now: Date) -> some View {
        VStack(spacing: 8) {
            SleeperView(
                phase: MoonView.phase(onset: onset, alarm: alarm, now: now), mood: .asleep, moves: service.moves, day: $day)
                .padding(.bottom, 12)
            Text(time(alarm))
                .font(.system(size: alarmSize, weight: .bold, design: .rounded))
                .foregroundStyle(Color.moon)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("Sveglia tra \(sleepText(minutes: minutesLeft(until: alarm, from: now)))")
            Text("Sonno iniziato alle \(time(onset))").font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 20)
        .accessibilityElement(children: .combine)
    }

    /// Dark text: white cannot be read on the colour of the moon.
    private func mainButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(Color(red: 0.05, green: 0.05, blue: 0.16))
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.bottom, 16)
    }

    private func scene(_ phase: Double, _ mood: SleeperMood, _ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            SleeperView(
                phase: phase, mood: mood, moves: mood == .morning ? service.moves : [],
                waiting: mood == .morning && service.needsMoves, day: $day)
                .padding(.bottom, 12)
            Text(title)
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(text).foregroundStyle(soft)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 20)
    }

    /// The blue sky needs a stronger white.
    private var soft: Color { .white.opacity(day ? 0.88 : 0.6) }

    private func times(onset: Date, alarm: Date) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(time(onset)).font(.system(.title, design: .rounded, weight: .bold))
                Text("inizio sonno").font(.footnote).foregroundStyle(soft)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            VStack(alignment: .trailing) {
                Text(time(alarm)).font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(Color.moon)
                Text("sveglia").font(.footnote).foregroundStyle(soft)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// For 4 hours after the alarm; then the screen is ready for the next night.
    private func isMorning(_ alarm: Date, _ now: Date) -> Bool {
        alarm <= now && now.timeIntervalSince(alarm) < 4 * 3600
    }

    private var settings: some View {
        VStack(spacing: 16) {
            Toggle("Sveglia automatica", isOn: $service.enabled)
            Divider()
            Stepper(value: $service.minutes, in: 240...720, step: 15) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quanto dormire")
                    Text(sleepText(minutes: service.minutes)).foregroundStyle(.secondary)
                }
            }
        }
        .card()
    }

    private func lastNight(onset: Date, alarm: Date) -> some View {
        LabeledContent("Ultima notte", value: "\(time(onset)) – \(time(alarm))").card()
    }

    private func warningCard(_ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

/// Only needed when something does not work.
private struct DetailsView: View {
    @Bindable var service: AlarmService
    @State private var copied = false
    @State private var askToCancel = false
    @State private var heart = HeartLog()

    var body: some View {
        Form {
            Section { summary }.listRowBackground(Color.clear)
            Group { sections }.listRowBackground(Color.veil)
        }
        .nightList()
        .navigationTitle("Dettagli")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: heart.enabled) {
            await heart.refresh(onset: service.onset, alarm: service.alarmDate)
        }
    }

    /// Says first whether something needs attention.
    private var summary: some View {
        let warning = service.isAuthorized ? service.warning(now: .now) : "Manca il permesso per le sveglie."
        let fine = service.enabled && warning == nil
        return VStack(alignment: .leading, spacing: 6) {
            Text(!service.enabled ? "Sveglia spenta" : fine ? "Tutto a posto" : "Da sistemare")
                .font(.system(.title, design: .rounded, weight: .bold))
            if service.enabled, let warning {
                Text(warning).foregroundStyle(.secondary)
            }
        }
        .listRowInsets(EdgeInsets())
    }

    private func moment(_ date: Date?, otherwise none: String) -> String {
        date?.formatted(date: .abbreviated, time: .shortened) ?? none
    }

    @ViewBuilder
    private var sections: some View {
        Section("Stato") {
            LabeledContent("Risposta del Watch", value: moment(service.lastSync, otherwise: "in attesa della prima"))
            LabeledContent("Avvio automatico", value: moment(service.lastAutomation, otherwise: "in attesa del primo"))
            LabeledContent("Permesso sveglie", value: service.authorization)
        }
        Section {
            Button("Chiama il Watch") { AppCore.shared.pulse.call() }
            Button("Sveglia di prova tra 2 minuti") { service.testAlarm() }
            Toggle("Notifiche di prova", isOn: $service.testMode)
        } header: {
            Text("Prove")
        } footer: {
            Text("Le notifiche segnalano ogni passaggio tra iPhone e Watch e si spengono dopo 2 ore.")
        }
        Section {
            Button(copied ? "Copiato" : "Copia tutto") {
                UIPasteboard.general.string = service.fullReport + heart.report
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            }
            NavigationLink("Watch") { LogView(title: "Watch", lines: service.watchDiary) }
            NavigationLink("Movimenti") { LogView(title: "Movimenti", lines: service.moveLines) }
            NavigationLink("iPhone") { LogView(title: "iPhone", lines: service.log) }
            if heart.enabled { NavigationLink("Battito") { HeartView(heart: heart) } }
        } header: {
            Text("Registro")
        } footer: {
            if service.untracedStop != nil {
                Text("Il Watch non ha ancora detto come si è mosso il polso all'ultimo stop. Riapri l'app 5 minuti "
                    + "dopo lo stop, e copia quando questa scritta non c'è più.")
            }
        }
        Section {
            Toggle("Raccogli il battito", isOn: $heart.enabled)
        } footer: {
            Text("Dati letti da Salute, solo per analisi. La sveglia non li usa.")
        }
        Section {
            Button("Cancella le sveglie dell'app", role: .destructive) { askToCancel = true }
                .confirmationDialog(
                    "Cancellare le sveglie dell'app?", isPresented: $askToCancel, titleVisibility: .visible
                ) {
                    Button("Cancella", role: .destructive) { service.cancelAll() }
                } message: {
                    Text("Se la sveglia di stanotte è già impostata, non suonerà.")
                }
        }
    }
}

private extension View {
    func card() -> some View {
        padding().background(Color.veil, in: .rect(cornerRadius: 20))
    }
}
