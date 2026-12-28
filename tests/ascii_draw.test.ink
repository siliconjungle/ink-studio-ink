module Studio.AsciiDrawTests;
import "../src/porttype_ascii.ink" as a;

// KIT.ascii.draw from kit/kza-ascii.js, ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// RGB digests are FNV-1a over the complete original Uint8Array.
fn digest(bytes:List<u32>)->u32 {
    var h:u32=2166136261;
    for x in bytes {h=(h ^ x)*16777619;}
    return h;
}
fn zero()->u32 {return 0;}
fn art()->a.Picture {
    let bytes=buffer_fill(351,0).freeze().map_indexed(fn(i)=>fn(v)=>rem_or(i*37+quot_or(i,13,0)*91,256,0));
    return a.Picture{..a.picture(13,9,bytes),px:2,palette:Some([0x081130,0x636363,0x774038,0x36aacc,0xe0bb87,0xf2f2ff])};
}
fn test_draw_clipped_cells_and_picture_defaults()->Bool {
    return a.draw(art(),a.defaults()).fold(fn(d)=>
        d.w==26 && d.h==18 && d.cols==3 && d.rows==2 && length(d.rgb)==1404 &&
        d.text=="hhT\n]]D" && d.glyph==[72,72,52,61,61,36] &&
        d.fg==[4,4,4,5,3,5] && d.bg==[1,1,1,1,1,3] && digest(d.rgb)==4144616761,
        fn(e)=>false);
}
fn symbolRows(p:a.Plan)->Bool {
    let pic=art();
    let frame=a.drawPrepared(p,pic);
    let last=a.drawRow(p,pic,1);
    return frame.fold(fn(d)=>d.w==13 && d.h==9 && d.text=="▓☻♪\n▐▐◙" &&
        d.glyph==[97,140,151,137,137,148] && d.fg==[3,3,3,3,3,3] && d.bg==[1,1,1,1,1,3] &&
        digest(d.rgb)==2251538843 && last.fold(fn(b)=>b.text=="▐▐◙" && b.top==8 && b.height==1 &&
            b.rgb==d.rgb.drop(312),fn(e)=>false),fn(e)=>false) &&
        a.drawRow(p,pic,2).fold(fn(b)=>false,fn(e)=>true) &&
        a.drawPrepared(p,a.picture(1,1,[0,0,0])).fold(fn(d)=>false,fn(e)=>true);
}
fn test_retained_atlas_and_alphabet_changes()->Bool {
    let atlas=a.atlas(a.circles());
    let symbols=a.Options{..a.defaults(),set:"symbols",g:1f64,px:1,colour:"ink",ink:Some(3)};
    let braille=a.Options{..a.defaults(),set:"braille",colour:"mono",ink:Some(259)};
    let blocks=a.Options{..a.defaults(),set:"blocks",g:1.5f64,pal:Some([0,0xffffff,0x44aabb])};
    return a.prepare(atlas,art(),symbols).fold(fn(p)=>symbolRows(p),fn(e)=>false) &&
        a.prepare(atlas,art(),braille).fold(fn(p)=>a.drawPrepared(p,art()).fold(fn(d)=>
            d.text=="⠿⠿⠏\n⢸⢸⡿" && d.glyph==[312,312,272,419,419,376] &&
            d.fg==[3,3,3,3,3,3] && d.bg==[0,0,0,0,0,0] && digest(d.rgb)==86131757,
            fn(e)=>false),fn(e)=>false) &&
        a.prepare(atlas,art(),blocks).fold(fn(p)=>a.drawPrepared(p,art()).fold(fn(d)=>
            d.text=="==╬\n╪▀▒" && d.glyph==[29,29,123,131,138,96] &&
            d.fg==[1,1,1,2,2,1] && d.bg==[2,2,2,0,0,2] && digest(d.rgb)==650342657,
            fn(e)=>false),fn(e)=>false);
}
fn test_repaint_sparse_detail_and_preserve_empty_line()->Bool {
    let atlas=a.atlas(a.circles());
    let opts=a.Options{..a.defaults(),g:1f64,set:"unknown"};
    let blank:Buffer<u32>=buffer_fill(144,0);
    let white=blank.set(0,255).set(1,255).set(2,255).freeze();
    let single:a.Picture=a.picture(6,8,white);
    let marked=a.Picture{..a.picture(6,8,white),detail:[1]};
    let pixels:List<u32>=buffer_fill(576,0).freeze().map_indexed(fn(i)=>fn(v)=>choose(rem_or(i,36,0)>=18 || i>=288,zero(),255));
    let quadrant=a.picture(12,16,pixels);
    return a.prepare(atlas,single,opts).fold(fn(p)=>
        a.drawPrepared(p,single).fold(fn(d)=>d.text=="" && d.glyph==[0],fn(e)=>false) &&
        a.drawPrepared(p,marked).fold(fn(d)=>d.text=="`" && d.glyph==[64] && digest(d.rgb)==3836200123,fn(e)=>false),
        fn(e)=>false) &&
        a.prepare(atlas,quadrant,opts).fold(fn(p)=>a.drawPrepared(p,quadrant).fold(fn(d)=>
            d.text=="@\n" && d.glyph==[32,0,0,0] && digest(d.rgb)==36870901,fn(e)=>false),fn(e)=>false);
}
fn test_large_palette_and_invalid_index()->Bool {
    let atlas=a.atlas(a.circles());
    let pic=a.picture(1,1,[255,255,255]);
    let inks:Buffer<u32>=buffer_fill(257,0);
    let pal=inks.set(256,0xffffff).freeze();
    let valid=a.Options{..a.defaults(),colour:"mono",pal:Some(pal)};
    let invalid=a.Options{..a.defaults(),pal:Some([])};
    return a.prepare(atlas,pic,valid).fold(fn(p)=>a.drawPrepared(p,pic).fold(fn(d)=>
        d.text=="@" && d.fg==[256] && d.bg==[0] && digest(d.rgb)==1253111735,fn(e)=>false),fn(e)=>false) &&
        a.prepare(atlas,pic,invalid).fold(fn(p)=>a.drawPrepared(p,pic).fold(fn(d)=>false,fn(e)=>true),fn(e)=>false);
}
fn test_dab_set_does_not_consume_wind_bit()->Bool {
    return a.sets()==["ascii","symbols","braille","blocks"] && a.flag()==2048 &&
        a.setOf(4096+16384)== -1f64 && a.setOf(2048+8192)==0f64 &&
        a.setOf(2048+4096)==1f64 && a.setOf(2048+16384)==2f64 && a.setOf(2048+4096+8192+16384)==3f64;
}

fn test_raw_font_and_retained_coverage_match()->Bool {
    let atlas=a.atlas(a.circles());
    let raw=a.Surface{pixels:atlas.pixels,width:384f64,per:64f64};
    let pic=art();
    return a.prepare(atlas,pic,a.defaults()).fold(fn(p)=>a.drawRow(p,pic,1).fold(fn(b)=>
        length(p.coverage)==768 && b.rgb==a.render(raw,p.grid,b.cells,p.settings.pal,1f64,16f64,2).bytes,
        fn(e)=>false),fn(e)=>false);
}
fn test_repertoire_and_empty_bands()->Bool {
    let atlas=a.atlas(a.circles());
    var h:u32=2166136261;
    for letter in a.characters(atlas) {
        for i in 0..3 {
            if i<string_byte_len(letter) {
                let byte=string_byte_at(letter,i).fold(fn(v)=>v,fn(unit)=>0);
                h=(h ^ byte)*16777619;
            }
        }
    }
    let empty=a.picture(0,20,[]);
    return h==785963943 && a.prepare(atlas,empty,a.defaults()).fold(fn(p)=>a.drawPrepared(p,empty).fold(fn(d)=>
        d.cols==0 && d.rows==2 && d.text=="\n" && length(d.rgb)==0,fn(e)=>false),fn(e)=>false);
}
