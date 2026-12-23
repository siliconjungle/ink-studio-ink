module StudioAuthorTiles;

import "js_math.ink" as math;
import "js_number.ink" as number;
import "js_vectors.ink" as vectors;

pub fn validId(codes:List<f64>)->Bool {
    if length(codes)==0 || length(codes)>64 {return false;}
    var first:Bool=true; var valid:Bool=true;
    for c in codes {
        if !(c>=97f64 && c<=122f64) && (first || !(c==45f64 || (c>=48f64 && c<=57f64))) {valid=false;}
        first=false;
    }
    return valid;
}
pub fn edge(x:f64)->Bool {return x>=1f64 && x<=2048f64 && x==floor(x);}
pub fn positive(x:f64)->Bool {return is_finite(x) && x>0f64;}
pub fn source(face:Bool,format:Bool,version:Bool)->Bool {return face && format && version;}
pub fn slots(a:f64,b:f64,c:f64)->Bool {
    return a>=0f64 && a<=3f64 && floor(a)==a && b>=0f64 && b<=3f64 && floor(b)==b &&
        c>=0f64 && c<=3f64 && floor(c)==c && a!=b && a!=c && b!=c;
}

// Clamp even a sub-texel interval to its midpoint before normalizing.
fn normalize(x:f64,first:f64,size:f64,count:f64)->f64 {
    return math.max(first,math.min(first+size-1f64,x))/math.max(1f64,count-1f64);
}
pub fn centers(lo:f64,hi:f64,first:f64,size:f64,count:f64)->List<f64> {
    let middle=(lo+hi-1f64)/2f64;
    return [normalize(math.min(lo,middle),first,size,count),normalize(math.max(hi-1f64,middle),first,size,count)];
}
pub fn endOf(x:f64,size:f64)->f64 {return x+size;}

// The corner order is bottom left, bottom right, top right, top left.
// Apply reflections before the clockwise quarter turns.
pub fn destination(i:u32,angle:f64,flipX:Bool,flipY:Bool)->u32 {
    let x=(i==1 || i==2)!=flipX;
    let y=(i<2)!=flipY;
    let slot:u32=if y {if x {1} else {0}} else {if x {2} else {3}};
    let turns:u32=if angle==90f64 {1} else {if angle==180f64 {2} else {if angle==270f64 {3} else {0}}};
    return (slot+4-turns) & 3;
}
fn x(p:List<f64>)->f64 {return vectors.atNumber(p,0);}
fn y(p:List<f64>)->f64 {return vectors.atNumber(p,1);}
pub fn bounds(points:List<List<f64>>)->List<f64> {
    let inf=f64_from_bits(9218868437227405312);
    var l:f64=inf; var t:f64=inf; var r:f64= -inf; var b:f64= -inf;
    for p in points {
        l=math.min(l,x(p)); t=math.min(t,y(p));
        r=math.max(r,x(p)); b=math.max(b,y(p));
    }
    return [l,t,r,b];
}
fn same(a:f64,b:f64)->Bool {return math.abs(a-b)<=1e-6f64;}
pub fn matches(a:List<f64>,b:List<f64>)->Bool {return same(x(a),x(b)) && same(y(a),y(b));}
fn snap(n:f64)->f64 {let i=number.round(n); return if same(n,i) {i} else {n};}
pub fn selection(l:f64,t:f64,r:f64,b:f64)->List<f64> {
    let left=floor(snap(l)); let top=floor(snap(t));
    return [left,top,ceil(snap(r))-left+1f64,ceil(snap(b))-top+1f64];
}
pub fn fits(a:f64,size:f64,limit:f64)->Bool {return a>=0f64 && size>0f64 && a+size<=limit;}
pub fn margins(l:f64,t:f64,r:f64,b:f64,left:f64,top:f64,w:f64,h:f64)->List<f64> {
    return [l-left,t-top,left+w-1f64-r,top+h-1f64-b];
}
pub fn contained(values:List<f64>)->Bool {
    var valid:Bool=true;
    for value in values {valid=valid && value>= -1e-6f64;}
    return valid;
}
pub fn inset(value:f64)->f64 {return if value<=1e-6f64 {0f64} else {value};}

// Separating axes for the sheet and each oriented triangle edge.
fn separated(points:List<List<f64>>,axis:u32,low:f64,high:f64)->Bool {
    var before:Bool=true; var after:Bool=true;
    for p in points {
        let v=vectors.atNumber(p,axis);
        before=before && v<low-1e-7f64;
        after=after && v>high+1e-7f64;
    }
    return before || after;
}
pub fn overlaps(points:List<List<f64>>,low:List<f64>,high:List<f64>)->Bool {
    return !separated(points,0,x(low),x(high)) && !separated(points,1,y(low),y(high));
}
pub fn touches(points:List<List<f64>>,low:List<f64>,high:List<f64>)->Bool {
    if !overlaps(points,low,high) {return false;}
    var i:u32=0; var hit:Bool=true;
    for p in points {
        let next=points.at_or(if i==2 {0} else {i+1},[]);
        let a=y(p)-y(next); let b=x(next)-x(p);
        let lo=a*(if a<0f64 {x(high)} else {x(low)})+b*(if b<0f64 {y(high)} else {y(low)});
        let hi=a*(if a<0f64 {x(low)} else {x(high)})+b*(if b<0f64 {y(low)} else {y(high)});
        let tolerance=1e-7f64*(math.abs(a)+math.abs(b));
        var lower:f64=f64_from_bits(9218868437227405312); var upper:f64= -lower;
        for q in points {
            let projection=a*x(q)+b*y(q);
            lower=math.min(lower,projection); upper=math.max(upper,projection);
        }
        hit=hit && upper>=lo-tolerance && lower<=hi+tolerance;
        i=if i==2 {0} else {i+1};
    }
    return hit;
}
