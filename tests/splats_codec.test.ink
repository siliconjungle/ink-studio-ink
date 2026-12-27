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
