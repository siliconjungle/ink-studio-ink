// Resolve the shared take service after the linker has registered animation.
// Keeping its frame registry avoids reinterpreting issued frames as plain data.
export function musicalTime(load){
  let service;
  return ()=>service??=load('KIT.procedural.takeTime');
}
export function sampleIndex(time,rate){
  const hz=[BigInt(rate),1n];
  return value=>time.index(time.roundDown(time.mul(time.read(value),hz)));
}
