import SwiftUI

/// Sleep timer and wake-up light. Nothing here switches the light unless it was set.
struct TimerCard: View {
    @Environment(Station.self) var station
    @AppStorage("sleepFadeMinutes") var savedFadeOut = 5
    @State var fadeOut: Double = 5
    @State var choosingTime = false

    @State var wakeOn = false
    @State var wakeTime = Date()
    @State var wakeDays = 31
    @State var fadeIn: Double = 30
    @State var editing = false
    @State var sending: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeader(title: "Timer", subtitle: station.timerMissing
                          ? "Your light controller needs the new sketch for this"
                          : "The light only follows what you set here")
            if station.timer != nil {
                sleepPart
                Rectangle().fill(Theme.divider).frame(height: 1)
                wakePart
            }
        }
        .card()
        .task(id: station.link) {
            while !Task.isCancelled {
                await station.pollTimer()
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
        .onChange(of: station.timer) { _, state in
            show(state)
        }
        .onAppear {
            fadeOut = Double(savedFadeOut)
            show(station.timer)
        }
        .sheet(isPresented: $choosingTime) {
            SleepTimeSheet(fadeOut: Int(fadeOut)) { minutes in
                startSleep(minutes)
            }
        }
    }

    // MARK: Sleep timer

    @ViewBuilder
    var sleepPart: some View {
        let isOn = station.light?.on == true
        VStack(alignment: .leading, spacing: 12) {
            if let sleep = station.timer?.sleep, let at = station.timerAt {
                let end = at.addingTimeInterval(Double(sleep.left))
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        (Text("Light goes off at ") + Text(end, style: .time))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        (Text("in ") + Text(end, style: .relative) + Text(" · " + TimerCard.fadeText("fade-out", sleep.fade)))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    Button("Cancel") {
                        Task { await station.setTimer("sleep=0") }
                    }
                    .buttonStyle(SecondaryButtonStyle(tone: .danger))
                    .frame(width: 92)
                }
            } else {
                SliderHeader(title: "Switch off in", value: isOn ? "" : "Light is off")
                HStack(spacing: 8) {
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        Button("\(minutes) min") { startSleep(minutes) }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .disabled(!isOn)
                Button("Own time…") { choosingTime = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(!isOn)
                VStack(alignment: .leading, spacing: 4) {
                    SliderHeader(title: "Fade-out", value: "\(Int(fadeOut)) min")
                    NexoraSlider(value: $fadeOut,
                                 range: 0...60,
                                 step: 1,
                                 accessibilityStep: 5,
                                 label: "Fade-out",
                                 valueText: "\(Int(fadeOut)) minutes",
                                 onCommit: { value in savedFadeOut = Int(value) },
                                 onCancel: { fadeOut = Double(savedFadeOut) })
                    SliderFooter(left: "Off at once", right: "60 min")
                }
            }
        }
    }

    func startSleep(_ minutes: Int) {
        Task { await station.setTimer("sleep=\(minutes)&fade=\(min(Int(fadeOut), min(minutes, 60)))") }
    }

    // MARK: Wake-up light

    var wakePart: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(get: { wakeOn }, set: { newValue in
                wakeOn = newValue
                if newValue && wakeDays == 0 {
                    wakeDays = 127
                }
                sendWake(after: 0)
            })) {
                SectionHeader(title: "Wake-up light", subtitle: wakeText)
            }
            .toggleStyle(PillToggleStyle())
            HStack {
                Text("Full brightness at")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                Spacer()
                DatePicker("Full brightness at", selection: Binding(get: { wakeTime }, set: { newValue in
                    wakeTime = newValue
                    sendWake(after: 1)
                }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .tint(Theme.tealText)
            }
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { day in
                    dayButton(day)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                SliderHeader(title: "Fade-in", value: "\(Int(fadeIn)) min")
                NexoraSlider(value: $fadeIn,
                             range: 0...60,
                             step: 1,
                             accessibilityStep: 5,
                             label: "Fade-in",
                             valueText: "\(Int(fadeIn)) minutes",
                             onEditingChanged: { editing = $0 },
                             onCommit: { _ in sendWake(after: 0) },
                             onCancel: { show(station.timer) })
                SliderFooter(left: "On at once", right: "60 min")
            }
        }
    }

    func dayButton(_ day: Int) -> some View {
        let picked = wakeDays & (1 << day) != 0
        return Button {
            wakeDays ^= 1 << day
            if wakeDays == 0 {
                wakeOn = false   // no days left is the same as off
            }
            sendWake(after: 1)
        } label: {
            Text(TimerCard.days[day].prefix(2))
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(picked ? Theme.tealText : Theme.muted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(picked ? Theme.mint : Theme.segment))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(EnabledOpacity())
        .accessibilityLabel(TimerCard.days[day])
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// What will happen, in words.
    var wakeText: String {
        guard wakeOn else { return "Off" }
        guard let state = station.timer, let at = station.timerAt else { return "On" }
        if !state.clock {
            return "Waiting for the time: your light controller had no internet since its last start"
        }
        guard sending == nil, state.wake.on, state.wake.next >= 0 else { return "On" }
        let full = at.addingTimeInterval(Double(state.wake.next))
        let begin = full.addingTimeInterval(Double(-state.wake.fade * 60))
        let day = full.formatted(.dateTime.weekday(.wide))
        let time = begin.formatted(date: .omitted, time: .shortened)
        return state.wake.fade == 0 ? "Next: \(day)" : "Next: \(day), starts to brighten at \(time)"
    }

    /// Several quick changes become one request.
    func sendWake(after seconds: Double) {
        sending?.cancel()
        sending = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            let parts = Calendar.current.dateComponents([.hour, .minute], from: wakeTime)
            let time = String(format: "%02d:%02d", parts.hour ?? 7, parts.minute ?? 0)
            await station.setTimer("wake=\(wakeOn ? 1 : 0)&time=\(time)&days=\(wakeDays)&fade=\(Int(fadeIn))")
            guard !Task.isCancelled else { return }
            sending = nil
            show(station.timer)   // also after an error: back to what the light controller has saved
        }
    }

    func show(_ state: TimerState?) {
        guard let wake = state?.wake, !editing, sending == nil else { return }
        wakeOn = wake.on
        wakeDays = wake.days
        fadeIn = Double(wake.fade)
        let parts = wake.time.split(separator: ":").compactMap { Int($0) }
        if parts.count == 2, let date = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) {
            wakeTime = date
        }
    }

    static let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    static func fadeText(_ name: String, _ minutes: Int) -> String {
        minutes == 0 ? "no \(name)" : "\(name) \(minutes) min"
    }
}

/// Any time for the sleep timer: a number of minutes, or a time on the clock.
struct SleepTimeSheet: View {
    enum Kind: String, Hashable {
        case duration, clock
    }

    let fadeOut: Int
    let start: (Int) -> Void
    @Environment(\.dismiss) var dismiss
    @AppStorage("sleepKind") var kind: Kind = .duration
    @AppStorage("sleepMinutes") var savedMinutes = 90
    @State var hours = 1
    @State var minutes = 30
    @State var clock = Date()
    @State var loaded = false

    static let longest = 720

    /// Minutes from now, or nil if that isn't possible.
    var chosen: Int? {
        let total: Int
        switch kind {
        case .duration:
            total = hours * 60 + minutes
        case .clock:
            total = SleepTimeSheet.minutes(until: clock, from: Date())
        }
        return (1...SleepTimeSheet.longest).contains(total) ? total : nil
    }

    static func minutes(until clock: Date, from now: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: clock)
        guard let next = Calendar.current.nextDate(after: now, matching: parts, matchingPolicy: .nextTime) else { return 0 }
        return max(1, Int((next.timeIntervalSince(now) / 60).rounded()))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                SegmentedPicker(options: [SegmentOption(value: Kind.duration, title: "Off after"),
                                          SegmentOption(value: Kind.clock, title: "Off at")],
                                selection: $kind)
                if kind == .duration {
                    HStack(spacing: 0) {
                        wheel("Hours", $hours, 0...12, "h")
                        wheel("Minutes", $minutes, 0...59, "min")
                    }
                    .frame(height: 180)
                } else {
                    DatePicker("Off at", selection: $clock, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(height: 180)
                }
                Text(summary)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding(18)
            .background(Theme.background)
            .navigationTitle("Sleep timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        guard let chosen else { return }
                        if kind == .duration {
                            savedMinutes = chosen
                        }
                        start(chosen)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(chosen == nil)
                }
            }
        }
        .tint(Theme.tealText)
        .presentationDetents([.medium])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            hours = savedMinutes / 60
            minutes = savedMinutes % 60
            clock = Date().addingTimeInterval(3_600)
        }
    }

    func wheel(_ title: String, _ selection: Binding<Int>, _ range: ClosedRange<Int>, _ unit: String) -> some View {
        Picker(title, selection: selection) {
            ForEach(range, id: \.self) { value in
                Text("\(value) \(unit)").tag(value)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
    }

    var summary: String {
        guard let chosen else { return "Choose 1 minute to 12 hours." }
        let end = Date().addingTimeInterval(Double(chosen * 60)).formatted(date: .omitted, time: .shortened)
        return "The light goes off at \(end), " + TimerCard.fadeText("fade-out", min(fadeOut, chosen)) + "."
    }
}
