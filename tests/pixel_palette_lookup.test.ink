module Studio.PixelPaletteLookupTests;
import "../src/pixel_palette_lookup.ink" as lookup;
import "../src/rig.ink" as r;
import "../src/pixel_look.ink" as look;
fn test_duplicate_background()->Bool {
    return lookup.compile([0,0xffffff,0,0xffffff],4).fold(fn(p)=>p.all==[0,1] && p.solid==[1,2] &&
        lookup.nearest(p,r.zero(),false)==0 && lookup.nearest(p,r.zero(),true)==2,fn(e)=>false);
}
// PixelPaletteLookup.compile at ee23e527e767bd90a47edc8a817c6774dbfd7a83,
// little-endian words from texels. First 16 entries of scene.js Painted
// Palette at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
fn test_authored_texels()->Bool {
    let palette:List<u32>=[0x060911,0x111722,0x1b232e,0x253443,0x304255,0x40546a,0x52677d,0x66798d,
        0x80919e,0xa2aeb3,0x202820,0x2b3325,0x363e2e,0x414a34,0x4d5739,0x5c653e];
    return lookup.compile(palette,lookup.minColors()).fold(fn(p)=>
        lookup.texel(p,0)==0xffffff00 && lookup.texel(p,32768)==0xffffff01 &&
        lookup.texel(p,65535)==0xffffff09 && lookup.texel(p,16912)==0xffff0807 &&
        lookup.texel(p,4448)==0x0d0c0403,fn(e)=>false);
}
fn test_fifth_candidate_requires_full_search()->Bool {
    return lookup.compile([0x808080,0x818080,0x808180,0x808081,0x818181],5).fold(fn(p)=>
        lookup.texel(p,16912)==0xffffffff && lookup.texel(p,49680)==0x04030201 &&
        lookup.nearest(p,r.point(0.506f64,0.506f64,0.506f64),false)==4,fn(e)=>false);
}
fn test_edge_and_fallback()->Bool {
    return lookup.address(r.point(1f64,1f64,1f64),true)==Some(65535) &&
        lookup.address(r.point(-0.001f64,0f64,1f64),false)==None &&
        lookup.compile([0,0xffffff],2).fold(fn(p)=>
            lookup.nearest(p,r.point(0.5f64,0.5f64,0.5f64),false)==0 &&
            lookup.nearest(p,r.point(1.2f64,1f64,1f64),false)==1,fn(e)=>false);
}
fn bind(p:lookup.Lookup)->Bool {
    let sentinel=lookup.webgl(lookup.cold(),None);
    let upload=lookup.webgl(sentinel.resident,Some(p));
    let off=lookup.webgl(upload.resident,None);
    return sentinel.side==1 && upload.side==256 && off.side==0 &&
        lookup.webgl(off.resident,Some(p)).side==0;
}
fn test_texture_reuse()->Bool {
    return lookup.compile([0x12000000,0x000000],1).fold(fn(p)=>p.key==[0] && bind(p),fn(e)=>false);
}
// Two packed rows from the original compile(), on each side of the
// background exclusion switch. Slot x=16 needs a full scan in row 66.
fn rowSamples(p:lookup.Lookup)->Bool {
    let a=lookup.rasterRows(p,66,1);
    let b=lookup.rasterRows(p,194,1);
    return length(a)==256 && length(b)==256 &&
        a.at_or(0,0)==0xff030200 && a.at_or(15,0)==0x04030200 &&
        a.at_or(16,0)==0xffffffff && a.at_or(17,0)==0xffff0401 &&
        b.at_or(0,0)==0xffff0302 && b.at_or(15,0)==0xff040302 &&
        b.at_or(16,0)==0x04030201 && b.at_or(255,0)==0xffffff04;
}
fn test_packed_rows()->Bool {
    return lookup.compile([0x808080,0x818080,0x808180,0x808081,0x818181],5).fold(fn(p)=>rowSamples(p),fn(e)=>false);
}

// JS masks undefined trailing slots to black. Hit the same key via an
// explicit third colour, then touch it after six distinct compilations.
fn test_missing_slots()->Bool {
    return lookup.compile([0xff123456,0xffabcdef],3).fold(fn(p)=>p.key==[0x123456,0xabcdef,0] &&
        lookup.texel(p,0)==0xffffff02 && lookup.texel(p,32768)==0xffffff02 &&
        lookup.texel(p,65535)==0xffffff01,fn(e)=>false);
}
fn cached(c:lookup.Cache,colors:List<u32>,count:u32)->lookup.Compiled {
    return lookup.compileCached(c,colors,count).fold(fn(a)=>a,fn(e)=>lookup.Compiled{cache:c,table:lookup.build([],0)});
}
fn test_eviction_and_rebind()->Bool {
    let a=cached(lookup.emptyCache(),[0xff123456,0xffabcdef],3);
    let b=cached(a.cache,[0x123456],1);
    let first=lookup.webgl(lookup.cold(),Some(b.table));
    var state:lookup.Cache=b.cache;
    for i in 0..6 {state=cached(state,[i],1).cache;}
    let warm=cached(state,[0x123456,0xabcdef,0],3);
    let extra=cached(warm.cache,[99],1);
    let replaced=cached(extra.cache,[0x123456],1);
    let hit=cached(replaced.cache,[0x123456,0xabcdef,0],3);
    return length(hit.cache.recent)==8 && warm.table.identity==a.table.identity &&
        hit.table.identity==a.table.identity && replaced.table.identity!=b.table.identity &&
        lookup.webgl(first.resident,Some(b.table)).side==0 &&
        lookup.webgl(first.resident,Some(replaced.table)).side==256;
}

fn transition()->Result<Bool,String> {
    let colors:List<u32>=[0x060911,0x111722,0x1b232e,0x253443,0x304255,0x40546a,0x52677d,0x66798d,
        0x80919e,0xa2aeb3,0x202820,0x2b3325,0x363e2e,0x414a34,0x4d5739,0x5c653e,0xf6dc91];
    let contrast=look.Step{..look.step("contrast",1.06f64),pivot:0.35f64};
    let grade=look.Plan{..look.empty(),steps:[look.step("saturation",0.87f64),contrast]};
    let p=lookup.setPalette(colors,Some(16),grade)?;
    let short=lookup.setPalette(colors,Some(15),look.empty())?;
    return switchViews(p,short);
}
fn switchViews(p:lookup.Palette,short:lookup.Palette)->Result<Bool,String> {
    let a=lookup.bindPost(lookup.initial(),p,false,0)?;
    let b=lookup.bindPost(a.next,p,true,0)?;
    let c=lookup.bindPost(b.next,p,true,4)?;
    let d=lookup.bindPost(c.next,short,true,0)?;
    let e=lookup.bindPost(d.next,p,true,0)?;
    return Ok(a.side==0 && a.next.cache.last==0 && b.side==256 && c.table==None && c.additionRows==4 &&
        d.table==None && e.side==0 && e.table==b.table && p.count==16 && graded(p,short,a,b,d,e));
}
fn graded(p:lookup.Palette,short:lookup.Palette,a:lookup.Binding,b:lookup.Binding,d:lookup.Binding,e:lookup.Binding)->Bool {
    let at=r.point(0.25f64,0.33f64,0.416f64);
    return
        lookup.resolve(p,e,Some(16),at,false)==0xfbe39e &&
        lookup.resolve(p,b,None,at,false)==0x415368 && lookup.resolve(p,a,None,at,false)==0x415368 &&
        lookup.resolve(short,d,Some(16),at,false)==0xf6dc91;
}
fn test_addition_sampler_preserves_original_palette_and_direct_grades()->Bool {
    return transition()==Ok(true);
}
