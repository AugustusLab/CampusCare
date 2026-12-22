import * as ui from '@zos/ui'

export function calendarScreen(width,height,journal,link,leave) {
  const cx=width/2, round=width===height, dy=round?10:0
  const widgets=[]
  let count=0, page='month', week=false, focus=new Date(), metric=0, draft, hold=0
  const accent=0x86d5ff, grey=0x262831, muted=0x979ca9
  const colors=[0xffab4d,0x52b4ff,0xc195ff,0xf86276,0x56de8b]
  const fields=['steps','cups','sleep','pulse','exercise'], names=['步数','饮水','睡眠','心率','运动']
  const format=d=>(d.getMonth()+1)+'月'+d.getDate()+'日'
  const number=(v,s='')=>v==null?'—':v+s
  function box(x,y,w,h,text,fn,color=0xffffff,bg=grey,font=22,long) {
    const option={x:Math.round(cx+x),y:dy+y,w,h,radius:Math.min(18,Math.floor(h/3)),text,text_size:font,color,
      normal_color:bg,press_color:fn?0x354b66:bg,
      click_func:()=>{if(fn&&Date.now()>=hold) safe(fn)},
      longpress_func:()=>{if(long){hold=Date.now()+600;safe(long)}}}
    let widget=widgets[count]
    if (!widget) {widget=ui.createWidget(ui.widget.BUTTON,option);widgets.push(widget)}
    else { widget.setProperty(ui.prop.MORE,option); widget.setProperty(ui.prop.VISIBLE,true) }
    count++
  }
  function safe(fn) {
    try { fn() } catch(_) { page='error'; draw() }
  }
  function show(next) { page=next; draw() }
  function hide() { widgets.forEach(w=>w.setProperty(ui.prop.VISIBLE,false)) }
  function close() { hide(); leave() }
  function move(delta) {
    if(page==='settings') { draft=Math.min(365,Math.max(1,draft+delta)); draw(); return }
    if(page==='backup'||page==='error'||page==='confirm'||page==='delete') return
    const d=new Date(focus.getTime())
    if(page==='detail'||week) d.setDate(d.getDate()+delta*(page==='detail'?1:7))
    else { d.setDate(1); d.setMonth(d.getMonth()+delta) }
    focus=d>new Date()?new Date():d
    draw()
  }
  function backup() {
    const s=journal.state(), row=journal.daily(focus)
    box(-102,28,204,41,'手表备份',null,accent,0,27)
    box(-152,77,304,43,'待传 '+s.pending+' 条   ·   '+s.age+' 天',null,s.age>=7?0xffb15b:0xffffff)
    box(-162,126,324,34,'最近同步  '+(s.last?format(new Date(s.last))+' '+new Date(s.last).toTimeString().slice(0,5):'暂无'),null,muted,0,20)
    const space=s.free===null?'空闲未知':(s.low?'空间不足 ':'剩余 ')+Math.floor(s.free/1048576)+' MB'
    box(-170,163,340,34,'约 '+Math.ceil(s.size/1024)+' KB · '+space,null,s.low?0xff947d:muted,0,19)
    box(-180,200,360,44,format(focus)+' 待传 '+row.pending+' / 已存 '+row.count,null,0xffffff,grey,21)
    box(-163,248,326,34,row.deadline?'最早 '+Math.max(0,Math.ceil((row.deadline-Date.now())/86400000))+' 天后到期':'未确认记录不会清理',null,accent,0,20)
    box(-152,285,304,46,'同步后保留 '+s.days+' 天  ›',()=>{draft=s.days;show('settings')},accent)
    box(-147,338,142,48,'立即同步',()=>{link.syncNow();hide();leave(true)},0xffffff,0x006798)
    box(5,338,142,48,'明天提醒',()=>{journal.snooze();show('month')})
    box(-74,391,148,35,'返回日历',()=>show('month'),muted,0,20)
  }
  function settings() {
    box(-102,38,204,42,'保留期限',null,accent,0,26)
    const presets=[7,30,90,180,365]
    presets.forEach((n,i)=>box(-144+(i%3)*98,98+Math.floor(i/3)*58,92,50,n+'天',()=>{draft=n;draw()},n===draft?accent:0xffffff))
    box(52,156,92,50,'清理',()=>show('delete'),0xffadab)
    box(-151,236,74,56,'−',()=>move(-1))
    box(-70,236,140,56,draft+' 天',null,accent,0,26)
    box(77,236,74,56,'+',()=>move(1))
    box(-154,304,308,43,'缩短后可能清理到期备份',null,muted,0,19)
    box(-122,353,116,49,'取消',()=>show('backup'))
    box(6,353,116,49,page==='confirm'?'确认':'应用',()=>{
      if(page!=='confirm') return show('confirm')
      journal.retention(draft);show('backup')
    },0xffffff,0x006798)
  }
  function detail() {
    const d=journal.daily(focus)
    box(-102,32,204,45,format(focus),null,accent,0,27)
    const rows=[['步数',number(d.steps)+' / '+d.goals.steps],['饮水',number(d.cups,' 杯')+' · '+number(d.cups==null?null:d.cups*d.goals.ml,' mL')],
      ['睡眠',number(d.sleep,' 分钟')],['心率',number(d.pulse,' 次/分')],['血氧',number(d.oxygen,'%')+'   压力 '+number(d.stress)],
      ['活动',number(d.energy,' kcal')+'   '+number(d.distance,' m')]]
    rows.push(['运动',number(d.exercise,' 分')+'   站立 '+number(d.standing,' 时')],['体表温度',number(d.temperature,'℃')])
    rows.forEach(([k,v],i)=>box(-153,84+i*32,306,30,k+'   '+v,null,i<4?colors[i]:i===6?colors[4]:0xeeeeee,grey,19))
    box(-146,345,138,48,'返回',()=>show('month'))
    box(8,345,138,48,'备份',()=>show('backup'),accent)
  }
  function calendar() {
    const pitch=round?47:53, h=round?38:40
    box(-103,19,206,42,focus.getFullYear()+'年'+(focus.getMonth()+1)+'月',()=>{focus=new Date();draw()},0xffffff,0,26)
    box(-155,64,96,37,week?'月历':'周历',()=>{week=!week;draw()},accent)
    box(-50,64,100,37,names[metric],()=>{metric=(metric+1)%fields.length;draw()},colors[metric])
    box(59,64,96,37,'今天',()=>{focus=new Date();draw()},accent)
    const first=new Date(focus.getTime())
    if(!week) first.setDate(1)
    first.setDate(first.getDate()-(first.getDay()+6)%7)
    const today=new Date()
    const batch=journal.range()
    for(let i=0;i<7;i++) box((i-3.5)*pitch,104,pitch-2,23,'一二三四五六日'[i],null,muted,0,16)
    for(let i=0;i<(week?7:42);i++){
      const date=new Date(first.getTime())
      date.setDate(date.getDate()+i)
      if (!week && date.getMonth()!==focus.getMonth()) continue
      const d=batch(date), key=fields[metric], value=d[key]
      const portion=value==null?null:value/(d.goals[key]||180)
      const past=date.toDateString()===focus.toDateString()
      const now=date.toDateString()===today.toDateString()
      const future=date>today && !now
      const c=colors[metric]
      const shade=portion==null?0x191b20:portion===0?0x30343b:Math.min(1,portion)
      const bg=shade>1?shade:[16,8,0].reduce((n,shift)=>n+(Math.round(((c>>shift)&255)*(0.22+0.62*shade))<<shift),0)
      box((i%7-3.5)*pitch,130+Math.floor(i/7)*h,pitch-3,week?58:h-3,
        String(date.getDate())+(d.pending?'·':d.count?'✓':''),future?null:()=>{focus=date;show('detail')},
        future?0x686871:now?0xffa4ba:past?accent:0xffffff,future?0:bg,week?22:19,
        future?null:()=>{focus=date;show('backup')})
    }
    if(week) {
      const d=batch(focus)
      box(-158,206,316,54,format(focus)+'  '+names[metric]+'  '+number(d[fields[metric]]),()=>show('detail'),colors[metric])
      box(-160,273,320,36,'· 待同步    ✓ 已同步',null,muted,0,20)
      box(-141,315,282,32,'左右滑动切换周',null,muted,0,19)
    }
    box(-116,round?367:374,108,46,'返回',close)
    box(8,round?367:374,108,46,'备份',()=>show('backup'),accent)
  }
  function draw() {
    count=0
    if(page==='error'){
      box(-155,160,310,64,'存储不足或文件异常',null,0xff9a94)
      box(-128,244,256,58,'保留原记录并返回',close)
    } else if(page==='delete'){
      box(-154,105,308,52,'清除表上已同步备份？',null,0xffadab,0,23)
      box(-160,164,320,49,'不会删除手机或待传记录',null,muted,0,21)
      box(-148,246,141,60,'取消',()=>show('backup'))
      box(7,246,141,60,'确认清除',()=>{journal.clearSynced();show('backup')},0xffadab,0x411f26)
    } else if (page==='backup') backup()
    else if (page==='settings'||page==='confirm') settings()
    else if (page==='detail') detail()
    else calendar()
    for(let i=count;i<widgets.length;i++) widgets[i].setProperty(ui.prop.VISIBLE,false)
  }
  return {open:mode=>safe(()=>show(mode)),move:d=>safe(()=>move(d)),hide}
}
