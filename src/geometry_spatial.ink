module StudioGeometrySpatial;
import "rig.ink" as r;
import "geometry_math.ink" as m;

record Box { min:r.Point,max:r.Point, }
fn box(a:r.Point,b:r.Point)->Box { return Box{min:a,max:b}; }
fn lo(a:r.Point,b:r.Point)->r.Point { return r.point(r.min(a.x,b.x),r.min(a.y,b.y),r.min(a.z,b.z)); }
fn hi(a:r.Point,b:r.Point)->r.Point { return r.point(r.max(a.x,b.x),r.max(a.y,b.y),r.max(a.z,b.z)); }
fn below(a:r.Point,b:r.Point)->Bool { return a.x<=b.x && a.y<=b.y && a.z<=b.z; }
pub fn valid(b:Box)->Bool { return below(b.min,b.max); }
pub fn contains(b:Box,p:r.Point)->Bool { return below(b.min,p) && below(p,b.max); }
pub fn overlap(a:Box,b:Box)->Bool { return below(a.min,b.max) && below(b.min,a.max); }
pub fn include(a:Box,b:Box)->Box { return box(lo(a.min,b.min),hi(a.max,b.max)); }
pub fn expand(b:Box,value:f64)->Box {
    let delta=r.point(value,value,value);
    return box(r.sub(b.min,delta),r.add(b.max,delta));
}
pub fn boxOf(points:List<r.Point>)->Box {
    let first=points.at_or(0,r.zero());
    return foldl(points,box(first,first),fn(p)=>fn(b)=>include(b,box(p,p)));
}
pub fn enclose(boxes:List<Box>)->Box {
    let first=boxes.at_or(0,box(r.zero(),r.zero()));
    return foldl(boxes,first,fn(b)=>fn(out)=>include(out,b));
}
record Slab { near:f64,far:f64,hit:Bool, }
fn clip(incoming:Slab,min:f64,max:f64,pos:f64,direction:f64)->Slab {
    if m.abs(direction)<1e-8f64 {
        return Slab{..incoming,hit:incoming.hit && pos>=min && pos<=max};
    }
    let a=(min-pos)/direction;
    let b=(max-pos)/direction;
    let near=r.max(incoming.near,r.min(a,b));
    let far=r.min(incoming.far,r.max(a,b));
    return Slab{near:near,far:far,hit:incoming.hit && near<=far};
}
pub fn rayBox(b:Box,p:r.Point,v:r.Point,stop:f64)->Slab {
    let x=clip(Slab{near:0f64,far:stop,hit:true},b.min.x,b.max.x,p.x,v.x);
    let y=clip(x,b.min.y,b.max.y,p.y,v.y);
    return clip(y,b.min.z,b.max.z,p.z,v.z);
}

// Compose Z-Y-X Euler rotations before applying the local stretch.
pub fn local(t:r.Point,angles:r.Point,s:r.Point)->r.Transform {
    let x=m.rot(r.point(1f64,0f64,0f64),angles.x);
    let y=m.rot(r.point(0f64,1f64,0f64),angles.y);
    let z=m.rot(r.point(0f64,0f64,1f64),angles.z);
    let turn=r.multiply(z,r.multiply(y,x));
    return r.Transform{axes:r.multiply(turn,r.diagonal(s.x,s.y,s.z)),offset:t};
}
pub fn point(t:r.Transform,p:r.Point)->r.Point { return r.place(t,p); }
pub fn normal(t:r.Transform,n:r.Point)->r.Point { return m.unit(r.apply(r.transpose(m.inv(t.axes)),n)); }
pub fn inversePoint(t:r.Transform,p:r.Point)->r.Point { return r.apply(m.inv(t.axes),r.sub(p,t.offset)); }
pub fn combine(a:r.Transform,b:r.Transform)->r.Transform {
    return r.Transform{axes:r.multiply(a.axes,b.axes),offset:point(a,b.offset)};
}
pub fn bounds(t:r.Transform,b:Box)->Box {
    var out:Box=box(point(t,b.min),point(t,b.min));
    for i in 0..8 {
        let corner=r.point(if (i & 4)==0 { b.min.x } else { b.max.x },
            if (i & 2)==0 { b.min.y } else { b.max.y },if (i & 1)==0 { b.min.z } else { b.max.z });
        let p=point(t,corner);
        out=include(out,box(p,p));
    }
    return out;
}
pub fn distanceScale(matrix:r.Matrix)->f64 {
    let a=m.inv(matrix);
    let xy=m.abs(r.dot(a.x,a.y));
    let xz=m.abs(r.dot(a.x,a.z));
    let yz=m.abs(r.dot(a.y,a.z));
    let bound=r.max(r.dot(a.x,a.x)+xy+xz,r.max(r.dot(a.y,a.y)+xy+yz,r.dot(a.z,a.z)+xz+yz));
    return 1f64/sqrt(bound*(1f64+3.552713678800501e-15f64));
}

// Both the static and the refittable index use a median split. Sorting
// compares binary64 keys directly. Ties preserve input order after rank.
record Row { bounds:Box,rank:f64, }
record SortKey { value:f64,rank:f64,slot:u32, }
fn first(a:SortKey,b:SortKey)->Bool { return a.value<b.value || (a.value==b.value && a.rank<=b.rank); }
fn merge(keys:List<SortKey>,stride:u32)->List<SortKey> {
    let n=length(keys);
    var base:u32=0;
    var start:u32=0;
    var second:u32=stride;
    var pos:u32=0;
    var out:Buffer<SortKey>=Buffer.empty();
    for fallback in keys {
        if pos==base+2*stride {
            base=pos;
            start=base;
            second=base+stride;
        }
        let a=keys.at_or(start,fallback);
        let b=keys.at_or(second,fallback);
        let left=start<n && start<base+stride && (second>=n || second>=base+2*stride || first(a,b));
        if left { out=out.push(a);start=start+1; } else { out=out.push(b);second=second+1; }
        pos=pos+1;
    }
    return out.freeze();
}
fn order(keys:List<SortKey>)->List<u32> {
    let n=length(keys);
    var sorted:List<SortKey>=keys;
    var stride:u32=1;
    for i in 0..32 {
        if stride<n { sorted=merge(sorted,stride);stride=stride*2; }
    }
    return sorted.map(fn(k)=>k.slot);
}
fn centre(b:Box)->r.Point { return r.add(r.scale(b.min,0.5f64),r.scale(b.max,0.5f64)); }
fn along(p:r.Point,axis:u32)->f64 {
    if axis==0 { return p.x; }
    return if axis==1 { p.y } else { p.z };
}
fn key(row:Row,i:u32,axis:u32,live:Bool)->SortKey {
    let b=row.bounds;
    let p=if live { r.add(b.min,b.max) } else { centre(b) };
    return SortKey{value:along(p,axis),rank:row.rank,slot:i};
}
record Branch { bounds:Box,left:List<u32>,right:List<u32>, }
pub fn branch(rows:List<Row>,live:Bool)->Branch {
    let extent=enclose(rows.map(fn(row)=>row.bounds));
    let count=length(rows);
    if count<=choose(live,6,8) { return Branch{bounds:extent,left:[],right:[]}; }
    let b=if live { extent } else { boxOf(rows.map(fn(row)=>centre(row.bounds))) };
    let p=r.sub(b.max,b.min);
    let axis:u32=if p.x>=p.y && p.x>=p.z { 0 } else { if p.y>=p.z { 1 } else { 2 } };
    let sorted=order(rows.map_indexed(fn(i)=>fn(row)=>key(row,i,axis,live)));
    let middle=wrapping_shr(count,1);
    return Branch{bounds:extent,left:sorted.take(middle),right:sorted.drop(middle)};
}
pub fn measure(b:Box)->f64 {
    let p=r.sub(b.max,b.min);
    return p.x*p.y+p.y*p.z+p.z*p.x;
}
pub fn lowerBound(b:Box,p:r.Point)->f64 {
    let a=hi(r.sub(b.min,p),r.sub(p,b.max));
    let max=r.max(a.x,r.max(a.y,a.z));
    return if max<=0f64 { max } else { m.len(hi(a,r.zero())) };
}
pub fn outside(bound:f64,value:f64,p:r.Point)->Bool {
    let rounding=r.max(1f64,m.largest(p))*1e-12f64;
    return bound>value && bound-value>m.abs(bound)*1e-8f64+rounding;
}
pub fn update(changed:Bool,energy:f64,quality:f64,n:u32)->Bool {
    return changed || (energy>quality*3f64 && n>24);
}
pub fn nearest(candidate:f64,rank:f64,value:f64,present:Bool,prior:f64)->Bool {
    return candidate<value || (present && candidate==value && rank<prior);
}
pub fn cell(p:r.Point,size:f64)->r.Point {
    return r.point(floor(p.x/size),floor(p.y/size),floor(p.z/size));
}
record Range { scan:Bool,cells:List<r.Point>, }
pub fn grid(b:Box,size:f64,count:u32)->Range {
    let a=cell(b.min,size);
    let end=cell(b.max,size);
    let span=r.sub(end,a);
    let volume=(span.x+1f64)*(span.y+1f64)*(span.z+1f64);
    let cap=r.min(4096f64,r.max(32f64,f64_from_u32(count)));
    if m.largest(a)>9007199254740991f64 || m.largest(end)>9007199254740991f64 || volume>cap {
        return Range{scan:true,cells:[]};
    }
    if !below(a,end) { return Range{scan:false,cells:[]}; }
    let width=span.x+1f64;
    let sheet=width*(span.y+1f64);
    let steps=buffer_fill(m.unsigned(volume),0).freeze();
    let points=steps.map_indexed(fn(i)=>fn(unused)=>r.add(a,r.point(m.mod(f64_from_u32(i),width),
        floor(m.mod(f64_from_u32(i),sheet)/width),floor(f64_from_u32(i)/sheet))));
    return Range{scan:false,cells:points};
}
