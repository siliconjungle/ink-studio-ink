module Studio.GeometryRecipes;

// Generated from the pinned Studio package by scripts/raising/geometry-recipes.mjs.
import "js_number.ink" as number;
import "js_math.ink" as numeric;
import "js_vectors.ink" as vectors;

// pu44-world-link-geometry.js fractions
pub fn spanFractions()->List<f64> {
return buffer_fill(9,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>number.divide(f64_from_u32(web_local_0),f64_from_bits(4620693217682128896)));
}

// p74-hermite-surfaces.js corners
pub fn hermiteCorners()->List<List<f64>> {
return buffer_fill(8,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>[number.bit_and(f64_from_u32(web_local_0),f64_from_bits(4607182418800017408)),number.bit_and(number.right(f64_from_u32(web_local_0),f64_from_bits(4607182418800017408)),f64_from_bits(4607182418800017408)),number.bit_and(number.right(f64_from_u32(web_local_0),f64_from_bits(4611686018427387904)),f64_from_bits(4607182418800017408))]);
}

// par-geometry-raster.js octants
pub fn rasterOctants_aux_430_number(web_local_2:f64)->List<f64> {
return [number.bit_and(web_local_2,f64_from_bits(4607182418800017408)),number.bit_and(number.right(web_local_2,f64_from_bits(4607182418800017408)),f64_from_bits(4607182418800017408)),number.bit_and(number.right(web_local_2,f64_from_bits(4611686018427387904)),f64_from_bits(4607182418800017408))];
}
pub fn rasterOctants()->List<List<f64>> {
return buffer_fill(8,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>rasterOctants_aux_430_number(f64_from_u32(web_local_0)));
}

// p42-spectral-fields.js quadrature
pub fn quadrature()->List<List<f64>> {
return buffer_fill(128,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>[number.divide(number.multiply(number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904)),f64_from_u32(web_local_0)),f64_from_bits(4638707616191610880)),numeric.sin(number.divide(number.multiply(number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904)),f64_from_u32(web_local_0)),f64_from_bits(4638707616191610880)))]);
}

// par-geometry-raster.js orient.x
pub fn sliceX(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_0,1),number.negate(vectors.atNumber(web_local_0,0))];
}

// par-geometry-raster.js orient.y
pub fn sliceY(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_0,2),number.negate(vectors.atNumber(web_local_0,1))];
}

// par-geometry-raster.js orient.z
pub fn sliceZ(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_0,2)];
}

// p42-spectral-fields.js timePhase
pub fn timePhase(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.multiply(number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904)),number.remainder(number.multiply(web_local_0,web_local_1),f64_from_bits(4607182418800017408))),number.remainder(web_local_2,number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904))));
}
