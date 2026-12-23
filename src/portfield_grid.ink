module StudioPortfieldGrid;
pub fn tangent(value:f64,dist:f64,ortho:Bool)->f64 {
    return if ortho {dist*value} else {value};
}
pub fn valid(t:f64,near:f64,far:f64)->Bool {
    return is_finite(t) && t>0f64 && is_finite(near) && near>0f64 && is_finite(far) && far>near;
}
