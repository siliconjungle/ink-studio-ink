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
    const s=I.screen(pic.w,pic.h,o.px||pic.px||1,o.g||2);
    const {w,h,cols,rows}=s;
    const pal=I.palette(Array.from(o.pal||pic.palette||[0,0xffffff]));
    const settings={entries,pal,centers:A.circles.map(convert),radius:A.r,
      ink:o.ink===undefined?I.brightest(pal):o.ink>>>0,
      mode:o.colour==='mono'?2:o.colour==='ink'?1:0};
    const surface={pixels:Array.from(A.font.data),width:A.font.w,per:A.per};
    const Index=pal.length>256?Uint32Array:Uint8Array;
    const glyph=new Int32Array(cols*rows),fg=new Index(cols*rows),bg=new Index(cols*rows),lines=[];
    const rgb=new Uint8Array(w*h*3);
    const slice=(data,a,b)=>data.subarray?data.subarray(a,b):data.slice(a,b);
    // Stream source rows and output bands to bound temporary ABI allocations.
    const limit=Math.max(1,Math.floor(32768/Math.max(1,w)));
    for(let row=0;row<rows;row++){
      const {x:start,y:end}=I.stripRange(s,row,pic.h);
      const lo=start*pic.w,hi=end*pic.w;
      const cells=I.rowCells({w:pic.w,h:pic.h,start,
        rgb:Array.from(slice(pic.rgb,lo*3,hi*3)),
        detail:pic.detail?Array.from(slice(pic.detail,lo,hi),v=>+!!v):[]
      },s,settings,row);
      cells.forEach((cell,col)=>{
        const i=row*cols+col;
        glyph[i]=cell.glyph;
        fg[i]=cell.fg;
        bg[i]=cell.bg;
      });
      lines.push(cells.map(cell=>A.chars[cell.glyph]).join('').replace(/\s+$/,''));
      const {first,count}=I.rowScan(s,row);
      for(let j=0;j<count;j+=limit){
        const top=first+j,n=Math.min(limit,count-j);
        const band=I.render(surface,s,cells,pal,row,top,n);
        if(band.invalid)throw new TypeError("Cannot read properties of undefined (reading '0')");
        if(Number.isInteger(w)&&top+n<=h)rgb.set(band.bytes,top*w*3);
        else{
          // Fractional image dimensions preserve typed-array property semantics.
          let k=0;
          for(let y=top;y<top+n;y++)for(let x=0;x<w;x++){
            const at=(y*w+x)*3;
            for(let c=0;c<3;c++)rgb[at+c]=band.bytes[k++];
          }
        }
      }
    }
    return {w,h,rgb,cols,rows,text:lines.join('\n'),glyph,fg,bg};
  }
  provide('KIT.ascii.atlas',atlas);
  provide('KIT.ascii.draw',draw);
}
