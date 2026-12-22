import Foundation
import CoreBluetooth
import Combine

// All packets fit the default 20-byte ATT payload. Integers are little endian.
enum ZeppPacket {
    static func number(_ bytes: [UInt8], _ start: Int, _ count: Int) -> Int {
        (0..<count).reduce(0) { $0 | Int(bytes[start + $1]) << (8 * $1) }
    }

    @MainActor static func reply(code: Int, model: HealthDataModel, date: Date) -> Data {
        let goals = model.goals(on: date)
        var result = Data([2])
        func put(_ value: Int, _ size: Int) {
            for i in 0..<size { result.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
        }
        put(code, 4)
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        let packed = ((parts.year! - 2000) << 9) | (parts.month! << 5) | parts.day!
        put(packed, 2)
        put(min(65535, model.cups(on: date) ?? 0), 2)
        put(goals.steps, 2)
        put(goals.cups, 1)
        put(goals.milliliters, 2)
        put(goals.sleepMinutes, 2)
        put(goals.exerciseMinutes / 5, 1)
        let flags = model.plan.primary == nil ? 0 : 0x800000
        put((model.stepCount(on: date) ?? 0x7fffff) | flags, 3)
        return result
    }

    @MainActor static func accept(_ bytes: [UInt8], into model: HealthDataModel) -> Bool {
        guard bytes.count == 20 else { return false }
        let time = Date(timeIntervalSince1970: Double(number(bytes, 1, 4)))
        guard time.timeIntervalSince1970 >= 1577836800, time.timeIntervalSinceNow <= 120 else { return false }
        switch bytes[0] {
        case 3, 4:
            let b = bytes
            let id = UUID(uuid: (0x5a,b[5],b[6],b[7],b[8],b[9],b[10],b[11],
                                 b[12],b[13],b[14],b[15],b[16],b[17],b[18],b[19]))
            return model.receiveCup(id: id, date: time, delta: b[0] == 3 ? 1 : -1)
        case 5:
            func field(_ pos: Int, _ size: Int, _ range: ClosedRange<Int>) -> Int? {
                let value = number(bytes, pos, size)
                return range.contains(value) ? value : nil
            }
            let daily = SensorDay(captured: time, steps: field(5, 4, 0...500000),
                                  pulse: field(9, 1, 1...254), oxygen: field(10, 1, 1...100),
                                  sleep: field(11, 2, 1...1440), stress: field(13, 1, 1...100),
                                  calories: field(14, 2, 0...65534), distance: field(16, 4, 0...1000000))
            return model.recordSensors(daily, fromZepp: true)
        default: return false
        }
    }
}

// Pair interactively once. Resume only with the bonded central and return the saved phone ID for verification.
@MainActor
final class ZeppLink: NSObject, ObservableObject, @preconcurrency CBPeripheralManagerDelegate {
    static let shared = ZeppLink()
    private let defaults = UserDefaults.standard
    private var extras: [UInt8]?
    private var header: [UInt8]?
    private var responseData: Data?
    private var credentialPending = false
    @Published private(set) var automatic = UserDefaults.standard.bool(forKey: "zeppAuto")
    var paired: Bool { defaults.string(forKey: "zeppCentral") != nil }
    func resume() { if automatic && paired && !active { start() } }
    func enable(_ value: Bool) {
        automatic = value
        defaults.set(value, forKey: "zeppAuto")
        if value { resume() } else { stop("自动同步已暂停") }
    }
    func forget() {
        enable(false)
        defaults.removeObject(forKey: "zeppCentral")
        defaults.removeObject(forKey: "zeppPhone")
        HealthDataModel.shared.updatePlan { $0.zeppConnected = false }
        status = "已解除配对"
    }
    private let serviceID = CBUUID(string: "9C42CC01-B581-4F19-ABA7-61C44B5D7FAB")
    private let syncID = CBUUID(string: "9C42CC02-B581-4F19-ABA7-61C44B5D7FAB")
    private var manager: CBPeripheralManager?
    private var peer: UUID?
    @Published private(set) var active = false
    @Published private(set) var code: Int?
    @Published private(set) var approved = false
    @Published private(set) var status = "尚未开启"
    private var timeout: Task<Void, Never>?

    func start() {
        guard !active else { return }
        active = true
        status = "正在启动蓝牙…"
        manager = CBPeripheralManager(delegate: self, queue: .main)
        if paired { return }
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(180)) } catch { return }
            self?.stop("本次同步已结束，可重新开启")
        }
    }

    func confirm() {
        guard active, peer != nil, code != nil else { return }
        approved = true
        timeout?.cancel()
        defaults.set(peer?.uuidString, forKey: "zeppCentral")
        var uuid = UUID().uuid
        defaults.set(withUnsafeBytes(of: &uuid) { Data($0) }, forKey: "zeppPhone")
        enable(true)
        status = "请在手表上确认同步"
    }

    func stop(_ message: String = "已停止") {
        timeout?.cancel()
        if manager?.state == .poweredOn {
            manager?.stopAdvertising()
            manager?.removeAllServices()
        }
        manager?.delegate = nil
        manager = nil
        active = false
        approved = false
        peer = nil
        code = nil
        status = message
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard peripheral === manager else { return }
        switch peripheral.state {
        case .poweredOn:
            let characteristic = CBMutableCharacteristic(type: syncID, properties: [.read, .write], value: nil,
                permissions: [.readEncryptionRequired, .writeEncryptionRequired])
            let service = CBMutableService(type: serviceID, primary: true)
            service.characteristics = [characteristic]
            peripheral.add(service)
        case .unknown: break
        case .poweredOff, .resetting:
            approved = false
            code = nil
            peer = nil
            status = "等待蓝牙恢复"
        case .unauthorized: stop("请在系统设置中允许 CampusCare 使用蓝牙")
        default: stop("蓝牙当前不可用，请使用支持蓝牙的 iPhone 重试")
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard peripheral === manager else { return }
        guard error == nil else { stop("无法启动同步服务"); return }
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceID]])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        guard peripheral === manager else { return }
        guard error == nil else { stop("无法启动蓝牙广播"); return }
        status = "等待手表连接…"
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard peripheral === manager, request.characteristic.uuid == syncID,
              request.central.identifier == peer, let code else {
            peripheral.respond(to: request, withResult: .insufficientAuthorization)
            return
        }
        let response: Data
        if !approved { response = Data([0]) }
        else if credentialPending, let token = defaults.data(forKey: "zeppPhone") {
            response = Data([7]) + token
        } else {
            response = responseData ?? ZeppPacket.reply(code: code, model: .shared, date: Date())
        }
        guard request.offset <= response.count else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = response.subdata(in: request.offset..<response.count)
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let request = requests.first else { return }
        guard peripheral === manager, requests.count == 1, request.offset == 0,
              request.characteristic.uuid == syncID, let data = request.value else {
            peripheral.respond(to: request, withResult: .requestNotSupported)
            return
        }
        let id = request.central.identifier
        let bytes = Array(data)
        if paired && defaults.string(forKey: "zeppCentral") != id.uuidString {
            peripheral.respond(to: request, withResult: .insufficientAuthorization)
            return
        }
        if bytes.count == 5, [1,8].contains(bytes[0]), peer == nil || peer == id {
            if bytes[0] == 8 && (!paired || !automatic) {
                peripheral.respond(to: request, withResult: .insufficientAuthorization)
                return
            }
            let candidate = ZeppPacket.number(bytes, 1, 4)
            guard (100000...999999).contains(candidate) else {
                peripheral.respond(to: request, withResult: .invalidAttributeValueLength)
                return
            }
            header = nil
            responseData = nil
            peer = id
            code = candidate
            credentialPending = true
            approved = bytes[0] == 8
            status = approved ? "正在自动连接" : "核对手表显示的数字"
            peripheral.respond(to: request, withResult: .success)
            return
        }
        guard peer == id, approved else {
            peripheral.respond(to: request, withResult: .insufficientAuthorization)
            return
        }
        if credentialPending {
            guard bytes.count == 5, bytes[0] == 9, ZeppPacket.number(bytes, 1, 4) == code else {
                peripheral.respond(to: request, withResult: .insufficientAuthorization)
                return
            }
            credentialPending = false
            HealthDataModel.shared.updatePlan { $0.zeppConnected = true }
            status = "已连接 · 自动同步中"
            peripheral.respond(to: request, withResult: .success)
            return
        }
        let model = HealthDataModel.shared
        if bytes == [14] || bytes.first == 16 {
            if bytes.first == 16 {
                guard let revision = model.revision(for:"zepp"), bytes == [16] + Array(revision.frame.dropFirst()),
                      model.confirmEdit(revision.token,source:"zepp") else {
                    peripheral.respond(to:request,withResult:.unlikelyError)
                    return
                }
            }
            responseData = model.revision(for:"zepp").map { Data($0.frame) }
            header = nil
            peripheral.respond(to:request,withResult:.success)
            return
        }
        if bytes.count == 7, bytes[0] == 12 {
            let stamp = Date(timeIntervalSince1970:Double(ZeppPacket.number(bytes,3,4)))
            if stamp.timeIntervalSince1970 > 0, stamp > model.archive.policyDate, stamp.timeIntervalSinceNow < 120 {
                guard model.setRetention(ZeppPacket.number(bytes,1,2),at:stamp) else {
                    peripheral.respond(to:request,withResult:.unlikelyError); return
                }
                WaterConnection.shared.publishWater()
            }
            let policy = max(0,Int(model.archive.policyDate.timeIntervalSince1970))
            var result = Data([13])
            result.append(contentsOf:ZeppPacket.little(model.archive.retention,2))
            result.append(contentsOf:ZeppPacket.little(policy,4))
            result.append(contentsOf:ZeppPacket.little(Int(Date().timeIntervalSince1970),4))
            responseData = result
            peripheral.respond(to:request,withResult:.success)
            return
        }
        if bytes.count == 20, bytes[0] == 10 {
            extras = nil
            header = bytes
            responseData = nil
            peripheral.respond(to:request,withResult:.success)
            return
        }
        if bytes.count == 17, bytes[0] == 17, header?.last == 5 {
            extras = bytes
            peripheral.respond(to:request,withResult:.success)
            return
        }
        if let header {
            do {
                responseData = try ZeppPacket.persist(header:header,payload:bytes,extras:extras,device:id,model:model)
                status = "已保存记录 · " + Date().formatted(date:.omitted,time:.standard)
                peripheral.respond(to:request,withResult:.success)
            } catch {
                status = error.localizedDescription
                peripheral.respond(to:request,withResult:.unlikelyError)
            }
            return
        }
        let saved = ZeppPacket.accept(bytes, into: .shared)
        if saved {
            status = "已接收记录 · " + Date().formatted(date: .omitted, time: .standard)
        }
        peripheral.respond(to: request, withResult: saved ? .success : .unlikelyError)
    }
}
