module Studio.GeometryCurveText;
import "geometry_path.ink" as p;
import "geometry_curve_source.ink" as source;
import "geometry_voxel_text.ink" as utf;
import "portcurve_sampling.ink" as k;
import "rig.ink" as v;

// kt-nodes.js has a dedicated 4 by 6 stroke alphabet for poly2.
// Pairs of digits are coordinates in grid units, with positive Y up.
fn alphabet()->List<List<String>> {
    return [
        ["0004264440","0343"],["00063645443303","3342413000"],["4536160501103041"],["00062644422000"],
        ["40000646","0333"],["000646","0333"],["45361605011030414323"],["0006","4046","0343"],
        ["1030","2026","1636"],["4641301001"],["0006","4602","1340"],["060040"],["0006234640"],
        ["00064046"],["100105163645413010"],["00063645443303"],["100105163645413010","2240"],
        ["00063645443303","2340"],["453616050413334241301001"],["0646","2620"],["060110304146"],
        ["062046"],["0610233046"],["0640","0046"],["062346","2320"],["06460040"],
        ["100105163645413010","0145"],["152620","1030"],["05163645440040"],["05163645443313","334241301001"],
        ["30360242"],["460604344341301001"],["453616050110304142331302"],["064620"],
        ["13040516364544331302011030414233"],["443313040516364541301001"],
        ["2020"],["2111"],["1333"],["2425"],["2622","2020"],["05163645443323","2020"]
    ];
}
fn slot(ch:u32)->u32 {
    if ch>=65 && ch<=90 {return ch-65;}
    if ch>=48 && ch<=57 {return 26+ch-48;}
    if ch==46 {return 36;}
    if ch==44 {return 37;}
    if ch==45 {return 38;}
    if ch==39 {return 39;}
    if ch==33 {return 40;}
    if ch==63 {return 41;}
    return 42;
}
// Only uppercase results in the stroke alphabet need exact character
// values. An unsupported character still takes up one column. Unicode
// expansions in Greek and Armenian can take two or three columns.
fn unsupported(ch:u32)->List<u32> {
    if ch==912 || ch==944 || ch==8018 || ch==8020 || ch==8022 || ch==8119 || ch==8135 ||
        ch==8146 || ch==8147 || ch==8151 || ch==8162 || ch==8163 || ch==8167 || ch==8183 {return [0,0,0];}
    if ch==1415 || ch==8016 || (ch>=8064 && ch<=8111) || (ch>=8114 && ch<=8116) || ch==8118 || ch==8124 ||
        (ch>=8130 && ch<=8132) || ch==8134 || ch==8140 || ch==8150 || ch==8164 || ch==8166 ||
        (ch>=8178 && ch<=8180) || ch==8182 || ch==8188 || (ch>=64275 && ch<=64279) {return [0,0];}
    return [0];
}
fn upper(ch:u32)->List<u32> {
    if ch>=97 && ch<=122 {return [ch-32];}
    if ch<128 {return [ch];}
    if ch==223 {return [83,83];}
    if ch==305 {return [73];}
    if ch==329 {return [0,78];}
    if ch==383 {return [83];}
    if ch==496 {return [74,0];}
    if ch>=7830 && ch<=7834 {
        let forms:List<List<u32>>=[[72,0],[84,0],[87,0],[89,0],[65,0]];
        return forms.at_or(ch-7830,[]);
    }
    if ch>=64256 && ch<=64262 {
        let forms:List<List<u32>>=[[70,70],[70,73],[70,76],[70,70,73],[70,70,76],[83,84],[83,84]];
        return forms.at_or(ch-64256,[]);
    }
    return unsupported(ch);
}
fn digit(s:String,i:u32)->f64 {return f64_from_u32(string_byte_at(s,i).fold(fn(n)=>n,fn(err)=>48)-48);}
fn stroke(s:String,x:f64,y:f64)->List<p.XY> {
    return k.ids(quot_or(string_byte_len(s),2,0)).map(fn(i)=>p.XY{x:x+digit(s,2*i),y:y+digit(s,2*i+1)});
}
fn rows(chars:List<u32>,gap:f64)->List<List<p.XY>> {
    let font=alphabet();
    var x:f64=0f64;
    var y:f64=0f64;
    var lines:Buffer<List<p.XY>>=Buffer.empty();
    for c in chars {
        for ch in upper(c) {
            if ch==10 {x=0f64;y=y-9f64;} else {
                for code in font.at_or(slot(ch),[]) {lines=lines.push(stroke(code,x,y));}
                x=x+(if ch==32 {3f64} else {4f64+gap});
            }
        }
    }
    return lines.freeze();
}
fn centered(lines:List<List<p.XY>>,scale:f64)->List<List<p.XY>> {
    var lowX:f64=1e9f64;
    var highX:f64= -1e9f64;
    var lowY:f64=1e9f64;
    var highY:f64= -1e9f64;
    for line in lines {
        for point in line {
            lowX=v.min(lowX,point.x);highX=v.max(highX,point.x);
            lowY=v.min(lowY,point.y);highY=v.max(highY,point.y);
        }
    }
    let cx=(lowX+highX)/2f64;
    let cy=(lowY+highY)/2f64;
    return lines.map(fn(line)=>line.map(fn(pt)=>p.XY{x:(pt.x-cx)*scale,y:(pt.y-cy)*scale}));
}
record Options {size:f64,gap:Option<f64>,width:Option<f64>,layout:p.Layout,}
pub fn defaults(curve:source.Curve)->Options {
    return Options{size:0.22f64,gap:None,width:None,layout:p.layout(source.path(curve))};
}
pub fn text(curve:source.Curve,label:String,o:Options)->Result<p.Drawing,String> {
    let limit="Curve: text needs at most 512 characters";
    if string_byte_len(label)>2048 {return Err(limit);}
    // A supplementary character has two UTF-16 units but advances once.
    let chars=utf.units(label).filter(fn(c)=>c<56320 || c>57343);
    if length(chars)>512 {return Err(limit);}
    let width=o.width.fold(fn(w)=>w,fn(e)=>o.size*0.16f64);
    if !(o.size>=1e-4f64 && o.size<=1e3f64 && width>=1e-5f64 && width<=1e3f64) ||
        !o.gap.fold(fn(g)=>g>=0f64 && g<=1e3f64,fn(e)=>true) {return Err("Curve: invalid text size or spacing");}
    let scale=o.size/6f64;
    let gap=o.gap.fold(fn(g)=>g/scale,fn(e)=>1.6f64);
    return source.drawOnPath(curve,centered(rows(chars,gap),scale),width,o.layout);
}
