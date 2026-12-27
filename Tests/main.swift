import Foundation
let now = Calendar.current.startOfDay(for: Date())
for (seconds, expected) in [(172800,3),(172799,2),(86400,2),(86399,1),(0,0),(-1,0)] {
    let r = Record(name:"Test", start:now.addingTimeInterval(-500000),end:now.addingTimeInterval(Double(seconds)))
    precondition(r.level(now) == expected)
}
var a = Record(name:"Demo",start:now.addingTimeInterval(-540000),end:now.addingTimeInterval(64800))
precondition(Int((100*a.fraction(now)).rounded()) == 11)
a.renew(now)
precondition(a.fraction(now) == 1 && a.counted(on:now.addingTimeInterval(-86400)))
a.removed = now
precondition(!a.counted(on:now))
let decoded = try JSONDecoder().decode(Record.self,from:JSONEncoder().encode(a))
precondition(decoded == a)
print("SideRain tests passed")
