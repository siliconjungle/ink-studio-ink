function fieldBands(I){
  const record = (value, keys) => value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => keys.includes(key));
  const unit = value => Number.isFinite(value) && value >= 0 && value <= 1;

  function settings(value) {
    if (!record(value, ['stops', 'edge']) || !Array.isArray(value.stops) || !value.stops.length || value.stops.length > 32)
      throw new TypeError('Field bands need one to 32 color stops');
    let last = -1;
    const stops = Array.from(value.stops, stop => {
      if (!record(stop, ['at', 'color']) || !unit(stop.at) || stop.at <= last || stop.color === undefined)
        throw new RangeError('Field band stops need a color and strictly increasing thresholds in [0, 1]');
      last = stop.at;
      return { at: stop.at, color: stop.color };
    });
    const { edge } = value;
    if (edge !== undefined && (!record(edge, ['width', 'color']) || !unit(edge.width) || edge.width <= 0 ||
        edge.color === undefined || edge.width > (stops[1]?.at ?? 1) - stops[0].at + Number.EPSILON))
      throw new RangeError('The field band edge needs a color and a positive width inside the first band');
    return { stops, ...(edge && { edge: { width: edge.width, color: edge.color } }) };
  }

  function bind({ stops, edge }, color) {
    const entries = stops.map(({ at, color: swatch }) => ({ at, rgb: color(swatch) }));
    const rim = edge && { at: entries[0].at, rgb: color(edge.color) };
    const limit = rim && I.add(rim.at,edge.width);
    return {
      palette: (rim ? [...entries, rim] : entries).map(entry => entry.rgb),
      sample(value) {
        if (!Number.isFinite(value) || value < entries[0].at) return;
        if (rim && value < limit) return rim;
        for (let i = entries.length - 1; i > 0; i--) if (value >= entries[i].at) return entries[i];
        return entries[0];
      }
    };
  }
  return {settings,bind};
}

export function palette(I,load){
  let animatedBands;
  const bands=fieldBands(I);
  const object = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const unit = n => Number.isFinite(n) && n >= 0 && n <= 1;

  function swatch(value) {
    if (typeof value === 'string' && /^#[\da-f]{6}$/i.test(value))
      return [1, 3, 5].map(i => I.channel(parseInt(value.slice(i,i+2),16)));
    if (Array.isArray(value) && value.length === 3 && Array.from(value).every(unit)) return value.slice();
    throw new TypeError('Atmosphere palette needs hex or normalized RGB swatches');
  }

  const paletteBands = (...args)=>(animatedBands??=load('PaletteFields.animate')(({ settings, palette }, resolveColor) => {
    const bound = bands.bind({ ...settings,
      stops: settings.stops.map((stop,i)=>({ ...stop, color:palette[i] })) }, resolveColor);
    const stops = settings.stops.map(({ at }, i) => ({ at, rgb: bound.palette[i] }));
    if (settings.edge) {
      const { width } = settings.edge, first = stops[0];
      stops.unshift({ at: first.at, rgb: bound.palette.at(-1) });
      stops[1] = { ...first, at: I.add(first.at,width) };
    }
    return { sampleUnit:t=>bound.sample(t)?.rgb, stops };
  }, 'bands'))(...args);

  function compile(value, domains, resolveColor = swatch) {
    if (value === undefined || value === false) return null;
    if (!object(value) || Object.keys(value).some(key => !['source', 'domain', 'field', 'strength'].includes(key)))
      throw new TypeError('Atmosphere palette needs source, domain, field and optional strength');
    const { source = Object.keys(domains)[0], domain = domains[source], field, strength = 1 } = value;
    if (!Object.hasOwn(domains, source)) throw new RangeError('Atmosphere palette source must be ' + Object.keys(domains).join(', '));
    if (!Array.isArray(domain) || domain.length !== 2 || !Array.from(domain).every(Number.isFinite) ||
        !(domain[1] > domain[0]) || !Number.isFinite(domain[1] - domain[0]) || !object(field) || !unit(strength))
      throw new RangeError('Atmosphere palette needs an increasing finite domain, a field and strength in [0, 1]');
    const [low, high] = domain, span = I.subtract(high,low);
    let program;
    if (field.type === 'bands') {
      const { type, animation, ...definition } = field;
      const settings = bands.settings(definition);
      program = paletteBands({ settings, palette:settings.stops.map(stop=>stop.color), animation }, resolveColor);
    } else program = load('PaletteFields.ramp')(field, resolveColor);

    function bound(current) {
      const color = [0,0,0];
      const { stops, sampleUnit = t => current.sample(t,color) } = current;
      function apply(value, input, out = input, gain = strength) {
        const tint = gain && Number.isFinite(value) ? sampleUnit(I.normalized(value,low,span)) : undefined;
        for (let i = 0; i < 3; i++) out[i] = tint ? I.mix(input[i],tint[i],gain) : input[i];
        return out;
      }
      return { source, low, span, strength, stops, sampleUnit, apply };
    }
    return Object.freeze({ ...bound(program), ...(program.frame && { frame:time=>bound(program.frame(time)) }) });
  }

  return {compile,bands};
}
