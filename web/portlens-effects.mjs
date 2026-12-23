import {point} from './geometry-values.mjs';

// Keep callback calls lazy. Depth, owner and weight samplers can observe the
// exact order of reads, including rejected taps and early ends of sorted runs.
export function effects(I,F,load){
  return function render(node,input,w,h,layout,{weight,depth,group,time=0}){
    const {width:W,height:H,samples}=layout,l={w,h,width:W,height:H};
    const {type}=node,glow=type==='bloom'||type==='halation',outline=type==='outline';
    const sourceMask=node.maskMode!=='output',outputMask=node.maskMode!=='source';
    const packet=new Uint8Array(W*H*4);
    const bytes=(buffer,q)=>Array.from(buffer.slice(q,q+4));
    const read=(x,y)=>I.read(bytes(input,I.index(x,y,l)));
    const gate=(x,y)=>sourceMask?weight(x,y):1;
    function same(x,y,sx,sy,emission=false){
      if(!I.inside(sx,sy,l))return false;
      if(!I.same(depth(x,y),depth(sx,sy),emission,node.depthThreshold))return false;
      return emission||!node.protectObjects||group(x,y)===group(sx,sy);
    }
    function eligible(x,y,x0,y0){
      if(!same(x0,y0,x,y)||gate(x,y)<=0)return false;
      return I.eligible(read(x,y),...node.threshold);
    }
    function sort(i,j,x,y){
      const horizontal=node.axis==='x',site=horizontal?i:j;
      const [start,end]=I.run(site,horizontal?W:H,node.span,samples);
      const at=k=>horizontal?[I.coordinate(k,w,W),y]:[x,I.coordinate(k,h,H)];
      let left=site,right=site;
      while(left>start&&eligible(...at(left-1),...at(left)))left--;
      while(right+1<end&&eligible(...at(right+1),...at(right)))right++;
      const colors=Array.from({length:right-left+1},(_,k)=>read(...at(left+k)));
      return I.ranked(colors,site-left,!!node.descending);
    }
    function sample(i,j){
      const x=I.coordinate(i,w,W),y=I.coordinate(j,h,H),base=read(x,y);
      if(glow){
        const taps=[];
        for(let k=0;k<samples;k++){
          const {sx,sy,t}=F.glowSample(x,y,k,samples,node.radius,node.inner,type==='halation');
          if(same(x,y,sx,sy,true))taps.push({color:read(sx,sy),weight:gate(sx,sy),t});
        }
        return I.glow(taps,node.threshold,point(node.tint),samples,type==='bloom',node.intensity);
      }
      if(outline){
        const z=depth(x,y),g=group(x,y),weights=[];
        for(let k=0;k<Math.min(8,samples);k++){
          const {sx,sy}=F.outlineSample(x,y,k,samples,node.width);
          if(!I.inside(sx,sy,l))continue;
          const nz=depth(sx,sy),ng=group(sx,sy);
          const edge=I.edge(z,nz,g!==ng,!!node.protectObjects,node.depthThreshold,node.relativeDepth,node.side);
          if(edge.inner)weights.push(gate(x,y));
          if(edge.outer)weights.push(gate(sx,sy));
        }
        return I.outline(point(node.color),weights);
      }
      let result=base.slice();
      if(type==='chromatic'){
        for(const [ch,sign] of [[0,1],[2,-1]]){
          const sx=I.chromatic(x,w,node.center[0],node.radial,node.offset[0],sign);
          const sy=I.chromatic(y,h,node.center[1],node.radial,node.offset[1],sign);
          if(same(x,y,sx,sy)&&gate(sx,sy)>0)result[ch]=read(sx,sy)[ch];
        }
      }else if(type==='blocks'){
        const key=load('KIT.renderGraph.effects.hash')(I.key(x,y,...node.blockSize,time,node.rate,node.seed));
        const [sx,sy]=I.block(key,node.probability,x,y,...node.offset);
        if(sx!==undefined&&same(x,y,sx,sy)&&gate(sx,sy)>0)result=read(sx,sy);
      }else if(eligible(x,y,x,y))result=sort(i,j,x,y);
      return I.delta(base,result,gate(x,y));
    }
    for(let j=0;j<H;j++)for(let i=0;i<W;i++)packet.set(sample(i,j),(j*W+i)*4);
    const output=input.slice(),emission=glow||outline&&node.side!=='inner';
    for(let y=0;y<h;y++)for(let x=0;x<w;x++){
      const xx=x+.5,yy=y+.5,q=(y*w+x)*4;
      const amount=node.opacity*(outputMask?weight(xx,yy):1);
      if(!amount)continue;
      const rows=[];
      for(const tap of I.taps(xx,yy,l,node.budget.filter==='linear')){
        if(same(xx,yy,tap.x,tap.y,emission))rows.push({bytes:bytes(packet,tap.offset),weight:tap.weight});
      }
      const channels=I.reconstruct(bytes(input,q),rows,amount,type);
      for(let c=0;c<channels.length;c++)output[q+c]=channels[c];
    }
    return output;
  };
}
