import Foundation

extension ZeppPacket {
    static func little(_ value: Int, _ count: Int) -> [UInt8] {
        (0..<count).map { UInt8(truncatingIfNeeded:value >> ($0*8)) }
    }
    @MainActor static func persist(header h: [UInt8], payload b: [UInt8], extras: [UInt8]? = nil, device: UUID, model: HealthDataModel) throws -> Data {
        guard h.count == 20, h[0] == 10, b.count == 20, [3,4,5].contains(b[0]), h[19] == b[0],
              let zone = TimeZone(secondsFromGMT:(number(h,11,2)-1440)*60) else { throw ArchiveError.invalid }
        let time = Date(timeIntervalSince1970:Double(number(b,1,4)))
        let day = WatchEntry.dayKey(time,zone:zone)
        let id: UUID
        var values = [String:Double]()
        var delta: Int?
        if b[0] == 5 {
            if let x = extras {
                guard x.count == 17, x[0] == 17 else { throw ArchiveError.invalid }
                for (name,i,n,limit) in [("exercise",1,2,1440),("standHours",3,1,24),("deep",4,2,1440),
                    ("surface",6,2,6000),("pai",8,2,65534),("sleepQuality",10,1,100),("burning",11,2,1440),
                    ("vo2",13,2,254),("trainingLoad",15,2,65534)] {
                    let value = number(x,i,n)
                    if value <= limit { values[name] = Double(value)/(name == "surface" ? 100:1) }
                }
            }
            id = UUID(uuid:(0x5a,h[1],h[2],h[3],h[4],h[5],h[6],h[7],h[8],b[1],b[2],b[3],b[4],0,0,5))
            for (name,i,n,range) in [("steps",5,4,0...500000),("pulse",9,1,1...254),("oxygen",10,1,1...100),
                ("sleep",11,2,0...1440),("stress",13,1,0...100),("energy",14,2,0...65534),("distanceM",16,4,0...1000000)] {
                let value = number(b,i,n)
                if range.contains(value) { values[name] = Double(value) }
            }
        } else {
            id = UUID(uuid:(0x5a,b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15],b[16],b[17],b[18],b[19]))
            delta = b[0] == 3 ? 1 : -1
            values["cupDelta"] = Double(delta!)
        }
        let item = WatchEntry(id:id,owner:model.archive.owner,device:device.uuidString,source:"zepp",captured:time,
            zone:zone.identifier,day:day,modified:time,version:number(h,9,2),goals:model.goals(on:time),values:values,cupDelta:delta)
        let free = number(h,17,2)
        let first = try model.ingest(item,pending:number(h,13,2),bytes:number(h,15,2)*1024,
                                     free:free == 65535 ? nil : Int64(free)*1048576)
        return Data([11]+Array(h[1...10])+little(Int(first.timeIntervalSince1970),4))
    }
}
