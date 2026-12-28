module Studio.SpriteSurface;

// The history belongs to one atlas, independently of readers and of
// geometry changes. External pixel stores need only History and Rect.
record Rect {x:u32,y:u32,width:u32,height:u32,}
record Change {revision:f64,rect:Rect,}
record History {revision:f64,changes:List<Change>,}
record Raster {width:u32,height:u32,pixels:List<u32>,}
record Atlas {image:Raster,history:History,}
pub fn fresh()->History {return History{revision:0f64,changes:[]};}
pub fn whole(width:u32,height:u32)->Rect {
    return Rect{x:0,y:0,width:width,height:height};
}
fn valid(width:u32,height:u32,rect:Rect)->Bool {
    return rect.width>0 && rect.height>0 && rect.x<width && rect.y<height &&
        rect.width<=width-rect.x && rect.height<=height-rect.y;
}
pub fn markDirty(history:History,width:u32,height:u32,rect:Rect)->Result<History,String> {
    if !valid(width,height,rect) {return Err("Invalid atlas update rectangle");}
    let revision=history.revision+1f64;
    if !(revision>=1f64 && revision<=9007199254740991f64 && floor(revision)==revision) {
        return Err("Invalid atlas revision");
    }
    let change=Change{revision:revision,rect:rect};
    let prior=history.changes;
    let keep=if length(prior)>31 {prior.drop(length(prior)-31)} else {prior};
    return Ok(History{revision:revision,changes:keep.concat([change])});
}
fn packed(image:Raster)->Bool {
    return f64_from_u32(image.width)*f64_from_u32(image.height)==f64_from_u32(length(image.pixels));
}
// One RGBA8 word per pixel in top-down order, including invisible RGB.
pub fn update(atlas:Atlas,rect:Rect,patch:Raster)->Result<Atlas,String> {
    let image=atlas.image;
    if !valid(image.width,image.height,rect) {return Err("Invalid atlas update rectangle");}
    if patch.width!=rect.width || patch.height!=rect.height || !packed(image) || !packed(patch) {
        return Err("A surface update needs a matching top-down RGBA raster");
    }
    let history=markDirty(atlas.history,image.width,image.height,rect)?;
    var data:Buffer<u32>=buffer(image.pixels);
    var index:u32=0;
    for pixel in patch.pixels {
        let y=rect.y+quot_or(index,patch.width,0);
        let x=rect.x+rem_or(index,patch.width,0);
        data=data.set(y*image.width+x,pixel);
        index=index+1;
    }
    return Ok(Atlas{history:history,image:Raster{..image,pixels:data.freeze()}});
}
// Some([]) means current. None means a full refresh, including a
// revision discontinuity or a reader older than the 32 retained writes.
pub fn updatesSince(history:History,seen:f64)->Option<List<Change>> {
    if seen==history.revision {return Some([]);}
    let rows=history.changes.filter(fn(change)=>change.revision>seen);
    if length(rows)==0 {return None;}
    let missing=Change{revision:-1f64,rect:whole(0,0)};
    if rows.at_or(0,missing).revision!=seen+1f64 ||
        rows.at_or(length(rows)-1,missing).revision!=history.revision {return None;}
    return Some(rows);
}
// Rebirth reads each rectangle from the *current* image with unpack
// row length equal to atlas width, even when two writes overlap.
pub fn uploads(history:History,seen:f64,width:u32,height:u32)->List<Rect> {
    return updatesSince(history,seen).fold(fn(rows)=>rows.map(fn(row)=>row.rect),fn(unit)=>[whole(width,height)]);
}

// The packed mesh has five Float32 values per vertex (XYZ, UV).
// Its revision and bounded journal are independent of pixel changes.
record Range {first:u32,count:u32,}
record GeometryChange {revision:f64,first:u32,count:u32,}
record GeometryHistory {revision:f64,changes:List<GeometryChange>,}
pub fn freshGeometry()->GeometryHistory {return GeometryHistory{revision:0f64,changes:[]};}
pub fn markGeometryDirty(history:GeometryHistory,vertices:List<f32>,range:Option<Range>)->Result<GeometryHistory,String> {
    let count=quot_or(length(vertices),5,0);
    let edit=range.fold(fn(q)=>q,fn(unit)=>Range{first:0,count:count});
    if rem_or(length(vertices),15,0)!=0 || edit.first>=count || edit.count==0 ||
        rem_or(edit.first,3,0)!=0 || rem_or(edit.count,3,0)!=0 || edit.count>count-edit.first {
        return Err("Invalid surface geometry range");
    }
    let start=5*edit.first;
    let valid=repeat_until(5*edit.count,true,fn(ok)=>!ok,
        fn(i)=>fn(ok)=>is_finite(f64_from_f32(vertices.at_or(start+i,0.0))));
    if !valid {return Err("Invalid surface geometry range");}
    let revision=history.revision+1f64;
    if !(revision>=1f64 && revision<=9007199254740991f64 && floor(revision)==revision) {
        return Err("Invalid surface geometry revision");
    }
    let change=GeometryChange{revision:revision,first:edit.first,count:edit.count};
    let prior=history.changes;
    let keep=if length(prior)>31 {prior.drop(length(prior)-31)} else {prior};
    return Ok(GeometryHistory{revision:revision,changes:keep.concat([change])});
}
pub fn geometryUpdatesSince(history:GeometryHistory,seen:f64)->Option<List<GeometryChange>> {
    if seen==history.revision {return Some([]);}
    let rows=history.changes.filter(fn(change)=>change.revision>seen);
    if length(rows)==0 {return None;}
    let missing=GeometryChange{revision:-1f64,first:0,count:0};
    if rows.at_or(0,missing).revision!=seen+1f64 ||
        rows.at_or(length(rows)-1,missing).revision!=history.revision {return None;}
    return Some(rows);
}
// forkGeometry copies the revision numbers but not the WeakMap journals.
// Lists are immutable: later writes can safely diverge without cloning
// the depth and normal images on an untouched fork.
record Mesh {atlas:Atlas,vertices:List<f32>,normalPixels:List<u32>,geometry:GeometryHistory,}
pub fn forkGeometry(mesh:Mesh)->Mesh {
    let atlas=mesh.atlas;
    return Mesh{..mesh,atlas:Atlas{..atlas,history:History{..atlas.history,changes:[]}},
        geometry:GeometryHistory{..mesh.geometry,changes:[]}};
}

// Slate render/sprite-surfaces.js upload/refresh. Surface and cycle are
// caller-owned identities, independent of the revision counters. Source
// windows and destinations are in vertices; byte offsets apply only to
// direct buffer writes. Stream writes keep their original source ranges.
record Rope {revision:f64,start:u32,words:u32,moving:u32,bound:Bool,}
record Channels {
    surface:u64,cycle:u64,stream:Bool,packedStream:Bool,authoredKey:Bool,
    actorStart:u32,actors:Option<List<Range>>,dynamic:List<Range>,treasure:List<Range>,
    travelerRevision:f64,playerCorners:u32,live:Bool,normalWords:u32,
    paintVersion:f64,paintRegion:Option<Rect>,rope:Option<Rope>,
}
pub fn channels(surface:u64)->Channels {
    return Channels{surface:surface,cycle:0,stream:false,packedStream:false,authoredKey:false,actorStart:0,
        actors:None,dynamic:[],treasure:[],travelerRevision:0f64,playerCorners:0,live:false,normalWords:0,
        paintVersion:0f64,paintRegion:None,rope:None};
}
record Resident {
    surface:u64,cycle:u64,geometry:f64,pixels:f64,traveler:f64,paint:f64,rope:f64,
}
record Write {source:String,stream:Bool,byteOffset:u32,firstWord:u32,words:u32,}
record Plan {next:Resident,replace:Bool,linear:Bool,normals:List<Write>,paint:Option<Rect>,geometry:List<Write>,pixels:List<Rect>,}
fn direct(source:String,first:u32,count:u32,stride:u32)->Write {
    return Write{source:source,stream:false,byteOffset:first*stride*4,firstWord:first*stride,words:count*stride};
}
fn alternate(row:Write,stream:Bool,source:String)->Write {
    return Write{..row,source:source,stream:stream,firstWord:0};
}
fn ranges(c:Channels)->List<Range> {return c.actors.fold(fn(a)=>a,fn(unit)=>[]);}
fn geometry(count:u32,c:Channels,replace:Bool,changed:Bool)->List<Write> {
    if replace {
        if (c.stream && c.packedStream) || count==0 {return [];}
        return [direct("vertices",0,count,5)];
    }
    if !changed {return [];}
    if c.actors==None {
        if c.actorStart>=count {return [];}
        return [direct("vertices",c.actorStart,count-c.actorStart,5)];
    }
    var writes:Buffer<Write>=Buffer.empty();
    for q in ranges(c) {
        let dst=direct("vertices",q.first,q.count,5);
        let row=if c.stream && c.live {alternate(dst,true,"traveler")} else {Write{..dst,stream:c.stream}};
        writes=writes.push(row);
    }
    for q in c.dynamic.concat(c.treasure) {
        writes=writes.push(Write{..direct("vertices",q.first,q.count,5),stream:c.stream});
    }
    return writes.freeze();
}
fn normalWrites(count:u32,c:Channels,replace:Bool,changed:Bool)->List<Write> {
    if count==0 || c.normalWords!=count*3 {return [];}
    if replace {return [direct("normals",0,count,3)];}
    if !changed || c.playerCorners==0 {return [];}
    return ranges(c).map(fn(q)=>direct("normals",q.first,c.playerCorners,3));
}
fn ropeWrites(writes:List<Write>,c:Channels,prior:f64)->List<Write> {
    let q=c.rope.fold(fn(t)=>t,fn(unit)=>Rope{revision:prior,start:0,words:0,moving:0,bound:false});
    if q.revision==prior {return writes;}
    let short=if c.stream {q.bound} else {prior>=0f64};
    let size=if short {q.moving} else {q.words};
    return writes.concat([Write{source:"rope",stream:c.stream,byteOffset:q.start*4,firstWord:0,words:size}]);
}
fn revision(mesh:Mesh,c:Channels,prior:f64)->Resident {
    return Resident{surface:c.surface,cycle:c.cycle,geometry:mesh.geometry.revision,pixels:mesh.atlas.history.revision,
        traveler:c.travelerRevision,paint:c.paintVersion,rope:c.rope.fold(fn(q)=>q.revision,fn(unit)=>prior)};
}
fn fits(rows:List<Write>,count:u32,stride:u32)->Bool {
    var ok:Bool=true;
    for row in rows {
        let first=quot_or(row.byteOffset,4,0);
        ok=ok && first<=count*stride && row.words<=count*stride-first && rem_or(row.words,stride,0)==0;
    }
    return ok;
}
fn bounded(c:Channels,n:u32)->Bool {
    let rope=c.rope.fold(fn(q)=>q.start<=n*5 && q.words<=n*5-q.start && q.moving<=q.words &&
        rem_or(q.start,5,0)==0 && rem_or(q.moving,5,0)==0 && rem_or(q.words,5,0)==0,fn(unit)=>true);
    if !rope || c.actorStart>n || c.playerCorners>n {return false;}
    var ok:Bool=true;
    for q in ranges(c).concat(c.dynamic).concat(c.treasure) {
        ok=ok && q.first<=n && q.count<=n-q.first;
    }
    return ok;
}
fn plan(mesh:Mesh,c:Channels,old:Resident,replace:Bool)->Plan {
    let n=quot_or(length(mesh.vertices),5,0);
    let image=mesh.atlas.image;
    let next=revision(mesh,c,old.rope);
    let normals=normalWrites(n,c,replace,old.traveler!=next.traveler);
    let paint=if !replace && next.paint!=old.paint {c.paintRegion} else {None};
    let writes=geometry(n,c,replace,next.geometry!=old.geometry);
    let pixels=if replace {[whole(image.width,image.height)]} else {uploads(mesh.atlas.history,old.pixels,image.width,image.height)};
    return Plan{next:next,replace:replace,linear:c.authoredKey,normals:normals,paint:paint,
        geometry:ropeWrites(writes,c,old.rope),pixels:pixels};
}
pub fn refresh(mesh:Mesh,c:Channels,previous:Option<Resident>)->Result<Plan,String> {
    let n=quot_or(length(mesh.vertices),5,0);
    let image=mesh.atlas.image;
    if rem_or(length(mesh.vertices),5,0)!=0 || n>214748364 || !packed(image) || !bounded(c,n) {
        return Err("Invalid surface buffers");
    }
    let replace=previous.fold(fn(p)=>p.surface!=c.surface || p.cycle!=c.cycle,fn(unit)=>true);
    let first=revision(mesh,c,-1f64);
    let old=if replace {Resident{..first,rope: -1f64}} else {previous.fold(fn(p)=>p,fn(unit)=>first)};
    let q=plan(mesh,c,old,replace);
    if !fits(q.normals,n,3) || !fits(q.geometry,n,5) || !q.paint.fold(fn(a)=>valid(image.width,image.height,a),fn(unit)=>true) {
        return Err("Invalid surface transfer");
    }
    return Ok(q);
}
// Extract one top-down subimage for hosts without UNPACK_ROW_LENGTH.
pub fn patch(image:Raster,rect:Rect)->Result<Raster,String> {
    if !valid(image.width,image.height,rect) || !packed(image) {return Err("Invalid atlas update rectangle");}
    let out:Buffer<u32>=Buffer.empty();
    let pixels=repeat_until(rect.width*rect.height,out,fn(rows)=>false,fn(i)=>fn(rows)=>
        rows.push(image.pixels.at_or((rect.y+quot_or(i,rect.width,0))*image.width+rect.x+rem_or(i,rect.width,0),0)));
    return Ok(Raster{width:rect.width,height:rect.height,pixels:pixels.freeze()});
}
