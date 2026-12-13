'use strict';
const fs = require('node:fs'), path = require('node:path');
const {member, savePbo, names} = require('../../producer/portable/lib/pbo-runtime.cjs');
// The masks are derived from the skeleton the engine reports, so a mod soldier
// gets the bones it actually has, and from the selection positions, so a bone
// the engine cannot address is not named. See masks.cjs for the rules.
const {masks} = require('./masks.cjs');

const {limits,mounts,xml,key,storage,className,keyName} = require('../../producer/portable/lib/registry.cjs');
// The recorded page drives the bake, not this default. The standing rifle idle
// is a clip every install carries, so the slot keys hold a valid path before
// the replay assigns a recorded file.
const defaultPath = 'a3\\anims_f\\data\\anim\\sdr\\mov\\erc\\stp\\ras\\rfl\\amovpercmstpsraswrfldnon.rtm';
const flags='aiming="";aimingBody="";head="";weaponIK=0;leftHandIKBeg=0;leftHandIKEnd=0;leftHandIKCurve[]={0};rightHandIKBeg=0;rightHandIKEnd=0;rightHandIKCurve[]={0};variantsPlayer[]={};variantsAI[]={};connectTo[]={};interpolateTo[]={};interpolateWith[]={};';
function assets() {
  const states=[], defaults=[];
  for(const [mask,count] of Object.entries(limits))for(let i=0;i<count;i++){
    const slot=storage(mask,i);
    for(const [mode] of mounts){
      const name=keyName(slot,mode);
      states.push('class '+className(slot,mode)+':DRTemplate{file="$'+name+'";mask="DR'+mask+'";};');
      defaults.push(key(name,defaultPath));
    }
  }
  const leases=Array.from({length:128},(_,i)=>'R'+i);
  const blends=Object.entries(masks).map(([k,v])=>'DR'+k+'[]={'+v.map(n=>'"'+n+'",1').join(',')+'};').join('');
  const declarations=names.map(n=>'class '+n+';').join('');
  const aliases=names.map((n,i)=>'class DRNative'+i+':'+n+'{'+flags+'};').join('\n');
  const config='class CfgPatches{class DRPortableDirect{units[]={};weapons[]={};requiredAddons[]={"A3_Characters_F_BLUFOR","A3_Anims_F_Config_Sdr"};};};\n'+
    'class CfgMovesBasic;class CfgMovesMaleSdr:CfgMovesBasic{class BlendAnims{'+blends+'};class States{'+declarations+aliases+
    'class DRTemplate:AmovPknlMstpSrasWrflDnon{looped=0;static=1;preload=0;speed=-10000;'+flags+'};'+states.join('\n')+'};};\n'+
    leases.map(l=>'class DRMoves'+l+':CfgMovesMaleSdr{};').join('')+'\nclass CfgVehicles{class B_Soldier_F;'+
    leases.map(l=>'class DRCarrier'+l+':B_Soldier_F{scope=1;moves="DRMoves'+l+'";};').join('')+'};';
  return [['config.cpp',Buffer.from(config)],['stringtable.xml',Buffer.from(xml(defaults))]];
}
function build(root) {
  const addons=path.join(root,'addons');
  fs.mkdirSync(addons,{recursive:true});
  savePbo(path.join(addons,'dr_portable.pbo'),assets().map(([name,data])=>member(name,data)),'dr_portable');
}
module.exports = { build, assets };
