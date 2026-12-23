module StudioGeometryDomain;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Grid {width:u32,height:u32,dx:f64,dz:f64,ox:f64,oz:f64,}
fn bounded(x:f64,min:f64,max:f64)->Bool {return is_finite(x)&&x>=min&&x<=max;}
pub fn valid(g:Grid)->Bool {
    return g.width>=1&&g.width<=768&&g.height>=1&&g.height<=768&&g.width*g.height<=220000&&
        bounded(g.dx,1e-5f64,1e4f64)&&bounded(g.dz,1e-5f64,1e4f64)&&
        bounded(g.ox,-1e7f64,1e7f64)&&bounded(g.oz,-1e7f64,1e7f64);
}
fn width(g:Grid)->f64 {return f64_from_u32(g.width);}
fn height(g:Grid)->f64 {return f64_from_u32(g.height);}
pub fn maximum(g:Grid)->p.UV {return p.uv(g.ox+g.dx*width(g),g.oz+g.dz*height(g));}
pub fn center(g:Grid,i:f64)->p.UV {
    return p.uv(g.ox+(number.remainder(i,width(g))+0.5f64)*g.dx,g.oz+(floor(i/width(g))+0.5f64)*g.dz);
}
pub fn centers(g:Grid,first:u32,n:u32)->List<p.UV> {
    return p.indices(n).map(fn(i)=>center(g,f64_from_u32(first+i)));
}
fn coordinates(g:Grid,x:f64,z:f64)->p.UV {return p.uv((x-g.ox)/g.dx,(z-g.oz)/g.dz);}
fn cell(g:Grid,q:p.UV)->p.UV {
    return p.uv(math.min(width(g)-1f64,floor(q.x)),math.min(height(g)-1f64,floor(q.y)));
}
// The first slot after the array is the shared outside sentinel.
fn slot(g:Grid,x:f64,z:f64)->u32 {
    if x<0f64||z<0f64||x>=width(g)||z>=height(g) {return g.width*g.height;}
    return m.unsigned(z)*g.width+m.unsigned(x);
}
pub fn address(g:Grid,x:f64,z:f64)->u32 {
    let hi=maximum(g);
    if !bounded(x,g.ox,hi.x)||!bounded(z,g.oz,hi.y) {return g.width*g.height;}
    let here=cell(g,coordinates(g,x,z));
    return slot(g,here.x,here.y);
}

record Axis {dir:f64,stride:f64,border:f64,margin:f64,}
record Boundary {index:u32,across:u32,along:u32,t:f64,}
record Scan {x:f64,z:f64,tx:f64,tz:f64,rows:Buffer<Boundary>,done:Bool,}
fn axis(start:f64,end:f64,spacing:f64,u:f64,i:f64)->Axis {
    let a=(end-start)/spacing;
    if a==0f64 {
        let inf=f64_from_bits(9218868437227405312);
        return Axis{dir:0f64,stride:inf,border:inf,margin:0f64};
    }
    let stride=1f64/m.abs(a);
    let border=(i+(if a>0f64 {1f64} else {0f64})-u)/a;
    let roundoff=8.881784197001252e-16f64*math.max(m.abs(start),m.abs(end))/spacing;
    let margin=math.max(1e-8f64,roundoff)*stride;
    return Axis{dir:if a>0f64 {1f64} else {-1f64},stride:stride,border:border,margin:margin};
}
fn advance(g:Grid,x:Axis,z:Axis,s:Scan)->Scan {
    let t=math.min(s.tx,s.tz);
    if t>1f64 {return Scan{..s,done:true};}
    let cx=s.tx<=t+1e-12f64;
    let cz=s.tz<=t+1e-12f64;
    let i=if cx {s.x+x.dir} else {s.x};
    let j=if cz {s.z+z.dir} else {s.z};
    let next=slot(g,i,j);
    let dx=if cx {x.margin} else {0f64};
    let dz=if cz {z.margin} else {0f64};
    let row=Boundary{index:next,across:if cx&&cz {slot(g,i,s.z)} else {next},
        along:if cx&&cz {slot(g,s.x,j)} else {next},t:math.max(0f64,t-math.max(dx,dz))};
    return Scan{x:i,z:j,tx:if cx {s.tx+x.stride} else {s.tx},tz:if cz {s.tz+z.stride} else {s.tz},
        rows:s.rows.push(row),done:next==g.width*g.height};
}
pub fn trace(g:Grid,x:f64,z:f64,qx:f64,qz:f64)->List<Boundary> {
    let uv=coordinates(g,x,z);
    let here=cell(g,uv);
    let ax=axis(x,qx,g.dx,uv.x,here.x);
    let az=axis(z,qz,g.dz,uv.y,here.y);
    let first=Scan{x:here.x,z:here.y,tx:ax.border,tz:az.border,rows:Buffer.empty(),done:false};
    let end=repeat_until(g.width+g.height+1,first,fn(s)=>s.done,fn(i)=>fn(s)=>advance(g,ax,az,s));
    return end.rows.freeze();
}

record Corner {index:u32,across:u32,along:u32,weight:f64,}
record Deposit {index:u32,value:f64,}
fn corner(g:Grid,base:p.UV,col:f64,row:f64,w:f64)->Corner {
    let index=slot(g,col,row);
    let diagonal=col!=base.x&&row!=base.y;
    return Corner{index:index,across:if diagonal {slot(g,col,base.y)} else {index},
        along:if diagonal {slot(g,base.x,row)} else {index},weight:w};
}
pub fn stencil(g:Grid,x:f64,z:f64)->List<Corner> {
    let q=coordinates(g,x,z);
    let base=cell(g,q);
    let u=m.clamp(q.x-0.5f64,0f64,width(g)-1f64);
    let v=m.clamp(q.y-0.5f64,0f64,height(g)-1f64);
    let a=floor(u);
    let b=floor(v);
    let c=math.min(a+1f64,width(g)-1f64);
    let d=math.min(b+1f64,height(g)-1f64);
    let fx=u-a;
    let fz=v-b;
    return [corner(g,base,a,b,(1f64-fx)*(1f64-fz)),corner(g,base,c,b,fx*(1f64-fz)),
        corner(g,base,a,d,(1f64-fx)*fz),corner(g,base,c,d,fx*fz)];
}
pub fn distribute(rows:List<Corner>,open:List<Bool>)->List<Deposit> {
    let ids=p.indices(length(rows)).filter(fn(i)=>open.at_or(i,false));
    let none=Corner{index:0,across:0,along:0,weight:0f64};
    let valid=ids.map(fn(i)=>rows.at_or(i,none)).filter(fn(v)=>v.weight>0f64);
    let total=foldl(valid,0f64,fn(v)=>fn(t)=>t+v.weight);
    return valid.map(fn(v)=>Deposit{index:v.index,value:v.weight/total});
}
pub fn sample(rows:List<Corner>,open:List<f64>,values:List<f64>)->f64 {
    let weights=rows.map_indexed(fn(i)=>fn(c)=>c.weight*open.at_or(i,0f64));
    let total=foldl(weights,0f64,fn(v)=>fn(t)=>t+v);
    if total==0f64 {return 0f64;}
    let terms=weights.map_indexed(fn(i)=>fn(w)=>w*values.at_or(i,0f64));
    return foldl(terms.drop(1),terms.at_or(0,0f64),fn(v)=>fn(t)=>t+v)/total;
}
