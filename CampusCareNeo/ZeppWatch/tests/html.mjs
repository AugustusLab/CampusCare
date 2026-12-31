import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'
const html=readFileSync(new URL('../../../华米手表交互预览.html',import.meta.url),'utf8')
const nodes=[],memory=new Map()
const node=()=>({style:{},children:[],append(child){this.children.push(child)},addEventListener(){}})
const section=node()
const document={
  querySelector(q){return q==='section'?section:{...node(),valueAsNumber:3286}},
  createElement(type){const el=node();if(type==='article'){
    const screen=node();screen.parentElement=node();nodes.push(screen);el.querySelector=()=>screen
  }return el}
}
runInNewContext(html.split('<script>')[1].split('</script>')[0],{
  document,innerWidth:1000,addEventListener(){},window:{setInterval(){}},clearInterval(){},
  localStorage:{getItem:k=>memory.get(k),setItem:(k,v)=>memory.set(k,v)}
})
assert.equal(nodes.length,2)
for(const screen of nodes){
  function tap(text){
    const el=screen.children.find(x=>x.textContent===text && x.style.display!=='none' && x.onclick)
    assert.ok(el,text);el.onclick()
  }
  tap('+ 一杯');tap('今日概览 · 日历 ›');tap('周历');tap('月历')
  screen.onpointerdown({clientX:280});screen.onpointerup({clientX:120})
  screen.onpointerdown({clientX:100});screen.onpointerup({clientX:100})
  tap('今天');tap('备份');tap('同步后保留 30 天  ›');tap('90天');tap('应用');tap('确认')
  tap('同步后保留 90 天  ›');tap('清理');tap('取消');tap('立即同步')
  tap('停止')
}
console.log('local preview scripts, both layouts and simulated sync passed')
