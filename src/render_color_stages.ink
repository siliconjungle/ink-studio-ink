module Studio.RenderColorStages;
import "render_spatial_grade.ink" as spatial;
import "portsky_order.ink" as order;
import "rig.ink" as rig;

// Display-referred channels. Surface RGB is a signed offset, never an
// absolute tint. The fourth float selects a one-based lit layer or zero.
record RGB {r:f64,g:f64,b:f64,}
record Row {delta:RGB,slot:u32,}
record Address {x:u32,y:u32,}
record Lookup {layer:u32,u0:f64,u1:f64,v:f64,blend:f64,}

fn rgb(r:f64,g:f64,b:f64)->RGB {return RGB{r:r,g:g,b:b};}
fn finite(value:RGB)->Bool {return is_finite(value.r) && is_finite(value.g) && is_finite(value.b);}
fn clip(c:f64)->f64 {return choose(c<0f64,0f64,choose(c>1f64,1f64,c));}
fn channel(word:u32)->f64 {return f64_div(f64_from_u32(word&255),255f64);}
fn unpack(word:u32)->RGB {
    return rgb(channel(word),channel(wrapping_shr(word,8)),channel(wrapping_shr(word,16)));
}
// Match the authored lookup and mask quantizers, including positive
// half ties. Adding 0.5 before floor can round a near-tie up too soon.
fn nearest(x:f64)->f64 {
    let lo=floor(x);
    return choose(x-lo<0.5f64,lo,lo+1f64);
}
fn byte(x:f64)->u32 {
    return u32_from_f64(nearest(clip(x)*255f64)).fold(fn(k)=>k,fn(e)=>0);
}
pub fn litWord(c:RGB)->u32 {
    return 4278190080+byte(c.r)+256*byte(c.g)+65536*byte(c.b);
}
fn rowAddress(index:u32)->Address {
    return Address{x:index&511,y:wrapping_shr(index,9)};
}
fn rowHeight(count:u32,capacity:u32)->u32 {
    let n=choose(count>capacity,count,capacity);
    if n==0 {return 1;}
    return 1+wrapping_shr(n-1,9);
}
fn materialDelta(packed:u32,paint:RGB)->RGB {
    let c=unpack(packed);
    return rgb(paint.r-c.r,paint.g-c.g,paint.b-c.b);
}
pub fn material(c:RGB,row:Row)->RGB {
    return rgb(clip(c.r+row.delta.r),clip(c.g+row.delta.g),clip(c.b+row.delta.b));
}
fn readChannel(words:List<u32>,i:u32)->f64 {return f64_from_f32(f32_from_bits(words.at_or(i,0)));}
pub fn rowAt(words:List<u32>,index:u32,enabled:Bool)->Row {
    if !enabled || index>=quot_or(length(words),4,0) {return Row{delta:rgb(0f64,0f64,0f64),slot:0};}
    let k=4*index;
    let c=rgb(readChannel(words,k),readChannel(words,k+1),readChannel(words,k+2));
    return Row{delta:c,slot:u32_from_f64(readChannel(words,k+3)).fold(fn(i)=>i,fn(e)=>0)};
}
fn rowWords(row:Row)->List<u32> {
    return [surfaceWord(row.delta.r),surfaceWord(row.delta.g),
        surfaceWord(row.delta.b),surfaceWord(f64_from_u32(row.slot))];
}

// Upload order is layer, green, blue, red. Red and green filter inside
// each 25-square tile. Blue interpolates between adjacent tiles.
fn lutIndex(layer:u32,r:u32,g:u32,b:u32)->u32 {return layer*15625+g*625+b*25+r;}
pub fn lattice(index:u32)->RGB {
    let k=rem_or(index,15625,0);
    return rgb(f64_div(f64_from_u32(rem_or(k,25,0)),24f64),
        f64_div(f64_from_u32(quot_or(k,625,0)),24f64),
        f64_div(f64_from_u32(rem_or(quot_or(k,25,0),25,0)),24f64));
}
fn lookup(c:RGB,layer:u32)->Lookup {
    let u=f64_div(clip(c.r)*24f64+0.5f64,625f64);
    let v=f64_div(clip(c.g)*24f64+0.5f64,25f64);
    let q=clip(c.b)*24f64;
    let lo=floor(q);
    let hi=choose(lo<24f64,lo+1f64,24f64);
    return Lookup{layer:layer,u0:u+f64_div(lo,25f64),u1:u+f64_div(hi,25f64),v:v,blend:q-lo};
}
fn blend(a:RGB,b:RGB,t:f64)->RGB {
    let s=1f64-t;
    return rgb(a.r*s+b.r*t,a.g*s+b.g*t,a.b*s+b.b*t);
}
// Frame looks sample the authored display-referred stack on the same
// 25-cubed lattice as lit layers. Each ramp stop carries all three rows.
// Ink Wash addresses them with luma. RGB curves use each channel's input.
record Stop {x:f64,value:RGB,}
fn stop(x:f64,c:RGB)->Stop {return Stop{x:x,value:c};}
fn luma(c:RGB)->f64 {return 0.30f64*c.r+0.55f64*c.g+0.15f64*c.b;}
fn stretch(c:RGB,pivot:f64,factor:f64)->RGB {
    return rgb(pivot+(c.r-pivot)*factor,pivot+(c.g-pivot)*factor,pivot+(c.b-pivot)*factor);
}
fn saturate(c:RGB,factor:f64)->RGB {return stretch(c,luma(c),factor);}
fn ramp(stops:List<Stop>,v:f64)->RGB {
    var left:Stop=stops.at_or(0,stop(0f64,rgb(0f64,0f64,0f64)));
    var result:RGB=left.value;
    for right in stops {
        if v>=right.x {result=right.value;}
        if v>left.x && v<right.x {
            result=blend(left.value,right.value,f64_div(v-left.x,right.x-left.x));
        }
        left=right;
    }
    return result;
}
fn channels(stops:List<Stop>,c:RGB)->RGB {
    return rgb(ramp(stops,c.r).r,ramp(stops,c.g).g,ramp(stops,c.b).b);
}
record Axis {lo:u32,hi:u32,t:f64,}
fn axis(x:f64)->Axis {
    let q=clip(x)*24f64;
    let lo=u32_from_f64(floor(q)).fold(fn(i)=>i,fn(e)=>0);
    return Axis{lo:lo,hi:choose(lo==24,24,lo+1),t:q-floor(q)};
}
fn square(a:u32,b:u32,c:u32,d:u32,x:f64,y:f64)->RGB {
    return blend(blend(unpack(a),unpack(b),x),blend(unpack(c),unpack(d),x),y);
}
// CPU reference samples the same packed RGBA8 buffer as the shader.
// Index the large table in this scope to avoid copying it for each tap.
pub fn lit(c:RGB,slot:f64,words:List<u32>)->RGB {
    if slot<=0.5f64 {return c;}
    let label=u32_from_f64(floor(slot)).fold(fn(i)=>i,fn(e)=>0);
    let layers=quot_or(length(words),15625,0);
    if layers==0 {return c;}
    let layer:u32=if label==0 {0} else {choose(label>layers,layers-1,label-1)};
    let x=axis(c.r);
    let y=axis(c.g);
    let z=axis(c.b);
    let lo=lutIndex(layer,x.lo,y.lo,z.lo);
    let hi=lutIndex(layer,x.lo,y.lo,z.hi);
    let dx=x.hi-x.lo;
    let dy=625*(y.hi-y.lo);
    let a=square(words.at_or(lo,0),words.at_or(lo+dx,0),words.at_or(lo+dy,0),words.at_or(lo+dy+dx,0),x.t,y.t);
    let b=square(words.at_or(hi,0),words.at_or(hi+dx,0),words.at_or(hi+dy,0),words.at_or(hi+dy+dx,0),x.t,y.t);
    return blend(a,b,z.t);
}

// Snapshot the input needed by a material or mask evaluator. Positions
// are authored splat centers, with an eight-float optional pixel row.
// A missing albedo reference is distinct from palette entry zero.
record Point {x:f64,y:f64,z:f64,}
record Sample {position:Point,worldPosition:Point,normal:List<Point>,time:f64,}
record Source {packed:u32,color:RGB,albedo:List<u32>,cacheKey:u64,sample:List<Sample>,}
pub fn sourceAt(base:List<f32>,pixels:List<f32>,index:u32,ref:u32,masked:Bool)->Source {
    let i=16*index;
    let n=8*index;
    let packed=u32_from_f64(f64_from_f32(base.at_or(i+7,0.0))).fold(fn(k)=>k,fn(e)=>0);
    let albedo:List<u32>=if ref==0 {[]} else {[ref-1]};
    let key=word_widen_u32_to_u64(packed)+wrapping_shl(word_widen_u32_to_u64(ref),24);
    let input=Source{packed:packed,color:unpack(packed),albedo:albedo,cacheKey:key,sample:[]};
    if !masked {return input;}
    let at=Point{x:f64_from_f32(base.at_or(i,0.0)),y:f64_from_f32(base.at_or(i+1,0.0)),
        z:f64_from_f32(base.at_or(i+2,0.0))};
    let normal:List<Point>=if pixels.at_or(n,0.0)==0.0 {[]} else {
        [Point{x:f64_from_f32(pixels.at_or(n+3,0.0)),y:f64_from_f32(pixels.at_or(n+4,0.0)),
            z:f64_from_f32(pixels.at_or(n+5,0.0))}]
    };
    return Source{..input,sample:[Sample{position:at,worldPosition:at,normal:normal,time:0f64}]};
}

// Rule identities are stable within one plan. Supply the material
// transform result and mask samples at the authored point, before
// animation. A sample of one also represents an unmasked rule.
record Rule {id:u32,weight:f64,stackAmount:f64,mask:f64,}
record Surface {packed:u32,painted:Bool,paint:RGB,shade:List<Rule>,}
record Active {id:u32,weight:f64,stackAmount:f64,}
record Plan {height:u32,used:Bool,rows:List<u32>,groups:List<List<Active>>,reflectionSlot:u32,}

fn maskWeight(sample:f64)->f64 {
    return f64_div(nearest(sample*15f64),15f64);
}
fn activeRules(rules:List<Rule>)->List<Active> {
    var out:Buffer<Active>=Buffer.empty();
    for rule in rules {
        let mask=maskWeight(rule.mask);
        if mask!=0f64 && rule.weight!=0f64 && rule.stackAmount!=0f64 {
            out=out.push(Active{id:rule.id,weight:rule.weight*mask,stackAmount:rule.stackAmount});
        }
    }
    return out.freeze();
}
fn edge(parent:u32,token:u32)->u64 {
    return wrapping_shl(word_widen_u32_to_u64(parent),32)|word_widen_u32_to_u64(token);
}
// The group key includes every rule, even when its applied weight is
// zero. Intern ordered prefixes rather than comparing whole rule sets.
record Paths {links:Map<u64,u32>,nodes:u32,masks:Map<u64,u32>,samples:u32,leaf:u32,}
fn path(trie:Paths,rules:List<Rule>)->Paths {
    var links:Map<u64,u32>=trie.links;
    var nodes:u32=trie.nodes;
    var masks:Map<u64,u32>=trie.masks;
    var samples:u32=trie.samples;
    var leaf:u32=0;
    for rule in rules {
        let weight=maskWeight(rule.mask);
        let key=f64_bits(choose(weight==0f64,0f64,weight));
        if !masks.contains(key) {
            samples=samples+1;
            masks=masks.set(key,samples);
        }
        let next=edge(leaf,rule.id);
        if !links.contains(next) {
            nodes=nodes+1;
            links=links.set(next,nodes);
        }
        let branch=edge(links.get_or(next,0),masks.get_or(key,0));
        if !links.contains(branch) {
            nodes=nodes+1;
            links=links.set(branch,nodes);
        }
        leaf=links.get_or(branch,0);
    }
    return Paths{links:links,nodes:nodes,masks:masks,samples:samples,leaf:leaf};
}

// Original rows are first cast to float, then stored in RGBA16F. Keep
// the half precision result in an f32 buffer for a storage-only shader.
fn surfaceWord(x:f64)->u32 {
    let bits=f32_bits(f32_from_f64(x));
    let sign=bits&2147483648;
    let mag=bits&2147483647;
    if mag>=2139095040 {return bits;}
    if mag>=1199566848 {return sign|2139095040;}
    if mag<947912704 {
        let units=f64_from_f32(f32_from_bits(mag))*16777216f64;
        let lo=floor(units);
        let odd=lo!=2f64*floor(lo*0.5f64);
        let up=units-lo>0.5f64 || (units-lo==0.5f64 && odd);
        return sign|f32_bits(f32_from_f64(f64_div(choose(up,lo+1f64,lo),16777216f64)));
    }
    return sign|((mag+4095+(wrapping_shr(mag,13)&1))&2147475456);
}

record Layers {trie:Paths,slots:Map<u32,u32>,groups:Buffer<List<Active>>,count:u32,slot:u32,}
fn register(s:Layers,rules:List<Rule>)->Layers {
    if length(rules)==0 {return Layers{..s,slot:0};}
    let trie=path(s.trie,rules);
    let leaf=trie.leaf;
    if s.slots.contains(leaf) {return Layers{..s,trie:trie,slot:s.slots.get_or(leaf,0)};}
    let active=activeRules(rules);
    if length(active)==0 {return Layers{..s,trie:trie,slots:s.slots.set(leaf,0),slot:0};}
    let slot=s.count+1;
    return Layers{trie:trie,slots:s.slots.set(leaf,slot),groups:s.groups.push(active),count:slot,slot:slot};
}
fn finish(s:Layers,rows:List<u32>,height:u32,used:Bool,maximum:u32,reflection:List<Active>)->Result<Plan,String> {
    let append=length(reflection)>0;
    let count=choose(append,s.count+1,s.count);
    if count>maximum {return Err("Too many WebGL lit look combinations");}
    let groups=if append {s.groups.push(reflection)} else {s.groups};
    return Ok(Plan{height:height,used:used,rows:rows,groups:groups.freeze(),reflectionSlot:choose(append,count,0)});
}
pub fn prepareSurfaces(points:List<Surface>,capacity:u32,maximum:u32,reflection:List<Active>)->Result<Plan,String> {
    let height=rowHeight(length(points),capacity);
    if height>2097151 {return Err("Surface row buffer too large");}
    let trie=Paths{links:Map.empty(),nodes:0,masks:Map.empty(),samples:0,leaf:0};
    var layers:Layers=Layers{trie:trie,slots:Map.empty(),groups:Buffer.empty(),count:0,slot:0};
    var rows:Buffer<u32>=buffer_fill(height*2048,0);
    var used:Bool=false;
    var valid:Bool=true;
    var index:u32=0;
    for point in points {
        let c=if point.painted {materialDelta(point.packed,point.paint)} else {rgb(0f64,0f64,0f64)};
        valid=valid && finite(c);
        layers=register(layers,point.shade);
        used=used || c.r!=0f64 || c.g!=0f64 || c.b!=0f64 || layers.slot!=0;
        rows=rows.set(index,surfaceWord(c.r));
        rows=rows.set(index+1,surfaceWord(c.g));
        rows=rows.set(index+2,surfaceWord(c.b));
        rows=rows.set(index+3,surfaceWord(f64_from_u32(layers.slot)));
        index=index+4;
    }
    if !valid {return Err("Material color outside the declared range or table domain");}
    return finish(layers,rows.freeze(),height,used,maximum,reflection);
}

graphics {
    // Keep the rowWords bit pattern on all targets, including WebGL2's
    // integer storage textures. Interpret it only where the row is read.
    @group(0) @binding(30) storage stageRows:Array<u32>;
    @group(0) @binding(31) storage stageLit:Array<u32>;

    fn renderStageRow(index:u32,enabled:Bool)->Vec4<f32> {
        if !enabled {return Vec4<f32>(0.0,0.0,0.0,0.0);}
        let k=4u*index;
        return Vec4<f32>(reinterpret<f32>(stageRows[k]),reinterpret<f32>(stageRows[k+1u]),
            reinterpret<f32>(stageRows[k+2u]),reinterpret<f32>(stageRows[k+3u]));
    }
    fn renderStageMaterial(color:Vec3<f32>,row:Vec4<f32>)->Vec3<f32> {
        return clamp(color+row.xyz,Vec3<f32>(0.0,0.0,0.0),Vec3<f32>(1.0,1.0,1.0));
    }
    fn stageTexel(i:u32)->Vec3<f32> {
        let w=stageLit[i];
        return Vec3<f32>(f32(w&255u),f32((w>>8u)&255u),f32((w>>16u)&255u))/255.0;
    }
    fn stageTriplet(i:u32)->Vec3<f32> {
        return Vec3<f32>(reinterpret<f32>(stageLit[i]),reinterpret<f32>(stageLit[i+1u]),reinterpret<f32>(stageLit[i+2u]));
    }
    fn stageThreshold(i:u32)->f32 {
        return reinterpret<f32>(stageLit[i]);
    }
    fn stageValue(first:u32,i:u32,wide:Bool)->Vec3<f32> {
        if wide {return stageTriplet(first+3u*i);}
        return stageTexel(first+i);
    }
    fn stageSlice(first:u32,i:u32,dx:u32,dy:u32,k:Vec2<f32>,wide:Bool)->Vec3<f32> {
        let a=mix(stageValue(first,i,wide),stageValue(first,i+dx,wide),k.x);
        let b=mix(stageValue(first,i+dy,wide),stageValue(first,i+dy+dx,wide),k.x);
        return mix(a,b,k.y);
    }
    fn stageLookup(color:Vec3<f32>,first:u32,wide:Bool)->Vec3<f32> {
        let q=clamp(color,Vec3<f32>(0.0,0.0,0.0),Vec3<f32>(1.0,1.0,1.0))*24.0;
        let r=u32(q.x);
        let g=u32(q.y);
        let b=u32(q.z);
        let k=fract(q);
        let origin=g*625u+r;
        let dx=min(1u,24u-r);
        let dy=625u*min(1u,24u-g);
        let low=stageSlice(first,origin+b*25u,dx,dy,k.xy,wide);
        let high=stageSlice(first,origin+min(b+1u,24u)*25u,dx,dy,k.xy,wide);
        return mix(low,high,k.z);
    }
    fn renderStageLut(color:Vec3<f32>,layer:u32)->Vec3<f32> {
        return stageLookup(color,layer*15625u,false);
    }
    // Protected swatches follow the searchable colors. The original
    // continuous rank and compact ordinal tile share the same decision.
    fn stageQuantize(c:Vec3<f32>,start:u32,swatches:u32,total:u32,strength:f32,rank:f32)->Vec3<f32> {
        if swatches==0u {return c;}
        let weights=Vec3<f32>(0.30,0.55,0.15);
        var first=Vec3<f32>(0.0);
        var second=Vec3<f32>(0.0);
        var a=1000000000.0;
        var b=1000000000.0;
        for (var i=0u;i<total;i++) {
            let ink=stageTexel(start+i);
            let delta=ink-c;
            if i>=swatches {
                let d=abs(delta);
                if max(d.x,max(d.y,d.z))<=0.5/255.0 {return ink;}
                continue;
            }
            let error=dot(weights,delta*delta);
            if error<a {
                b=a;
                second=first;
                a=error;
                first=ink;
            } else if error<b {
                b=error;
                second=ink;
            }
        }
        if swatches<2u || strength<=0.0 {return first;}
        if rank>=0.5 {return first;}
        let axis=second-first;
        let k=0.5+(rank-0.5)*strength;
        if dot(weights*axis,c-first)>=k*dot(weights*axis,axis) {return second;}
        return first;
    }
    fn renderStagePalette(c:Vec3<f32>,p:Vec2<i32>,start:u32,swatches:u32,tile:u32,side:u32,strength:f32)->Vec3<f32> {
        var rank=1.0;
        if swatches>=2u && side>0u && strength>0.0 {
            let address=tile+(u32(p.y)%side)*side+u32(p.x)%side;
            rank=(f32(stageLit[address])+0.5)/f32(side*side);
        }
        return stageQuantize(c,start,swatches,swatches,strength,rank);
    }
    // paletteWords layout. Convert frame coordinates to the original
    // bottom-up palette coordinates once before indexing the rank tile.
    fn stagePalettePass(c:Vec3<f32>,p:Vec2<u32>,height:u32,start:u32,info:Vec4<u32>,strength:f32)->Vec3<f32> {
        var rank=1.0;
        if info.x>=2u && strength>0.0 {
            let address=start+48u+((height-1u-p.y)%info.w)*info.z+p.x%info.z;
            rank=reinterpret<f32>(stageLit[address]);
        }
        return stageQuantize(c,start,info.x,info.y,strength,rank);
    }
    // Return normalized coordinates and a validity lane. Hosts supply the
    // sampled grade volume. Camera axes are columns of inverse rotation.
    fn stageWorldMask(uv:Vec2<f32>,depth:f32,eye:Vec3<f32>,right:Vec3<f32>,up:Vec3<f32>,back:Vec3<f32>,
        camera:Vec4<f32>,ortho:Bool,lo:Vec3<f32>,invSpan:Vec3<f32>)->Vec4<f32> {
        if depth>=0.999 || depth<0.0 {return Vec4<f32>(0.0);}
        let z=mix(camera.z,camera.w,depth);
        let plane=(uv*2.0-1.0)*camera.xy*select(z,1.0,ortho);
        let world=eye+(right*plane.x+up*plane.y-back*z);
        let q=(world-lo)*invSpan;
        if min(q.x,min(q.y,q.z))<0.0 || max(q.x,max(q.y,q.z))>1.0 {return Vec4<f32>(0.0);}
        return Vec4<f32>(q,1.0);
    }
    fn stageFrameWeight(rule:Vec2<f32>,masks:Vec4<f32>)->f32 {
        if rule.x<0.0 {return rule.y;}
        if rule.x<1.0 {return rule.y*masks.x;}
        if rule.x<2.0 {return rule.y*masks.y;}
        if rule.x<3.0 {return rule.y*masks.z;}
        return rule.y*masks.w;
    }
    // The voxel center convention mirrors LINEAR sampling with edge
    // clamping. Out-of-range world positions have already been rejected.
    fn stageVoxel(i:u32)->Vec4<f32> {
        let w=stageLit[i];
        return Vec4<f32>(f32(w&255u),f32((w>>8u)&255u),f32((w>>16u)&255u),f32(w>>24u))/255.0;
    }
    fn stagePlane(i:u32,dx:u32,dy:u32,t:Vec2<f32>)->Vec4<f32> {
        let a=mix(stageVoxel(i),stageVoxel(i+dx),t.x);
        let b=mix(stageVoxel(i+dy),stageVoxel(i+dy+dx),t.x);
        return mix(a,b,t.y);
    }
    fn stageVolume(first:u32,base:u32,q:Vec3<f32>)->Vec4<f32> {
        let w=stageLit[base+4u];
        let h=stageLit[base+5u];
        let d=stageLit[base+6u];
        let size=Vec3<f32>(f32(w),f32(h),f32(d));
        let p=clamp(q*size-Vec3<f32>(0.5),Vec3<f32>(0.0),size-Vec3<f32>(1.0));
        let x=u32(p.x);
        let y=u32(p.y);
        let z=u32(p.z);
        let t=fract(p);
        let i=first+x+w*(y+h*z);
        let dx=min(1u,w-1u-x);
        let dy=w*min(1u,h-1u-y);
        let dz=w*h*min(1u,d-1u-z);
        return mix(stagePlane(i,dx,dy,t.xy),stagePlane(i+dz,dx,dy,t.xy),t.z);
    }
    record StageView {eye:Vec3<f32>,right:Vec3<f32>,up:Vec3<f32>,back:Vec3<f32>,camera:Vec4<f32>,ortho:Bool,}
    fn stageMasks(base:u32,p:Vec2<u32>,size:Vec2<u32>,depth:f32,v:StageView)->Vec4<f32> {
        let first=stageLit[base+3u];
        if first==0u {return Vec4<f32>(0.0);}
        let uv=(Vec2<f32>(f32(p.x),f32(p.y))+Vec2<f32>(0.5))/Vec2<f32>(f32(size.x),f32(size.y));
        let q=stageWorldMask(uv,depth,v.eye,v.right,v.up,v.back,v.camera,v.ortho,stageTriplet(base+7u),stageTriplet(base+10u));
        if q.w==0.0 {return Vec4<f32>(0.0);}
        return stageVolume(first,base,q.xyz);
    }
    // base is Stream.control.offset. Evaluate at source resolution,
    // before any nearest-neighbor presentation blit.
    fn stagePresent(c:Vec3<f32>,p:Vec2<u32>,size:Vec2<u32>,depth:f32,v:StageView,base:u32)->Vec3<f32> {
        if stageLit[base+2u]!=0u && c.x==0.0 && c.y==0.0 && c.z==0.0 {return c;}
        let masks=stageMasks(base,p,size,depth,v);
        let wide=stageLit[base+3u]!=0u;
        var color=c;
        var at=base+13u;
        for (var i=0u;i<stageLit[base];i++) {
            let rule=Vec2<f32>(reinterpret<f32>(stageLit[at+1u]),reinterpret<f32>(stageLit[at+2u]));
            let amount=stageFrameWeight(rule,masks);
            if amount>0.0 {color=mix(color,stageLookup(color,stageLit[at],wide),amount);}
            at=at+3u;
        }
        for (var j=0u;j<stageLit[base+1u];j++) {
            let info=Vec4<u32>(stageLit[at+1u],stageLit[at+2u],stageLit[at+3u],stageLit[at+4u]);
            color=stagePalettePass(color,p,size.y,stageLit[at],info,reinterpret<f32>(stageLit[at+5u]));
            at=at+6u;
        }
        return color;
    }
    fn renderStageLit(color:Vec3<f32>,slot:f32)->Vec3<f32> {
        if slot>0.5 {return renderStageLut(color,max(1u,u32(slot))-1u);}
        return color;
    }
}

// The host supplies prepared RenderStages rules (stable ids for stack.sample)
// and evaluated material deltas. Raw masks keep their paths until upload.
// Palette colors here use the original policy's 0xRRGGBB byte order.
record Palette {count:u32,packed:List<u32>,width:u32,height:u32,ranks:List<f32>,amount:f64,}
record Policy {palette:Palette,weight:f64,masked:Bool,}
record FrameRule {stack:Active,order:f64,selected:Bool,mask:Option<spatial.Mask>,}
record Layer {channel:f64,amount:f64,rules:List<Active>,}
record Frames {rules:List<FrameRule>,layers:List<Layer>,volume:Option<spatial.Grade>,}
record Pool {linked:Bool,wet:Bool,first:u32,end:u32,tint:RGB,deepTint:RGB,surface:RGB,extinction:RGB,
    near:f64,far:f64,reflection:List<Active>,}
record Upload {planned:Bool,stage:String,capacity:u32,maximum:u32,surfaces:List<Surface>,pool:Pool,optics:Bool,
    skipMasks:Bool,grade:Option<spatial.Grade>,frames:List<FrameRule>,palettes:List<Policy>,}
record Stages {active:Bool,post:Bool,blackStable:Bool,surfaces:Plan,frame:Frames,palettes:List<Palette>,
    pool:Pool,width:u32,height:u32,released:Bool,}
fn black()->RGB {return rgb(0f64,0f64,0f64);}
pub fn dry()->Pool {
    let c=black();
    return Pool{linked:false,wet:false,first:0,end:0,tint:c,deepTint:c,surface:c,extinction:c,
        near:0f64,far:0f64,reflection:[]};
}
pub fn defaults()->Upload {
    return Upload{planned:false,stage:"",capacity:0,maximum:256,surfaces:[],pool:dry(),optics:false,
        skipMasks:false,grade:None,frames:[],palettes:[]};
}
fn noFrames()->Frames {return Frames{rules:[],layers:[],volume:None};}
fn noPlan()->Plan {return Plan{height:1,used:false,rows:[],groups:[],reflectionSlot:0};}
// KIT.rendering.colorStages.create
pub fn create()->Stages {
    return Stages{active:false,post:false,blackStable:false,surfaces:noPlan(),frame:noFrames(),palettes:[],
        pool:dry(),width:0,height:0,released:false};
}
pub fn resize(s:Stages,width:u32,height:u32)->Stages {
    if s.released || (s.width==width && s.height==height) {return s;}
    return Stages{..s,width:width,height:height};
}
pub fn dispose(s:Stages)->Stages {return Stages{..create(),released:true};}
fn enabled(stage:String,name:String)->Bool {return stage=="" || stage==name;}
fn masked(rule:FrameRule)->Bool {return rule.mask.fold(fn(m)=>true,fn(u)=>false);}
fn slot(g:Option<spatial.Grade>,rule:FrameRule)->f64 {
    return rule.mask.fold(fn(m)=>spatial.channel(g,m),fn(u)=> -1f64);
}
fn selectFrames(u:Upload)->List<FrameRule> {
    let rows=u.frames.filter(fn(r)=> !r.selected && (!masked(r) || (!u.skipMasks && slot(u.grade,r)>=0f64)));
    let ids=order.sortedIndices(rows.map(fn(r)=>r.order),rows.map_indexed(fn(i)=>fn(v)=>i));
    return ids.map(fn(i)=>rows.at_or(i,FrameRule{stack:Active{id:0,weight:0f64,stackAmount:0f64},order:0f64,selected:false,mask:None}));
}
fn floatLane(v:f64)->f64 {return f64_from_f32(f32_from_f64(v));}
fn layer(g:Option<spatial.Grade>,rule:FrameRule)->Layer {
    let a=rule.stack;
    return Layer{channel:slot(g,rule),amount:floatLane(a.weight*a.stackAmount),
        rules:[Active{..a,weight:1f64,stackAmount:1f64}]};
}
pub fn uploadFrame(u:Upload)->Frames {
    if !u.planned || !enabled(u.stage,"frame") {return noFrames();}
    let rows=selectFrames(u);
    if length(rows)==0 {return noFrames();}
    if length(rows.filter(fn(r)=>masked(r)))==0 {
        let group=Layer{channel:-1f64,amount:1f64,rules:rows.map(fn(r)=>r.stack)};
        return Frames{rules:rows,layers:[group],volume:None};
    }
    return Frames{rules:rows,layers:rows.map(fn(r)=>layer(u.grade,r)),volume:u.grade};
}
fn surfacePlan(u:Upload,pool:Pool)->Result<Plan,String> {
    let paint=u.planned && enabled(u.stage,"material");
    let shade=u.planned && enabled(u.stage,"lit");
    if !paint && !shade {
        if length(pool.reflection)==0 {return Ok(noPlan());}
        if u.maximum==0 {return Err("Too many WebGL lit look combinations");}
        return Ok(Plan{..noPlan(),groups:[pool.reflection],reflectionSlot:1});
    }
    let points=u.surfaces.map(fn(p)=>Surface{..p,painted:paint && p.painted,shade:if shade {p.shade} else {[]}});
    return prepareSurfaces(points,u.capacity,u.maximum,pool.reflection);
}
fn policyRgb(w:u32)->RGB {return rgb(channel(wrapping_shr(w,16)),channel(wrapping_shr(w,8)),channel(w));}
fn diff(a:RGB,b:RGB)->RGB {return rgb(a.r-b.r,a.g-b.g,a.b-b.b);}
fn weighted(a:RGB,b:RGB)->f64 {return 0.30f64*a.r*b.r+0.55f64*a.g*b.g+0.15f64*a.b*b.b;}
fn within(v:f64)->Bool {return v>= -0.5f64/255f64 && v<=0.5f64/255f64;}
fn rankAt(p:Palette,x:u32,y:u32)->f64 {
    return f64_from_f32(p.ranks.at_or(rem_or(y,p.height,0)*p.width+rem_or(x,p.width,0),0.5));
}
// The pixel-look.js material, lit and optical binders compare packed
// RGB after clamping. The screen shader instead tests its half-byte
// window in float and enables the rank test. Preserve both tie rules.
pub fn quantizeStage(p:Palette,c:RGB,x:u32,y:u32,dither:Bool)->RGB {
    var a:f64=1e9f64;
    var b:f64=1e9f64;
    var first:RGB=black();
    var second:RGB=black();
    var locked:Bool=false;
    let exact=if !dither && length(p.packed)>p.count {byte(c.r)*65536+byte(c.g)*256+byte(c.b)} else {0};
    var i:u32=0;
    for word in p.packed {
        let ink=policyRgb(word);
        let d=diff(ink,c);
        if i>=p.count {
            let matches=if dither {within(d.r) && within(d.g) && within(d.b)} else {word==exact};
            if !locked && matches {first=ink;locked=true;}
        } else {
            let err=if dither {weighted(d,d)} else {0.30f64*(d.r*d.r)+0.55f64*(d.g*d.g)+0.15f64*(d.b*d.b)};
            if err<a {b=a;second=first;a=err;first=ink;}
            else {if err<b {b=err;second=ink;}}
        }
        i=i+1;
    }
    if locked || !dither || p.amount<=0f64 || p.count<2 {return first;}
    let rank=rankAt(p,x,y);
    let delta=diff(second,first);
    let k=0.5f64+(rank-0.5f64)*floatLane(p.amount);
    if rank<0.5f64 && weighted(delta,diff(c,first))>=k*weighted(delta,delta) {return second;}
    return first;
}
fn validPalette(p:Palette)->Bool {
    return p.count>0 && p.count<=length(p.packed) && length(p.packed)<=48 && p.width>0 && p.height>0 &&
        quot_or(length(p.ranks),p.width,0)==p.height && rem_or(length(p.ranks),p.width,0)==0;
}
// Store the same 48 RGBA8 swatches as the source, followed by the
// active rectangle of the rank texture without inter-layer padding.
pub fn paletteWords(p:Palette)->List<u32> {
    if !validPalette(p) {return [];}
    let colors=p.packed.map(fn(v)=>litWord(policyRgb(v)));
    let pad:Buffer<u32>=buffer_fill(48-length(colors),0);
    return colors.concat(pad.freeze()).concat(p.ranks.map(fn(v)=>f32_bits(v)));
}
fn policies(u:Upload)->List<Palette> {
    if !u.planned || !enabled(u.stage,"palette") {return [];}
    return u.palettes.filter(fn(p)=> !p.masked && p.weight>=0.5f64).map(fn(p)=>p.palette);
}
fn optics(u:Upload,transform:fn(RGB)->RGB)->Pool {
    let p=u.pool;
    if !u.optics || u.stage!="" {return Pool{..p,reflection:[]};}
    if !p.wet {return p;}
    return Pool{..p,tint:transform(p.tint),deepTint:transform(p.deepTint),surface:transform(p.surface)};
}
fn committed(s:Stages,u:Upload,p:Pool,plan:Plan,frame:Frames,palettes:List<Palette>,blackSamples:List<RGB>)->Result<Stages,String> {
    if p.wet && (!finite(p.tint) || !finite(p.deepTint) || !finite(p.surface)) {
        return Err("Water color outside its declared range");
    }
    if length(palettes.filter(fn(v)=> !validPalette(v)))>0 {return Err("Invalid stage palette");}
    var allBlack:Bool=true;
    var validBlack:Bool=true;
    for response in blackSamples {
        if allBlack {
            validBlack=finite(response);
            allBlack=response==black();
        }
    }
    if !validBlack {return Err("Frame black outside the declared range or table domain");}
    let stable=allBlack && length(palettes.filter(fn(v)=>quantizeStage(v,black(),0,0,false)!=black()))==0;
    return Ok(Stages{..s,active:u.planned && u.stage!="off",post:length(frame.layers)>0 || length(palettes)>0,
        blackStable:stable,surfaces:plan,frame:frame,palettes:palettes,pool:p});
}
pub fn upload(s:Stages,u:Upload,sample:fn(u32,RGB)->RGB,transform:fn(RGB)->RGB)->Result<Stages,String> {
    if s.released {return Err("Color stages disposed");}
    let p=optics(u,transform);
    let plan=surfacePlan(u,p)?;
    let frame=uploadFrame(u);
    let palettes=policies(u);
    if length(frame.rules)>64 || length(palettes)>64 {return Err("Expected up to 64 render stage rules");}
    let responses=frame.rules.map(fn(rule)=>sample(rule.stack.id,black()));
    return committed(s,u,p,plan,frame,palettes,responses);
}
pub fn bindSurface(s:Stages,on:Bool,index:u32)->Row {
    return rowAt(s.surfaces.rows,index,on && s.surfaces.used);
}
record Optics {pool:Pool,reflectionSlot:u32,}
pub fn bindPoolOptics(s:Stages,on:Bool)->Optics {
    let p=if on && s.pool.wet {s.pool} else {Pool{..dry(),linked:s.pool.linked}};
    return Optics{pool:p,reflectionSlot:choose(on,s.surfaces.reflectionSlot,0)};
}

// Trace follows the unquantized stack, while presentation samples the
// uploaded RGBA8 / RGBA16F lookup. Keep the two interpolation orders distinct.
record Contribution {rule:FrameRule,maskWeight:f64,effectiveWeight:f64,applied:Bool,input:RGB,transformed:Option<RGB>,output:RGB,}
record Trace {rgb:RGB,contributions:List<Contribution>,}
fn applyWeight(a:RGB,b:RGB,t:f64)->RGB {
    if t==1f64 {return b;}
    return rgb(a.r+(b.r-a.r)*t,a.g+(b.g-a.g)*t,a.b+(b.b-a.b)*t);
}
fn masks(frame:Frames,p:rig.Point)->List<f64> {
    let q=spatial.probe(spatial.context(frame.volume),"spatial-grade",p);
    return q.reply.value.map(fn(v)=>v.amount);
}
fn coverage(weights:List<f64>,index:f64)->f64 {
    if index<0f64 {return 1f64;}
    return weights.at_or(u32_from_f64(index).fold(fn(i)=>i,fn(u)=>4),0f64);
}
pub fn trace(s:Stages,p:rig.Point,c:RGB,sample:fn(u32,RGB)->RGB)->Trace {
    let weights=masks(s.frame,p);
    var color:RGB=c;
    var rows:Buffer<Contribution>=Buffer.empty();
    for r in s.frame.rules {
        let w=coverage(weights,slot(s.frame.volume,r));
        let t=r.stack.weight*r.stack.stackAmount*w;
        let input=color;
        let value:Option<RGB>=if t>0f64 {Some(sample(r.stack.id,input))} else {None};
        color=value.fold(fn(v)=>applyWeight(input,v,t),fn(u)=>input);
        rows=rows.push(Contribution{rule:r,maskWeight:w,effectiveWeight:t,applied:t>0f64,input:input,transformed:value,output:color});
    }
    return Trace{rgb:color,contributions:rows.freeze()};
}
fn half(v:f64)->f64 {return f64_from_f32(f32_from_bits(surfaceWord(v)));}
fn evaluate(group:List<Active>,index:u32,sample:fn(u32,RGB)->RGB)->RGB {
    return foldl(group,lattice(index),fn(a)=>fn(input)=>if a.weight*a.stackAmount>0f64 {
        applyWeight(input,sample(a.id,input),a.weight*a.stackAmount)
    } else {input});
}
pub fn lookupTexel(group:List<Active>,index:u32,continuous:Bool,sample:fn(u32,RGB)->RGB)->RGB {
    return stored(evaluate(group,index,sample),continuous);
}
fn stored(c:RGB,continuous:Bool)->RGB {
    if !finite(c) {return c;}
    if continuous {return rgb(half(c.r),half(c.g),half(c.b));}
    return unpack(litWord(c));
}
// Stream contiguous ranges in original layer/green/blue/red order. A row
// is 625 texels and a full layer is 15625. Lit groups always use RGBA8.
pub fn uploadLookup(first:u32,count:u32,continuous:Bool,apply:fn(RGB)->RGB)->List<RGB> {
    if first>=15625 {return [];}
    let size=choose(count>15625-first,15625-first,count);
    return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(v)=>stored(apply(lattice(first+i)),continuous));
}
record Camera {eye:rig.Point,view:rig.Matrix,near:f64,far:f64,x:f64,y:f64,ortho:Bool,}
record Pixel {x:u32,y:u32,depth:f64,color:RGB,}
// view is the world-to-camera rotation (rows). The source view's inverse
// rotation is used for the ray, including the orthographic camera case.
pub fn worldLookPoint(cam:Camera,x:f64,y:f64,depth:f64)->Option<rig.Point> {
    if depth<0f64 || depth>=0.999f64 {return None;}
    let z=cam.near*(1f64-depth)+cam.far*depth;
    let k=choose(cam.ortho,1f64,z);
    let v=rig.point((x*2f64-1f64)*cam.x*k,(y*2f64-1f64)*cam.y*k,-z);
    return Some(rig.add(cam.eye,rig.apply(rig.transpose(cam.view),v)));
}
fn pixelMasks(s:Stages,cam:Camera,p:Pixel)->List<f64> {
    if !s.frame.volume.fold(fn(v)=>true,fn(u)=>false) {return [];}
    let u=(f64_from_u32(p.x)+0.5f64)/f64_from_u32(s.width);
    let v=(f64_from_u32(p.y)+0.5f64)/f64_from_u32(s.height);
    return worldLookPoint(cam,u,v,p.depth).fold(fn(at)=>masks(s.frame,at),fn(unit)=>[]);
}
fn tile(x:Axis,y:Axis,z:u32,read:fn(u32)->RGB)->RGB {
    let a=blend(read(lutIndex(0,x.lo,y.lo,z)),read(lutIndex(0,x.hi,y.lo,z)),x.t);
    let b=blend(read(lutIndex(0,x.lo,y.hi,z)),read(lutIndex(0,x.hi,y.hi,z)),x.t);
    return blend(a,b,y.t);
}
// Interpolate at native lookup precision. Resident RGBA8 and three-word
// half-rounded pages can be sampled without expanding to a second RGB list.
pub fn sampleWith(c:RGB,read:fn(u32)->RGB)->RGB {
    let x=axis(c.r);
    let y=axis(c.g);
    let z=axis(c.b);
    return blend(tile(x,y,z.lo,read),tile(x,y,z.hi,read),z.t);
}
pub fn sampleLookup(c:RGB,texels:List<RGB>)->RGB {
    return sampleWith(c,fn(i)=>texels.at_or(i,black()));
}
record Destination {direct:Bool,source:Address,}
// Grade before the NEAREST blit. Resolve output coordinates before
// reading the depth and color at the same source pixel.
pub fn destination(s:Stages,size:Address,at:Address)->Option<Destination> {
    if s.released || s.width==0 || s.height==0 || at.x>=size.x || at.y>=size.y {return None;}
    let direct=size.x==s.width && size.y==s.height;
    let src=if direct {at} else {Address{x:nearestSource(at.x,s.width,size.x),y:nearestSource(at.y,s.height,size.y)}};
    return Some(Destination{direct:direct,source:src});
}
// fetch(layer, color) samples the selected frame LUT, e.g. via sampleLookup.
pub fn present(s:Stages,p:Pixel,cam:Camera,fetch:fn(u32,RGB)->RGB)->RGB {
    if p.x>=s.width || p.y>=s.height || s.released {return p.color;}
    if s.blackStable && p.color==black() {return p.color;}
    let weights=pixelMasks(s,cam,p);
    var color:RGB=p.color;
    var i:u32=0;
    for group in s.frame.layers {
        let amount=coverage(weights,group.channel)*group.amount;
        if amount>0f64 {color=blend(color,fetch(i,color),amount);}
        i=i+1;
    }
    return foldl(s.palettes,color,fn(policy)=>fn(v)=>quantizeStage(policy,v,p.x,s.height-1-p.y,true));
}
fn nearestSource(p:u32,source:u32,destinationSize:u32)->u32 {
    let k=(f64_from_u32(p)+0.5f64)*f64_from_u32(source)/f64_from_u32(destinationSize);
    return u32_from_f64(floor(k)).fold(fn(i)=>i,fn(u)=>0);
}

// The storage path preserves the existing lit-layer prefix. A post pass
// appends a directory, one compact tile per palette, optional grade voxels
// and frame layers. Each upload carries an absolute word offset so a host
// can stream one texture row at a time in any order.
record StagePage {offset:u32,words:List<u32>,}
record LookupTable {offset:u32,continuous:Bool,rules:List<Active>,}
record Volume {offset:u32,bytes:List<u32>,}
record Stream {size:u32,control:StagePage,lit:List<LookupTable>,frame:List<LookupTable>,volume:Volume,}
fn asWord(v:f64)->u32 {return f32_bits(f32_from_f64(v));}
fn vector(p:rig.Point)->List<u32> {return [asWord(p.x),asWord(p.y),asWord(p.z)];}
fn coordinate(v:f64)->u32 {return u32_from_f64(v).fold(fn(i)=>i,fn(e)=>0);}
fn validGrade(g:spatial.Grade)->Bool {
    let size=g.bounds.size;
    return spatial.valid(g.bounds,g.names) && length(g.bytes)==coordinate(size.x*size.y*size.z)*4;
}
fn volumeHeader(g:spatial.Grade,offset:u32)->List<u32> {
    let size=g.bounds.size;
    let head:List<u32>=[offset,coordinate(size.x),coordinate(size.y),coordinate(size.z)];
    return head.concat(vector(g.bounds.min)).concat(vector(spatial.context(Some(g)).invSpan));
}
fn head(s:Stages,offset:u32)->List<u32> {
    let first:List<u32>=[length(s.frame.layers),length(s.palettes),choose(s.blackStable,1,0)];
    return first.concat(s.frame.volume.fold(fn(g)=>volumeHeader(g,offset),fn(u)=>[0,0,0,0,0,0,0,0,0,0]));
}
fn tableSize(continuous:Bool)->u32 {return choose(continuous,46875,15625);}
fn paletteLength(s:Stages)->f64 {
    var total:f64=0f64;
    for p in s.palettes {total=total+48f64+f64_from_u32(length(p.ranks));}
    return total;
}
fn palettePayload(palettes:List<Palette>,offset:u32)->List<u32> {
    var directory:Buffer<u32>=Buffer.empty();
    var colors:Buffer<u32>=Buffer.empty();
    var at:u32=offset;
    for p in palettes {
        let block=paletteWords(p);
        directory=directory.push(at).push(p.count).push(length(p.packed)).push(p.width).push(p.height).push(asWord(p.amount));
        for word in block {colors=colors.push(word);}
        at=at+length(block);
    }
    return directory.freeze().concat(colors.freeze());
}
fn layerPayload(s:Stages,at:u32,wide:Bool)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var start:u32=at;
    for row in s.frame.layers {
        out=out.push(start).push(asWord(row.channel)).push(asWord(row.amount));
        start=start+tableSize(wide);
    }
    return out.freeze();
}
fn withPost(s:Stages,prefix:Stream)->Result<Stream,String> {
    let wide=s.frame.volume.fold(fn(g)=>true,fn(u)=>false);
    let bytes=s.frame.volume.fold(fn(g)=>g.bytes,fn(u)=>[]);
    let n=length(s.frame.layers);
    let count=13+3*n+6*length(s.palettes);
    let total=f64_from_u32(prefix.size)+f64_from_u32(count+tableSize(wide)*n+wrapping_shr(length(bytes),2))+paletteLength(s);
    if total>4294967295f64 {return Err("Stage storage too large");}
    let colors=palettePayload(s.palettes,prefix.size+count);
    let voxels=Volume{offset:prefix.size+13+3*n+length(colors),bytes:bytes};
    let start=voxels.offset+wrapping_shr(length(bytes),2);
    let header=head(s,voxels.offset).concat(layerPayload(s,start,wide)).concat(colors);
    let frame=s.frame.layers.map_indexed(fn(i)=>fn(row)=>LookupTable{offset:start+i*tableSize(wide),continuous:wide,rules:row.rules});
    return Ok(Stream{..prefix,control:StagePage{offset:prefix.size,words:header},frame:frame,volume:voxels,
        size:start+n*tableSize(wide)});
}
pub fn stream(s:Stages)->Result<Stream,String> {
    if s.released {return Err("Color stages disposed");}
    if length(s.surfaces.groups)>274877 {return Err("Stage storage too large");}
    let tables=s.surfaces.groups.map_indexed(fn(i)=>fn(group)=>LookupTable{offset:i*15625,continuous:false,rules:group});
    let end=length(tables)*15625;
    let prefix=Stream{size:end,lit:tables,control:StagePage{offset:end,words:[]},frame:[],volume:Volume{offset:0,bytes:[]}};
    if !s.post {return Ok(prefix);}
    if length(s.frame.layers)>64 || length(s.palettes)>64 {return Err("Expected up to 64 render stage rules");}
    if length(s.palettes.filter(fn(p)=> !validPalette(p)))>0 {return Err("Invalid stage palette");}
    if !s.frame.volume.fold(fn(g)=>validGrade(g),fn(u)=>true) {return Err("Invalid stage volume");}
    return withPost(s,prefix);
}
// A byte LUT uses one RGBA8 word. Each spatial layer stores the three
// half-rounded RGB channels as f32 words, just like the surface rows.
pub fn tablePage(job:LookupTable,first:u32,count:u32,sample:fn(u32,RGB)->RGB)->StagePage {
    let lo=choose(first>15625,15625,first);
    let n=choose(count>15625-lo,15625-lo,count);
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    while i<n limit 15625 {
        let c=evaluate(job.rules,lo+i,sample);
        if finite(c) {
            if job.continuous {out=out.push(surfaceWord(c.r)).push(surfaceWord(c.g)).push(surfaceWord(c.b));}
            else {out=out.push(litWord(c));}
            i=i+1;
        } else {
            // Discard the whole page on an invalid lookup. The checked
            // display path reports the failure before installing any row.
            out=Buffer.empty();
            i=n;
        }
    }
    return StagePage{offset:job.offset+lo*choose(job.continuous,3,1),words:out.freeze()};
}
fn voxel(bytes:List<u32>,k:u32)->u32 {
    return (bytes.at_or(k,0)&255)|wrapping_shl(bytes.at_or(k+1,0)&255,8)|
        wrapping_shl(bytes.at_or(k+2,0)&255,16)|wrapping_shl(bytes.at_or(k+3,0)&255,24);
}
pub fn volumePage(v:Volume,first:u32,count:u32)->StagePage {
    let size=wrapping_shr(length(v.bytes),2);
    let lo=choose(first>size,size,first);
    let n=choose(count>size-lo,size-lo,count);
    let out=buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(a)=>voxel(v.bytes,4*(lo+i)));
    return StagePage{offset:v.offset+lo,words:out};
}
