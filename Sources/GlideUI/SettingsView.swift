import AppKit
import GlideKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, voice, knowledge, day, apps, privacy, routines
    var id: String { rawValue }
    func title(_ l: Language) -> String { switch self { case .general: Copy.general(l); case .voice: Copy.voice(l); case .knowledge: KnowledgeCopy.title(l); case .day: Copy.day(l); case .apps: Copy.apps(l); case .privacy: Copy.privacy(l); case .routines: Copy.routines(l) } }
}

struct SettingsView: View {
    @Bindable var settings: GlideSettings
    @State var tab = SettingsTab.general
    @State var editing: Routine?
    private var l: Language { settings.values.language }

    var body: some View {
        Page(settings: settings) {
            HStack(spacing: 0) {
                Sidebar(tab: $tab, l: l)
                VStack(alignment: .leading, spacing: 0) {
                    Text(tab.title(l)).font(.title).accessibilityAddTraits(.isHeader).padding(.bottom, Space.two)
                    switch tab {
                    case .general: GeneralPage(s: settings)
                    case .voice: VoicePage(s: settings)
                    case .knowledge: KnowledgePage(s: settings)
                    case .day: DayPage(s: settings)
                    case .apps: AppsPage(s: settings)
                    case .privacy: PrivacyPage(s: settings)
                    case .routines: RoutinesPage(s: settings, editing: $editing)
                    }
                }
                .padding(.horizontal, Space.four).padding(.top, 28).padding(.bottom, Space.three)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: 720, height: 512)
        .onChange(of: settings.asksForKnowledge, initial: true) { if settings.asksForKnowledge { tab = .knowledge; settings.asksForKnowledge = false } }
    }
}

private struct Sidebar: View {
    @Binding var tab: SettingsTab
    let l: Language
    @Environment(\.ink) private var ink
    var body: some View {
        VStack(alignment: .leading, spacing: Space.half) {
            ForEach(SettingsTab.allCases.filter { $0 != .day || GlideSettings.dayReady }) { t in
                Button { tab = t } label: {
                    Text(t.title(l)).font(t == tab ? .strong13 : .body13).foregroundStyle(t == tab ? ink.text : ink.muted)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(t == tab ? ink.line.opacity(0.7) : .clear))
                        .contentShape(Rectangle())
                }.buttonStyle(Bare()).accessibilityAddTraits(t == tab ? .isSelected : [])
            }
            Spacer()
            VersionLine(edition: .current)
        }
        .padding(.horizontal, 12).padding(.top, 28).frame(width: 168)
        .overlay(alignment: .trailing) { Rectangle().fill(ink.line).frame(width: 1).ignoresSafeArea() }
        .accessibilityElement(children: .contain)
    }
}

/// Title, one sentence, one control. Rows are divided by a line, never boxed.
struct SettingRow<C: View>: View {
    let title: String, why: String?
    @ViewBuilder var control: () -> C
    @Environment(\.ink) private var ink
    init(_ t: String, _ w: String? = nil, @ViewBuilder control: @escaping () -> C) { title = t; why = w; self.control = control }
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: Space.three) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.strong13)
                    if let why { Text(why).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                control()
            }.padding(.vertical, 12)
            Rule()
        }
    }
}

private struct GeneralPage: View {
    @Bindable var s: GlideSettings
    var body: some View {
        let l = s.values.language
        VStack(spacing: 0) {
            SettingRow(Copy.language(l), Copy.languageWhy(l)) { Choice(name: Copy.language(l), options: [(.en, "English"), (.fr, "Français")], value: $s.values.language) }
            SettingRow(Copy.brain(l), Copy.brainWhy(l)) { BrainPicker(s: s) }
            SettingRow(Copy.look(l)) { Choice(name: Copy.look(l), options: [(.system, Copy.lookSystem(l)), (.light, Copy.lookLight(l)), (.dark, Copy.lookDark(l))], value: $s.values.appearance) }
            SettingRow(Copy.openAtLogin(l), Copy.openAtLoginWhy(l)) { Toggle(Copy.openAtLogin(l), isOn: $s.values.openAtLogin).toggleStyle(QuietToggle()) }
            SettingRow(Copy.pointer(l), Copy.pointerWhy(l)) { Toggle(Copy.pointer(l), isOn: $s.values.showPointer).toggleStyle(QuietToggle()) }
            SettingRow(Copy.permissions(l), Copy.permissionsWhy(l)) { Button(Copy.check(l)) { s.onCheckPermissions?() }.buttonStyle(QuietButton()) }
        }
    }
}

/// Claude, or one of the open models on this Mac.
private struct BrainPicker: View {
    @Bindable var s: GlideSettings
    @State private var found: [String]?
    var body: some View {
        let l = s.values.language, mine = s.values.openModel, all = (found ?? []) + (mine.isEmpty || (found ?? []).contains(mine) ? [] : [mine])
        Picker(Copy.brain(l), selection: $s.values.openModel) {
            Text(Copy.brainClaude(l)).tag("")
            if !all.isEmpty { Divider() }
            ForEach(all, id: \.self) { Text($0).tag($0) }
            if found == nil { Divider(); Text(Copy.brainNone(l)).tag("\u{1}").disabled(true) }
        }
        .labelsHidden().pickerStyle(.menu).frame(width: 200).accessibilityLabel(Copy.brain(l))
        .task { found = await s.openModels?() }
    }
}

/// The name, kept once the user has finished writing it.
struct NameField: View {
    let s: GlideSettings
    @State private var text = ""
    @FocusState private var writing: Bool
    @Environment(\.ink) private var ink
    var body: some View {
        TextField(Copy.callName(s.values.language), text: $text).textFieldStyle(.plain).font(.body13).focused($writing)
            .padding(.horizontal, 12).frame(width: 160, height: 32)
            .background(RoundedRectangle(cornerRadius: 8).stroke(writing ? ink.text : ink.edge, lineWidth: 1))
            .accessibilityLabel(Copy.callName(s.values.language))
            .onAppear { text = s.values.callName }.onSubmit(keep).onChange(of: writing) { if !writing { keep() } }.onDisappear(perform: keep)
    }
    private func keep() { guard !text.isEmpty else { return }; let n = GlideSettings.name(text); text = n; if s.values.callName != n { s.values.callName = n } }
}

private struct VoicePage: View {
    @Bindable var s: GlideSettings
    var body: some View {
        let l = s.values.language
        VStack(spacing: 0) {
            SettingRow(Copy.spoken(l), Copy.spokenWhy(l)) { Choice(name: Copy.spoken(l), options: [(.en, "English"), (.fr, "Français")], value: $s.values.spokenLanguage) }
            SettingRow(Copy.talkKey(l), Copy.talkKeyWhy(l)) { Choice(name: Copy.talkKey(l), options: TalkKey.allCases.map { ($0, $0.copy(l)) }, value: $s.values.talkKey) }
            SettingRow(Copy.callName(l), Copy.callNameWhy(l)) { NameField(s: s) }
            SettingRow(String(format: Copy.wake(l), s.values.callName), Copy.wakeWhy(l)) { Toggle(String(format: Copy.wake(l), s.values.callName), isOn: $s.values.listensForName).toggleStyle(QuietToggle()) }
            if GlideSettings.dayReady {
            SettingRow(Copy.myVoice(l), Copy.myVoiceWhy(l)) {
                HStack(spacing: Space.one) {
                    if s.values.onlyMyVoice { Button(s.knowsMyVoice ? Copy.learnAgain(l) : Copy.learn(l)) { s.onLearnVoice?() }.buttonStyle(QuietButton()) }
                    Toggle(Copy.myVoice(l), isOn: $s.values.onlyMyVoice).toggleStyle(QuietToggle())
                }
            }
            if GlideSettings.speaks { SettingRow(Copy.speak(l), Copy.speakWhy(l)) { Toggle(Copy.speak(l), isOn: $s.values.speaksAnswers).toggleStyle(QuietToggle()) } }
            }
        }
    }
}

/// The morning brief, the calendar and the mail. The last two are read only after they are switched on here or asked for.
private struct DayPage: View {
    @Bindable var s: GlideSettings
    @Environment(\.ink) private var ink
    private var time: Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(s.values.briefAt) * 60) }, set: { s.values.briefAt = min(minutes($0), 719) })      // after noon it is no morning brief
    }
    var body: some View {
        let l = s.values.language
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(Copy.brief(l), Copy.briefWhy(l)) {
                HStack(spacing: Space.one) {
                    if s.values.briefDaily {
                        DatePicker(Copy.brief(l), selection: time, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field).padding(.horizontal, 2)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(ink.edge, lineWidth: 1))
                    }
                    Toggle(Copy.brief(l), isOn: $s.values.briefDaily).toggleStyle(QuietToggle())
                }
            }
            SettingRow(Copy.calendar(l), Copy.calendarWhy(l)) { Toggle(Copy.calendar(l), isOn: $s.values.usesCalendar).toggleStyle(QuietToggle()) }
            SettingRow(Copy.mail(l), Copy.mailWhy(l)) { Toggle(Copy.mail(l), isOn: $s.values.countsMail).toggleStyle(QuietToggle()) }
            Button(Copy.briefNow(l)) { s.onBrief?() }.buttonStyle(QuietButton()).padding(.top, Space.two)
        }
    }
}

private struct AppsPage: View {
    @Bindable var s: GlideSettings
    @Environment(\.ink) private var ink
    private func rules(_ l: Language) -> [(AppRule, String)] { [(.allow, Copy.ruleAllow(l)), (.ask, Copy.ruleAsk(l)), (.block, Copy.ruleBlock(l))] }
    var body: some View {
        let l = s.values.language
        VStack(alignment: .leading, spacing: 0) {
            Text(Copy.askNote(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.bottom, Space.one)
            Capped(height: 308) { ScrollView {
                VStack(spacing: 0) {
                    SettingRow(Copy.otherApps(l)) { Choice(name: Copy.otherApps(l), options: rules(l), value: $s.values.otherApps).padding(.trailing, 36) }
                    ForEach($s.values.apps) { $a in
                        SettingRow(a.name) {
                            HStack(spacing: Space.half + 4) {
                                Choice(name: a.name, options: rules(l), value: $a.rule)
                                let id = a.bundleID, name = a.name
                                Button { s.values.apps.removeAll { $0.bundleID == id } } label: { Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(ink.muted).frame(width: 28, height: 28).contentShape(Rectangle()) }
                                    .buttonStyle(Bare()).accessibilityLabel("\(Copy.remove(l)) \(name)").help(Copy.remove(l))
                            }
                        }
                    }
                    ForEach(s.alwaysBlocked, id: \.self) { n in
                        SettingRow(n) { Text(Copy.alwaysBlocked(l)).font(.body13).foregroundStyle(ink.muted).frame(height: 24).padding(.trailing, 46) }
                    }
                }
            }.scrollBounceBehavior(.basedOnSize) }
            Button(Copy.addApp(l)) { pick(l) }.buttonStyle(QuietButton()).padding(.top, Space.two)
        }
    }
    private func pick(_ l: Language) {
        let p = NSOpenPanel(); p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.application]; p.prompt = Copy.addApp(l)
        guard p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier, !s.values.apps.contains(where: { $0.bundleID == id }) else { return }
        s.values.apps.append(AppSetting(bundleID: id, name: FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: ""), rule: .ask))
    }
}

private func minutes(_ d: Date) -> Int { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return (c.hour ?? 0) * 60 + (c.minute ?? 0) }

struct PrivacyPage: View {
    @Bindable var s: GlideSettings
    @State var showsTasks = false
    @Environment(\.ink) private var ink
    var body: some View {
        let l = s.values.language
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(Copy.privateMode(l), Copy.privateWhy(l)) { Toggle(Copy.privateMode(l), isOn: $s.values.privateMode).toggleStyle(QuietToggle()) }
            if let open = s.onSecrets { SensitiveRow(l, open: open) }
            SettingRow(Copy.cost(l), s.ownKey ? WelcomeCopy.spentWhy(l) : Copy.costWhy(l)) { Text(Say.cost(s.costTodayEUR, l, own: s.ownKey)).font(.strong13).monospacedDigit() }
            if s.ownKey { SettingRow(WelcomeCopy.account(l), WelcomeCopy.accountWhy(l)) { Button(WelcomeCopy.change(l)) { s.onAccount?() }.buttonStyle(QuietButton()).accessibilityLabel("\(WelcomeCopy.change(l)), \(WelcomeCopy.account(l))") } }
            SettingRow(Copy.tasks(l), s.tasks.isEmpty ? Copy.tasksNone(l) : Copy.tasksWhy(l)) {
                if !s.tasks.isEmpty { HStack(spacing: Space.half) {
                    Button(showsTasks ? Copy.tasksHide(l) : Copy.tasksShow(l)) { showsTasks.toggle() }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(showsTasks ? Copy.tasksHide(l) : Copy.tasksShow(l)), \(Copy.tasks(l))")
                    Button(Copy.forget(l)) { s.onForgetTasks?(); s.tasks = []; showsTasks = false }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(Copy.forget(l)), \(Copy.tasks(l))")
                } }
            }
            if showsTasks, !s.tasks.isEmpty { lines(s.tasks, l) } else { log(l) }
        }
    }
    @ViewBuilder private func log(_ l: Language) -> some View {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) { Text(Copy.log(l)).font(.strong13); Text(Copy.logWhy(l)).font(.body13).foregroundStyle(ink.muted) }.accessibilityElement(children: .combine)
                Spacer()
                if let show = s.onShowLogFile { Button(Copy.logFile(l), action: show).buttonStyle(QuietButton()) }
            }.padding(.vertical, 12)
            if s.log.isEmpty { Text(Copy.logEmpty(l)).font(.body13).foregroundStyle(ink.muted) } else { lines(s.log.reversed(), l) }
    }
    private func lines(_ all: [GlideSettings.LogLine], _ l: Language) -> some View {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(all) { e in
                            HStack(alignment: .firstTextBaseline, spacing: Space.two) {
                                Text(Say.time(minutes(e.at), l)).foregroundStyle(ink.muted).monospacedDigit().frame(width: 64, alignment: .leading)
                                Text(verbatim: e.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }.font(.body13).accessibilityElement(children: .combine)
                        }
                    }
                }.padding(.top, Space.half)
    }
}

private struct RoutinesPage: View {
    @Bindable var s: GlideSettings
    @Binding var editing: Routine?
    @Environment(\.ink) private var ink
    var body: some View {
        let l = s.values.language
        if let r = editing { RoutineEditor(draft: r, isNew: !s.values.routines.contains { $0.id == r.id }, l: l, save: save, delete: delete) { editing = nil } } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(Copy.routinesWhy(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true).padding(.bottom, Space.one)
                if s.values.routines.isEmpty { Text(Copy.routineEmpty(l)).font(.body13).padding(.top, Space.three) } else {
                    Capped(height: 264) { ScrollView {
                        VStack(spacing: 0) {
                            ForEach($s.values.routines) { $r in
                                SettingRow(r.name, r.dailyAt.map { "\(Copy.everyDay(l)) \(Copy.at(l)) \(Say.time($0, l))" } ?? Copy.onRequest(l)) {
                                    HStack(spacing: Space.half) {
                                        let copy = r
                                        Button(Copy.runNow(l)) { s.onRunRoutine?(copy) }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(Copy.runNow(l)), \(copy.name)")
                                        Button(Copy.edit(l)) { editing = copy }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(Copy.edit(l)) \(copy.name)")
                                        Toggle("\(copy.name), \(Copy.on(l))", isOn: $r.isOn).toggleStyle(QuietToggle()).padding(.leading, Space.one)
                                    }
                                }
                            }
                        }
                    }.scrollBounceBehavior(.basedOnSize) }
                }
                Button(Copy.routineAdd(l)) { editing = Routine(name: "", request: "") }.buttonStyle(QuietButton()).padding(.top, Space.two)
            }
        }
    }
    private func save(_ r: Routine) {
        if let i = s.values.routines.firstIndex(where: { $0.id == r.id }) { s.values.routines[i] = r } else { s.values.routines.append(r) }
        editing = nil
    }
    private func delete(_ r: Routine) { s.values.routines.removeAll { $0.id == r.id }; editing = nil }
}

private struct RoutineEditor: View {
    @State var draft: Routine
    @State private var sure = false
    let isNew: Bool, l: Language, save: (Routine) -> Void, delete: (Routine) -> Void, cancel: () -> Void
    @Environment(\.ink) private var ink
    private var ready: Bool { ![draft.name, draft.request].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
    private var daily: Binding<Bool> { Binding(get: { draft.dailyAt != nil }, set: { draft.dailyAt = $0 ? draft.dailyAt ?? 480 : nil }) }
    private var time: Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(draft.dailyAt ?? 480) * 60) },
                set: { draft.dailyAt = minutes($0) })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.two) {
            field(Copy.routineName(l), $draft.name, Copy.routineNamePlaceholder(l))
            field(Copy.routineText(l), $draft.request, Copy.routineTextPlaceholder(l))
            VStack(alignment: .leading, spacing: 6) {
                Text(Copy.routineWhen(l)).font(.strong13)
                HStack(spacing: Space.one) {
                    Choice(name: Copy.routineWhen(l), options: [(false, Copy.onRequest(l)), (true, Copy.everyDay(l))], value: daily)
                    if draft.dailyAt != nil {
                        Text(Copy.at(l)).font(.body13).foregroundStyle(ink.muted)
                        DatePicker(Copy.routineWhen(l), selection: time, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field).padding(.horizontal, 2).overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(ink.edge, lineWidth: 1)).environment(\.locale, Locale(identifier: l == .en ? "en_US" : "fr_FR"))
                    }
                }.frame(height: 28)
            }
            if draft.steps > 0 { Text(Copy.routineStepsWhy(l)).font(.body13).foregroundStyle(ink.muted).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: Space.one) {
                Button(Copy.save(l)) { save(draft) }.buttonStyle(QuietButton(main: true)).disabled(!ready).keyboardShortcut(.defaultAction)
                Button(Copy.cancel(l), action: cancel).buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Spacer()
                if sure {
                    Text(Copy.routineSure(l)).font(.body13).foregroundStyle(ink.muted)
                    Button(Copy.keepIt(l)) { sure = false }.buttonStyle(QuietButton(small: true))
                    Button(Copy.delete(l)) { delete(draft) }.buttonStyle(QuietButton(small: true)).accessibilityLabel("\(Copy.delete(l)) \(draft.name)")
                } else if !isNew { Button { sure = true } label: { Text(Copy.delete(l)).underline(color: ink.muted) }.buttonStyle(QuietButton(small: true)) }
            }.padding(.top, Space.one)
        }
    }
    private func field(_ t: String, _ b: Binding<String>, _ p: String) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(t).font(.strong13).accessibilityHidden(true); QuietField(label: t, text: b, placeholder: p) }
    }
}
