module Studio.RenderColorStages;

// Display-referred channels. Surface RGB is a signed offset, never an
// absolute tint. The fourth float selects a one-based lit layer or zero.
record RGB {r:f64,g:f64,b:f64,}
record Row {delta:RGB,slot:u32,}
record Address {x:u32,y:u32,}
record Lookup {layer:u32,u0:f64,u1:f64,v:f64,blend:f64,}

fn rgb(r:f64,g:f64,b:f64)->RGB {return RGB{r:r,g:g,b:b};}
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
fn litWord(c:RGB)->u32 {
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
fn material(c:RGB,row:Row)->RGB {
    return rgb(clip(c.r+row.delta.r),clip(c.g+row.delta.g),clip(c.b+row.delta.b));
}
fn readChannel(words:List<u32>,i:u32)->f64 {return f64_from_f32(f32_from_bits(words.at_or(i,0)));}
fn rowAt(words:List<u32>,index:u32,enabled:Bool)->Row {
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
fn lattice(index:u32)->RGB {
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
fn lit(c:RGB,slot:f64,words:List<u32>)->RGB {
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
fn sourceAt(base:List<f32>,pixels:List<f32>,index:u32,ref:u32,masked:Bool)->Source {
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
fn prepareSurfaces(points:List<Surface>,capacity:u32,maximum:u32,reflection:List<Active>)->Result<Plan,String> {
    let height=rowHeight(length(points),capacity);
    if height>2097151 {return Err("Surface row buffer too large");}
    let trie=Paths{links:Map.empty(),nodes:0,masks:Map.empty(),samples:0,leaf:0};
    var layers:Layers=Layers{trie:trie,slots:Map.empty(),groups:Buffer.empty(),count:0,slot:0};
    var rows:Buffer<u32>=buffer_fill(height*2048,0);
    var used:Bool=false;
    var index:u32=0;
    for point in points {
        let c=if point.painted {materialDelta(point.packed,point.paint)} else {rgb(0f64,0f64,0f64)};
        layers=register(layers,point.shade);
        used=used || c.r!=0f64 || c.g!=0f64 || c.b!=0f64 || layers.slot!=0;
        rows=rows.set(index,surfaceWord(c.r));
        rows=rows.set(index+1,surfaceWord(c.g));
        rows=rows.set(index+2,surfaceWord(c.b));
        rows=rows.set(index+3,surfaceWord(f64_from_u32(layers.slot)));
        index=index+4;
    }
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
    fn stageSlice(i:u32,dx:u32,dy:u32,k:Vec2<f32>)->Vec3<f32> {
        let a=mix(stageTexel(i),stageTexel(i+dx),k.x);
        let b=mix(stageTexel(i+dy),stageTexel(i+dy+dx),k.x);
        return mix(a,b,k.y);
    }
    fn renderStageLut(color:Vec3<f32>,layer:u32)->Vec3<f32> {
        let q=clamp(color,Vec3<f32>(0.0,0.0,0.0),Vec3<f32>(1.0,1.0,1.0))*24.0;
        let r=u32(q.x);
        let g=u32(q.y);
        let b=u32(q.z);
        let k=fract(q);
        let origin=layer*15625u+g*625u+r;
        let dx=min(1u,24u-r);
        let dy=625u*min(1u,24u-g);
        let low=stageSlice(origin+b*25u,dx,dy,k.xy);
        let high=stageSlice(origin+min(b+1u,24u)*25u,dx,dy,k.xy);
        return mix(low,high,k.z);
    }
    // The rank tile follows RGB swatches in stageLit. p is measured from
    // the bottom left of the framebuffer. Resolve ties in authored order.
    fn renderStagePalette(c:Vec3<f32>,p:Vec2<i32>,start:u32,swatches:u32,tile:u32,side:u32,strength:f32)->Vec3<f32> {
        if swatches==0u {return c;}
        let weights=Vec3<f32>(0.30,0.55,0.15);
        var first=Vec3<f32>(0.0);
        var second=Vec3<f32>(0.0);
        var a=1000000000.0;
        var b=1000000000.0;
        for (var i=0u;i<swatches;i++) {
            let ink=stageTexel(start+i);
            let delta=ink-c;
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
        if swatches<2u || side==0u || strength<=0.0 {return first;}
        let address=tile+(u32(p.y)%side)*side+u32(p.x)%side;
        let rank=(f32(stageLit[address])+0.5)/f32(side*side);
        if rank>=0.5 {return first;}
        let axis=second-first;
        let k=0.5+(rank-0.5)*strength;
        if dot(weights*axis,c-first)>=k*dot(weights*axis,axis) {return second;}
        return first;
    }
    fn renderStageLit(color:Vec3<f32>,slot:f32)->Vec3<f32> {
        if slot>0.5 {return renderStageLut(color,max(1u,u32(slot))-1u);}
        return color;
    }
}
