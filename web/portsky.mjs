import {installBuild} from './portsky-build.mjs';
import {installGrid} from './portsky-grid.mjs';
import {installDiorama} from './portsky-diorama.mjs';
import {installEcology} from './portsky-ecology.mjs';
import {particles} from './portsky-particles.mjs';
import {clouds} from './portsky-cloud.mjs';
import {climate} from './portsky-climate.mjs';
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

export function install(studio){
  installGrid(studio);
  installBuild(studio);
  installCore(studio);
  installClouds(studio);
  installParticles(studio);
  installClimate(studio);
  installDiorama(studio);
  installEcology(studio);
}

export function installClouds({ink,provide,load}){
  const api=clouds(ink('portsky_cloud'),load);
  for(const prefix of ['KIT.clouds','CloudField'])
    for(const [name,fn] of Object.entries(api))provide(prefix+'.'+name,fn,{partial:true});
}

export function installParticles({ink,provide}){
  for(const [name,fn] of Object.entries(particles(ink('portsky_particles'))))
    provide('KIT.atmosphere.emitters.'+name,fn);
}

export function installClimate({ink,provide,load}){
  const api=climate(ink('portsky_weather'),load);
  provide('KIT.weather.bind',api.bind,{partial:true});
  provide('KIT.weather.tracks.compile',api.compile,{partial:true});
  for(const name of ['wind','timeline','opticalWeather'])provide('EnvironmentFrame.'+name,api[name],{partial:true});
}

export function installCore({ink,provide,load}){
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
