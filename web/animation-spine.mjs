import {point,rows,xyz} from './geometry-values.mjs';

const pack=({c,t,d,b})=>({c:point(c),t:point(t),d:point(d),b:point(b)});
const unpack=({c,t,d,b})=>({c:xyz(c),t:xyz(t),d:xyz(d),b:xyz(b)});

export function spine(I){
  return (ctrl,n,options)=>{
    const o=options||{},dense=I.dense(ctrl.map(point)).map(xyz);
    if(o.shape)o.shape(dense);
    const {arc,total:L,step:SL,c}=I.line(dense.map(point),n);
    const C=c.map(xyz),T=[],D=[],B=[],rad=o.rad||(()=>0.5);
    const sp={n,L,SL,C,T,D,B,rad,cur:{l:0,a:0,seg:-1},lenAt:i=>arc[Math.min(arc.length-1,(i-1)*24)]};
    for(let j=0;j<=n;j++){
      const t=xyz(I.direction(point(C[Math.max(0,j-1)]),point(C[Math.min(n,j+1)])));
      const r=o.back?o.back(j*SL,C[j],t):[0,1,0];
      const frame=I.back(point(t),point(r));
      T.push(t); D.push(xyz(frame.d)); B.push(xyz(frame.b));
    }
    const frameAt=i=>pack({c:C[i],t:T[i],d:D[i],b:B[i]});
    sp.frame=l=>{
      const q=I.segment(l,SL,n),i=Math.floor(q);
      return unpack(I.frame(frameAt(i),frameAt(i+1),q-i));
    };
    sp.at=(frame,r,a,back)=>xyz(I.at(pack(frame),r,a,back||0));
    // Preserve author callback order, including the segment in scope at bake time.
    sp.rings=(l0,l1,k,res,emit,keep,off)=>{
      const step=res*.8,cur=sp.cur;
      for(let m=Math.ceil(l0/step-.5);(m+.5)*step<l1;m++){
        const l=(m+.5)*step,f=sp.frame(l),r=rad(l)*k,count=I.ring_count(r,res),w=(off||0)*rad(l);
        cur.l=l; cur.seg=Math.round(l/SL);
        for(let q=m%2*.5;q<count;q++){
          const a=I.angle(q,count);
          if(keep&&!keep(l,a))continue;
          cur.a=a;
          const p=I.offset(point(sp.at(f,r,a)),point(f.d),w);
          emit(p.x,p.y,p.z);
        }
      }
      cur.seg=-1;
    };
    sp.skin=(surface,mat,options)=>{
      const o=options||{},k=o.k||1,out=[];
      for(let i=0;i<n;i+=8){
        const stop=Math.min(n,i+8),l0=i*SL,l1=stop*SL;
        if(o.where&&!o.where(l0,l1))continue;
        const pts=C.slice(i,stop+1).map((c,m)=>o.off?
          xyz(I.offset(point(c),point(D[i+m]),o.off*rad((i+m)*SL))):c);
        const part=surface.tube(pts,t=>rad(l0+t*(l1-l0))*k,0,mat,{tag:o.tag||'spine',ghost:o.ghost,res:o.res});
        part.spine=sp;
        part.sample=function(emit){sp.rings(l0,l1,k,this.res,emit,o.keep,o.off);};
        out.push(part);
      }
      return out;
    };
    sp.parts=(rig,prefix)=>{
      prefix=prefix||'s';
      const first=rig.part(prefix+0);
      for(let i=1;i<=n;i++)rig.part(prefix+i);
      sp.first=first;
      sp.loose=[];
      const before=rig.resolve;
      rig.resolve=solid=>{
        if(solid.spine!==sp)return before?before(solid):undefined;
        if(sp.cur.seg>=0)return first+sp.cur.seg;
        sp.pending=true;
        return first;
      };
      return first;
    };
    sp.settle=stage=>{
      const {base,rig,N}=stage,cnt=new Int32Array(rig.names.length);
      for(let i=0;i<N;i++)if(rig.bid[i]===sp.first){
        const k=i*16,p={x:base[k],y:base[k+1],z:base[k+2]};
        const radii=C.map((_,j)=>rad(j*SL));
        rig.bid[i]=sp.first+I.nearest(C.map(point),radii,p);
      }
      for(let i=0;i<N;i++)cnt[rig.bid[i]]++;
      for(let j=0;j<=n;j++)rig.list[sp.first+j]=new Int32Array(cnt[sp.first+j]);
      cnt.fill(0);
      for(let i=0;i<N;i++){
        const b=rig.bid[i];
        if(b>=sp.first&&b<=sp.first+n)rig.list[b][cnt[b]++]=i;
      }
    };
    const P=sp.P=C.map(p=>p.slice()),want=sp.want=new Float32Array((n+1)*3);
    sp.wish=(i,x,y,z)=>{want[i*3]=x;want[i*3+1]=y;want[i*3+2]=z;};
    sp.lay=(start,end)=>{
      const step=end>start?1:-1,points=[];
      for(let j=start;j!==end;){
        j+=step;
        points.push({x:want[j*3],y:want[j*3+1],z:want[j*3+2]});
      }
      const posed=I.lay(point(P[start]),points,SL);
      posed.forEach((p,i)=>{
        const dst=P[start+step*(i+1)];
        dst[0]=p.x;dst[1]=p.y;dst[2]=p.z;
      });
    };
    sp.drive=(rig,options)=>{
      const o=options||{};
      let last=T[n];
      for(let i=0;i<=n;i++){
        const t=I.drive(point(P[Math.max(0,i-1)]),point(P[Math.min(n,i+1)]),point(T[i]),
          !!o.twist,o.twist?o.twist(i):0,!!o.squash,o.squash?o.squash(i):1);
        rig.set(sp.first+i,rows(t.a),C[i],P[i]);
        last=xyz(t.t);
      }
      return last;
    };
    return sp;
  };
}
