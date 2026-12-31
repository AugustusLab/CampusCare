import { calendarScreen } from './calendar'
import { onGesture, offGesture, GESTURE_LEFT, GESTURE_RIGHT } from '@zos/interaction'
import { notify } from '@zos/notification'
import * as ui from '@zos/ui'
import { LocalStorage } from '@zos/storage'
import { getDeviceInfo, getDiskInfo } from '@zos/device'
import { syncJournal } from './water'
import { phoneLink } from './link'
import { sensorReader } from './sensors'

const colors = [0xff6884, 0xff6884, 0xffae57, 0xa7a4ff, 0x58d8c0, 0x81c5ff, 0x82ceff, 0x4edbff]
const headings = ['今日概览', '心率与血氧', '今日活动', '睡眠记录', '运动与活力', '训练状态', '手机同步', '饮水记录']
const pairing = headings.length - 2
const hydration = headings.length - 1
function number(value, suffix = '', decimals = 0) {
  return value == null ? '—' : value.toFixed(decimals) + suffix
}
function duration(minutes) {
  if (minutes == null) return '—'
  return Math.floor(minutes / 60) + '时' + String(minutes % 60).padStart(2, '0') + '分'
}

Page({
  build() {
    const { width, height } = getDeviceInfo()
    const cx = width / 2
    const top = Math.round((height - 386) / 2)
    let page = 0
    const home=[]
    let calendar, inside=false
    function create(type,options) { const w=ui.createWidget(type,options);home.push(w);return w }
    function open(mode) {
      if(!journal) {hint.setProperty(ui.prop.TEXT,'存储不可用');return}
      if(!calendar) calendar=calendarScreen(width,height,journal,link,(pair)=>{
        inside=false
        home.forEach(w=>w.setProperty(ui.prop.VISIBLE,true))
        if(pair) page=pairing
        reader.monitor(page===1)
        refresh()
      })
      inside=true
      reader.monitor(false)
      home.forEach(w=>w.setProperty(ui.prop.VISIBLE,false))
      calendar.open(mode)
    }
    let journal, link
    let goals = {steps:8000, cups:8, ml:250, sleep:480, exercise:30}
    let lastCapture = 0
    let phoneSteps = null, selected = false
    let cups = null
    let yesterday = null
    let lastChange = 0
    let lastDelta = 0
    const reader = sensorReader()
    let data
    function label(x, y, w, h, size, color) {
      return create(ui.widget.TEXT, {
        x: cx + x, y: top + y, w, h, text: '', text_size: size, color,
        align_h: ui.align.CENTER_H, align_v: ui.align.CENTER_V
      })
    }
    const title = label(-127, 0, 254, 37, 25, colors[0])
    const value = label(-162, 39, 324, 69, 53, 0xffffff)
    const caption = label(-169, 108, 338, 34, 22, 0xb3b7c4)
    const bars = []
    for (let i = 0; i < headings.length; i++) {
      bars.push(create(ui.widget.FILL_RECT, {
        x: cx - 97 + 25 * i, y: top + 151, w: 19, h: 6, radius: 3, color: 0x37373e
      }))
    }
    const progress = []
    for (let i = 0; i < 8; i++) {
      progress.push(create(ui.widget.FILL_RECT, {
        x: cx - 132 + 34 * i, y: top + 272, w: 26, h: 5, radius: 2, color: 0x000000
      }))
    }
    const rows = [-1, 1].map(side => {
      const left = side < 0 ? -170 : 6
      create(ui.widget.FILL_RECT, {
        x: cx + left, y: top + 176, w: 164, h: 91, radius: 23, color: 0x191b21
      })
      return {
        value: label(left, 181, 164, 43, 28, 0xffffff),
        caption: label(left, 226, 164, 33, 21, 0xb4b8c4)
      }
    })

    function render() {
      if(inside)return
      const pulse = data.live ? '当前心率' : '最近心率'
      const wear = ['未佩戴', '已佩戴', '运动中', '未知'][data.wear] || '未知'
      const info = link ? link.info() : {message:'存储不可用',action:'重试'}
      const usePhone = selected || (phoneSteps != null && data.steps == null)
      const total = usePhone ? phoneSteps : data.steps
      const pages = [
        [number(total), (usePhone ? '手机汇总  /  ' : '今日步数  /  ') + String(goals.steps).replace(/(\d)(?=(\d{3})+$)/g, '$1,'), number(data.pulse), pulse + ' · 次/分', number(cups, ' 杯'), '已记饮水'],
        [number(data.pulse), pulse + ' · 次/分', number(data.oxygen, '%'), '最近血氧', number(data.stress), '压力指数'],
        [number(data.energy), '消耗 · 千卡', number(data.distance == null ? null : data.distance / 1000, ' km', 2), '距离', number(data.standing, ' 时'), '站立小时'],
        [duration(data.sleep), '睡眠目标 · ' + duration(goals.sleep), duration(data.deep), '深度睡眠', number(data.quality), '睡眠评分'],
        [number(data.pai), '今日 PAI  /  累计 ' + number(data.totalPai), number(data.burning, ' 分'), '燃脂时间', number(data.workoutSeconds == null ? null : data.workoutSeconds / 60, ' 分'), '上次运动'],
        [number(data.vo2), '最大摄氧量 · ' + wear, number(data.load), '训练负荷', number(data.temperature, '℃', 1), '体表温度'],
        [info.code ? String(info.code) : 'iPhone', info.message, number(goals.exercise,' 分'), '运动目标', '', ''],
        [number(cups, ' 杯'), cups == null ? '饮水记录不可用' : cups >= goals.cups ? '已完成 ' + goals.cups + ' 杯目标' : '距目标还差 ' + (goals.cups - cups) + ' 杯', '', '', number(yesterday, ' 杯'), '昨日饮水']
      ]
      const current = pages[page]
      calendarButton.setProperty(ui.prop.VISIBLE,page===0)
      title.setProperty(ui.prop.VISIBLE,page!==0)
      title.setProperty(ui.prop.TEXT, headings[page])
      title.setProperty(ui.prop.MORE, { color: colors[page] })
      value.setProperty(ui.prop.TEXT, current[0])
      caption.setProperty(ui.prop.TEXT, current[1])
      bars.forEach((bar, i) => bar.setProperty(ui.prop.MORE, { color: i === page ? colors[page] : 0x37373e }))
      rows.forEach((row, i) => {
        row.value.setProperty(ui.prop.TEXT, current[2 + i * 2])
        row.caption.setProperty(ui.prop.TEXT, current[3 + i * 2])
      })
      const amount = page === 0 ? (total == null ? null : total * 8 / goals.steps) : page === hydration && cups != null ? cups * 8 / goals.cups : null
      progress.forEach((bar, i) => bar.setProperty(ui.prop.MORE, {
        color: amount == null ? 0 : i < Math.floor(amount) ? (page === 0 ? 0xffae57 : 0x4edbff) : 0x32343a
      }))
      undo.setProperty(ui.prop.VISIBLE, page === hydration)
      connect.setProperty(ui.prop.VISIBLE, page === pairing)
      if (page === pairing) connect.setProperty(ui.prop.MORE, {...connectOptions, text:info.action})
      hint.setProperty(ui.prop.TEXT, cups == null ? '保存异常，请检查空间' : page === hydration
        ? '约 ' + cups * goals.ml + ' / ' + goals.cups * goals.ml + ' mL' : '今日已记 ' + cups + ' 杯')
    }

    function refresh(delta = 0) {
      try {
        if (!journal) {
          journal = syncJournal(new LocalStorage(),()=>getDiskInfo().free)
          link = phoneLink(journal, () => refresh())
        }
        goals = journal.goals()
        const now = new Date()
        phoneSteps = journal.phoneSteps(now)
        selected = journal.selected(now)
        if (delta && lastDelta === delta && now.getTime() - lastChange >= 0 && now.getTime() - lastChange < 800) return
        cups = journal.change(now, delta)
        if (delta) {
          lastChange = now.getTime()
          lastDelta = delta
        }
        if (page === hydration) {
          now.setDate(now.getDate() - 1)
          try { yesterday = journal.change(now, 0) } catch (error) { yesterday = null }
        }
      } catch (error) {
        cups = null
      }
      if (!delta) data = reader.snapshot()
      if (journal && Date.now() - lastCapture > 60000) {
        try {
          journal.capture(new Date(), data)
          lastCapture = Date.now()
        } catch (_) { cups = null }
      }
      render()
    }

    function move(delta) {
      page = (page + delta + headings.length) % headings.length
      reader.monitor(page === 1)
      refresh()
    }

    function button(x, w, text, color, action) {
      return create(ui.widget.BUTTON, {
        x: cx + x, y: top + 286, w, h: 63, radius: 31, text, text_size: 26,
        color: 0xffffff, normal_color: color, press_color: 0x41566a, click_func: action
      })
    }
    button(-145, 64, '‹', 0x282b32, () => move(-1))
    button(-70, 140, '+ 一杯', 0x006d91, () => refresh(1))
    button(81, 64, '›', 0x282b32, () => move(1))
    const undo = create(ui.widget.BUTTON, {
      x: cx - 170, y: top + 176, w: 164, h: 91, radius: 23, text: '减一杯', text_size: 25,
      color: 0xff9eaa, normal_color: 0x321e24, press_color: 0x522832, click_func: () => {
        if (page === hydration && cups > 0) refresh(-1)
      }
    })
    const connectOptions = {
      x: cx + 6, y: top + 176, w: 164, h: 91, radius: 23, text: '连接', text_size: 25,
      color: 0x82ceff, normal_color: 0x162b40, press_color: 0x284865,
      click_func: () => {
        if (page !== pairing || !link) return
        lastCapture = 0
        refresh()
        link.tap()
      }
    }
    const connect = create(ui.widget.BUTTON, connectOptions)
    const hint = label(-126, 355, 252, 30, 18, 0x989da8)
    const calendarButton=create(ui.widget.BUTTON,{x:cx-118,y:top,w:236,h:37,radius:18,text:'今日概览 · 日历 ›',text_size:22,
      normal_color:0x20141d,press_color:0x432236,color:0xff92ac,click_func:()=>open('month')})
    onGesture(event=>{
      if(event!==GESTURE_LEFT && event!==GESTURE_RIGHT)return false
      const d=event===GESTURE_LEFT?1:-1
      if(inside) calendar.move(d)
      else move(d)
      return true
    })
    function remind(){
      try {
        if(!journal)return
        const state=journal.state()
        if(!state.remind)return
        journal.cleanup()
        journal.snooze()
        if(!inside)open('backup')
        notify({title:'CampusCare',content:state.low?'剩余空间不足，请同步并释放空间。':'记录等待同步已满 7 天，请连接手机。',actions:[],vibrate:4})
      } catch(_) {}
    }
    refresh()
    remind()
    let elapsed = 0
    this.timer = setInterval(() => {
      if (link) link.tick()
      elapsed += 1
      if(elapsed%300===0)remind()
      if(inside && elapsed%60!==0)return
      if (elapsed % 15 === 0) refresh()
      else if (page === 1) {
        Object.assign(data, reader.heart())
        render()
      }
    }, 1000)
    this.cleanup = () => { offGesture();reader.monitor(false); if (link) link.stop() }
  },
  onDestroy() {
    clearInterval(this.timer)
    if (this.cleanup) this.cleanup()
  }
})
