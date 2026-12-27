import SwiftUI

struct Panel: View {
    let page: Page
    @ObservedObject var db: Ledger
    @State private var chosen = Set<UUID>()
    @State private var name = ""
    @State private var icon: Data?
    @State private var date = Date()
    @State private var end = Date().addingTimeInterval(604800)
    @State private var custom = false
    @State private var warning = ""
    @State private var days = 30
    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .history:
                    List {
                        ForEach(0..<days,id:\.self) { offset in
                            let day = Calendar.current.date(byAdding:.day,value: -offset,to:Date())!
                            LabeledContent(day.formatted(date:.abbreviated,time:.omitted),
                                           value:"\(db.items.filter { $0.counted(on:day) }.count) 个应用")
                        }
                        Button("更早的记录") { days += 30 }
                    }.navigationTitle("每日记录")
                case .detail(let item):
                    TimelineView(.periodic(from:.now,by:30)) { tick in
                        ScrollView {
                            VStack(alignment:.leading,spacing:18) {
                                HStack { Badge(record:item); Text(item.left(tick.date)).font(.title.bold()) }
                                item.bar(tick.date,height:9)
                                LabeledContent("预计到期",value:item.end.formatted())
                                LabeledContent("上次签名",value:item.start.formatted())
                                LabeledContent("有效期",value:"\(Int(item.end.timeIntervalSince(item.start)/60)/60) 小时")
                                Button("记录续签") { db.page = .renew([item.id]) }
                                    .buttonStyle(.bordered).frame(maxWidth:.infinity)
                            }.padding(24)
                        }
                    }.navigationTitle(item.name)
                    .toolbar { ToolbarItem(placement:.confirmationAction) {
                        Button("编辑") { db.page = .edit(item) }
                    }}
                case .edit(let original):
                    Form {
                        TextField("应用名称",text:$name)
                        IconPicker(icon:$icon,warning:$warning)
                        if original == nil { Button("填入 SideRain") { name = "SideRain" } }
                        DatePicker("上次签名",selection:$date,in: ...Date())
                        Toggle("指定到期时间",isOn:$custom)
                        if custom { DatePicker("到期时间",selection:$end) }
                        else { Text("从签名时间起按 7 天估算").foregroundStyle(.secondary) }
                    }.navigationTitle(original == nil ? "添加应用" : "编辑应用")
                    .onAppear {
                        if let r = original {
                            name = r.name; date = r.start; end = r.end
                            icon = r.icon
                            custom = r.end.timeIntervalSince(r.start) != 604800
                        }
                    }.toolbar { ToolbarItem(placement:.confirmationAction) {
                        Button("保存") {
                            let text = name.trimmingCharacters(in:.whitespacesAndNewlines)
                            let expiry = custom ? end : date.addingTimeInterval(604800)
                            guard !text.isEmpty, expiry > date, date >= (original?.previous.last ?? .distantPast) else {
                                warning = "请填写应用名，并检查签名和到期时间。"; return
                            }
                            var all = db.items
                            if let r = original, let i = all.firstIndex(where:{$0.id == r.id}) {
                                all[i].name = text; all[i].start = date; all[i].end = expiry
                                all[i].icon = icon
                            } else { all.append(Record(name:text,start:date,end:expiry,icon:icon)) }
                            db.save(all)
                        }
                    }}
                case .renew(let initial):
                    Form {
                        Section("勾选已在电脑上成功续签的应用") {
                            ForEach(db.active) { r in
                                Button {
                                    if !chosen.insert(r.id).inserted { chosen.remove(r.id) }
                                } label: {
                                    HStack {
                                        Badge(record:r)
                                        Text(r.name).foregroundStyle(Color.primary)
                                        Spacer()
                                        Image(systemName:chosen.contains(r.id) ? "checkmark.circle.fill" : "circle")
                                    }
                                }.accessibilityValue(chosen.contains(r.id) ? "已选" : "未选")
                            }
                        }
                        DatePicker("签名时间",selection:$date,in: ...Date())
                        Text("按各应用上一次的有效期重新计算。").font(.footnote)
                    }.navigationTitle("记录续签").onAppear { chosen = initial }
                    .toolbar { ToolbarItem(placement:.confirmationAction) {
                        Button("保存 (\(chosen.count))") {
                            var all = db.items
                            for i in all.indices where chosen.contains(all[i].id) {
                                guard date > all[i].start else { warning = "续签时间须晚于上次签名。"; return }
                                all[i].renew(date)
                            }
                            db.save(all)
                        }.disabled(chosen.isEmpty)
                    }}
                }
            }.navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) {
                Button("关闭",systemImage:"xmark") { db.page = nil }
            }}
        }
        .alert("请检查记录",isPresented:Binding(get:{ !warning.isEmpty || db.error != nil },set:{if !$0 {warning=""; db.error=nil}})) {
            Button("好") { warning = ""; db.error = nil }
        } message: { Text(db.error ?? warning) }
    }
}
