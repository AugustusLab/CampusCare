import assert from 'node:assert/strict'
import {runInNewContext} from 'node:vm'
import {readFileSync,writeFileSync} from 'node:fs'
import {syncJournal} from '../page/water.js'
const source=readFileSync(new URL('../page/calendar.js',import.meta.url),'utf8').replace(/^import .*$/gm,'').replace('export function','function')
const db=new Map()
let full=false
const store={getItem:key=>db.get(key),setItem:(key,v)=>{if (full) throw Error('full'); db.set(key,v)}}
const journal=syncJournal(store)
const now=Math.floor(Date.now()/1000)*1000,old=now-400*86400000
for(let i=0;i<112;i++)journal.capture(new Date(old+i*900000),{steps:i,pulse:70})
assert.equal(syncJournal(store).state().pending,112)
assert.equal(journal.state(old+7*86400000-1).remind,false)
assert.equal(journal.state(old+7*86400000).remind,true)
journal.snooze(now);assert.equal(journal.state(now+100).remind,false)
journal.cleanup(now,true)
assert.equal(journal.state().pending,112)
assert.equal(journal.state().days,30)
assert.throws(()=>journal.retention(366))
journal.retention(365)
assert.equal(journal.state().days,365)
journal.retention(30)
full=true
assert.throws(()=>journal.change(new Date(),1))
assert.equal(syncJournal(store).state().pending,112)
full=false
function send(j){
  const p=j.first(),h=j.header(p)
  const receipt=new Uint8Array(15)
  receipt.set([11,...h.slice(1,11)])
  new DataView(receipt.buffer).setUint32(11,Math.floor(now/1000),true)
  receipt[10]++
  assert.equal(j.ack(p,receipt),false)
  receipt[10]--
  assert.equal(j.ack(p,receipt),true)
  assert.equal(j.ack(p,receipt),false)
}
send(journal)
assert.equal(journal.state().backups,1)
journal.cleanup(now+29*86400000,true)
assert.equal(journal.state().backups,1)
journal.cleanup(now+30*86400000,true)
assert.equal(journal.state().backups,0)
assert.equal(journal.state().pending,111)
const cache=new Map()
const preview=syncJournal({getItem:k=>cache.get(k),setItem:(k,v)=>cache.set(k,v)},()=>128*1048576)
for(let i=20;i>=0;i--){
  const d=new Date(now-86400000*i)
  preview.capture(d,{steps:(i*3721+6211)%12000,pulse:68+i,sleep:420+i,oxygen:98})
  if(i>1) send(preview)
}
for(const [width,height] of [[466,466],[390,450]]) {
  const widgets=[]
  const ui={widget:{BUTTON:'button'},prop:{MORE:'more',VISIBLE:'visible'},createWidget(_,options){
    const w={...options,visible:true,setProperty(k,v){if(k==='more')Object.assign(this,v);else this[k]=v}}
    widgets.push(w);return w
  }}
  const screen=runInNewContext(source+'\ncalendarScreen',{ui})(width,height,preview,{syncNow(){}},()=>{})
  const all=()=>widgets.filter(w=>w.visible)
  function check(name){
    for(const w of all()){
      for (const x of [w.x,w.x+w.w]) for(const y of [w.y,w.y+w.h]){
        assert.ok(x>=0 && x<=width && y>=0 && y<=height)
        if(width===height)assert.ok(Math.hypot(x-233,y-233)<233,JSON.stringify(w))
      }
      for(const b of all())if(w!==b) assert.ok(w.x+w.w<=b.x||b.x+b.w<=w.x||w.y+w.h<=b.y||b.y+b.h<=w.y,w.text+' '+b.text)
    }
    if(process.env.CC_PREVIEW)writeFileSync(process.env.CC_PREVIEW+'/'+width+'-'+name+'.json',JSON.stringify(all()))
  }
  const tap=t=>{const b=all().find(w=>w.text===t);assert.ok(b,t);b.click_func()}
  screen.open('month');check('month')
  const top=all()[0].text;screen.move(-1);assert.notEqual(all()[0].text,top);check('previous')
  tap('今天');tap('步数');tap('饮水');tap('睡眠');tap('心率');tap('运动');tap('周历');check('week');tap('月历')
  all().find(w=>/^\d+·/.test(w.text)).click_func()
  check('detail');tap('返回');tap('备份');check('backup')
  tap('同步后保留 30 天  ›');check('policy');tap('90天');tap('+');tap('应用');tap('确认')
  assert.equal(preview.state().days,91)
  preview.retention(30)
  tap('返回日历')
  all().find(w=>/^\d+·/.test(w.text)).longpress_func()
  assert.ok(all().some(w=>w.text==='明天提醒'))
  console.log(width,'calendar, swipe, offline history, long press, policy, safe area & overlap passed')
}
const original=new Map()
const legacy={queue:[[3,1,2,3,100,...Array(15).fill(9)]],cups:{},samples:{},goals:{steps:8000,ml:250,cups:8,exercise:30,sleep:480}}
original.set('campus-sync-v1',JSON.stringify(legacy))
const memory={getItem:k=>original.get(k),setItem:(k,v)=>original.set(k,v)}
const j=syncJournal(memory)
assert.deepEqual(j.first(),legacy.queue[0])
j.change(new Date(),1)
original.set('campus-sync-v1.0','truncated')
assert.deepEqual(syncJournal(memory).first(),legacy.queue[0])
const frame=new Uint8Array(19)
const view=new DataView(frame.buffer)
frame[0]=15;view.setUint32(1,20240229,true);view.setUint32(5,2,true);view.setUint32(9,2000,true)
view.setUint16(15,7,true);view.setUint16(17,435,true)
assert.ok(preview.revise(frame))
view.setUint32(9,1900,true)
assert.equal(preview.revise(frame),false)
assert.equal(preview.daily(new Date(2024,1,29)).cups,7)
assert.equal(preview.daily(new Date(2024,1,29)).sleep,435)
console.log('migration, fallback and delayed revision passed')

assert.equal(syncJournal(store,()=>50000).state(now+2*86400000).low,true)
assert.equal(syncJournal(store,()=>{throw Error()}).state().free,null)
console.log('low storage and unavailable disk info passed')

const waiting=preview.state().pending
preview.clearSynced()
assert.equal(preview.state().pending,waiting)
assert.equal(preview.state().backups,0)
console.log('manual removal keeps pending samples')
