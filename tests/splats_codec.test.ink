module Studio.SplatCodecTest;
import "../src/splats_codec.ink" as codec;
fn test_empty()->Bool {
    return codec.decode([73,82,67,49,0,0,0,0]).fold(fn(p)=>p.count==0 && length(p.data)==0,fn(e)=>false);
}

// First four rows of slate-crossing/overrides/rill/owlNest-coat.bin,
// blob d65a8d0a83a6c0c444e7b5c497723684420a1bc5 at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
// Retain the first four bytes of each plane, one compact and three
// exact tensors. JS SplatCodec.decode at ee23e527e767bd90a47edc8a817c6774dbfd7a83
// gives identical Float32Array words for this slice and the full sheet.
fn nest()->List<u32> {
    return [73,82,67,49,4,0,0,0,
        2,188,243,143,192,111,43,155,64,28,9,187,31,55,5,4,4,
        2,226,19,171,61,88,231,118,64,218,28,136,104,197,6,5,4,
        2,35,72,137,192,234,136,162,64,174,158,240,92,124,2,2,3,
        1,31,31,31,31,133,133,133,133,43,43,43,43,63,63,63,63,
        3,8,77,106,37,200,102,195,112,
        202,240,218,7,62,129,150,142,106,59,59,59,114,195,145,138,149,156,13,3,200,187,187,186,
        123,11,55,49,105,92,13,21,25,187,187,187,142,183,124,164,245,3,164,155,114,58,58,58,
        188,49,188,13,90,251,139,145,139,58,58,58,136,199,118,245,253,121,163,192,243,58,58,58,
        1,204,212,216,224,208,208,192,196,76,56,60,64,74,74,74,74,
        0,0,0,64,65,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
}
fn expected()->List<u32> {
    return [0xc05f82ce,0x3fc56281,0xc0008aaa,0x3f2b851f,0x3b9607ca,0xbb0d8a72,0xbb0d317b,0x4a4cd0cc,
        0x3aa4a48e,0x3a8b0dbc,0x3aa3f588,0x41400000,0,0,0,0,
        0xc065661f,0x3fcb264a,0xbffaf3f3,0x3f2b851f,0x3b8e3ef0,0xbb0395c3,0xbb15690b,0x4a38d0d4,
        0x3a9bf5b7,0x3a915a31,0x3ac0fdc7,0x41400000,0,0,0,0,
        0xc06aee4c,0x3fd05e6d,0xbff41280,0x3f2b851f,0x3b6a81da,0xbac89c91,0xbb195c37,0x4a3cc0d8,
        0x3a72037c,0x3a8bfbbc,0x3af37976,0x41400000,0,0,0,0,
        0xc06fc031,0x3fd486ce,0xbfec3413,0x3f2b851f,0x3b262993,0xba78a64c,0xbb14de08,0x4a40c4e0,
        0x3a0d3d2a,0x3a6dc6cc,0x3b18d863,0x41400000,0,0,0,0];
}
fn test_coat()->Bool {
    return codec.decodeLimited(nest(),4,Some(4)).fold(fn(p)=>p.count==4 &&
        p.data.map(fn(v)=>f32_bits(v))==expected(),fn(e)=>false);
}
fn change(i:u32,value:u32)->List<u32> {
    return nest().take(i).concat([value]).concat(nest().drop(i+1));
}
fn rejected(bytes:List<u32>,reason:String)->Bool {
    return codec.decode(bytes).fold(fn(p)=>false,fn(e)=>e==reason);
}
fn test_bad_tensor()->Bool {
    return rejected(change(77,16),"Invalid splat covariance mask") &&
        rejected(change(80,64),"Invalid splat covariance direction") &&
        rejected(nest().take(77),"Truncated splat covariance mask") &&
        rejected(nest().take(156),"Truncated splat covariance payload");
}
fn test_bounds_and_format()->Bool {
    return rejected(nest().take(7),"Invalid splat codec header") &&
        rejected(change(0,0),"Unsupported splat codec format") &&
        rejected(change(8,3),"Invalid or missing splat codec column") &&
        rejected(nest().take(9).concat([0,0,128,127]).concat(nest().drop(13)),"Invalid splat position bounds") &&
        rejected(nest().take(8).concat([1,0,0,0,0,0,0,0,0,128,0,0,0,127,0,0,0]),"Splat position must be finite") &&
        rejected(nest().concat([0]),"Unexpected trailing splat codec data");
}
fn test_row_limits()->Bool {
    return codec.decodeLimited(nest(),3,None)==Err("Splat codec row limit exceeded") &&
        codec.decodeLimited(nest(),4,Some(2))==Err("Expected 2 splat rows, got 4") &&
        rejected([73,82,67,49,0,9,61,0],"Invalid or missing splat codec column");
}
// SplatCodec.encode: 2048 zero rows then [-.5,0,0,.75, ...].
// Check the validation plan without expanding the 2048 identical rows.
fn test_block_boundary()->Bool {
    let header:List<u32>=[73,82,67,49,1,8,0,0];
    let first:Buffer<u32>=buffer_fill(80,0);
    let tail:Buffer<u32>=buffer_fill(60,0);
    let bytes=header.concat(first.freeze()).concat([0,0,0,0,191,0,0,0,0,0,0,0,0,0,0,0,0,0,64,63]).concat(tail.freeze());
    return codec.columns(bytes,2049).fold(fn(plan)=>length(plan)==32 &&
        length(plan.drop(16).filter(fn(c)=>c.first==2048 && c.rows==1))==16,fn(e)=>false) &&
        rejected(bytes.take(167),"Truncated splat codec column");
}

// JS at ee23e527. The second row has a negative zero in its Z field,
// and row four's tensor cannot pass the axial error bound. The remaining
// eight tensors are packed across the two mask bytes.
fn sample()->List<f32> {
    let xs:List<f32>=[0.0,1.0,0.5,0.875,0.625,0.25,0.375,0.75,0.125];
    var data:List<f32>=[];
    for i in 0..9 {
        let k=f32_from_f64(f64_from_u32(i+1)/256f64);
        let z=f32_from_bits(choose(i==1,0x80000000,0));
        let front:List<f32>=[xs.at_or(i,0.0),0.5,z,0.75];
        let cv:List<f32>=if i==3 {[1.0,0.375,0.0,6636321.0,0.125,0.5,2.0]} else {[k,0.0,0.0,6636321.0,k,0.0,k*4.0]};
        data=data.concat(front).concat(cv).concat([12.0,0.0,0.0,0.0,0.0]);
    }
    return data;
}
fn stream()->List<u32> {
    return [73,82,67,49,9,0,0,0,2,0,0,0,0,0,0,128,63,0,1,253,254,255,253,0,254,2,0,0,255,191,127,191,64,191,192,
        0,0,0,0,63,
        1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,128,0,0,0,0,0,0,0,
        0,0,0,64,63,
        3,247,1,0,0,0,0,0,0,0,0,4,4,4,4,4,4,4,4,32,32,32,32,32,32,32,32,
        0,0,44,165,44,157,0,87,112,114,115,116,117,117,118,118,0,0,44,165,44,157,0,87,116,118,119,120,121,121,122,122,
        0,0,128,63,0,0,192,62,0,0,0,0,0,0,0,62,0,0,0,63,0,0,0,64,
        0,66,134,202,74,0,0,0,64,65,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0];
}
fn bits(data:List<f32>)->List<u32> {return data.map(fn(x)=>f32_bits(x));}
fn mixed(q:codec.Decoded)->Bool {
    let words=bits(q.data);
    return q.count==9 && words.take(16)==[0,0x3f000000,0,0x3f400000,0x3b800006,0x3140904b,0x36c04815,0x4aca8642,
        0x3b800006,0x36c04815,0x3c7ffffa,0x41400000,0,0,0,0] && words.at_or(18,0)==0x80000000 &&
        words.drop(52).take(7)==bits(sample()).drop(52).take(7);
}
fn test_quantized_xyz_axis_mask_exact_fallback_and_field_order()->Bool {
    return codec.encode(sample())==Ok(stream()) &&
        codec.decodeLimited(stream(),9,Some(9)).fold(fn(q)=>mixed(q),fn(e)=>false);
}
fn exact()->codec.Options {return codec.Options{maxPositionError:0f64,maxCovarianceError:0f64};}
fn lossless(data:List<f32>)->Bool {
    let greater=data.concat([f32_from_bits(0x7f800000)]);
    return codec.encodeWith(greater,9,exact()).fold(fn(bytes)=>length(bytes)==312 &&
        codec.decode(bytes).fold(fn(q)=>bits(q.data)==bits(data),fn(e)=>false),fn(e)=>false);
}
fn test_exact_writer_retains_active_native_rows_and_ignores_unused_capacity()->Bool {
    let data=sample();
    let padding:List<u32>=[73,82,67,49,0,0,0,0];
    return lossless(data) && codec.encodeWith(data.concat([0.0]),9,codec.options())==Ok(stream()) &&
        codec.encode([])==Ok(padding) && codec.encodeWith(data,0,codec.options())==Ok(padding);
}
fn test_writer_rejects_bad_counts_errors_and_every_nonfinite_position()->Bool {
    let data=sample();
    let row="Splat codec needs native rows and a valid count";
    let pos="Splat codec position error must be finite and nonnegative";
    let cov="Splat codec covariance error must be in [0, 0.05]";
    let nan=f32_from_bits(0x7fc01234);
    let inf=f32_from_bits(0x7f800000);
    return codec.encode(data.drop(1))==Err(row) && codec.encodeWith(data,10,exact())==Err(row) &&
        codec.encodeWith(data,4000001,exact())==Err(row) &&
        codec.encodeWith(data,9,codec.Options{..exact(),maxPositionError: -1f64})==Err(pos) &&
        codec.encodeWith(data,9,codec.Options{..exact(),maxCovarianceError:f64_from_f32(nan)})==Err(cov) &&
        codec.encodeWith(data,9,codec.Options{..exact(),maxCovarianceError:0.0501f64})==Err(cov) &&
        codec.encode([nan].concat(data.drop(1)))==Err("Splat position must be finite") &&
        codec.encode(data.take(130).concat([inf]).concat(data.drop(131)))==Err("Splat position must be finite");
}

// An exact-size tie keeps native planes. One additional accepted tensor
// saves 17 bytes and changes the mode and the order of the exact rows.
fn diagonal(compact:u32)->List<f32> {
    var data:List<f32>=[];
    for i in 0..14 {
        let k=f32_from_f64(f64_from_u32(i+1)/256f64);
        let mid=if i<compact {k} else {k*2.0};
        data=data.concat([0.0,0.0,0.0,0.0,k,0.0,0.0,0.0,mid,0.0,k*4.0,0.0,0.0,0.0,0.0,0.0]);
    }
    return data;
}
fn shorter(n:u32,size:u32,tag:List<u32>)->Bool {
    return codec.encode(diagonal(n)).fold(fn(v)=>length(v)==size && v.drop(28).take(3)==tag,
        fn(e)=>false);
}
fn test_axis_size_tie_stays_exact_and_mask_padding_is_canonical()->Bool {
    return shorter(8,244,[1,0,0]) && shorter(9,244,[1,0,0]) && shorter(10,227,[3,255,3]) &&
        shorter(14,159,[3,255,63]);
}
fn test_position_error_at_one_half_step_includes_zigzag_wrap()->Bool {
    let rows=sample().take(80);
    let step=f64_div(0.5f64,65535f64);
    let on=codec.encodeWith(rows,5,codec.Options{..exact(),maxPositionError:step});
    let off=codec.encodeWith(rows,5,codec.Options{..exact(),maxPositionError:step-1e-13f64});
    return on.fold(fn(v)=>v.at_or(8,0)==2 && v.drop(17).take(10)==[0,1,253,254,255,0,0,255,191,127],fn(e)=>false) &&
        off.fold(fn(v)=>v.at_or(8,0)==1,fn(e)=>false);
}
fn test_nonposition_nan_payloads_and_negative_zero_remain_exact()->Bool {
    let data=sample().take(14).concat([f32_from_bits(0x7fc01234),f32_from_bits(0x80000000)]);
    return codec.encode(data).fold(fn(bytes)=>bytes.drop(78)==[0,52,18,192,127,0,0,0,0,128] &&
        codec.decode(bytes).fold(fn(q)=>bits(q.data)==bits(data),fn(e)=>false),fn(e)=>false);
}
