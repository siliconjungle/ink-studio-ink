import {windField} from './portsky-wind.mjs';
import {binding} from './portsky-binding.mjs';
import {numberValue} from './numeric-values.mjs';

function conditional(I,load){
  const limit=2048;
  const name = value => typeof value === 'string' && value.trim() && value.length <= 96;
  const seconds = value => Number.isFinite(value) && value >= 0 && value <= 1e9;

  function compile(sky, authored) {
    if (authored === undefined || authored === false || sky === false) return null;
    const W = load('KIT.world'), { check, record, copy, own, id } = W.data, { freeze } = load('KIT.procedural.data');
    const fields = (value, allowed) => record(value) && Object.keys(value).every(key => allowed.includes(key));
    check(sky && fields(authored,['rules','cues']) && Array.isArray(authored.rules) && authored.rules.length <= 128,
      'Conditional weather needs a sky environment and up to 128 rules');
    const { rules: definitions, cues: authoredCues = [] } = freeze(copy(authored));
    const clock = load('SkyEnvironment.compile')(sky);
    const ids = new Map();

    function readCue(value) {
      const cue = Array.isArray(value) ? { time:value[0], id:value[1] } : value;
      check(record(cue) && name(cue.id) && seconds(cue.time),'Weather cue needs an ID and scene time');
      return cue;
    }
    function markers(source) {
      check(Array.isArray(source) && source.length <= limit,'Expected a bounded weather cue list');
      return Array.from(source,readCue).filter(cue => cue.enabled !== false);
    }
    const scheduled = markers(authoredCues).sort((a,b) => a.time-b.time);
    const rules = definitions.map((rule, order) => {
      check(fields(rule,['id','trigger','transition','repeat']) && id(rule.id) && !ids.has(rule.id) &&
        (rule.repeat === undefined || typeof rule.repeat === 'boolean'),'Weather rules need unique IDs and optional repeat');
      const { trigger, transition } = rule;
      check(record(trigger) && fields(transition,['profile','duration','ease']),'Weather rule needs a trigger and transition');
      const types = ['cue','enter','condition'].filter(key => own(trigger,key));
      check(types.length === 1,'Choose exactly one weather trigger');
      const type = types[0], spec = trigger[type];
      let matches;
      if (type === 'cue') {
        check(fields(trigger,['cue','where']) && name(spec),'Weather cue trigger needs a cue name');
        W.query.condition(trigger.where,{});
        matches = cue => cue.id === spec && W.query.condition(trigger.where,cue);
      } else if (type === 'enter') {
        check(fields(trigger,['enter']) && fields(spec,['entity','socket','bounds']) && id(spec.entity) &&
          (spec.socket === undefined || id(spec.socket)),'Weather region trigger needs an entity and bounds');
        const { min, max } = W.fields.bounds(spec.bounds);
        matches = ({query}) => {
          const point = query?.frame({entity:spec.entity,socket:spec.socket})?.point;
          return Boolean(point && point.every((n,i) => n >= min[i] && n <= max[i]));
        };
      } else {
        check(fields(trigger,['condition']) && fields(spec,['field','at','args','when']) && record(spec.when) &&
          (spec.field === undefined || name(spec.field)) &&
          (spec.args === undefined || record(spec.args)),'Weather condition needs a predicate and optional field query');
        W.query.condition(spec.when,{});
        matches = ({query, view}) => {
          if (spec.field === undefined) return W.query.condition(spec.when,view);
          const observed = query?.probe(spec.field,spec.at,spec.args);
          return observed?.status === 'ok' && W.query.condition(spec.when,observed.value);
        };
      }
      const result = { id:rule.id, order, type, matches, repeat:rule.repeat === true, transition };
      ids.set(rule.id,result);
      return result;
    });
    clock.withTransitions(rules.map(rule=>({...rule.transition,at:0})));

    function transitions(state) {
      return state.firings.map(({ id, at }) => ({ ...ids.get(id).transition, at }));
    }
    function validate(state, time) {
      check(fields(state,['time','active','firings']) && state.time === time && seconds(time) &&
        Array.isArray(state.active) && state.active.length === rules.length && Array.from(state.active).every(value=>typeof value==='boolean') &&
        Array.isArray(state.firings) && state.firings.length + clock.transitions.length <= limit,'Invalid saved weather tracks');
      const seen = new Map();
      let previous = -1;
      for (const firing of state.firings) {
        check(fields(firing,['id','at']) && ids.has(firing.id) && seconds(firing.at) && firing.at >= previous && firing.at <= time &&
          (!seen.has(firing.id) || ids.get(firing.id).repeat && seen.get(firing.id)<firing.at),'Invalid saved weather trigger');
        seen.set(firing.id,firing.at);
        previous = firing.at;
      }
      return state;
    }
    function step(state, { time, cues = [], query, view, events = [], timeline = [] }) {
      check(seconds(time) && (!state || time >= state.time),'Weather tracks need nondecreasing scene time');
      const before = state?.time ?? -1;
      const candidates = [], active = state?.active.slice() ?? rules.map(()=>false);
      const fired = new Map(state?.firings.map(({id,at})=>[id,at]));
      const available = scheduled.filter(cue=>I.between(cue.time,before,time));
      for (const cue of markers(timeline)) if (I.between(cue.time,before,time)) available.push(cue);
      check(Array.isArray(cues) && Array.isArray(events),'Expected scene cue and simulation event arrays');
      for (const cue of cues) {
        const event = readCue(typeof cue === 'string' ? {id:cue,time} : {...cue,time});
        if (event.enabled !== false) available.push(event);
      }
      for (const event of events) if (event.kind === 'cue') {
        if (name(event.cue)) available.push({...event,id:event.cue,time});
      }
      const observation = { ...view, time, events };
      for (const rule of rules) {
        if (!rule.repeat && fired.has(rule.id)) continue;
        if (rule.type === 'cue') {
          for (const cue of available) if (rule.matches(cue)) candidates.push({rule,at:cue.time});
          continue;
        }
        if (!view && !query) continue;
        const truth = rule.matches({query,view:observation});
        if (I.rising(!!truth,!!active[rule.order],!!state,rule.type==='condition')) candidates.push({rule,at:time});
        active[rule.order] = truth;
      }
      const firings = state?.firings ?? [];
      candidates.sort((a,b)=>I.compare(a.at,a.rule.order,b.at,b.rule.order));
      const decisions=I.select(
        candidates.map(({rule,at})=>({order:rule.order,at,duration:rule.transition.duration,repeatable:rule.repeat})),
        rules.map(rule=>fired.get(rule.id)??-1));
      check(!decisions.invalid,'Weather transition duration is too small at its trigger time');
      const added=decisions.accepted.map(index=>{
        const {rule,at}=candidates[index];
        return {id:rule.id,at};
      });
      check(firings.length + added.length + clock.transitions.length <= limit,'Conditional weather exceeds the sky transition budget');
      return freeze({time,active,firings:added.length ? firings.concat(added) : firings});
    }
    function sceneState(timeline = []) {
      return step(undefined,{time:1e9,timeline});
    }
    function sceneTransitions(timeline) { return transitions(sceneState(timeline)); }
    return Object.freeze({ step,validate,transitions,sceneState,sceneTransitions });
  }

  return compile;
}

export function climate(I,load){
  const windFieldAPI=windField(I),airflow=windFieldAPI.air;
  const api=binding(I);
  function clockTime(settings,seconds,channel='scene'){
    const rate=settings?.cadence[channel];
    return rate?numberValue(I.cadence(seconds,rate)):seconds;
  }
  function timeline(world, options, sceneTime, direction, tracks, trace = false) {
    const source = options.skyEnvironment ?? world.skyEnvironment;
    const skyTime = clockTime(direction, options.skyTime ?? sceneTime, 'environment');
    const time = clockTime(direction, sceneTime);
    let clock = source ? load('SkyEnvironment.compile')(source) : null;
    const override = options.skyTransitions !== undefined;
    if (clock && override) clock = clock.withTransitions(options.skyTransitions);
    if (!clock && override && options.skyTransitions !== false && source !== false)
      throw new TypeError('Sky transitions need a sky environment');
    const origins = trace && (clock?.transitions ?? []).map(event=>({at:event.at,kind:override ? 'override' : 'sky-environment'}));
    let conditional;
    if (source !== false && options.weatherTracks !== false && world.weatherTracks !== undefined && world.weatherTracks !== false) {
      const track = tracks.compile(clock, world.weatherTracks);
      const state = world.weatherTrackState ?? track.sceneState(world.animationTimeline?.cues?.());
      const cues = track.transitions(state);
      if (cues.length) clock = clock.withTransitions([...clock.transitions,...cues]);
      if (trace) {
        conditional = state.firings.filter(({at})=>at<=skyTime);
        for (const {id,at} of state.firings) {
          const rule = world.weatherTracks.rules.find(entry=>entry.id===id);
          origins.push({at,kind:'conditional',id,trigger:rule.trigger});
        }
        origins.sort((a,b)=>a.at-b.at);
      }
    }
    return { source, skyTime, time, clock, environment:clock?.frame(skyTime,options.skyProfiles), origins, conditional };
  }

  function wind(world,o,{weather,exposure,skyTime}) {
    const windConfig = windFieldAPI.settings(world.windField,o.windField);
    const fallbackWind = o.wind ?? weather?.wind ?? windConfig?.fallback ?? world.anim?.wind ?? (windConfig && world.volumeWind) ?? undefined;
    const weatherWindAt = o.wind == null ? weather?.windAt : undefined;
    const weatherWindHere = o.wind == null ? weather?.windHere : undefined;
    const flow = (windConfig || exposure?.wind) && windFieldAPI.create(windConfig ?? windFieldAPI.settings(true),{
      ambient: time => weatherWindAt?.(time) ?? fallbackWind,
      local:weatherWindHere,
      gust:windConfig ? weather?.gustAt : undefined, localGust:windConfig ? weather?.gustHere : undefined, exposure
    });
    const wind = airflow.frame(flow ? flow.open(skyTime) : fallbackWind);
    const localWind = flow && (windConfig?.cover || weatherWindHere || (windConfig && weather?.gustHere) || exposure?.wind)
      ? (time,x,z,_fallback,y=0) => flow.sample(x,y,z,time) : weatherWindHere;
    const windAt = flow ? flow.open : weatherWindAt;
    let lastAirTime = skyTime, timedAir = wind;
    const airAt = (x,y,z,time=skyTime) => {
      if (time !== lastAirTime) {
        lastAirTime = time;
        timedAir = time === skyTime ? wind : airflow.frame(windAt?.(time) ?? wind.velocity);
      }
      return localWind ? airflow.frame(localWind(time,x,z,timedAir.velocity,y)) : timedAir;
    };
    return { windConfig,flow,wind,localWind,airAt,windAt };
  }

  function opticalWeather(world, options, sampled, frontsEnabled = false) {
    if (!sampled.clock) return;
    const config = api.settings(world.weatherBinding, options.weatherBinding);
    if (!config) return;
    config.surface = undefined;
    return api.bind(sampled.clock, config, { profiles:options.skyProfiles, frontsEnabled })
      .frame(sampled.skyTime,sampled.environment?.parameters);
  }

  function bind(environment,descriptor=true,{profiles}={}){
    return api.bind(load('SkyEnvironment.compile')(environment),api.settings(descriptor),
      {profiles,createSurface:load('KIT.procedural.motion.surfaceWeather')});
  }
  return {timeline,wind,opticalWeather,bind,compile:conditional(I,load)};
}
