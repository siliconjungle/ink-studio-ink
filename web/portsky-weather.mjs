export function weather(I){
  return function fall(B,o){
    o=o||{};
    let state=I.seed(+(o.seed||61));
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
      const {x,z,state:next,outside}=I.candidate(state,[+box[0],+box[1],+box[2],+box[3]],!!o.rad,+rad);
      state=next;
      if(outside)continue;
      const h=I.subtract(+top,+ground(x,z));
      if(h<=.1)continue;
      const rain=kind==='rain',leaf=kind==='leaf',upright=spatial||o.profile===true;
      const d=I.drop(state,cols.length,rain?'rain':leaf?'leaf':'snow',+speed,rain?0:+sway,
        rain&&!upright?+wind[0]:0,rain&&!upright?+wind[1]:0,upright);
      state=d.state;
      const col=B.P[cols[d.color]];
      const an={k:rain?2:15,ph:d.phase,sp:d.velocity,rg:h,ex:d.extent,nd:true,...(rain&&{wind:o.profile===true&&!spatial})};
      if(rain)B.stick(x,top,z,d.axis,o.len||.09,size,col,1.1,an);
      else B.disc(x,top,z,d.axis,size,leaf?I.multiply(+size,.2):size,col,leaf?3:2.2,an);
      laid++;
    }
    if (spatial || kind === 'snow') B.describePrecipitation(first, B.count(), o.profile === true, spatial);
    return laid;
  };
}
