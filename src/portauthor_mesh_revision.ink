module StudioAuthorMeshRevision;
import "portauthor_document.ink" as d;
import "portauthor_topology.ink" as t;
import "portauthor_records.ink" as chars;
import "portmesh_core.ink" as k;
import "scene_revisions.ink" as enc;

// Emit the stored polygon order, never render-triangle or material order.
// Hash a row at a time to avoid building the whole JSON string.
record Digest {count:u32,value:k.Revision,}
fn append(h:Digest,codes:List<u32>)->Digest {
    return Digest{count:h.count+length(codes),value:k.revisionChunk(codes,h.value)};
}
fn consume(s:String,i:u32,h:Digest)->Digest {
    let c=chars.byteAt(s,i);
    if c<128 {return append(h,[c]);}
    if c<192 {return h;}
    if c<224 {return append(h,[(c-192)*64+chars.tail(s,i+1)]);}
    let low=chars.tail(s,i+1)*64+chars.tail(s,i+2);
    if c<240 {return append(h,[(c-224)*4096+low]);}
    let v=(c-240)*262144+low*64+chars.tail(s,i+3)-65536;
    return append(h,[55296+quot_or(v,1024,0),56320+rem_or(v,1024,0)]);
}
fn add(h:Digest,text:String)->Digest {
    return repeat_until(string_byte_len(text),h,fn(q)=>false,fn(i)=>fn(q)=>consume(text,i,q));
}
fn quote(s:String)->String {return enc.str(d.quoted(s));}
fn number(n:f64)->String {return if n==0f64 {"0"} else {d.token(n)};}
fn vertex(v:t.Vertex)->String {
    let p=v.position;
    return enc.cat(["{\"id\":",quote(v.id),",\"position\":",enc.array([number(p.x),number(p.y),number(p.z)]),"}"]);
}
fn layouts(values:List<u32>)->String {
    if length(values)==0 {return "";}
    var s:String=",\"uvSeams\":{";
    var comma:String="";
    for n in values {
        s=enc.cat([s,comma,quote(number(f64_from_u32(n))),":true"]);
        comma=",";
    }
    return string_concat(s,"}");
}
fn edge(e:t.Edge)->String {
    let smooth=e.smooth.fold(fn(v)=>if v {",\"smooth\":true"} else {",\"smooth\":false"},fn(u)=>"");
    let crease=e.crease.fold(fn(v)=>string_concat(",\"crease\":",number(v)),fn(u)=>"");
    return enc.cat(["{\"id\":",quote(e.id),smooth,crease,if e.seam {",\"uvSeam\":true"} else {""},
        layouts(e.uvSeams),",\"vertices\":",d.slot(e.a,e.b),"}"]);
}
fn corner(c:t.Corner)->String {
    return enc.cat(["{\"id\":",quote(c.id),",\"vertex\":",quote(c.vertex),",\"uv\":",enc.array([number(c.uv.x),number(c.uv.y)]),
        if c.pinned {",\"uvPinned\":true}"} else {"}"}]);
}
fn face(f:t.Face)->String {
    let corners=enc.array(f.corners.map(fn(c)=>corner(c)));
    return enc.cat(["{\"id\":",quote(f.id),",\"material\":",quote(f.material),",\"corners\":",corners,"}"]);
}
fn hash(m:t.Mesh)->Digest {
    let start=Digest{count:0,value:k.Revision{first:2166136261,second:2654435769}};
    var h:Digest=add(start,enc.cat(["{\"format\":\"ink-studio/mesh-topology\",\"version\":1,\"id\":",quote(m.id),",\"vertices\":["]));
    var comma:String="";
    for v in m.vertices {h=add(h,string_concat(comma,vertex(v))); comma=",";}
    h=add(h,"],\"edges\":[");
    comma="";
    for e in m.edges {h=add(h,string_concat(comma,edge(e))); comma=",";}
    h=add(h,"],\"faces\":[");
    comma="";
    for f in m.faces {h=add(h,string_concat(comma,face(f))); comma=",";}
    return add(h,"]}");
}
pub fn revision(m:t.Mesh)->String {
    let h=hash(m);
    return enc.cat([enc.base36(h.count),"-",enc.base36(h.value.first),"-",enc.base36(h.value.second)]);
}
