// One storage write commits the displayed total and its corresponding offline event.
export function syncJournal(store,readSpace) {
  const key = 'campus-sync-v1'
  const day = d => d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate()
  function freeSpace(){
    try {
      const n=readSpace()
      if(Number.isFinite(n)&&n>=0)return n
    }catch(_){}
    return null
  }
  const DAY = 86400000
  let cached, generation = 0, size = 0, firstPacket
  const stamp = p => (p[1]+256*p[2]+65536*p[3]+16777216*p[4])*1000
  function checksum(raw) {
    let n = 0
    for (let i=0;i<raw.length;i++) n = ((n<<5)-n+raw.charCodeAt(i))|0
    return n
  }
  function metadata(s,p,date) {
    const tag = p.join()
    if (!s.meta[tag]) s.meta[tag] = {id:Array.from({length:8},()=>Math.floor(Math.random()*256)),
      version:1,day:day(date),offset:-date.getTimezoneOffset(),goals:s.goals}
    return s.meta[tag]
  }
  function load() {
    if (cached) return JSON.parse(cached)
    let seen = false
    for (const suffix of ['.0','.1']) {
      const text = store.getItem(key+suffix)
      if (!text) continue
      seen = true
      try {
        const [seq,hash,raw] = JSON.parse(text)
        if (seq>generation && checksum(raw)===hash) {
          JSON.parse(raw)
          generation=seq; cached=raw; size=raw.length; firstPacket=undefined
        }
      } catch (_) {}
    }
    if (cached) return JSON.parse(cached)
    if (seen) throw Error('Damaged journal')
    const text = store.getItem(key)
    const s = text ? JSON.parse(text) : {cups:{},queue:[],samples:{},goals:{steps:8000,cups:8,ml:250,sleep:480,exercise:30}}
    if (!s || !Array.isArray(s.queue) || !s.cups || !s.goals || !s.samples) throw Error('Malformed journal')
    s.days=30; s.policy=0; s.meta={}; s.history=[]; s.targets={}
    for (const p of s.queue.concat(Object.values(s.samples))) metadata(s,p,new Date(stamp(p)))
    if (text) commit(s)
    return s
  }
  function commit(state) {
    const raw = JSON.stringify(state)
    if (cached===raw) return
    const seq = generation+1, target=key+'.'+(seq%2)
    const value = JSON.stringify([seq,checksum(raw),raw])
    store.setItem(target,value)
    if (store.getItem(target)!==value) throw Error('Storage unavailable')
    generation=seq; cached=raw; size=raw.length; firstPacket=undefined
  }
  function retention(days,policy=Math.floor(Date.now()/1000)) {
    if (!Number.isInteger(days)||days<1||days>365) throw Error('Invalid retention')
    const s=load()
    if (policy<s.policy || (s.days===days && s.policy===policy)) return
    s.days=days; s.policy=policy
    commit(s)
  }
  function settings() {
    const s=load()
    return [12,...bytes(s.days,2),...bytes(s.policy,4)]
  }
  function state(now=Date.now()) {
    const s=load()
    const packets=s.queue.concat(Object.values(s.samples))
    const oldest=packets.reduce((min,p)=>Math.min(min,stamp(p)),now)
    const age=Math.floor((now-oldest)/DAY)
    const free=freeSpace(),low=free!==null && free<Math.max(2*1024*1024,size*3)
    return {free,low,days:s.days,last:s.last,pending:packets.length,age,size,backups:s.history.length,
      remind:(age>=7 || low) && now>=(s.snooze||0)}
  }
  function snooze(now=Date.now()) { const s=load(); s.snooze=now+DAY; commit(s) }
  function cleanup(now=Date.now(),trusted=false,manual=false) {
    const s=load()
    if (trusted && (!s.trusted || Math.abs(now-s.trusted)>240000)) s.trusted=now
    // Never expire backups on an unverified jump in the watch clock.
    if (!manual && (!s.trusted || Math.abs(s.trusted-now)>300000)) return
    const before=s.history.length
    s.history=manual?[]:s.history.filter(row=>row.at+s.days*DAY>now)
    const keep={}
    for(const p of s.queue.concat(Object.values(s.samples))) keep[s.meta[p.join()].day]=true
    for(const row of s.history) keep[row.meta.day]=true
    if (before!==s.history.length) {
      for(const k of Object.keys(s.cups)) if(!keep[k] && Number(k)!==day(new Date(now))) delete s.cups[k]
      for(const k of Object.keys(s.targets)) if(!keep[k]) delete s.targets[k]
    }
    commit(s)
  }
  function revise(packet) {
    const v=new DataView(packet.buffer,packet.byteOffset,packet.byteLength)
    const day=v.getUint32(1,true),version=v.getUint32(5,true),stamp=v.getUint32(9,true)+4294967296*v.getUint16(13,true)
    const cups=v.getUint16(15,true),sleep=v.getUint16(17,true)
    const s=load()
    if(!s.revisions)s.revisions={}
    if(!version || !stamp || (s.revisions[day] && stamp<s.revisions[day].stamp))return false
    s.revisions[day]={version,stamp,cups,sleep}
    commit(s)
    return true
  }
  function range() { const s=load();return date=>daily(date,s) }
  function daily(date,s=load()) {
    const d=day(date)
    const rows=s.history.filter(row=>row.meta.day===d)
    const pending=s.queue.concat(Object.values(s.samples)).filter(p=>s.meta[p.join()].day===d)
    const data={cups:s.cups[d],goals:s.targets[d]||s.goals,pending:pending.length,count:rows.length}
    if (rows.length) data.deadline=Math.min(...rows.map(r=>r.at+s.days*DAY))
    const samples=rows.map(r=>r.p).concat(pending).filter(p=>p[0]===5).sort((a,b)=>stamp(a)-stamp(b))
    for (const p of samples) {
      data.time=stamp(p)
      for(const [name,i,n] of [['steps',5,4],['pulse',9,1],['oxygen',10,1],['sleep',11,2],['stress',13,1],['energy',14,2],['distance',16,4]]) {
        const v=p.slice(i,i+n).reduceRight((x,y)=>x*256+y,0)
        if(v!==256**n-1) data[name]=v
      }
    }
    const details=rows.map(r=>r.meta).concat(pending.map(p=>s.meta[p.join()])).filter(m=>m.extra)
    for(const {extra:x} of details) {
      if (x[1]+256*x[2]!==65535) data.exercise=x[1]+256*x[2]
      if (x[3]!==255) data.standing=x[3]
      if (x[6]+256*x[7]!==65535) data.temperature=(x[6]+256*x[7])/100
    }
    const edit=s.revisions && s.revisions[d]
    if(edit){
      if(edit.cups!==65535)data.cups=edit.cups
      if(edit.sleep!==65535)data.sleep=edit.sleep
      data.version=edit.version
    }
    return data
  }
  function bytes(n, size) {
    const value = Number.isFinite(n) && n >= 0 ? Math.round(n) : -1
    return Array.from({ length:size }, (_, i) => (value >>> (8 * i)) & 255)
  }
  function change(date, delta) {
    const state = load()
    const id = day(date)
    const oldKey = ['cups',date.getFullYear(),date.getMonth()+1,date.getDate()].join('-')
    const previous = state.cups[id] == null ? Number(store.getItem(oldKey) || 0) : state.cups[id]
    if (!Number.isSafeInteger(previous) || previous < 0 || ![-1,0,1].includes(delta)) throw Error('Invalid cups')
    const next = Math.max(0, previous + delta)
    if (next !== previous) {
      state.cups[id] = next
      const seconds = Math.floor(date.getTime()/1000)
      const unique = [...bytes(seconds,4), ...bytes(date.getMilliseconds(),2),
        ...Array.from({length:9}, () => Math.floor(Math.random()*256))]
      state.queue.push([delta === 1 ? 3 : 4, ...bytes(seconds,4), ...unique])
      metadata(state,state.queue[state.queue.length-1],date)
      state.targets[id]=state.goals
      commit(state)
    }
    return next
  }
  function capture(date, data) {
    const state = load()
    const id = Math.floor(date.getTime()/900000)
    const fields = [...bytes(data.steps,4), ...bytes(data.pulse,1), ...bytes(data.oxygen,1),
      ...bytes(data.sleep,2), ...bytes(data.stress,1), ...bytes(data.energy,2), ...bytes(data.distance,4)]
    const extra=[17,...bytes(data.exercise,2),...bytes(data.standing,1),...bytes(data.deep,2),
      ...bytes(data.temperature==null?null:data.temperature*100,2),...bytes(data.pai,2),
      ...bytes(data.quality,1),...bytes(data.burning,2),...bytes(data.vo2,2),...bytes(data.load,2)]
    if (fields.every(b => b === 255) && extra.slice(1).every(b=>b===255)) return
    const old = state.lastSample && Math.floor(stamp(state.lastSample)/900000)===id ? state.lastSample : null
    if (old && old.slice(5).join() === fields.join() && state.lastExtra===extra.join()) return
    const packet = [5,...bytes(Math.floor(date.getTime()/1000),4),...fields]
    if(state.meta[packet.join()]) return
    const meta=metadata(state,packet,date)
    meta.extra=extra
    state.lastExtra=extra.join()
    state.samples[meta.id.join('-')]=packet
    state.lastSample=packet
    state.targets[day(date)]=state.goals
    commit(state)
  }
  function first() {
    if(firstPacket!==undefined)return firstPacket||undefined
    const state=load()
    firstPacket=state.queue[0] || Object.values(state.samples).sort((a,b)=>stamp(a)-stamp(b))[0] || null
    return firstPacket||undefined
  }
  function extra(p) {return load().meta[p.join()].extra}
  function header(p) {
    const s=load(), m=s.meta[p.join()]
    const space=freeSpace()
    return [10,...m.id,...bytes(m.version,2),...bytes(m.offset+1440,2),
      ...bytes(Math.min(65535,s.queue.length+Object.keys(s.samples).length),2),...bytes(Math.min(65535,Math.ceil(size/1024)),2),...bytes(space===null?null:Math.min(65534,Math.floor(space/1048576)),2),p[0]]
  }
  function ack(packet,receipt) {
    const state=load(), m=state.meta[packet.join()]
    if(!m || !receipt || receipt.length!==15 || receipt[0]!==11 ||
        header(packet).slice(1,11).join()!==Array.from(receipt.slice(1,11)).join()) return false
    const at=stamp([0,...receipt.slice(11)])
    if (at<1577836800000 || at>Date.now()+120000) return false
    state.last=Math.max(at,state.last||0)
    state.history.push({p:packet,meta:m,at})
    delete state.meta[packet.join()]
    if (packet[0] === 5) {
      for (const id of Object.keys(state.samples)) {
        if (state.samples[id].join() === packet.join()) delete state.samples[id]
      }
    } else if (state.queue.length && state.queue[0].join() === packet.join()) {
      state.queue.shift()
    }
    commit(state)
    return true
  }
  function accept(packet, code, date) {
    if (packet.length !== 20 || packet[0] !== 2) return false
    const view = new DataView(packet.buffer, packet.byteOffset, packet.byteLength)
    const u16 = i => view.getUint16(i, true)
    const packed = ((date.getFullYear()-2000)<<9) | ((date.getMonth()+1)<<5) | date.getDate()
    if (view.getUint32(1,true) !== code || u16(5) !== packed) return false
    const goals = { steps:u16(9), cups:packet[11], ml:u16(12), sleep:u16(14), exercise:packet[16]*5 }
    if (goals.steps < 500 || goals.steps > 60000 || goals.cups < 1 || goals.cups > 24 ||
        goals.ml < 50 || goals.ml > 1000 || goals.sleep < 60 || goals.sleep > 960 ||
        goals.exercise < 5 || goals.exercise > 300) return false
    const state = load()
    state.goals = goals
    state.targets[day(date)]=goals
    const total = u16(17) + (packet[19] & 127)*65536
    state.phone = {day: day(date), steps: total > 500000 ? null : total, selected:(packet[19] & 128) !== 0}
    // A tap can race the read. Keep local edits until their acknowledgements arrive.
    if (!state.queue.length) state.cups[day(date)] = u16(7)
    commit(state)
    return true
  }
  function phoneSteps(date) {
    const phone = load().phone
    return phone && phone.day === day(date) ? phone.steps : null
  }
  function selected(date) {
    const phone = load().phone
    return phone && phone.day === day(date) && phone.selected
  }
  function pairing(value) {
    if (value === undefined) return load().pairing
    const state = load()
    state.pairing = value
    commit(state)
  }
  return {clearSynced:()=>cleanup(Date.now(),false,true),extra,revise,range,retention,settings,header,state,daily,cleanup,snooze,pairing, selected, change, capture, first, ack, accept, phoneSteps, goals: () => load().goals}
}
