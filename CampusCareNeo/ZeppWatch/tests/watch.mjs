import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import { syncJournal } from '../page/water.js'

const source = readFileSync(new URL('../page/index.js', import.meta.url), 'utf8')
const sensorsSource = readFileSync(new URL('../page/sensors.js', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replace('export function', 'function')
const calSource=readFileSync(new URL('../page/calendar.js',import.meta.url),'utf8').replace(/^import .*$/gm,'').replace('export function','function')
const records = new Map()
class Storage {
  getItem(key) { return records.get(key) }
  setItem(key, value) { records.set(key, value) }
}
const changeWater = (store, date, delta) => syncJournal(store).change(date,delta)
const before = new Date(2026, 11, 31, 23, 59)
const after = new Date(2027, 0, 1)
assert.equal(changeWater(new Storage(), before, -1), 0)
assert.equal(changeWater(new Storage(), before, 1), 1)
assert.equal(changeWater(new Storage(), after, 0), 0)
assert.equal(changeWater(new Storage(), before, 0), 1)
assert.throws(() => changeWater({getItem: () => 'broken'}, after, 1))
assert.throws(() => changeWater({getItem: () => '0', setItem() {}}, after, 1))

for (const [width, height] of [[466, 466], [390, 450]]) {
  records.clear()
  const widgets = []
  let page, tick, steps = 1250
  const ui = {
    widget: { TEXT: 'text', BUTTON: 'button', FILL_RECT: 'rect' }, align: {}, prop: { TEXT: 'text', MORE: 'more', VISIBLE: 'visible' },
    createWidget(type, options) {
      const item = { type, ...options, setProperty(key, value) { this[key] = value } }
      widgets.push(item)
      return item
    }
  }
  let listener, time = Date.now(), oxygenSamples = []
  const sensors = {
    HeartRate: class {
      getLast() { return 71 }
      getCurrent() { return 87 }
      onCurrentChange(callback) { listener = callback }
      offCurrentChange(callback) { assert.equal(callback, listener); listener = undefined }
    },
    Sleep: class { getInfo() { return {totalTime:421, deepTime:60, score:84} } },
    BloodOxygen: class { getCurrent() { return {retCode:3, value:99} } getLastFewHour() { return oxygenSamples } },
    Workout: class { getStatus() { return {vo2Max:42, trainingLoad:57} } getHistory() { return {} } },
    Stress: class { getCurrent() { return {value:27} } },
    Step: class { getCurrent() { if (steps === null) throw Error('denied'); return steps } }
  }
  runInNewContext(calSource+sensorsSource + '\n' + source.replace(/^import .*$/gm, ''), {
    ui, syncJournal, onGesture(){},offGesture(){},notify(){}, phoneLink: () => ({tap(){}, tick(){}, stop(){}, info(){return {action:'连接'}}}), LocalStorage: Storage, getDeviceInfo: () => ({ width, height }),
    sensors, Date: class extends Date {
      constructor() { super(time) }
      static now() { return time }
    },
    Page(config) { page = config },
    setInterval(callback) { tick = callback; return 1 },
    clearInterval(id) { assert.equal(id, 1); tick = null }
  })
  page.build()
  const buttons = widgets.filter(item => item.type === 'button')
  assert.equal(buttons.length, 6)
  for (const button of buttons) {
    for (const x of [button.x, button.x + button.w]) {
      for (const y of [button.y, button.y + button.h]) {
        assert.ok(x >= 0 && x <= width && y >= 0 && y <= height)
        if (width === height) assert.ok(Math.hypot(x - width / 2, y - height / 2) < width / 2)
      }
    }
  }
  const labels = () => widgets.filter(item => item.type === 'text').map(item => item.text)
  const refresh = () => { for (let i = 0; i < 15; i++) tick() }
  const [previous, water, next, undo] = buttons.map(button => button.click_func)
  assert.equal(labels()[1], '1250')
  steps = null
  refresh()
  assert.equal(labels()[1], '—')
  water()
  water()
  assert.equal(labels().at(-1), '今日已记 1 杯')
  time += 810
  water()
  previous()
  assert.equal(buttons[3].visible, true)
  assert.equal(buttons[1].text, '+ 一杯')
  assert.equal(labels()[2], '距目标还差 6 杯')
  assert.equal(labels()[1], '2 杯')
  undo()
  undo()
  assert.equal(labels()[1], '1 杯')
  steps = 0
  next()
  assert.equal(buttons[3].visible, false)
  assert.equal(labels()[1], '0')
  next()
  assert.equal(labels()[1], '71')
  listener()
  tick()
  assert.equal(labels()[1], '87')
  assert.equal(labels()[3], '—') // unsuccessful oxygen measurement
  assert.equal(labels()[5], '27')
  time += 16000
  oxygenSamples = [{spo2:97},{spo2:98},{spo2:0}]
  refresh()
  assert.equal(labels()[1], '71')
  assert.equal(labels()[3], '98%')
  next()
  assert.equal(listener, undefined)
  assert.equal(labels()[1], '—') // no calorie sensor on this simulated device
  next()
  assert.equal(labels()[1], '7时01分')
  next()
  next()
  assert.equal(labels()[1], '42')
  assert.equal(labels()[3], '57')
  next()
  assert.equal(labels()[0], '手机同步')
  assert.equal(buttons[4].visible, true)
  next()
  next()
  next()
  assert.ok(listener)
  page.onDestroy()
  assert.equal(listener, undefined)
  assert.equal(tick, null)
  console.log(width, height, 'passed')
}
