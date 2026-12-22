import * as ble from '@zos/ble'

const service = '9c42cc01-b581-4f19-aba7-61c44b5d7fab'
const sync = '9c42cc02-b581-4f19-aba7-61c44b5d7fab'

// Keep only one ATT operation in flight. Old callbacks must never acknowledge a new session.
export function phoneLink(journal, changed) {
  let sending, epoch = 0, connection, profile, code, pending, deadline, nextRead, retryAt = 0, retryDelay = 5000, automatic = false, trusted = journal.pairing()
  let forgetUntil = 0
  let state = 'idle', message = '手机端先开启同步'
  const normalize = s => String(s).toLowerCase().replace(/-/g, '')
  function stop(reason = '同步已停止') {
    epoch++
    const old = state
    state = 'idle'
    retryAt = Date.now() + retryDelay
    retryDelay = Math.min(retryDelay * 2, 120000)
    message = reason
    if (old !== 'idle') {
      try { if (old === 'scan') ble.mstStopScan() } catch (_) {}
      try { ble.mstOffAllCb() } catch (_) {}
      try { if (profile != null) ble.mstDestroyProfileInstance(profile) } catch (_) {}
      try { if (connection != null) ble.mstDisconnect(connection) } catch (_) {}
    }
    pending = profile = connection = code = undefined
    changed()
  }
  function guard(callback) {
    const token = epoch
    return (...args) => {
      if (token !== epoch) return
      try { callback(...args) } catch (_) { stop('同步中断，请重试') }
    }
  }
  function send(packet) {
    pending = packet
    deadline = Date.now()+12000
    ble.mstWriteCharacteristic(profile, sync, new Uint8Array(packet).buffer, packet.length)
  }
  function drain() {
    const packet = journal.first()
    if (packet) {
      state = 'header'
      sending=packet
      send(journal.header(packet))
    } else {
      state = 'read'
      deadline = Date.now()+12000
      ble.mstReadCharacteristic(profile, sync)
    }
  }
  function connect(device) {
    if (state !== 'scan') return
    if (device.service_uuid_array && device.service_uuid_array.length &&
        !device.service_uuid_array.some(id => normalize(id) === normalize(service))) return
    state = 'connect'
    ble.mstStopScan()
    message = '正在连接…'
    deadline = Date.now()+45000
    changed()
    if (!ble.mstConnect(device.dev_addr, guard(result => {
      if (result.connected !== 0) return stop('连接断开，请重试')
      connection = result.connect_id
      const characteristic = {uuid:sync, len:0, list:[]}
      const entry = {uuid:service, len1:1, list:[characteristic]}
      if (!ble.mstBuildProfile({pair:true, id:connection, profile:'CampusCare', dev:device.dev_addr,
        len:1, list:[{len:1, list:[entry]}]})) stop('设备连接失败')
    }))) stop('连接未启动')
  }
  function start(resume = false) {
    automatic = resume
    epoch++
    state = 'scan'
    message = '正在寻找手机…'
    deadline = Date.now()+20000
    changed()
    ble.mstOnPrepare(guard((handle,status) => {
      if (state !== 'connect') return
      if (status !== 0) return stop('配对失败，请重试')
      profile = handle
      code = 100000 + Math.floor(Math.random()*900000)
      state = 'hello'
      message = automatic ? '正在自动重连' : '核对两端数字'
      changed()
      send([automatic ? 8 : 1,code & 255,(code>>>8)&255,code>>>16,0])
    }))
    ble.mstOnCharaWriteComplete(guard((handle,uuid,status) => {
      if (handle !== profile || normalize(uuid) !== normalize(sync) || !pending) return
      if (status !== 0) return stop('手机未接收，请重试')
      if (state === 'hello') {
        pending = undefined
        if (automatic) {
          state = 'identity'
          deadline = Date.now()+12000
          return ble.mstReadCharacteristic(profile, sync)
        }
        state = 'verify'
        message = '手机允许后点确认'
        deadline = Date.now()+60000
        changed()
      } else if (state === 'confirmed') {
        state='policy'
        send(journal.settings())
      } else if (state === 'policy') {
        pending=undefined
        state='settings'
        ble.mstReadCharacteristic(profile,sync)
      } else if (state === 'header' && journal.extra(sending)) {
        state='extra'
        send(journal.extra(sending))
      } else if (state === 'header'||state==='extra') {
        state='write'
        send(sending)
      } else if (state === 'write') {
        state='receipt'
        pending=undefined
        deadline=Date.now()+12000
        ble.mstReadCharacteristic(profile,sync)
      } else if (state === 'clear') {
        pending = undefined
        state = 'read'
        deadline = Date.now()+12000
        ble.mstReadCharacteristic(profile, sync)
      }
    }))
    ble.mstOnCharaValueArrived(guard((handle,uuid,buffer,status) => {
      if (!['read','identity','settings','receipt'].includes(state) || handle !== profile || normalize(uuid) !== normalize(sync)) return
      if (status !== 0) return stop('读取失败，请重试')
      const bytes = new Uint8Array(buffer)
      if(state==='read' && bytes.length===19 && bytes[0]===15){
        if(!journal.revise(bytes))return stop('修订版本不符')
        state='clear'
        send([16,...Array.from(bytes.slice(1))])
        return
      }
      if (state==='settings') {
        if(bytes.length!==11 || bytes[0]!==13) return stop('请更新手机端')
        const v=new DataView(buffer)
        journal.retention(v.getUint16(1,true),v.getUint32(3,true))
        const now=v.getUint32(7,true)*1000
        if(Math.abs(now-Date.now())<120000) journal.cleanup(now,true)
        state='clear'; send([14])
        return
      }
      if (state==='receipt') {
        if (!journal.ack(sending,bytes)) return stop('回执不符，已保留')
        sending=undefined
        if(journal.first()) drain()
        else { state='clear'; send([14]) }
        return
      }
      if (state === 'identity' && bytes.length === 17 && bytes[0] === 7) {
        const identity = Array.from(bytes.slice(1)).join('-')
        if (automatic && trusted !== identity) return stop('手机不匹配')
        if (!automatic) {
          journal.pairing(identity)
          trusted = identity
        }
        state = 'confirmed'
        send([9,code & 255,(code>>>8)&255,code>>>16,0])
        return
      }
      if (state === 'identity' && bytes.length === 1 && bytes[0] === 0 && !automatic) {
        state = 'verify'
        message = '请先在手机上允许'
        deadline = Date.now()+45000
      } else {
        if (state !== 'read' || !journal.accept(bytes, code, new Date())) return stop('校验失败，请检查日期')
        state = 'ready'
        retryDelay = 5000
        nextRead = Date.now()+8000
        message = journal.first() ? '正在同步…' : '自动同步中'
      }
      changed()
    }))
    if (!ble.mstStartScan(guard(connect), {service_uuid:service})) stop('无法搜索手机')
  }
  function tap() {
    try {
      if (trusted) {
        const now = Date.now()
        if (!forgetUntil || now >= forgetUntil) {
          forgetUntil = now + 5000
          changed()
          return
        }
        if (forgetUntil - now > 4200) return
        forgetUntil = 0
        journal.pairing(null)
        trusted = null
        return stop('已取消自动连接')
      }
      if (state === 'idle') return start()
      if (state === 'verify') {
        state = 'identity'
        deadline = Date.now()+12000
        ble.mstReadCharacteristic(profile, sync)
      } else stop()
    } catch (_) { stop('设备暂不支持连接') }
  }
  function tick() {
    const now = Date.now()
    if (forgetUntil && now >= forgetUntil) { forgetUntil = 0; changed() }
    if (state === 'idle') {
      if (trusted && now >= retryAt) {
        try { start(true) } catch (_) { stop('稍后自动重试') }
      }
      return
    }
    if (state !== 'ready' && now >= deadline) return stop('连接超时，请重试')
    if (state === 'ready') {
      try { if (journal.first()) drain(); else if (now>=nextRead) {state='policy';send(journal.settings())} } catch (_) { stop('读取失败，请重试') }
    }
  }
  function info() {
    if (forgetUntil) return {message:'再次点按解除绑定',action:'确认解除'}
    return {message, code:automatic || trusted ? null : code, action:trusted ? '解除绑定' : state === 'verify' ? '确认' : state === 'idle' ? '连接' : '停止'}
  }
  function syncNow() { retryAt=0; nextRead=0; if(!trusted && state==='idle') start(); else tick() }
  return {tap, tick, stop, info,syncNow}
}
