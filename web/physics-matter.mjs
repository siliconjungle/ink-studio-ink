import {point,xyz,axes,rows} from './geometry-values.mjs';

const id=()=>[1,0,0,0,1,0,0,0,1];
const coordinates=n=>({x:point(n.x),q:point(n.q),m:n.m});
const cachePoint=(a,p)=>{a[0]=p.x;a[1]=p.y;a[2]=p.z;};

// The stage stores each symmetric covariance in six of the sixteen slots.
// Keep splat indices and backing buffers stable across every resize and pose.
export function splat(base,j){
  const x={x:base[j+4],y:base[j+5],z:base[j+6]};
  const y={x:x.y,y:base[j+8],z:base[j+9]};
  const z={x:x.z,y:y.z,z:base[j+10]};
  return {position:{x:base[j],y:base[j+1],z:base[j+2]},cov:{x,y,z}};
}
export function draw(st,i,{position,cov}){
  const j=i*16,a=st.D;
  a[j]=position.x;a[j+1]=position.y;a[j+2]=position.z;
  a[j+4]=cov.x.x;a[j+5]=cov.x.y;a[j+6]=cov.x.z;
  a[j+8]=cov.y.y;a[j+9]=cov.y.z;a[j+10]=cov.z.z;
  st.rows[i>>9]=1;
}

export function matter(I,random){
  function jelly(st,ids,options){
    const o=options||{},{stiff=.35,damp=2.2,squash=.6}=o;
    const cell=o.cell||.6,vmax=o.vmax||9,ground=o.ground;
    const nodes=[],index=new Map(),B=st.base;
    let accumulated=0;
    for(const i of ids){
      const j=i*16,k=[0,1,2].map(a=>Math.floor(B[j+a]/cell)),key=k.join(',');
      if(!index.has(key)){
        const node={k,ids:[],q:[0,0,0],m:0,x:[0,0,0],v:[0,0,0],A:id(),goal:[0,0,0],gw:0,pin:null};
        index.set(key,node);nodes.push(node);
      }
      const n=index.get(key);
      n.ids.push(i);n.m++;
      for(let a=0;a<3;a++)n.q[a]+=B[j+a];
      if(st.rig)st.rig.free[i]=1;
    }
    for(const n of nodes){n.q=n.q.map(a=>a*(1/n.m));n.x=n.q.slice();}
    const clusters=nodes.map(node=>{
      const [x,y,z]=node.k,near=[];
      for(let i=x-1;i<=x+1;i++)for(let j=y-1;j<=y+1;j++)for(let k=z-1;k<=z+1;k++){
        const neighbour=index.get([i,j,k].join(','));
        if(neighbour)near.push(neighbour);
      }
      return {near,node,rest:I.rest(near.map(coordinates)),rotation:axes(id())};
    });
    function step(h){
      for(const n of nodes){n.gw=0;n.goal.fill(0);}
      for(const c of clusters){
        const match=I.match_cluster(c.near.map(coordinates),c.rest,c.rotation,squash);
        c.rotation=match.rotation;
        c.node.A=rows(match.pose);
        for(let j=0;j<c.near.length;j++){
          const n=c.near[j],q=match.goals[j];
          n.gw++;n.goal[0]+=q.x;n.goal[1]+=q.y;n.goal[2]+=q.z;
        }
      }
      for(const n of nodes){
        if(n.pin){
          n.v=n.pin.map((a,i)=>(a-n.x[i])*(1/h));n.x=n.pin.slice();
          continue;
        }
        let next=I.integrate({x:point(n.x),v:point(n.v)},point(n.goal),n.gw,stiff,o.gravity||0,damp,vmax);
        if(ground)next=I.land(next,ground(next.x.x,next.x.z)+(o.thick||.1));
        cachePoint(n.x,next.x);cachePoint(n.v,next.v);
      }
    }
    return {nodes,
      poke(p,dir,strength,radius){
        for(const n of nodes)cachePoint(n.v,I.poke(point(n.x),point(n.v),point(p),point(dir),strength,radius||1.6));
      },
      pin(test){for(const n of nodes)n.pin=test(n.q)?n.q.slice():null;},
      move(target){for(const n of nodes)if(n.pin)n.pin=target(n.q);},
      update(dt){
        const h=1/120;
        accumulated=Math.min(accumulated+dt,.1);
        while(accumulated>=h){accumulated-=h;step(h);}
        for(const n of nodes){
          const matrix=axes(n.A),rest=point(n.q),pos=point(n.x);
          for(const i of n.ids)draw(st,i,I.transform(matrix,rest,pos,splat(B,i*16)));
        }
      }
    };
  }
  function sand(st,pool,options){
    const o=options||{},cell=o.cell||.16,ground=o.ground||(()=>0),slope=o.slope||1.6;
    const colors=st.W.pal.map(h=>((h>>16)&255)+(h&0xff00)+((h&255)<<16));
    const cols=new Map(),falling=[];
    function column(ix,iz){
      const key=ix+','+iz;
      if(!cols.has(key))cols.set(key,{ix,iz,g:[],base:ground((ix+.5)*cell,(iz+.5)*cell)});
      return cols.get(key);
    }
    const under=(x,z)=>column(Math.floor(x/cell),Math.floor(z/cell));
    const height=c=>c.base+c.g.length*cell*.8;
    function place(c,grain){
      c.g.push(grain);
      pool.put(st,grain.i,(c.ix+.5)*cell+grain.jx,height(c)-cell*.4,(c.iz+.5)*cell+grain.jz,cell*.62,grain.col,3);
    }
    const system={cols,count:0,heightAt:(x,z)=>height(under(x,z)),
      pour(p,n,palette,spread){
        const offset=()=> (random()-.5)*(spread||.3);
        for(let i=0;i<n;i++)falling.push({i:pool.take(),p:[p[0]+offset(),p[1]+random()*.3,p[2]+offset()],
          v:[(random()-.5)*.6,-1,(random()-.5)*.6],col:colors[palette[Math.floor(random()*palette.length)]],
          jx:(random()-.5)*cell*.5,jz:(random()-.5)*cell*.5});
        system.count+=n;
      },
      update(dt){
        for(let k=falling.length-1;k>=0;k--){
          const gr=falling[k],next=I.fall({x:point(gr.p),v:point(gr.v)},dt);
          cachePoint(gr.p,next.x);cachePoint(gr.v,next.v);
          const c=under(gr.p[0],gr.p[2]);
          if(gr.p[1]<=height(c)){
            falling.splice(k,1);place(c,gr);system.dirty=true;
          }else pool.put(st,gr.i,...gr.p,cell*.55,gr.col,3);
        }
        if(!system.dirty)return;
        let moved=false;
        for(let pass=0;pass<3;pass++)for(const c of Array.from(cols.values())){
          if(!c.g.length)continue;
          const {ix:x,iz:z}=c,neighbours=[column(x+1,z),column(x-1,z),column(x,z+1),column(x,z-1)];
          const target=I.sand_direction(height(c),neighbours.map(height),cell,slope);
          if(target!==4){place(neighbours[target],c.g.pop());moved=true;}
        }
        if(!moved&&!falling.length)system.dirty=false;
      }
    };
    return system;
  }
  return {jelly,sand};
}
