module Studio.SplatBandTest;
import "../src/render_splat_upload.ink" as u;
import "../src/render_budget.ink" as budget;
import "../src/render_splats.ink" as splats;
import "../src/splats_codec.ink" as codec;

// First of 18432 boneOwl-coat rows (blob 97d3e2891b1f29597706a204cfa4561d224de47d).
// Re-encoded as one IRC1 row by Studio ee23e527. Values below are from
// e1d8ce65 editor/plumage.js decode / use with joint 97 and strength .42.
fn owl()->List<u32> {
    return [73,82,67,49,1,0,0,0,0,90,78,181,63,0,234,89,242,63,0,58,188,184,190,0,98,236,186,62,
        0,21,57,148,59,0,158,106,160,187,0,25,207,135,59,0,56,11,211,74,0,155,143,250,59,
        0,16,94,196,187,0,8,94,181,59,0,0,0,64,65,0,0,0,0,0,0,0,0,128,63,0,21,175,59,62,0,0,0,0,0];
}
fn sheet()->Result<u.Sheet,String> {return u.decodeSheet("boneOwl",owl(),1,0.42f64);}
fn test_decode_strength_once()->Bool {
    return codec.decode(owl()).fold(fn(v)=>v.count==1&&f64_from_f32(v.data.at_or(3,0.0))==0.365084707736969f64,fn(e)=>false)&&
        sheet().fold(fn(s)=>f64_from_f32(s.data.at_or(3,0.0))==0.1533355712890625f64,fn(e)=>false)&&
        u.decodeSheet("boneOwl",owl(),2,1f64).fold(fn(v)=>false,fn(e)=>e=="Expected 2 splat rows, got 1");
}
fn edge()->u.Transfer {
    return u.Transfer{rect:splats.Rectangle{x:2044,y:0,width:4,height:1,offset:8176},read:16,zeros:0};
}
fn resident(s:u.Sheet)->Bool {
    let first=u.placeSheet(buffer_fill(515*16,-1.0),u.reserve(511,4,97),s);
    let ok=first.error==""&&first.band.count==1&&first.writes==[edge()]&&
        first.spans==[budget.Span{start:511,end:512}];
    let again=u.placeSheet(first.data,first.band,s);
    let raw=again.data.freeze();
    let row=raw.drop(8176).take(16);
    return ok&&again.error==""&&length(again.writes)==0&&length(again.rows)==0&&length(again.spans)==0&&
        raw.at_or(8175,0.0)== -1.0&&raw.at_or(8192,0.0)== -1.0&&row.at_or(12,0.0)==97.0&&row.at_or(13,0.0)==98.0&&
        row.take(12)==s.data.take(12)&&row.drop(14)==s.data.drop(14)&&s.data.at_or(13,0.0)==1.0&&
        u.payload(raw,edge()).fold(fn(v)=>v==row,fn(e)=>false);
}
fn test_identical_sheet_preserves_palette()->Bool {
    return sheet().fold(fn(s)=>resident(s),fn(e)=>false);
}
fn crossing(s:u.Sheet)->Bool {
    let rows=u.Sheet{..s,count:3,data:s.data.concat(s.data).concat(s.data)};
    let second=u.Transfer{rect:splats.Rectangle{x:0,y:1,width:8,height:1,offset:8192},read:32,zeros:0};
    let editor=u.Transfer{rect:splats.Rectangle{x:0,y:0,width:2048,height:2,offset:0},read:8240,zeros:8144};
    let change=u.placeSheet(buffer_fill(515*16,-1.0),u.reserve(511,4,48),rows);
    let ok=change.error==""&&change.writes==[edge(),second]&&change.rows==[editor];
    let failed=u.placeSheet(change.data,u.reserve(511,2,48),rows);
    let raw=failed.data.freeze();
    return ok&&failed.error!=""&&length(failed.writes)==0&&raw.at_or(8224,0.0)== -1.0&&
        raw.at_or(8221,0.0)==49.0&&u.payload(raw,second).fold(fn(p)=>length(p)==32&&p.at_or(12,0.0)==48.0,fn(e)=>false);
}
fn test_partial_row_upload_and_capacity()->Bool {return sheet().fold(fn(s)=>crossing(s),fn(e)=>false);}
fn test_thaw_without_reupload()->Bool {
    let b=u.Band{..u.reserve(511,32768,97),sheet:"boneOwl",count:18432};
    return u.drawEnd(b,13.7f64,0.55f64)==5883&&u.drawEnd(b,13.7f64,0f64)==11710&&
        u.drawEnd(b,23.1f64,1f64)==518&&u.drawEnd(b,0f64,0f64)==18943&&u.drawEnd(b,24f64,0f64)==511;
}
