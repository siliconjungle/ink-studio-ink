module StudioPortfieldVector;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
fn rad(x:f64)->f64 {return x*3.141592653589793f64/180f64;}
pub fn turn(x:f64,u:f64,v:f64,center:Bool)->List<f64> {
    let a=rad(n.remainder(x,360f64));
    let c=m.cos(a);
    let s=m.sin(a);
    if !center {return [c,s,-s,c,0f64,0f64];}
    return [c,s,-s,c,u-c*u+s*v,v-s*u-c*v];
}
pub fn skew(x:f64)->f64 {return m.tan(rad(n.remainder(x,180f64)));}
pub fn viewport(x:f64,y:f64,bw:f64,bh:f64,w:f64,h:f64,fit:Bool,slice:Bool,ax:f64,ay:f64)->List<f64> {
    let u=w/bw;
    let v=h/bh;
    let k=if slice {m.max(u,v)} else {m.min(u,v)};
    let a=if fit {k} else {u};
    let b=if fit {k} else {v};
    let dx=if fit {(w-bw*a)*ax} else {0f64};
    let dy=if fit {(h-bh*b)*ay} else {0f64};
    return [a,0f64,0f64,b,dx-x*a,dy-y*b];
}
pub fn add(x:f64,y:f64,a:f64,b:f64)->List<f64> {return [x+a,y+b];}
pub fn reflect(x:f64,y:f64,a:f64,b:f64)->List<f64> {return [2f64*x-a,2f64*y-b];}
pub fn paired(x:f64,y:f64,u:f64,v:f64,a:f64,b:f64,mirror:Bool)->List<f64> {
    let dx=x-u;
    let dy=y-v;
    let length=m.hypot(dx,dy);
    if !mirror && length==0f64 {return [];}
    let scale=if mirror {1f64} else {m.hypot(a-x,b-y)/length};
    return [x+dx*scale,y+dy*scale];
}
record Segment {kind:u32,x:f64,y:f64,}
record Handle {x:f64,y:f64,a:f64,b:f64,}
pub fn handles(rows:List<Segment>)->List<Handle> {
    var out:Buffer<Handle>=Buffer.empty();
    var p:g.UV=g.uv(0f64,0f64);
    var start:g.UV=p;
    for row in rows {
        let before=p;
        p=if row.kind==2 {start} else {g.uv(row.x,row.y)};
        if row.kind==1 {start=p;}
        out=out.push(Handle{x:p.x,y:p.y,a:before.x,b:before.y});
    }
    return out.freeze();
}
record Arc {center:g.UV,u:g.UV,v:g.UV,first:f64,delta:f64,}
pub fn arc(px:f64,py:f64,w:f64,h:f64,angle:f64,large:f64,sweep:f64,x:f64,y:f64)->Arc {
    let c=m.cos(rad(angle));
    let s=m.sin(rad(angle));
    let dx=(px-x)/2f64;
    let dy=(py-y)/2f64;
    let u=c*dx+s*dy;
    let v= -s*dx+c*dy;
    let scale=m.max(1f64,m.hypot(u/w,v/h));
    let rx=w*scale;
    let ry=h*scale;
    let up=u/rx;
    let vp=v/ry;
    let q=up*up+vp*vp;
    let gain=(if large==sweep {-1f64} else {1f64})*sqrt(m.max(0f64,1f64/q-1f64));
    let cx=gain*vp*rx;
    let cy= -gain*up*ry;
    let center=g.uv(c*cx-s*cy+(px+x)/2f64,s*cx+c*cy+(py+y)/2f64);
    let first=m.atan2((v-cy)/ry,(u-cx)/rx);
    let d=m.atan2((-v-cy)/ry,(-u-cx)/rx)-first;
    let tau=6.283185307179586f64;
    let span=if sweep==1f64 && d<0f64 {d+tau} else {if sweep==0f64 && d>0f64 {d-tau} else {d}};
    return Arc{center:center,u:g.uv(rx*c,rx*s),v:g.uv(-ry*s,ry*c),first:first,delta:span};
}
pub fn arcPoint(a:Arc,i:f64,steps:f64)->List<f64> {
    let t=a.first+a.delta*i/steps;
    let c=m.cos(t);
    let s=m.sin(t);
    return [a.center.x+a.u.x*c+a.v.x*s,a.center.y+a.u.y*c+a.v.y*s];
}
pub fn steps(d:f64,t:f64,x:f64,y:f64,u:f64,v:f64,a:f64,b:f64)->f64 {
    let reach=m.hypot(u-x,v-y)+m.hypot(a-x,b-y);
    return m.max(1f64,ceil(m.abs(d)*sqrt(reach/(8f64*t))));
}
fn mid(a:g.UV,b:g.UV)->g.UV {return g.uv((a.x+b.x)/2f64,(a.y+b.y)/2f64);}
fn distance(p:g.UV,a:g.UV,b:g.UV)->f64 {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    let len=dx*dx+dy*dy;
    let t=if len==0f64 {0f64} else {m.max(0f64,m.min(1f64,((p.x-a.x)*dx+(p.y-a.y)*dy)/len))};
    return m.hypot(p.x-a.x-t*dx,p.y-a.y-t*dy);
}
record Split {flat:Bool,left:List<g.UV>,right:List<g.UV>,}
pub fn subdivide(a:g.UV,b:g.UV,c:g.UV,d:g.UV,cubic:Bool,t:f64)->Split {
    if distance(b,a,d)<=t && (!cubic || distance(c,a,d)<=t) {return Split{flat:true,left:[],right:[]};}
    let ab=mid(a,b);
    let bc=mid(b,c);
    let cd=mid(c,d);
    if !cubic {
        let h=mid(ab,cd);
        return Split{flat:false,left:[a,ab,h],right:[h,cd,d]};
    }
    let e=mid(ab,bc);
    let f=mid(bc,cd);
    let p=mid(e,f);
    return Split{flat:false,left:[a,ab,e,p],right:[p,f,cd,d]};
}
pub fn boundary(x:f64,max:f64,s:f64)->f64 {return m.max(0f64,m.min(max,ceil(x*s-0.5f64)));}
record Span {lo:f64,hi:f64,}
pub fn spans(points:List<List<f64>>,columns:f64,s:f64,even:Bool)->List<Span> {
    var out:Buffer<Span>=Buffer.empty();
    var count:f64=0f64;
    var last:f64=0f64;
    for p in points {
        let x=boundary(p.at_or(0,0f64),columns,s);
        if count!=0f64 && (!even || n.remainder(count,2f64)!=0f64) && x>last {
            out=out.push(Span{lo:last,hi:x});
        }
        count=count+p.at_or(1,0f64);
        last=x;
    }
    return out.freeze();
}
