import SwiftUI

struct ContentView: View {
    @Bindable var service: AlarmService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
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
            .background {
                LinearGradient(
                    colors: [Color(red: 0.18, green: 0.15, blue: 0.43), Color(red: 0.05, green: 0.05, blue: 0.16)],
                    startPoint: .top, endPoint: .bottom
                )
                .overlay { stars }
                .ignoresSafeArea()
            }
            .navigationTitle("Sonno Pieno")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                NavigationLink {
                    DetailsView(service: service)
                } label: {
                    Image(systemName: "wrench.and.screwdriver")
                }
                .accessibilityLabel("Dettagli e prove")
            }
        }
        .tint(Color.moon)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { service.refreshAuthorization() }
    }

    // MARK: - Pieces

    @ViewBuilder
    private func hero(now: Date) -> some View {
        if service.enabled && !service.isAuthorized {
            scene(0, "Manca il permesso", "Senza, la sveglia non può suonare.")
        } else if let alarm = service.alarmDate, alarm > now {
            let onset = service.onset ?? alarm.addingTimeInterval(-Double(service.minutes) * 60)
            alarmSet(onset: onset, alarm: alarm, now: now)
        } else if let onset = service.onset, let alarm = service.alarmDate,
                  onset < alarm, isMorning(alarm, now) {
            scene(1, "Buongiorno",
                  "Le tue \(sleepText(minutes: Int((alarm.timeIntervalSince(onset) / 60).rounded()))) sono complete.")
            times(onset: onset, alarm: alarm)
        } else if service.enabled && service.isCancelled(now: now) {
            scene(0, "Sveglia cancellata", "Non suonerà. Per rimetterla,\nspegni e riaccendi Sveglia automatica.")
        } else if service.enabled {
            scene(MoonView.evening, "\(sleepText(minutes: service.minutes)) di sonno",
                  service.warning(now: now) == nil
                      ? "Addormentati quando vuoi,\nla sveglia si regola da sola."
                      : "Leggi l'avviso qui sotto.")
        } else {
            scene(0, "Sveglia spenta", "Stanotte non suonerà.")
        }
    }

    private var stars: some View {
        Canvas { context, size in
            let places: [(x: Double, y: Double, radius: Double)] = [
                (0.12, 0.17, 1.4), (0.24, 0.29, 1), (0.85, 0.16, 1.2),
                (0.90, 0.25, 1.5), (0.09, 0.34, 1.1), (0.76, 0.335, 1),
            ]
            for star in places {
                let dot = CGRect(x: star.x * size.width, y: star.y * size.height,
                                 width: star.radius * 2, height: star.radius * 2)
                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.6)))
            }
        }
        .accessibilityHidden(true)
    }

    /// The time of the alarm comes first: it is what one looks for when half awake.
    private func alarmSet(onset: Date, alarm: Date, now: Date) -> some View {
        VStack(spacing: 8) {
            MoonView(phase: MoonView.phase(onset: onset, alarm: alarm, now: now))
                .frame(width: 150).padding(.bottom, 20)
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
        .padding(.vertical, 24)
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

    private func scene(_ phase: Double, _ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            MoonView(phase: phase).frame(width: 150).padding(.bottom, 20)
            Text(title)
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(text).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func times(onset: Date, alarm: Date) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(time(onset)).font(.system(.title, design: .rounded, weight: .bold))
                Text("inizio sonno").font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            VStack(alignment: .trailing) {
                Text(time(alarm)).font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(Color.moon)
                Text("sveglia").font(.footnote).foregroundStyle(.secondary)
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
            Section("Stato") {
                LabeledContent("Ultimo segnale dal Watch", value: service.lastSync.map {
                    $0.formatted(date: .abbreviated, time: .shortened)
                } ?? "mai")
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
            Section("Registro") {
                Button(copied ? "Copiato" : "Copia tutto") {
                    UIPasteboard.general.string = service.fullReport + heart.report
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                }
                NavigationLink("Watch") { LogView(title: "Watch", lines: service.watchDiary) }
                NavigationLink("iPhone") { LogView(title: "iPhone", lines: service.log) }
                if heart.enabled { NavigationLink("Battito") { HeartView(heart: heart) } }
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
        .navigationTitle("Dettagli e prove")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: heart.enabled) {
            await heart.refresh(onset: service.onset, alarm: service.alarmDate)
        }
    }
}

private extension View {
    func card() -> some View {
        padding().background(.white.opacity(0.08), in: .rect(cornerRadius: 20))
    }
}
