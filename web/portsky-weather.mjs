import {xyz} from './geometry-values.mjs';

export function weather(I){
  const norm=p=>{
    const v=xyz(p),length=Math.hypot(...v)||1;
    return v.map(x=>I.divide(x,length));
  };
  return function fall(B,o){
    o=o||{};
    let state=I.seed(+(o.seed||61));
    const R=()=>I.randomValue(state=I.advance(state));
    const kind = o.kind || 'snow',
      top = o.top === undefined ? 7 : o.top,
      ground = o.ground || (() => 0),
      cols = o.cols || [3],
      rad = o.rad || 6,
      box = o.box || [-rad, rad, -rad, rad],
      size = o.size || (kind === 'rain' ? 0.012 : kind === 'leaf' ? 0.07 : 0.025),
      speed = o.speed || (kind === 'rain' ? 9 : kind === 'leaf' ? 0.9 : 0.6),
      sway = o.sway === undefined ? (kind === 'leaf' ? 0.35 : kind === 'snow' ? 0.12 : 0) : o.sway,
      wind = o.wind || [0, 0];
    const spatial = o.worldSpace === true && (kind === 'rain' || kind === 'snow');
    if (spatial && (!Number.isFinite(speed) || speed <= 0 || !Number.isFinite(top)))
      throw new RangeError('World precipitation needs finite height and positive fall speed');
    const first = B.count();
    let laid = 0;
    for (let i = 0; i < (o.n || 300); i++) {
      const x = I.mix(box[0],box[1],R()),
        z = I.mix(box[2],box[3],R());
      if (o.rad && Math.hypot(x, z) > rad) continue;
      const h = I.subtract(+top,+ground(x,z));
      if (h <= 0.1) continue;
      const col = B.P[cols[I.index(R(),cols.length)]],
        an =
          kind === 'rain'
            ? { k: 2, ph: R(), sp: I.speed(+speed,true,R()), rg: h, ex: 0, nd: true, wind: o.profile === true && !spatial }
            : { k: 15, ph: R(), sp: I.speed(+speed,false,R()), rg: h, ex: I.sway(+sway,R()), nd: true };
      if (kind === 'rain') {
        // a streak, slanted with the wind
        const ax = spatial || o.profile === true ? [0, -1, 0] : norm(I.rain(+wind[0],+wind[1],+speed));
        B.stick(x, top, z, ax, o.len || 0.09, size, col, 1.1, an);
      } else if (kind === 'leaf') {
        const nv=norm(I.leaf(R(),R()));
        B.disc(x, top, z, nv, size, I.multiply(+size,.2), col, 3, an);
      } else B.disc(x, top, z, [0, 0, 1], size, size, col, 2.2, an);
      laid++;
    }
    if (spatial || kind === 'snow') B.describePrecipitation(first, B.count(), o.profile === true, spatial);
    return laid;
  };
}
