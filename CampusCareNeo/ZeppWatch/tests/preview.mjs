import {readFileSync, writeFileSync} from 'node:fs'
const read = file => readFileSync(new URL(file, import.meta.url), 'utf8')
const page = read('../page/index.js').replace(/^import .*$/gm, '')
const water = read('../page/water.js').replace('export function', 'function')
const sensors = read('../page/sensors.js').replace(/^import .*$/gm, '').replace('export function', 'function')
const calendar=read('../page/calendar.js').replace(/^import .*$/gm,'').replace('export function','function')
const template = read('preview.html')
writeFileSync(new URL('../../../华米手表交互预览.html',import.meta.url), template.replace('/* WATCH_CODE */',water+'\n'+calendar+'\n'+sensors+'\n'+page))
