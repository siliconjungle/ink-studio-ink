import {numberValue} from './numeric-values.mjs';

export function phases(I, freeze) {
  const check = (ok, why) => { if (!ok) throw Error(why); };
  const range = (ok, why) => { if (!ok) throw new RangeError('Phase change: ' + why); };
  const record = obj => obj !== null && typeof obj === 'object' && !Array.isArray(obj);
  const state = ({liquid, ice, heat, exchange = 0}) => ({liquid, ice, heat, exchange});
  const finite = (value, min, max) => Number.isFinite(value) && value >= min && value <= max;
  const pair = (value, valid) => Array.isArray(value) && value.length === 2 && Array.from(value).every(valid);
  const keys = (value, allowed) => record(value) && Object.keys(value).every(key => allowed.includes(key));
  const channels = ['liquid', 'ice', 'heat'];

  return function prepare(config, { size, cell, origin, profile, dt, ground, absoluteZero, maxTemperature }) {
    const [width, height] = [size[0], size[2]], count = width * height, firstId = size.reduce((a, b) => a * b);
    const { material, layer = 0, waterline = origin[1] + layer * cell, initial = [], closed = [],
      meltingPoint = 0, latentHeat, liquidCapacity = 3, leveling = 1, current = [0, 0],
      climate = [], depositSpread = 2, liquidColor = 0x55aeb8 } = config;
    const { mass, capacity } = profile;
    const spec = I.spec(mass, capacity, Number(latentHeat), Number(meltingPoint), absoluteZero, maxTemperature,
      Number(liquidCapacity), Number(dt), Number(leveling), Number(current?.[0]), Number(current?.[1]));
    const {latent, degrees: latentDegrees, maxHeat} = spec;
    check([width,height].every(v => Number.isSafeInteger(v) && finite(v,1,768)) && count <= 220000 &&
      finite(cell,1e-5,10000) && [origin[0],origin[2]].every(v => finite(v,-1e7,1e7)),
      'Motion grids need finite XZ dimensions and spacing');
    const grid = {width, height, layer, cell, ox:origin[0], oz:origin[2], waterline, spread:depositSpread};
    const index = at => pair(at, Number.isSafeInteger) && at[0] >= 0 && at[0] < width && at[1] >= 0 && at[1] < height ?
      at[0] + at[1] * width : -1;
    const lattice = i => I.lattice(grid, i);
    const cellY = origin[1] + layer * cell;
    check(keys(config, ['material', 'layer', 'waterline', 'initial', 'closed', 'meltingPoint', 'latentHeat',
      'liquidCapacity', 'leveling', 'current', 'climate', 'depositSpread', 'liquidColor']) &&
      Number.isSafeInteger(layer) && layer >= 0 && layer < size[1] && cellY >= ground - cell * 1e-7 &&
      finite(waterline, ground, origin[1] + cell * size[1]) &&
      finite(meltingPoint, absoluteZero + 1, maxTemperature - 1) &&
      finite(latentDegrees, 1e-6, 1e4) && finite(liquidCapacity, 1, 16) && finite(leveling, 0, 100) &&
      pair(current, v => finite(v, -100, 100)) && Number.isSafeInteger(depositSpread) &&
      depositSpread >= 0 && depositSpread <= 4 && Number.isSafeInteger(liquidColor) && finite(liquidColor, 0, 0xffffff),
    'Invalid material phase lattice, transport or thermodynamics');
    check(Array.isArray(closed) && closed.length < count && Array.from(closed).every(at => index(at) >= 0),
      'Material phase barriers need bounded XZ addresses');
    const blocked = new Set(closed.map(index));
    check(Array.isArray(climate) && climate.length <= 64 && Array.from(climate).every(zone =>
      keys(zone, ['min', 'max', 'temperature', 'rate']) &&
      pair(zone.min, Number.isFinite) && pair(zone.max, Number.isFinite) && zone.min.every((v, i) => v < zone.max[i]) &&
      finite(zone.temperature, absoluteZero, maxTemperature) && finite(zone.rate, 0, 100)),
    'Material phase climate needs bounded rectangles, temperatures and rates');
    const layout = I.layout(grid, spec, [...blocked], climate), {sites} = layout;

    check(Array.isArray(initial) && initial.length <= count, 'Material phase initial field exceeds its grid');
    function buffers() {
      return Object.fromEntries(channels.map(name => [name, Array(count).fill(0)]));
    }
    const field = buffers(), occupied = new Set();
    for (const row of initial) {
      check(keys(row, ['at', 'liquid', 'ice', 'temperature']), 'Invalid initial material phase cell');
      const { at, liquid = 0, ice = 0, temperature = meltingPoint } = row, i = index(at);
      check(i >= 0 && !blocked.has(i) && !occupied.has(i) && finite(liquid, 0, liquidCapacity) &&
        finite(ice, 0, 1) && finite(temperature, absoluteZero, maxTemperature), 'Invalid initial material phase contents');
      occupied.add(i);
      field.liquid[i] = liquid;
      field.ice[i] = ice;
      field.heat[i] = I.initialHeat(spec, temperature, liquid, ice);
    }
    const start = freeze({ ...field, nextId: firstId, exchange: 0 });

    range(finite(spec.dt,1e-5,1), 'expected bounded channels, rules, timestep, and work limits');
    range(finite(maxHeat,1e-6,1e6), 'invalid capacity, diffusion, or initial value for heat');
    range(sites.length, 'the mask needs at least one open cell');
    function advance(field, ctx) {
      range(Number.isFinite(ctx.time - ctx.dt), 'expected external channel buffers and a finite clock');
      for (const name of channels) {
        const data = field[name];
        range((Array.isArray(data) || ArrayBuffer.isView(data)) && data.length === count,
          'buffer must match the grid for ' + name);
        range(data.every((v,i) => blocked.has(i) ? v === 0 : name === 'ice' ? finite(v,0,1) : Number.isFinite(v)),
          'buffer exceeds its capacity or contains a blocked cell for ' + name);
      }
      const input = state(field);
      for (const name of channels) if (ArrayBuffer.isView(input[name])) input[name] = Array.from(input[name]);
      const {liquid, ice, heat, exchange} = I.advance(layout, input, ctx.dt);
      return {liquid, ice, heat, nextId:field.nextId, exchange};
    }

    function extract(field, i) {
      const id = field.nextId, result = I.extract(spec, field.liquid[i], field.ice[i], field.heat[i], id);
      field.ice[i] = numberValue(result.ice);
      field.heat[i] = numberValue(result.heat);
      check(id < Number.MAX_SAFE_INTEGER, 'Material phase parcel IDs exhausted');
      field.nextId = result.nextId;
      return {id, material, phase:true, energy:numberValue(result.energy), wetness:0};
    }

    const meltEnergy = I.meltEnergy(spec);
    function deposit(field, [x, , z], energy) {
      const result = I.deposit(layout, state(field), x, z, energy);
      if (!result.at.length) return null;
      field.liquid[result.index] = result.liquid;
      field.heat[result.index] = numberValue(result.heat);
      return result.at;
    }

    function validate(field) {
      check(keys(field, [...channels, 'nextId', 'exchange']) && Number.isSafeInteger(field.nextId) &&
        field.nextId >= firstId && Number.isFinite(field.exchange) &&
        channels.every(name => Array.isArray(field[name]) && field[name].length === count), 'Invalid saved material phase field');
      const input = state(field);
      for (const name of channels) input[name] = Array.from(input[name], v => typeof v === 'number' ? v : NaN);
      const error = I.invalid(layout, input);
      check(!error, 'Invalid saved phase mass or heat at cell ' + (error - 1));
    }

    return { start, material, meltingPoint, meltEnergy, latent, latentDegrees, firstId, mass, liquidColor, sites, lattice, advance, extract, deposit,
      totals: field => I.totals(layout, state(field)), rows: field => I.rows(layout, state(field)), validate,
      warm: (point, temp, dt) => I.warm(climate, point[0], point[2], temp, dt, capacity) };
  };
}
