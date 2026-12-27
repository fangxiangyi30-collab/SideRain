import SwiftUI
import UserNotifications
import UIKit
import WidgetKit

@main struct SideRain: App {
    var body: some Scene { WindowGroup { Home() } }
}

extension Record {
    func tint(_ date: Date) -> Color {
        switch level(date) {
        case 3: return .blue
        case 2: return .orange
        default: return .red
        }
    }
    func left(_ date: Date) -> String {
        let m = Int(ceil(remaining(date)/60))
        if m <= 0 { return "已过期" }
        if m < 60 { return "剩余 \(m) 分钟" }
        let minutes = m%60 == 0 ? "" : " \(m%60) 分钟"
        return "剩余 \(m/60) 小时" + minutes
    }
    func bar(_ date: Date, height: CGFloat) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(tint(date)).frame(width: g.size.width * CGFloat(fraction(date)))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

enum Page: Identifiable {
    case edit(Record?), detail(Record), renew(Set<UUID>), history
    var id: String {
        switch self {
        case .edit: return "edit"
        case .detail: return "detail"
        case .renew: return "renew"
        case .history: return "history"
        }
    }
}

@MainActor final class Ledger: ObservableObject {
    @Published var items: [Record] = []
    @Published var error: String?
    @Published var notice = ""
    @Published var widgetOK = false
    @Published var pin = UserDefaults.standard.string(forKey:"widgetPin") ?? ""
    func syncWidget() {
        let state = Shared(items, preference:pin)
        if !state.pinned { pin = "" }
        UserDefaults.standard.set(pin,forKey:"widgetPin")
        guard let url = Shared.location else { widgetOK = false; return }
        do {
            try JSONEncoder().encode(state).write(to:url,options:.atomic)
            widgetOK = true
            WidgetCenter.shared.reloadTimelines(ofKind:"RainDue")
        } catch { widgetOK = false }
    }
    @Published var page: Page?
    let file = URL.documentsDirectory.appendingPathComponent("records.json")
    var locked = false
    var task: Task<Void,Never>?
    var active: [Record] { items.filter { $0.removed == nil }.sorted { $0.end < $1.end } }
    init() {
        if FileManager.default.fileExists(atPath: file.path) {
            do { items = try JSONDecoder().decode([Record].self, from: Data(contentsOf: file)) }
            catch { locked = true; self.error = "读取失败，已暂停写入以保护原记录。" }
        }
    }
    func save(_ values: [Record]) {
        guard !locked else { error = "原记录不可读"; return }
        do {
            try JSONEncoder().encode(values).write(to: file, options: .atomic)
            items = values
            syncWidget()
            page = nil
            schedule(request: true)
        } catch { self.error = "保存失败，请检查可用空间后重试。" }
    }
    func schedule(request: Bool = false) {
        guard !locked else { return }
        task?.cancel()
        task = Task {
            let center = UNUserNotificationCenter.current()
            do {
                var status = await center.notificationSettings().authorizationStatus
                if request && status == .notDetermined {
                    _ = try await center.requestAuthorization(options: [.alert,.sound])
                    status = await center.notificationSettings().authorizationStatus
                }
                try Task.checkCancellation()
                notice = status == .denied ? "通知未开启，前往设置" : ""
                guard status == .authorized || status == .provisional else { return }
                let now = Date()
                let groups = Dictionary(grouping: active.filter { $0.end > now }) {
                    Int($0.end.timeIntervalSince1970 / 60)
                }
                let pending = await center.pendingNotificationRequests()
                try Task.checkCancellation()
                let wanted = Set(groups.keys.map { "due-\($0)" })
                center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !wanted.contains($0) })
                for key in groups.keys.sorted() {
                    let records = groups[key]!
                    let name = records.map(\.name).joined(separator: "、")
                    let due = records[0].end
                    let token = "due-\(key)"
                    let stamp = name + ":" + String(key)
                    let content = UNMutableNotificationContent()
                    content.title = "记得连接电脑续签"
                    content.body = name + " 预计于 " + due.formatted(date: .abbreviated,time: .shortened) + " 到期。"
                    content.sound = .default
                    let delay = max(1,due.timeIntervalSinceNow - 86400)
                    guard due.timeIntervalSinceNow > delay else { continue }
                    if delay <= 1 && UserDefaults.standard.bool(forKey: stamp) &&
                        !pending.contains(where: { $0.identifier == token }) { continue }
                    try Task.checkCancellation()
                    try await center.add(UNNotificationRequest(identifier: token, content: content,
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
                    UserDefaults.standard.set(true, forKey: stamp)
                }
            } catch { if !Task.isCancelled { notice = "提醒设置失败，请检查通知权限" } }
        }
    }
}

struct Home: View {
    @StateObject private var db = Ledger()
    @Environment(\.scenePhase) var phase
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var stopping: Record?
    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                let now = tick.date
                List {
                    if !db.notice.isEmpty {
                        Button(db.notice) { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    }
                    if let first = db.active.first {
                        summary(first, now).listRowSeparator(.hidden)
                        Text("应用  \(db.active.count)").font(.title2.bold()).listRowSeparator(.hidden)
                        ForEach(db.active) { item in
                            Button { db.page = .detail(item) } label: {
                                HStack(spacing: 16) {
                                    Badge(record:item)
                                    if item.level(now) == 0 { Image(systemName:"exclamationmark.circle").foregroundStyle(.red) }
                                    VStack(alignment: .leading, spacing: 9) {
                                        Text(item.name).font(.body.weight(.medium))
                                        item.bar(now,height: 5)
                                    }
                                    Image(systemName:"chevron.right").foregroundStyle(.secondary).font(.footnote)
                                }.frame(minHeight: 48).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(item.name + "，" + item.left(now))
                            .swipeActions {
                                Button("不再跟踪",role: .destructive) { stopping = item }
                                Button("编辑") { db.page = .edit(item) }
                            }
                        }
                    } else {
                        ContentUnavailableView {
                            Label("还没有应用",systemImage:"drop")
                        } actions: { Button("添加第一个应用") { db.page = .edit(nil) } }
                    }
                }.listStyle(.plain).animation(reduced ? nil : .easeInOut(duration: 0.3),value: db.items)
            }
            .navigationTitle("SideRain").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Menu {
                        Picker("桌面小组件",selection:Binding(get:{db.pin},set:{ db.pin = $0; db.syncWidget() })) {
                            Text("最早到期").tag("")
                            ForEach(db.active) { r in Text(r.name).tag(r.id.uuidString) }
                        }.pickerStyle(.inline)
                        if !db.widgetOK { Text("当前签名未启用小组件共享，请检查 App Groups。") }
                    } label: { Label("桌面小组件",systemImage:"square.grid.2x2") }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button("添加",systemImage:"plus") { db.page = .edit(nil) }
                }
                ToolbarItem(placement:.bottomBar) {
                    Button("每日记录",systemImage:"clock.arrow.circlepath") { db.page = .history }
                }
                ToolbarItem(placement:.bottomBar) { Spacer() }
                if !db.active.isEmpty {
                    ToolbarItem(placement:.bottomBar) {
                        Button { db.page = .renew([]) } label: {
                            Label("记录续签",systemImage:"checkmark.circle").labelStyle(.titleAndIcon)
                        }
                    }
                }
            }
        }
        .onAppear { db.schedule(); if !db.locked { db.syncWidget() } }
        .onChange(of: phase) { _, p in if p == .active { db.schedule() } }
        .sheet(item:$db.page) { page in
            Panel(page:page, db:db).id(page.id)
                .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
        }
        .alert("停止跟踪？",isPresented: Binding(get:{stopping != nil},set:{if !$0 { stopping = nil }})) {
            Button("取消",role:.cancel) {}
            Button("保留历史并停止",role:.destructive) {
                var all = db.items
                if let i = all.firstIndex(where:{$0.id == stopping?.id}) {
                    all[i].removed = Date()
                    db.save(all)
                }
            }
        }
        .alert("记录错误",isPresented:Binding(get:{ db.error != nil && db.page == nil },set:{if !$0 {db.error=nil}})) {
            Button("好") { db.error = nil }
        } message: { Text(db.error ?? "") }
    }
    func summary(_ item: Record, _ now: Date) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text("预计到期").foregroundStyle(.secondary)
            Text(item.end.formatted(.dateTime.month().day().hour().minute())).font(.largeTitle.bold())
            Label(item.name + " · " + item.left(now), systemImage:"circle.fill")
                .foregroundStyle(.secondary).font(.subheadline)
            item.bar(now,height:10).padding(.top,12)
            HStack {
                Text(item.fraction(now).formatted(.percent.precision(.fractionLength(0))) + " 剩余")
                Spacer()
                Text("共 " + item.end.timeIntervalSince(item.start).formatted(.number.scale(1/86400.0).precision(.fractionLength(0...2))) + " 天")
            }.font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical,24)
    }
}
