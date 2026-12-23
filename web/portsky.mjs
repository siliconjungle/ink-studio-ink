import {tracer,cutouts} from './portsky-trace.mjs';
import {environment} from './portsky-environment.mjs';
import {palette} from './portsky-palette.mjs';
import {descriptors} from './portsky-descriptors.mjs';
import {volume,emitters} from './portsky-volume.mjs';
import {exposure} from './portsky-exposure.mjs';
import {celestials} from './portsky-celestial.mjs';
import {weather} from './portsky-weather.mjs';
import {optics,shadows} from './portsky-optics.mjs';
import {lightning} from './portsky-lightning.mjs';
import {depthBands} from './portsky-depth.mjs';

export function install({ink,provide,load}){
  const I=ink('portsky_core');
  provide('KIT.atmosphere.trace',tracer(I,load),{partial:true});
  provide('KIT.atmosphere.cutouts',cutouts(I,load),{partial:true});
  const colors=palette(I,load);
  provide('SkyEnvironment.compile',environment(I,load,colors),{partial:true});
  provide('AtmospherePalette.compile',colors.compile,{partial:true});
  provide('KIT.weather.exposure',exposure(I));
  for(const [name,fn] of Object.entries(descriptors(I,load,colors)))provide('KIT.atmosphere.'+name,fn,{partial:true});
  for(const [name,fn] of Object.entries(volume(I)))provide('KIT.atmosphere.'+name,fn);
  for(const [name,fn] of Object.entries(emitters(I)))provide('KIT.atmosphere.emitters.'+name,fn);
  const tracks=celestials(I);
  provide('CelestialTracks.compile',tracks.compile);
  provide('CelestialTracks.settings',tracks.settings);
  provide('KIT.weather.fall',weather(I));
  const flashes=lightning(I),bands=depthBands(I,load),shadowSettings=shadows(I);
  for(const [name,fn] of Object.entries(optics(I)))provide('SkyEnvironment.'+name,fn);
  provide('CloudField.shadowSettings',shadowSettings);
  provide('KIT.clouds.shadowSettings',shadowSettings);
  provide('Lightning.compile',flashes.compile);
  provide('Lightning.settings',flashes.settings);
  provide('KIT.weather.lightning',flashes.compile);
  provide('KIT.atmosphere.depthBands.settings',bands.settings);
  provide('KIT.atmosphere.depthBands.frame',bands.frame,{partial:true});
}
