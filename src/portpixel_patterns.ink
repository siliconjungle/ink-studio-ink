module StudioPortPixelPatterns;
import "portpixel_raised.ink" as k;
import "portpixel_look.ink" as p;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Surface { x:f64,y:f64,z:f64,nx:f64,ny:f64,nz:f64,pixel:f64,band:f64,count:f64,seed:f64, }
record Hit { tex:f64,body:f64,below:f64,above:f64,left:f64,cell:List<f64>,key:f64, }
pub fn surface(x:f64,y:f64,z:f64,nx:f64,ny:f64,nz:f64,px:f64,fp:f64,t:f64,count:f64,seed:f64)->Surface {
    return Surface{x:x,y:y,z:z,nx:nx,ny:ny,nz:nz,pixel:k.level(px,fp),band:p.band(t,count),count:count,seed:seed};
}
fn hit(s:Surface,tex:f64,body:f64,below:f64,above:f64,left:f64,cell:List<f64>,key:f64)->Hit {
    return Hit{tex:k.rampStep(s.count,s.band,tex),body:k.rampStep(s.count,s.band,body),
        below:k.rampStep(s.count,s.band,below),above:k.rampStep(s.count,s.band,above),
        left:k.rampStep(s.count,s.band,left),cell:cell,key:key};
}
pub fn pitch(detail:f64)->f64 { return 1f64/detail; }
fn shr(x:f64,power:f64)->f64 { return floor(x/m.pow(2f64,power)); }
fn merge(kind:String,cell:List<f64>,level:f64)->List<f64> {
    if level<=0f64 { return cell; }
    let a=cell.at_or(0,0f64);
    let b=cell.at_or(1,0f64);
    let c=cell.at_or(2,0f64);
    let coarse=m.max(0f64,level-1f64);
    if kind=="masonry" { return [a,shr(b,coarse),shr(c,level+1f64)]; }
    if kind=="planks" || kind=="tiles" { return [shr(a,coarse),shr(b,level),c]; }
    if kind=="thatch" { return [shr(a,level),b,c]; }
    return cell;
}
pub fn pinned(kind:String,cell:List<f64>,fp:f64,px:f64,value:f64)->f64 {
    if length(cell)==0 || value!=value || !(fp>px) { return value; }
    let scale=m.min(m.log2(fp/px),3.99f64);
    let level=floor(scale);
    let next=merge(kind,cell,level+1f64);
    let hash=p.hash(next.at_or(0,0f64),next.at_or(1,0f64),next.at_or(2,0f64),4099f64);
    let chosen=if hash<scale-level { next } else { merge(kind,cell,level) };
    return ((chosen.at_or(0,0f64)+50000f64)*1e5f64+(chosen.at_or(1,0f64)+50000f64))*1e5f64+(chosen.at_or(2,0f64)+50000f64);
}
fn horizontal(s:Surface)->f64 { return if m.abs(s.nx)>m.abs(s.nz) { s.z } else { s.x }; }
fn key(a:f64,b:f64)->f64 { return (a+50000f64)*100000f64+(b+50000f64); }
pub fn tiles(s:Surface,w:f64,h:f64,notch:f64)->Hit {
    let tw=w*s.pixel;
    let th=h*s.pixel;
    let row=floor(s.y/th);
    let u=horizontal(s)+n.remainder(row,2f64)*0.5f64*tw;
    let col=floor(u/tw);
    let v=s.y-row*th;
    let fv=v+(if p.hash(col,row,1f64,s.seed)<0.18f64 { s.pixel } else { 0f64 });
    let body=if p.hash(col,row,0f64,s.seed)<0.08f64 { -1f64 } else { 0f64 };
    let tex=if fv<s.pixel*0.95f64 { -2f64 } else { if fv<s.pixel*1.95f64 { 1f64 } else {
        if u-col*tw<s.pixel*0.95f64 { -1f64 } else { body } }};
    return hit(s,tex,body,1f64,-2f64,if v<th*notch { -1f64 } else { body },[row,col,1f64],key(row,col));
}
record Bundle { col:f64,sag:f64, }
fn bundle(s:Surface,row:f64,bw:f64,droop:f64)->Bundle {
    let col=floor((horizontal(s)+p.hash(row,0f64,2f64,s.seed)*bw)/bw);
    return Bundle{col:col,sag:floor(p.hash(col,row,1f64,s.seed)*(droop+0.999f64))*s.pixel};
}
pub fn thatch(s:Surface,course:f64,width:f64,droop:f64)->Hit {
    let ch=course*s.pixel;
    let bw=width*s.pixel;
    let base=floor(s.y/ch);
    let next=bundle(s,base+1f64,bw,droop);
    let row=if s.y-base*ch>=ch-next.sag { base+1f64 } else { base };
    let current=bundle(s,row,bw,droop);
    let top=(row+1f64)*ch-bundle(s,row+1f64,bw,droop).sag-s.y;
    let foot=s.y-(row*ch-current.sag);
    let h=p.hash(current.col,row,3f64,s.seed);
    let body=if h<0.28f64 { -1f64 } else { if h>0.82f64 { 1f64 } else { 0f64 } };
    let tex=if foot<s.pixel*0.95f64 { 1f64 } else { if top<s.pixel*0.95f64 { -2f64 } else { body } };
    return hit(s,tex,body,1f64,-2f64,-1f64,[row,0f64,6f64],row+50000f64);
}
fn board_cross(s:Surface,axis:String)->f64 {
    if axis=="y" { return horizontal(s); }
    if m.abs(s.ny)>0.7f64 { return if axis=="x" { s.z } else { s.x }; }
    return s.y;
}
pub fn planks(s:Surface,width:f64,axis:String)->Hit {
    let w=width*s.pixel;
    let a=if axis=="x" { s.x } else { if axis=="z" { s.z } else { s.y } };
    let c=board_cross(s,axis);
    let start=floor(c/w);
    let wide=p.hash(start,9f64,0f64,s.seed)<0.3f64 && n.truthy(n.remainder(start,2f64));
    let board=if wide { start-1f64 } else { start };
    let f=c-start*w;
    let span=(6f64+10f64*p.hash(board,0f64,0f64,s.seed))*s.pixel*4f64;
    let e=a+p.hash(board,1f64,0f64,s.seed)*span;
    let seg=floor(e/span);
    let body=if p.hash(board,seg,4f64,s.seed)<0.2f64 { -1f64 } else { 0f64 };
    let gap=(f<s.pixel*0.95f64 && !wide) || e-seg*span<s.pixel*0.95f64;
    let grain=m.abs(f-w*(0.3f64+0.4f64*p.hash(board,2f64,seg,s.seed)))<s.pixel*0.5f64 &&
        p.hash(board,floor(a/(s.pixel*3f64)),3f64,s.seed)<0.5f64;
    let tex=if gap { -2f64 } else { if grain { -1f64 } else { body } };
    return hit(s,tex,body,-2f64,body,-2f64,[board,seg,0f64],key(board,seg));
}
record Stone { row:f64,face:f64,slot:f64,su:f64,fv:f64,width:f64,height:f64,seed:f64, }
fn stone(s:Surface,w:f64,h:f64)->Stone {
    let uv=k.uvOf(s.x,s.y,s.z,s.nx,s.ny,s.nz);
    let face=uv.at_or(2,0f64);
    let v=uv.at_or(1,0f64);
    let row=floor(v/h);
    let off=n.remainder(row,2f64)*0.5f64*w+p.hash(row,face,0f64,s.seed)*w*0.3f64;
    let u=uv.at_or(0,0f64)+off;
    let slot=floor(u/w);
    return Stone{row:row,face:face,slot:slot,su:u-slot*w,fv:v-row*h,width:w,height:h,seed:s.seed};
}
fn joint(c:Stone,slot:f64)->Bool { return p.hash(slot,c.row,c.face,c.seed+7f64)>0.28f64; }
fn split(c:Stone,slot:f64)->Bool { return p.hash(slot,c.row,c.face,c.seed+9f64)>0.86f64; }
fn shade(c:Stone,col:f64,vary:f64)->f64 {
    let h=p.hash(col,c.row,c.face,c.seed+3f64);
    return if h<vary*0.6f64 { -1f64 } else { if h>1f64-vary*0.4f64 { 1f64 } else { 0f64 } };
}
fn last(c:Stone)->f64 {
    var col:f64=0f64;
    var done:Bool=false;
    for i in 0..4 {
        let slot=c.slot-1f64-f64_from_u32(i);
        if !done {
            let half=split(c,slot);
            col=slot*2f64+(if half { 1f64 } else { 0f64 });
            done=half || joint(c,slot);
        }
    }
    return col;
}
pub fn masonry(s:Surface,w:f64,h:f64,depth:f64,vary:f64)->Hit {
    let c=stone(s,w*s.pixel,h*s.pixel);
    let keep=joint(c,c.slot);
    let half=split(c,c.slot) && c.su>c.width/2f64;
    let col=if half { c.slot*2f64+1f64 } else { if keep { c.slot*2f64 } else { last(c) } };
    let texcol=if keep { col } else { (c.slot-1f64)*2f64+1f64 };
    let fu=if half { c.su-c.width/2f64 } else { c.su };
    let gap=c.fv<s.pixel*0.95f64 || (fu<s.pixel*0.95f64 && (keep || half));
    let highlight=if s.band<s.count-1f64 { 1f64 } else { 0f64 };
    let tex=if gap { -depth } else { shade(c,texcol,vary)+(if c.fv>c.height-s.pixel*1.05f64 { highlight } else { 0f64 }) };
    let body=shade(c,col,vary);
    return hit(s,tex,body,-depth,body+highlight,-depth,[c.face,c.row,col],
        c.face*1e9f64+(c.row+50000f64)*100000f64+(col+50000f64));
}
