module StudioAuthorEdgeSettings;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "geometry_profile.ink" as seq;

record Settings {smooth:Option<Bool>,crease:Option<f64>,seam:Bool,layouts:List<u32>,}
fn boolean(v:j.Json)->Bool {return v==j.boolean(true) || v==j.boolean(false);}
fn key(n:u32)->String {return d.token(f64_from_u32(n));}
fn indexes()->List<u32> {return seq.indices(31).map(fn(i)=>i+1);}
fn valid(pair:j.Member)->Bool {
    let n=f64_from_decimal(pair.key).fold(fn(v)=>v,fn(e)=>0f64);
    return n>=1f64 && n<=31f64 && floor(n)==n && d.token(n)==pair.key && boolean(pair.value);
}
fn flags(row:j.Json)->Result<List<u32>,String> {
    if !d.has(row,"uvSeams") {return Ok([]);}
    let value=d.get(row,"uvSeams");
    if !d.object(value) || length(d.fields(value).filter(fn(p)=>!valid(p)))>0 {
        return Err("UV seam and pin flags need booleans on alternate layout numbers");
    }
    return Ok(indexes().filter(fn(i)=>d.get(value,key(i))==j.boolean(true)));
}
fn present(row:j.Json,k:String,edit:Bool)->Bool {return d.has(row,k) && (!edit || d.get(row,k)!=j.null());}
pub fn settings(row:j.Json,edit:Bool)->Result<Settings,String> {
    let layouts=flags(row)?;
    let smooth=d.get(row,"smooth");
    let crease=d.number(d.get(row,"crease"));
    let seam=d.get(row,"uvSeam");
    let hasSmooth=present(row,"smooth",edit);
    let hasCrease=present(row,"crease",edit);
    if (hasSmooth && !boolean(smooth)) || (hasCrease && !(crease>=0f64 && crease<=1f64)) ||
        (d.has(row,"uvSeam") && !boolean(seam)) {
        return Err("Edge smooth and UV seam need booleans and crease needs a weight in [0, 1]");
    }
    return Ok(Settings{smooth:if hasSmooth {Some(smooth==j.boolean(true))} else {None},
        crease:if hasCrease {Some(crease)} else {None},seam:seam==j.boolean(true),layouts:layouts});
}
pub fn fields(s:Settings)->List<j.Member> {
    let smooth:List<j.Member>=s.smooth.fold(fn(v)=>[d.member("smooth",j.boolean(v))],fn(u)=>[]);
    let crease:List<j.Member>=s.crease.fold(fn(v)=>[d.member("crease",j.number(if v==0f64 {"0"} else {d.token(v)}))],fn(u)=>[]);
    var result:List<j.Member>=smooth.concat(crease);
    if s.seam {result=result.concat([d.member("uvSeam",j.boolean(true))]);}
    if length(s.layouts)>0 {
        let data=j.object(s.layouts.map(fn(i)=>d.member(key(i),j.boolean(true))));
        result=result.concat([d.member("uvSeams",data)]);
    }
    return result;
}
