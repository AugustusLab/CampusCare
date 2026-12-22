import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import { syncJournal } from '../page/water.js'

const source = readFileSync(new URL('../page/link.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replace('export function', 'function')
const db = new Map()
const store = {getItem:k => db.get(k),setItem:(k,v)=>db.set(k,v)}
let journal = syncJournal(store)
const today = new Date()
const yesterday = new Date(today)
yesterday.setDate(today.getDate()-1)
assert.equal(journal.change(yesterday,1),1)
assert.equal(journal.change(today,1),1)
assert.equal(journal.change(today,-1),0)
journal.capture(today, {steps:10000, pulse:72, oxygen:98, sleep:450, stress:35, energy:311})
const first = journal.first()
assert.deepEqual(syncJournal(store).first(), first)
const calls = {}
const sent = []
let char, expected, reads = 0
const ble = {
  mstStartScan(fn, opts){calls.scan=fn; expected=opts.service_uuid; return true},
  mstStopScan(){},
  mstConnect(addr,fn){calls.connected=fn; return true},
  mstBuildProfile(obj){assert.equal(obj.pair,true);char=obj.list[0].list[0].list[0].uuid;return true},
  mstOnCharaWriteComplete(fn){calls.write=fn},
  mstOnCharaValueArrived(fn){calls.value=fn},
  mstOnPrepare(fn){calls.prepared=fn},
  mstWriteCharacteristic(handle,uuid,buffer,n){
    assert.equal(uuid,char);assert.equal(handle,23)
    assert.equal(buffer.byteLength,n);sent.push(Array.from(new Uint8Array(buffer)))
  },
  mstReadCharacteristic(){reads++},
  mstDestroyProfileInstance(){},mstDisconnect(){},mstOffAllCb(){}
}
let clock = Date.now()
const mockTime = class extends Date { static now() { return clock } }
let link = runInNewContext(source+'\nphoneLink(journal,()=>{})',{ble,journal})
function identify() {
  calls.value(23,char,new Uint8Array([7,...Array(16).fill(4)]).buffer,0)
  assert.equal(sent.pop()[0],9)
  calls.write(23,char,0)
  assert.equal(sent.pop()[0],12)
  calls.write(23,char,0)
  const policy=new Uint8Array(11)
  policy.set([13,30])
  new DataView(policy.buffer).setUint32(7,Math.floor(Date.now()/1000),true)
  calls.value(23,char,policy.buffer,0)
  assert.deepEqual(sent.pop(),[14])
  calls.write(23,char,0)
}
function payload(){
  const header=sent.pop()
  assert.equal(header[0],10)
  calls.write(23,char,0)
  if(sent.at(-1)[0]===17){
    assert.equal(sent.pop().length,17)
    calls.write(23,char,0)
  }
  const packet=sent.pop()
  calls.write(23,char,0)
  assert.deepEqual(journal.first(),packet)
  const ack=new Uint8Array(15)
  ack.set([11,...header.slice(1,11)])
  new DataView(ack.buffer).setUint32(11,Math.floor(Date.now()/1000),true)
  calls.value(23,char,ack.buffer,0)
  return packet
}
let sessionCode
function pair(auto = false) {
  if (auto) link.tick()
  else link.tap()
  calls.scan({service_uuid_array:[expected]})
  calls.connected({connected:0,connect_id:123})
  calls.prepared(23,0)
  const hello=sent.pop()
  assert.equal(hello[0],auto ? 8 : 1)
  sessionCode = Buffer.from(hello).readUInt32LE(1)
  if (!auto) assert.equal(sessionCode, link.info().code)
  calls.write(23,char,0)
  if (auto) return identify()
  assert.equal(link.info().action,'确认')
  link.tap()
}
function reply(cups) {
  const b = new Uint8Array(20)
  const v = new DataView(b.buffer)
  b[0]=2
  v.setUint32(1,sessionCode,true)
  v.setUint16(5,((today.getFullYear()-2000)<<9) | ((today.getMonth()+1)<<5) | today.getDate(),true)
  b.set([cups,0,16,39,10,200,0,194,1,9,216,39,0],7)
  calls.value(23,char,b.buffer,0)
}
pair()
calls.value(23,char,new Uint8Array([0]).buffer,0)
assert.equal(sent.length,0)
link.tap()
identify()
reply(4)
assert.equal(journal.change(today,0),0)
assert.equal(journal.goals().steps,10000)
assert.equal(journal.phoneSteps(today),10200)
assert.equal(journal.phoneSteps(yesterday),null)
link.tick()
assert.equal(sent.pop()[0],10)
calls.write(23,char,0)
assert.deepEqual(sent.pop(),first)
const late = calls.write
calls.connected({connected:2})
journal=syncJournal(store)
link = runInNewContext(source+'\nphoneLink(journal,()=>{})',{ble,journal,Date:mockTime})
pair(true)
reply(4)
link.tick()
late(23,char,0)
assert.deepEqual(journal.first(),first)
assert.deepEqual(payload(),first)
assert.equal(payload()[0],3)
assert.equal(payload()[0],4)
const snapshot=payload()
assert.deepEqual(sent.pop(),[14])
assert.deepEqual(snapshot.slice(5),[16,39,0,0,72,98,194,1,35,55,1,255,255,255,255])
calls.write(23,char,0)
assert.ok(reads>=4)
reply(6)
assert.equal(journal.change(today,0),6)
assert.equal(journal.first(),undefined)
link.tap()
assert.ok(journal.pairing())
clock+=1200
link.tap()
assert.equal(journal.pairing(),null)
assert.equal(link.info().action,'连接')
assert.equal(journal.accept(new Uint8Array(20),0,today),false)
console.log('BLE two-sided confirmation, resume, delayed callback, vitals and goals passed')

journal.pairing('another-phone')
link = runInNewContext(source+'\nphoneLink(journal,()=>{})',{ble,journal,Date:mockTime})
link.tick()
calls.scan({service_uuid_array:[expected]})
calls.connected({connected:0,connect_id:13})
calls.prepared(23,0)
assert.equal(sent.pop()[0],8)
calls.write(23,char,0)
calls.value(23,char,new Uint8Array([7,...Array(16).fill(4)]).buffer,0)
assert.equal(link.info().message,'手机不匹配')
assert.equal(sent.length,0)
clock+=6000
link.tick()
assert.equal(link.info().message,'正在寻找手机…')
console.log('unknown phone blocked before transfer, automatic retry passed')
