import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let item: Record?
    let message: String
}
struct Source: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date:.now,item:Record(name:"SideRain",start:Date().addingTimeInterval(-540000),end:Date().addingTimeInterval(64800)),message:"最早到期")
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry)->Void) {
        completion(context.isPreview ? placeholder(in:context) : entries()[0])
    }
    func entries() -> [Entry] {
        let now = Date()
        guard let url = Shared.location,
              let data = try? Data(contentsOf:url), let state = try? JSONDecoder().decode(Shared.self,from:data) else {
            return [Entry(date:now,item:nil,message:"请打开 SideRain 检查共享权限")]
        }
        guard let r = state.item else { return [Entry(date:now,item:nil,message:"在 SideRain 添加应用")] }
        let times = [now] + [172799.0,86399,0].map { r.end.addingTimeInterval(-$0) }.filter { $0 > now }
        return times.map { Entry(date:$0,item:r,message:state.pinned ? "指定应用" : "最早到期") }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>)->Void) {
        completion(Timeline(entries:entries(),policy:.after(Date().addingTimeInterval(1800))))
    }
}
struct Card: View {
    let entry: Entry
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            if let r = entry.item {
                HStack {
                    if let data = r.icon, let image = UIImage(data:data) {
                        Image(uiImage:image).resizable().frame(width:26,height:26).clipShape(RoundedRectangle(cornerRadius:6))
                    } else { Image(systemName:"drop.fill") }
                    Text(r.name).font(.headline).lineLimit(1)
                }
                Spacer(minLength:0)
                Text(entry.message).font(.caption).foregroundStyle(.secondary)
                if r.end <= entry.date { Text("已到期").bold().foregroundStyle(.red) }
                else { Text(r.end,style:.relative).font(.title3.bold()).minimumScaleFactor(0.6).lineLimit(1) }
                ProgressView(value:r.fraction(entry.date)).tint(r.level(entry.date)==3 ? Color.blue : r.level(entry.date)==2 ? .orange : .red)
                Text(r.end.formatted(.dateTime.month().day().hour().minute())).font(.caption2)
            } else { Text("SideRain").bold(); Text(entry.message).font(.caption) }
        }.frame(maxWidth:.infinity,alignment:.leading).containerBackground(.background,for:.widget)
    }
}
@main struct RainWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"RainDue",provider:Source()) { Card(entry:$0) }
            .configurationDisplayName("续签提醒").description("在 SideRain 中指定应用或自动显示最早到期项。")
            .supportedFamilies([.systemSmall,.systemMedium])
    }
}
