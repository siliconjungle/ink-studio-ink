module Studio.JsVectors;

// Fixed-length JavaScript arrays lower to homogeneous Ink lists. The compiler
// proves every subscript is in range for the reviewed input signature before
// emitting one of these calls. Guard list lengths at each public JS boundary.
pub fn atNumber(values:List<f64>,index:u32)->f64 {
    return values.at_or(index,f64_from_bits(9221120237041090560));
}
pub fn atBoolean(values:List<Bool>,index:u32)->Bool { return values.at_or(index,false); }
pub fn lengthNumber(values:List<f64>)->f64 { return f64_from_u32(length(values)); }
pub fn lengthBoolean(values:List<Bool>)->f64 { return f64_from_u32(length(values)); }
