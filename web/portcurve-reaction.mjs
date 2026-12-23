const integer=(n,a,b)=>Number.isSafeInteger(n)&&n>=a&&n<=b;
const fraction=n=>Number.isFinite(n)&&n>=0&&n<=1;
function check(ok,message){if(!ok)throw new RangeError('Gray–Scott: '+message);}
const codes=text=>Array.from(text,c=>c.charCodeAt(0));

export function installReaction({ink,provide}){
  const I=ink('portcurve_reaction');
  function react(points,links,{steps=400,dt=1,du=.8,dv=.39,feed=.0367,kill=.0649,spots,initial,
    seed=0,maxWork=34000000}={},grid){
    if(!integer(steps,0,20000))throw new RangeError('Gray–Scott needs a bounded number of steps');
    const n=points.length;
    check(Array.isArray(links)&&links.length<=n*12&&fraction(dt)&&dt>0&&fraction(du)&&fraction(dv)&&
      [feed,kill].every(x=>fraction(x)||typeof x==='function')&&(grid||initial===undefined||typeof initial==='function')&&
      (spots===undefined||Array.isArray(spots)&&spots.length<=n&&spots.every(i=>integer(i,0,n-1)))&&
      Number.isSafeInteger(seed)&&integer(maxWork,1,85000000),
      'expected a bounded domain, seed and stable integration controls');
    const edges=grid?links:Array.from(links,link=>{
      check(Array.isArray(link)&&integer(link.length,2,3)&&integer(link[0],0,n-1)&&integer(link[1],0,n-1)&&
        link[0]!==link[1]&&(link[2]===undefined||Number.isFinite(link[2])&&link[2]>0&&link[2]<=1e6),
        'surface links need distinct indices and positive weights');
      const [a,b,weight=1]=link;
      return {a,b,weight};
    });
    const start=initial?{u:[],v:[]}:I.initial(grid?.width??n,grid?.height??1,!!grid,grid?.allowed??[],
      Array.from(new Set(spots??[])).filter(Number.isInteger),spots!==undefined,seed>>>0,
      codes(grid?'gray-scott-grid':'reaction-diffusion'));
    const controls={dt,du,dv,feed:[],kill:[]};
    for(const [i,p] of points.entries()){
      const f=typeof feed==='function'?feed(p,i):feed;
      const k=typeof kill==='function'?kill(p,i):kill;
      const pair=initial?(grid&&!grid.allowed[i]?[1,0]:initial(p,i)):null;
      check(fraction(f)&&fraction(k)&&(!initial||Array.isArray(pair)&&pair.length===2&&
        fraction(pair[0])&&fraction(pair[1])),'field values must be between zero and one');
      if(initial){start.u.push(pair[0]);start.v.push(pair[1]);}
      controls.feed.push(f);
      controls.kill.push(k);
    }
    const updates=steps*(n+2*edges.length);
    check(maxWork>=updates,'exceeds the integration budget');
    const {u,v}=steps?I.solve(start,edges,controls,steps):start;
    return Object.freeze({u:Float64Array.from(u),v:Float64Array.from(v),work:Object.freeze({steps,updates})});
  }
  function grayScottSurface(points,links,options={}){
    if(!Array.isArray(points)||!integer(points.length,1,180000)||
      !points.every(p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite)))
      throw Error('Surface reaction–diffusion needs finite XYZ samples');
    return react(points.map(p=>p.slice()),links,options);
  }
  function grayScottGrid({width,height,wrap=false,mask,...options}={}){
    if(!integer(width,3,512)||!integer(height,3,512)||width*height>180000)
      throw Error('Growth grid dimensions exceed the cell budget');
    if(typeof wrap!=='boolean'||mask!==undefined&&typeof mask!=='function')
      throw Error('Gray–Scott grid needs valid boundary rules');
    const points=I.gridPoints(width,height);
    const allowed=points.map(([x,z])=>!mask||!!mask(x,z));
    const links=I.gridLinks(width,height,wrap,allowed);
    const result=react(points,links,options,{width,height,allowed});
    return Object.freeze({width,height,...result,sample:(x,z)=>integer(x,0,width-1)&&integer(z,0,height-1)?
      {u:result.u[z*width+x],v:result.v[z*width+x]}:null});
  }
  provide('KIT.procedural.growth.grayScottGrid',grayScottGrid);
  provide('KIT.procedural.growth.grayScottSurface',grayScottSurface);
}
