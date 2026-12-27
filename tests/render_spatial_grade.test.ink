module Studio.RenderSpatialGradeTest;
import "../src/render_spatial_grade.ink" as s;
import "../src/rig.ink" as r;
import "std:json" as json;

// Original rendering/spatial-grade.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn bounds()->s.Bounds {return s.Bounds{min:r.point(-1f64,1f64,0f64),max:r.point(3f64,4f64,4f64),size:r.point(2f64,3f64,2f64)};}
fn paint(name:String,p:r.Point)->f64 {
    if name=="mud" {return (p.x+p.y-p.z)/5f64;}
    if name=="sky" {return p.z/4f64;}
    if name=="sun" {return p.y/4f64;}
    return p.x/2f64;
}
fn grade()->Option<s.Grade> {
    return s.bake(bounds(),["mud","sky","sun","glow"],fn(name,p)=>paint(name,p)).fold(fn(g)=>Some(g),fn(e)=>None);
}
fn test_original_bytes()->Bool {
    let bytes:List<u32>=[26,64,96,0,128,64,96,255,77,64,159,0,179,64,159,255,128,64,223,0,230,64,223,255,
        0,191,96,0,26,191,96,255,0,191,159,0,77,191,159,255,26,191,223,0,128,191,223,255];
    return grade().fold(fn(g)=>g.bytes==bytes,fn(u)=>false);
}
fn sample(c:s.Context,p:r.Point)->s.Probe {return s.probe(c,"spatial-grade",p);}
fn matches(q:s.Probe,values:List<f64>)->Bool {
    return q.reply.status=="ok" && q.reply.value.map(fn(v)=>v.name)==["mud","sky","sun","glow"] &&
        q.reply.value.map(fn(v)=>v.amount)==values;
}
fn test_probe()->Bool {
    let c=s.context(grade());
    let p=r.point(0.6f64,1.9f64,1.8f64);
    let first=sample(c,p);
    let second=sample(first.next,p);
    return matches(first,[0.20301176470588234f64,0.45019607843137255f64,0.47529411764705876f64,0.30000000000000004f64]) &&
        first.reply==second.reply && matches(sample(second.next,r.point(1f64,2.5f64,2f64)),[0.3264705882352941f64,0.5f64,0.6235294117647059f64,0.5f64]);
}
fn test_edges()->Bool {
    let c=s.context(grade());
    return matches(sample(c,bounds().min),[0.10196078431372549f64,0.25098039215686274f64,0.3764705882352941f64,0f64]) &&
        matches(sample(c,bounds().max),[0.5019607843137255f64,0.7490196078431373f64,0.8745098039215686f64,1f64]) &&
        matches(sample(c,r.point(3.01f64,3f64,4f64)),[0f64,0f64,0f64,0f64]);
}
fn test_mask()->Bool {
    let g=grade();
    let m=s.mask("glow");
    return s.channel(g,m)==3f64 && s.channel(None,m)== -1f64 && s.channel(g,s.mask("missing"))== -1f64 &&
        s.channel(g,s.Mask{..m,range:true})== -1f64 && s.channel(g,s.Mask{..m,invert:true})== -1f64 &&
        s.channel(g,s.Mask{..m,path:["glow","sky"]})== -1f64 && s.channel(g,s.Mask{..m,space:"local"})== -1f64;
}
fn prior(q:s.Query)->Option<s.Reply> {
    let status=json.as_text(q.args).fold(fn(v)=>v,fn(e)=>"?");
    return Some(s.Reply{status:status,value:[s.Value{name:q.name,amount:q.point.x}]});
}
fn test_query_dispatch()->Bool {
    let q=s.Query{name:"river",point:r.point(5f64,6f64,7f64),args:json.text("prior")};
    let cached=sample(s.context(grade()),bounds().min);
    let other=s.probeWith(cached.next,q,fn(v)=>prior(v));
    let missing=s.probeWith(s.context(None),s.Query{..q,name:"spatial-grade"},fn(v)=>prior(v));
    let local=s.probeWith(other.next,s.Query{..q,name:"spatial-grade",point:bounds().min},fn(v)=>prior(v));
    return other.reply.status=="prior" && other.reply.value==[s.Value{name:"river",amount:5f64}] &&
        other.next.last==cached.next.last && local.reply==cached.reply && missing.reply.status=="prior" &&
        s.probe(cached.next,"river",r.zero()).reply.status=="absent" && sample(s.context(None),r.zero()).reply.status=="absent";
}
fn test_replace_volume()->Bool {
    let small=s.Bounds{..bounds(),size:r.point(1f64,1f64,1f64)};
    let a=sample(s.context(grade()),bounds().min);
    let changed:Option<s.Grade>=s.bake(small,["sky"],fn(n,p)=>0.5f64).fold(fn(g)=>Some(g),fn(e)=>None);
    let b=sample(s.context(changed),bounds().min);
    return a.reply!=b.reply && b.reply.value==[s.Value{name:"sky",amount:0.5019607843137255f64}] &&
        changed.fold(fn(g)=>g.bytes==[128,0,0,0],fn(u)=>false);
}
fn bad(b:s.Bounds,names:List<String>)->Bool {
    return s.bake(b,names,fn(n,p)=>0f64).fold(fn(g)=>false,fn(e)=>e=="Expected a bounded grade volume and one to four named samplers");
}
fn test_invalid()->Bool {
    let b=bounds();
    return bad(b,[]) && bad(b,["a","b","c","d","e"]) && bad(b,["a","a"]) && bad(s.Bounds{..b,max:b.min},["a"]) &&
        bad(s.Bounds{..b,size:r.point(1f64,65f64,1f64)},["a"]) && bad(s.Bounds{..b,size:r.point(1f64,1f64,0.5f64)},["a"]) &&
        s.bake(b,["a","b"],fn(n,p)=>if n=="a" {0f64} else {f64_from_bits(9218868437227405312)})
            .fold(fn(g)=>false,fn(e)=>e=="Non-finite spatial grade sample");
}
