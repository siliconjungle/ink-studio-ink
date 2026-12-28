module Studio.SceneRevisions;
import "scene_sections.ink" as sec;
import "scene_mesh.ink" as mesh;
import "scene_shapes.ink" as shapes;
import "geometry_profile.ink" as p;
import "geometry_curve.ink" as curve;
import "portscene_services.ink" as service;
import "rig.ink" as r;

// Section and topology revisions use ordered JSON, ASCII identifiers and
// two FNV accumulators, as in P.sectionMeshes and K.meshTopology.
record Attachment {id:String,section:String,u:f64,}
record Source {
    id:String,kind:String,options:sec.Options,ids:List<String>,anchors:List<Attachment>,
    frames:List<curve.Frame>,closed:Bool,loft:List<sec.Loft>,loops:List<List<p.UV>>,origin:r.Point,
}
pub fn source(kind:String,o:sec.Options)->Source {
    return Source{id:kind,kind:kind,options:o,ids:[],anchors:[],frames:[],closed:false,loft:[],loops:[],origin:r.zero()};
}
fn nameChar(c:u32)->Bool {
    return (c>=65&&c<=90)||(c>=97&&c<=122)||(c>=48&&c<=57)||c==95||c==46||c==45;
}
fn name(s:String)->Bool {
    let n=string_byte_len(s);
    return n>0&&n<=96&&foldl(p.indices(n),true,fn(i)=>fn(b)=>b&&nameChar(shapes.byte(s,i)));
}
fn cat(parts:List<String>)->String {return foldl(parts,"",fn(v)=>fn(s)=>string_concat(s,v));}
fn str(s:String)->String {return cat(["\"",s,"\""]);}
fn num(v:f64)->String {return if v==0f64 {"0"} else {mesh.text(v)};}
fn index(v:u32)->String {return num(f64_from_u32(v));}
fn bool(v:Bool)->String {return if v {"true"} else {"false"};}
fn array(items:List<String>)->String {
    let content=foldl(items,"",fn(v)=>fn(s)=>if s=="" {v} else {cat([s,",",v])});
    return cat(["[",content,"]"]);
}
fn vec(q:r.Point)->String {return array([num(q.x),num(q.y),num(q.z)]);}
fn uv(q:p.UV)->String {return array([num(q.x),num(q.y)]);}
fn base36(n:u32)->String {
    var digits:String="";
    var v:u32=n;
    for i in p.indices(7) {
        if v>0||i==0 {
            let k:u32=rem_or(v,36,0);
            digits=string_concat(string_slice("0123456789abcdefghijklmnopqrstuvwxyz",k,k+1).fold(fn(s)=>s,fn(u)=>""),digits);
            v=quot_or(v,36,0);
        }
    }
    return digits;
}
record Hash {n:u32,h:service.Digest,}
fn start()->Hash {return Hash{n:0,h:service.Digest{first:2166136261,second:2654435769}};}
fn add(h:Hash,s:String)->Hash {
    let n=string_byte_len(s);
    let bytes=p.indices(n).map(fn(i)=>shapes.byte(s,i));
    return Hash{n:h.n+n,h:service.sectionDigest(bytes,h.h)};
}
fn result(h:Hash)->String {return cat([base36(h.n),"-",base36(h.h.first),"-",base36(h.h.second)]);}
fn next(h:Hash,i:u32,s:String)->Hash {return add(if i==0 {h} else {add(h,",")},s);}
fn entry(src:Source,i:u32)->String {return src.ids.at_or(i,cat(["section-",index(i)]));}
fn vertex(src:Source,i:u32,j:u32)->String {return cat(["ring/",entry(src,i),"/",index(j)]);}
fn material(src:Source,i:u32)->String {
    return sec.setting(src.options,i).material.fold(fn(m)=>m.name,fn(u)=>src.options.material.name);
}
fn sweepRow(src:Source,f:curve.Frame,i:u32)->String {
    let o=src.options;
    let row=sec.setting(o,i);
    return cat(["\"position\":",vec(f.p),",\"right\":",vec(f.binormal),",\"up\":",vec(f.normal),
        ",\"w\":",num(row.width.fold(fn(x)=>x,fn(u)=>o.profile.w)),",\"h\":",num(row.height.fold(fn(x)=>x,fn(u)=>o.profile.h)),
        ",\"roll\":",num(row.roll.fold(fn(x)=>x,fn(u)=>service.roll(o.twist,f.t)))]);
}
fn loftRow(row:sec.Loft)->String {
    return cat(["\"y\":",num(row.y),",\"profile\":",array(row.profile.map(fn(v)=>uv(v))),",\"center\":",uv(row.center),
        ",\"scale\":",num(row.scale),",\"roll\":",num(row.roll)]);
}
fn rows(src:Source)->List<String> {
    if src.kind=="sweep" {return src.frames.map_indexed(fn(i)=>fn(f)=>sweepRow(src,f,i));}
    if src.kind=="loft" {return src.loft.map(fn(l)=>loftRow(l));}
    var out:Buffer<String>=Buffer.empty();
    for loop in src.loops {
        for q in loop {out=out.push(cat(["\"y\":",num(q.y),",\"radius\":",num(q.x)]));}
    }
    return out.freeze();
}
fn extra(src:Source)->String {
    let q=src.options.profile;
    if src.kind=="sweep" {return cat([",\"profile\":{\"shape\":",str(q.shape),",\"fold\":",num(q.fold),",\"cup\":",num(q.cup),",\"round\":",num(q.round),"}"]);}
    if src.kind=="loft" {return "";}
    var offset:u32=0;
    var loops:List<String>=[];
    for loop in src.loops {
        loops=loops.concat([array(p.indices(length(loop)).map(fn(i)=>str(entry(src,offset+i))))]);
        offset=offset+length(loop);
    }
    return cat([",\"origin\":",vec(src.origin),",\"loops\":",array(loops)]);
}
fn attachment(a:Attachment)->String {return cat(["{\"id\":",str(a.id),",\"section\":",str(a.section),",\"u\":",num(a.u),"}"]);}
pub fn revision(input:Source)->String {
    let src=normalize(input);
    let o=src.options;
    let caps=o.caps.fold(fn(v)=>v,fn(u)=>src.kind!="revolve"&&!src.closed);
    let head=cat(["{\"format\":\"ink-studio/section-mesh\",\"version\":1,\"id\":",str(src.id),",\"kind\":",str(src.kind),
        ",\"sides\":",index(o.sides),",\"closed\":",bool(src.closed),",\"caps\":",bool(caps),",\"sections\":["]);
    var h:Hash=add(start(),head);
    var i:u32=0;
    for row in rows(src) {
        let s=cat(["{\"id\":",str(entry(src,i)),",\"material\":",str(material(src,i)),",\"crease\":",num(sec.setting(o,i).crease),",",row,"}"]);
        h=next(h,i,s);
        i=i+1;
    }
    let cap=o.capMaterial.fold(fn(v)=>cat([",\"capMaterial\":",str(v.name)]),fn(u)=>"");
    h=add(h,cat(["],\"profileCreases\":",array(o.creases.sort().map(fn(k)=>index(k))),cap,extra(src),",\"attachments\":["]));
    i=0;
    for a in src.anchors {h=next(h,i,attachment(a));i=i+1;}
    return result(add(h,"]}"));
}
fn less(a:String,b:String)->Bool {
    var k:u32=0;
    for i in p.indices(string_byte_len(a)) {
        if k==i&&i<string_byte_len(b)&&shapes.byte(a,i)==shapes.byte(b,i) {k=k+1;}
    }
    return k<string_byte_len(b)&&(k==string_byte_len(a)||shapes.byte(a,k)<shapes.byte(b,k));
}
fn edgeId(a:String,b:String)->String {
    return cat(["edge/",if less(a,b) {array([str(a),str(b)])} else {array([str(b),str(a)])}]);
}
fn faceId(src:Source,f:sec.Face,i:u32)->String {
    let key=entry(src,f.row);
    if f.cap {return cat(["cap/",key]);}
    let part=if src.kind=="loft" {if rem_or(i,2,0)==0 {"/a"} else {"/b"}} else {""};
    return cat(["band/",key,"/",index(f.column),part]);
}
fn face(src:Source,c:sec.Cage,f:sec.Face,i:u32)->String {
    let id=faceId(src,f,i);
    let mat=c.materials.at_or(f.material,src.options.material).name;
    var out:Buffer<String>=Buffer.empty();
    for v in f.corners {
        let key=vertex(src,v.row,v.column);
        out=out.push(cat(["{\"id\":",str(cat([id,"/",key])),",\"vertex\":",str(key),",\"uv\":",array(v.uv.map(fn(x)=>num(x))),"}"]));
    }
    return cat(["{\"id\":",str(id),",\"material\":",str(mat),",\"corners\":",array(out.freeze()),"}"]);
}
fn seamRow(src:Source,i:u32)->Bool {
    var n:u32=0;
    var found:Bool=false;
    for loop in src.loops {found=found||n==i;n=n+length(loop);}
    return found;
}
fn edge(src:Source,c:sec.Cage,a:service.Corner,b:service.Corner)->String {
    let x=vertex(src,a.row,a.column);
    let y=vertex(src,b.row,b.column);
    let ordered=less(x,y);
    let e=if ordered {x} else {y};
    let f=if ordered {y} else {x};
    let id=cat(["\"edge/[\\\"",e,"\\\",\\\"",f,"\\\"]\""]);
    let pole=c.rows.at_or(a.row,service.Station{pole:false,crease:0f64}).pole;
    let j=if pole {b.column} else {a.column};
    let along=a.row!=b.row&&(a.column==b.column||pole||c.rows.at_or(b.row,service.Station{pole:false,crease:0f64}).pole);
    let cap=src.options.caps.fold(fn(v)=>v,fn(u)=>src.kind!="revolve"&&!src.closed)&&(a.row==0||a.row+1==length(c.rows));
    let seam=if a.row==b.row {cap||(src.closed&&a.row==0)||seamRow(src,a.row)} else {along&&j==0};
    let crease=if a.row==b.row {if cap {1f64} else {sec.setting(src.options,a.row).crease}} else {if along&&c.creases.at_or(j,false) {1f64} else {0f64}};
    let hard=if crease>0f64 {cat([",\"smooth\":false,\"crease\":",num(crease)])} else {""};
    return cat(["{\"id\":",id,hard,if seam {",\"uvSeam\":true"} else {""},",\"vertices\":",array([str(e),str(f)]),"}"]);
}
fn edgeHash(src:Source,c:sec.Cage,h:Hash)->Hash {
    var seen:Map<u32,Bool>=Map.empty();
    var state:Hash=h;
    var n:u32=0;
    for f in c.faces {
        let first=f.corners.at_or(0,sec.blank());
        var i:u32=0;
        for a in f.corners {
            i=i+1;
            let b=f.corners.at_or(i,first);
            let x=sec.id(c,a);
            let y=sec.id(c,b);
            let key=if x<y {x*32768+y} else {y*32768+x};
            if !seen.get_or(key,false) {
                state=next(state,n,edge(src,c,a,b));
                seen=seen.set(key,true);
                n=n+1;
            }
        }
    }
    return state;
}
pub fn meshRevision(input:Source,c:sec.Cage)->String {
    let src=normalize(input);
    var h:Hash=add(start(),cat(["{\"format\":\"ink-studio/mesh-topology\",\"version\":1,\"id\":",str(src.id),",\"vertices\":["]));
    var n:u32=0;
    var row:u32=0;
    for ring in c.rings {
        var j:u32=0;
        for v in ring {
            h=next(h,n,cat(["{\"id\":",str(vertex(src,row,j)),",\"position\":",vec(v),"}"]));
            j=j+1;
            n=n+1;
        }
        row=row+1;
    }
    h=edgeHash(src,c,add(h,"],\"edges\":["));
    h=add(h,"],\"faces\":[");
    n=0;
    for f in c.faces {h=next(h,n,face(src,c,f,n));n=n+1;}
    return result(add(h,"],\"shading\":{\"smooth\":true,\"weighting\":\"area-angle\"}}"));
}

// The prepared document keeps the generated cage separate from an editable
// one. A later local edit applies the generated delta to the editable ring.
record Anchor {id:String,section:String,u:f64,point:r.Point,vertices:List<String>,weights:List<f64>,before:r.Point,displacement:f64,}
record Document {source:Source,base:sec.Cage,cage:sec.Cage,revision:String,meshRevision:String,attachments:List<Anchor>,}
record Request {revision:Option<String>,meshRevision:Option<String>,candidate:Source,}
record Patch {document:Document,changedSections:List<String>,changedVertices:List<String>,changedCreases:List<String>,
    reboundFaces:List<String>,dirtyFaces:List<String>,reusedFaces:u32,}
fn columns(src:Source)->List<f64> {
    return service.columns([src.options.sides].concat(src.loft.map(fn(l)=>length(l.profile))));
}
fn locate(src:Source,s:String,n:u32)->u32 {
    return foldl(p.indices(n),n,fn(i)=>fn(old)=>if entry(src,i)==s {i} else {old});
}
fn sample(src:Source,c:sec.Cage,cols:List<f64>,a:Attachment)->Result<Anchor,String> {
    let i=locate(src,a.section,length(c.rings));
    if i>=length(c.rings)||!(a.u>=0f64&&a.u<=1f64) {return Err("Expected an existing section and unit perimeter position");}
    let ring=c.rings.at_or(i,[]);
    let pole=length(ring)==1;
    if !pole&&length(ring)!=length(cols) {return Err("Missing attachment vertices");}
    return interpolate(src,a,ring,cols,pole,i);
}
fn interpolate(src:Source,a:Attachment,ring:List<r.Point>,cols:List<f64>,pole:Bool,i:u32)->Result<Anchor,String> {
    let part=service.segment(cols,length(cols),a.u);
    let pos=if pole {ring.at_or(0,r.zero())} else {service.anchorPosition(ring.at_or(part.first,r.zero()),ring.at_or(part.second,r.zero()),part.t)};
    let ids=if pole {[vertex(src,i,0)]} else {[vertex(src,i,part.first),vertex(src,i,part.second)]};
    return Ok(Anchor{id:a.id,section:a.section,u:a.u,point:pos,vertices:ids,weights:if pole {[1f64]} else {part.weights},
        before:pos,displacement:0f64});
}
pub fn anchor(doc:Document,location:Attachment)->Result<Anchor,String> {
    return sample(doc.source,doc.cage,columns(doc.source),location);
}
fn attachments(src:Source,c:sec.Cage)->Result<List<Anchor>,String> {
    if length(src.anchors)>4096 {return Err("Too many section attachments");}
    let cols=columns(src);
    var out:Buffer<Anchor>=Buffer.empty();
    var error:Bool=false;
    var names:Map<u32,List<String>>=Map.empty();
    for a in src.anchors {
        let key=add(start(),a.id).h.first;
        let ids=names.get_or(key,[]);
        error=error||!name(a.id)||foldl(ids,false,fn(id)=>fn(v)=>v||id==a.id);
        names=names.set(key,ids.concat([a.id]));
        let q=sample(src,c,cols,a);
        error=error||q.fold(fn(v)=>false,fn(e)=>true);
        let fallback=Anchor{id:"",section:"",u:0f64,point:r.zero(),vertices:[],weights:[],before:r.zero(),displacement:0f64};
        out=out.push(q.fold(fn(v)=>v,fn(e)=>fallback));
    }
    if error {return Err("Invalid or duplicate section attachment");}
    return Ok(out.freeze());
}
fn sweep(src:Source)->Result<sec.Cage,String> {
    let o=src.options;
    let caps=o.caps.fold(fn(v)=>v,fn(u)=>!src.closed);
    let paths=src.frames.map(fn(f)=>f.p);
    if length(paths)<2||length(paths)>256||(src.closed&&length(paths)<3)||!service.distinctStations(paths,src.closed) {return Err("Invalid sweep stations");}
    if o.sides<3||o.sides>128||!sec.valid(o)||(caps&&src.closed)||(!caps&&o.capMaterial!=None) {return Err("Invalid sampling or cap settings");}
    if !foldl(src.frames,true,fn(f)=>fn(ok)=>ok&&service.frameValid(f.binormal,f.normal)&&mesh.vector(f.p)) {return Err("Invalid retained frame");}
    let cols=columns(src);
    let rings=src.frames.map_indexed(fn(i)=>fn(f)=>sec.ring(f,o,cols,i));
    return sec.straight(rings,cols,o,caps,src.closed,false,1f64,false);
}
fn build(src:Source)->Result<sec.Cage,String> {
    if src.kind=="sweep"&&length(src.loft)==0&&length(src.loops)==0 {return sweep(src);}
    if src.closed||length(src.frames)!=0 {return Err("Expected a sweep source");}
    if src.kind=="loft"&&length(src.loops)==0 {return sec.loftCage(src.loft,None,src.options);}
    if src.kind=="revolve"&&length(src.loft)==0 {return sec.revolveCage(src.loops,src.origin,src.options);}
    return Err("Expected a sweep, loft or revolve source");
}
fn normalize(src:Source)->Source {
    if src.kind!="revolve" {return src;}
    let loops=src.loops.map(fn(loop)=>sec.trimLoop(loop));
    if length(src.ids)>0 {return Source{..src,loops:loops};}
    var ids:Buffer<String>=Buffer.empty();
    var i:u32=0;
    for loop in loops {
        for j in p.indices(length(loop)) {ids=ids.push(cat(["section-",index(i),"-",index(j)]));}
        i=i+1;
    }
    return Source{..src,loops:loops,ids:ids.freeze()};
}
fn validate(src:Source,c:sec.Cage)->Bool {
    let n=length(c.rings);
    if !name(src.id)||(length(src.ids)!=0&&length(src.ids)!=n) {return false;}
    var ok:Bool=src.options.capMaterial.fold(fn(m)=>name(m.name),fn(u)=>true);
    for i in p.indices(n) {
        let id=entry(src,i);
        ok=ok&&name(id)&&name(material(src,i))&&(length(src.ids)==0||locate(src,id,n)==i);
    }
    return ok;
}
fn retain(src:Source,base:sec.Cage,actual:sec.Cage)->Result<Document,String> {
    if !validate(src,base) {return Err("Invalid or duplicate section name");}
    let anchors=attachments(src,actual)?;
    return Ok(Document{source:src,base:base,cage:actual,revision:revision(src),meshRevision:meshRevision(src,actual),attachments:anchors});
}
pub fn compile(input:Source)->Result<Document,String> {
    let src=normalize(input);
    let c=build(src)?;
    return retain(src,c,c);
}
pub fn authored(doc:Document,rings:List<List<r.Point>>)->Result<Document,String> {
    if rings.map(fn(v)=>length(v))!=doc.base.rings.map(fn(v)=>length(v)) {return Err("Editable ring connectivity changed");}
    if !foldl(rings,true,fn(row)=>fn(ok)=>ok&&foldl(row,true,fn(v)=>fn(b)=>b&&mesh.vector(v))) {return Err("Nonfinite editable vertex");}
    return retain(doc.source,doc.base,sec.Cage{..doc.cage,rings:rings});
}
fn compatible(a:Source,b:Source)->Bool {
    if a.kind!=b.kind||a.id!=b.id||a.ids!=b.ids||a.closed!=b.closed||a.anchors!=b.anchors||a.origin!=b.origin {return false;}
    if sec.Options{..a.options,rows:[]}!=sec.Options{..b.options,rows:[]} {return false;}
    if length(a.frames)!=length(b.frames)||length(a.loft)!=length(b.loft)||length(a.loops)!=length(b.loops) {return false;}
    return matching(a,b);
}
fn matching(a:Source,b:Source)->Bool {
    if a.kind=="loft" {
        let before=a.loft.map(fn(l)=>length(l.profile));
        let after=b.loft.map(fn(l)=>length(l.profile));
        let signs=a.loft.map(fn(l)=>service.sectionArea(l.profile,length(l.profile))>0f64);
        return before==after&&signs==b.loft.map(fn(l)=>service.sectionArea(l.profile,length(l.profile))>0f64);
    }
    if a.kind=="revolve" {
        let poles=a.loops.map(fn(loop)=>loop.map(fn(v)=>v.x==0f64));
        return poles==b.loops.map(fn(loop)=>loop.map(fn(v)=>v.x==0f64))&&service.meridians(a.loops)==service.meridians(b.loops);
    }
    return true;
}
record Changes {rings:List<List<r.Point>>,vertices:List<String>,edges:List<String>,sections:List<String>,dirty:List<Bool>,}
fn rim(src:Source,c:sec.Cage,i:u32)->Bool {
    return src.options.caps.fold(fn(v)=>v,fn(u)=>src.kind!="revolve"&&!src.closed)&&(i==0||i+1==length(c.rows));
}
fn moved(a:r.Point,b:r.Point,v:r.Point)->r.Point {
    if a==b {return v;}
    return if a==v {b} else {service.movedVertex(v,b,a)};
}
record RingChange {points:List<r.Point>,vertices:List<String>,edges:List<String>,dirty:List<Bool>,changed:Bool,}
fn moveRing(doc:Document,src:Source,c:sec.Cage,i:u32)->RingChange {
    let base=doc.base.rings.at_or(i,[]);
    let actual=doc.cage.rings.at_or(i,[]);
    let generated=c.rings.at_or(i,[]);
    let crease=sec.setting(doc.source.options,i).crease!=sec.setting(src.options,i).crease;
    let points=generated.map_indexed(fn(j)=>fn(v)=>moved(base.at_or(j,v),v,actual.at_or(j,v)));
    let hard=crease&&length(generated)>1&&!rim(src,c,i);
    let edges=if hard {p.indices(c.sides).map(fn(j)=>edgeId(vertex(src,i,j),vertex(src,i,rem_or(j+1,c.sides,0))))} else {[]};
    var vertices:Buffer<String>=Buffer.empty();
    var dirty:Buffer<Bool>=Buffer.empty();
    for j in p.indices(c.sides) {
        let delta=base.at_or(j,r.zero())!=generated.at_or(j,r.zero());
        if delta {vertices=vertices.push(vertex(src,i,j));}
        dirty=dirty.push(delta||hard);
    }
    return RingChange{points:points,vertices:vertices.freeze(),edges:edges,dirty:dirty.freeze(),
        changed:crease||material(doc.source,i)!=material(src,i)};
}
fn move(doc:Document,src:Source,c:sec.Cage)->Changes {
    let old=rows(doc.source);
    let latest=rows(src);
    let all=p.indices(length(c.rows)).map(fn(i)=>moveRing(doc,src,c,i));
    var vertices:Buffer<String>=Buffer.empty();
    var edges:Buffer<String>=Buffer.empty();
    var changed:Buffer<String>=Buffer.empty();
    var dirty:Buffer<Bool>=Buffer.empty();
    var i:u32=0;
    for row in all {
        if row.changed||old.at_or(i,"")!=latest.at_or(i,"") {changed=changed.push(entry(src,i));}
        for v in row.vertices {vertices=vertices.push(v);}
        for e in row.edges {edges=edges.push(e);}
        for d in row.dirty {dirty=dirty.push(d);}
        i=i+1;
    }
    return Changes{rings:all.map(fn(q)=>q.points),vertices:vertices.freeze(),edges:edges.freeze(),sections:changed.freeze(),dirty:dirty.freeze()};
}
fn displaced(now:Anchor,old:Anchor)->Anchor {
    return Anchor{..now,before:old.point,displacement:service.stationDistance(now.point,old.point)};
}
fn report(doc:Document,next:Document,changes:Changes)->Patch {
    let c=next.cage;
    let src=next.source;
    var dirty:Buffer<String>=Buffer.empty();
    var rebound:Buffer<String>=Buffer.empty();
    var count:u32=0;
    var i:u32=0;
    for f in c.faces {
        let rebind=(!f.cap||src.options.capMaterial==None)&&material(src,f.row)!=material(doc.source,f.row);
        if rebind {rebound=rebound.push(faceId(src,f,i));}
        if rebind||foldl(f.corners,false,fn(v)=>fn(b)=>b||changes.dirty.at_or(sec.id(c,v),false)) {
            dirty=dirty.push(faceId(src,f,i));
            count=count+1;
        }
        i=i+1;
    }
    let anchors=next.attachments.map_indexed(fn(k)=>fn(a)=>displaced(a,doc.attachments.at_or(k,a)));
    return Patch{document:Document{..next,attachments:anchors},changedSections:changes.sections,changedVertices:changes.vertices,
        changedCreases:changes.edges,reboundFaces:rebound.freeze(),dirtyFaces:dirty.freeze(),reusedFaces:length(c.faces)-count};
}
// The typed request carries the merged section rows. Source topology,
// winding, poles, labels and attachment identities must remain unchanged.
pub fn plan(doc:Document,request:Request)->Result<Patch,String> {
    if request.revision.fold(fn(v)=>v!=doc.revision,fn(u)=>false) {return Err("Source revision changed");}
    if request.meshRevision.fold(fn(v)=>v!=doc.meshRevision,fn(u)=>false) {return Err("Editable mesh revision changed");}
    let src=normalize(request.candidate);
    let c=build(src)?;
    if !compatible(doc.source,src)||!validate(src,c) {return Err("Local edits must retain section layout and winding");}
    return update(doc,src,c);
}
fn update(doc:Document,src:Source,c:sec.Cage)->Result<Patch,String> {
    let changes=move(doc,src,c);
    let actual=sec.Cage{..c,rings:changes.rings};
    let next=retain(src,c,actual)?;
    return Ok(report(doc,next,changes));
}
