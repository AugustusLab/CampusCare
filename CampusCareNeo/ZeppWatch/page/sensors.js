import * as sensors from '@zos/sensor'

export function sensorReader() {
  const instances = {}
  let livePulse = null
  let listening = false
  let lastPulseAt = 0

  function read(name, method = 'getCurrent', ...args) {
    try {
      if (!instances[name]) instances[name] = new sensors[name]()
      return instances[name][method](...args)
    } catch (error) {
      // A missing sensor or one denied category must not block other readings.
      return undefined
    }
  }

  function valid(value, minimum = 0, maximum = Infinity) {
    return Number.isFinite(value) && value >= minimum && value <= maximum ? value : null
  }

  function onPulse() {
    if (!listening) return
    livePulse = valid(read('HeartRate'), 1)
    lastPulseAt = Date.now()
  }

  function monitor(enabled) {
    if (enabled === listening) return
    listening = enabled
    livePulse = null
    read('HeartRate', enabled ? 'onCurrentChange' : 'offCurrentChange', onPulse)
  }

  function heart() {
    if (livePulse !== null && (Date.now() - lastPulseAt > 15000 || read('Wear', 'getStatus') === 0)) {
      livePulse = null
    }
    return { pulse: livePulse || valid(read('HeartRate', 'getLast'), 1), live: livePulse !== null }
  }

  function snapshot() {
    const sleep = read('Sleep', 'getInfo') || {}
    const measured = read('BloodOxygen') || {}
    const stress = read('Stress') || {}
    const temperature = read('BodyTemperature') || {}
    const status = read('Workout', 'getStatus') || {}
    const history = read('Workout', 'getHistory')
    const workouts = Array.isArray(history) ? history.filter(item => item && Number.isFinite(item.startTime)) : []
    const recent = workouts.reduce((latest, item) =>
      !latest || item.startTime > latest.startTime ? item : latest, null)
    let oxygen = measured.retCode === 2 ? valid(measured.value, 1, 100) : null
    if (oxygen == null) {
      const samples = read('BloodOxygen', 'getLastFewHour', 24)
      if (Array.isArray(samples)) {
        for (let i = samples.length - 1; i >= 0 && oxygen == null; i--) {
          if (samples[i]) oxygen = valid(samples[i].spo2, 1, 100)
        }
      }
    }
    // Only count dated workouts intersecting today. Unknown timestamp units stay missing.
    const now=Date.now(), midnight=new Date(now)
    midnight.setHours(0,0,0,0)
    const sessions=workouts.map(w=>{
      const start=w.startTime>1e12?w.startTime:w.startTime*1000
      return [Math.max(midnight.getTime(),start),Math.min(now,start+w.duration*1000)]
    }).filter(([a,b])=>b>a).sort((a,b)=>a[0]-b[0])
    let covered=0,end=0
    for(const [a,b] of sessions){covered+=Math.max(0,b-Math.max(a,end));end=Math.max(end,b)}
    const sleeping = valid(sleep.totalTime, 1)
    return {
      steps: valid(read('Step')),
      ...heart(),
      oxygen,
      stress: valid(stress.value, 1, 100),
      temperature: valid(temperature.current, 1),
      energy: valid(read('Calorie')),
      distance: valid(read('Distance')),
      standing: valid(read('Stand')),
      burning: valid(read('FatBurning')),
      pai: valid(read('Pai', 'getToday')),
      totalPai: valid(read('Pai', 'getTotal')),
      sleep: sleeping,
      deep: sleeping ? valid(sleep.deepTime, 0, sleeping) : null,
      quality: sleeping ? valid(sleep.score, 1, 100) : null,
      vo2: valid(status.vo2Max, 1),
      load: valid(status.trainingLoad),
      exercise:covered>0?Math.round(covered/60000):null,
      workoutSeconds: recent ? valid(recent.duration) : null,
      wear: valid(read('Wear', 'getStatus'), 0, 3)
    }
  }
  return { snapshot, monitor, heart }
}
