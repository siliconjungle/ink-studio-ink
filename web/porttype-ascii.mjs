const sets=['ascii','symbols','braille','blocks'];
const centers=[[1.55,1.95],[4.45,1.55],[1.55,4.25],[4.45,3.85],[1.55,6.55],[4.45,6.15]];
const convert=([x,y])=>({x,y,z:0});

export function installAscii({ink,provide,original}){
  const I=ink('porttype_ascii');
  let made;
  function atlas(){
    if(made)return made;
    const circles=centers.map(p=>p.slice());
    const {codes,pixels,table,counts,height}=I.atlas(circles.map(convert));
    const ranges={};
    let n=0;
    for(const [i,count] of counts.entries()){
      ranges[sets[i]]=[n,count];
      n+=count;
    }
    return made={font:{w:384,h:height,data:new Uint8Array(pixels)},per:64,glyphs:codes.length,
      chars:codes.map(c=>String.fromCodePoint(c)),table:{n,data:new Float32Array(table)},
      sets:ranges,SET:original('KIT.ascii.SET'),circles,r:1.75};
  }
  function draw(pic,o){
    o=o||{};
    const A=atlas(),set=A.sets[o.set||'ascii']||A.sets.ascii;
    const entries=I.entries(Array.from(A.table.data),A.table.n,...set);
    const g=Math.max(1,o.g||2),px=o.px||pic.px||1;
    const colors=o.pal||pic.palette||[0,0xffffff],pal=I.palette(Array.from(colors));
    const inkIndex=o.ink===undefined?I.brightest(pal):o.ink>>>0;
    const mode=o.colour==='mono'?2:o.colour==='ink'?1:0;
    const w=pic.w*px,h=pic.h*px,cw=g*6,ch=g*8,cols=Math.ceil(w/cw),rows=Math.ceil(h/ch);
    const dx=cw/px,dy=ch/px,circles=A.circles.map(convert);
    const at=({x,y})=>{
      const i=I.address(x,y,pic.w,pic.h);
      return I.rgb(pic.rgb[i],pic.rgb[i+1],pic.rgb[i+2]);
    };
    const Index=pal.length>256?Uint32Array:Uint8Array;
    const glyph=new Int32Array(cols*rows),fg=new Index(cols*rows),bg=new Index(cols*rows),lines=[];
    for(let row=0;row<rows;row++){
      let line='';
      for(let col=0;col<cols;col++){
        const x0=col*dx,y0=row*dy;
        let cell=I.cell(circles.map(c=>I.average(I.offsets(x0,y0,dx,dy,c,A.r).map(at))));
        if(pic.detail&&I.sparse(cell)){
          const lights=[],points=[];
          const right=Math.min(pic.w,Math.ceil(x0+dx-.5)),bottom=Math.min(pic.h,Math.ceil(y0+dy-.5));
          for(let y=Math.ceil(y0-.5);y<bottom;y++)for(let x=Math.ceil(x0-.5);x<right;x++){
            if(!pic.detail[y*pic.w+x])continue;
            lights.push(at({x,y}));
            points.push({x:(x+.5-x0)*6/dx,y:(y+.5-y0)*8/dy,z:0});
          }
          if(lights.length)cell=I.highlight(cell,lights,points,circles);
        }
        const result=I.selectGlyph(cell,entries,pal,col,row,mode,inkIndex);
        const i=row*cols+col;
        glyph[i]=result.glyph;
        fg[i]=result.fg;
        bg[i]=result.bg;
        line+=A.chars[result.glyph];
      }
      lines.push(line.replace(/\s+$/,''));
    }
    const rgb=new Uint8Array(w*h*3);
    const bytes=pal.map(({x,y,z})=>Uint8Array.of(x*255+.5,y*255+.5,z*255+.5));
    for(let y=0;y<h;y++)for(let x=0;x<w;x++){
      const col=x/cw|0,row=y/ch|0,q=row*cols+col;
      const pos=I.pixel(glyph[q],x-col*cw,y-row*ch,g,A.per,A.font.w);
      const color=bytes[A.font.data[pos]>127?fg[q]:bg[q]],i=(y*w+x)*3;
      rgb[i]=color[0];rgb[i+1]=color[1];rgb[i+2]=color[2];
    }
    return {w,h,rgb,cols,rows,text:lines.join('\n'),glyph,fg,bg};
  }
  provide('KIT.ascii.atlas',atlas);
  provide('KIT.ascii.draw',draw,{partial:true});
}
