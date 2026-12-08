import { strict as assert } from 'node:assert';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import { generateKeyPairSync } from 'node:crypto';
import { normalizeAlert, epoch } from './warnings.mjs';

const now=epoch(), area={EpochStartTime:now-30,EpochEndTime:now+600};
const base={CountryCode:'CN',AlertID:123,Level:'红色',Area:[area]};
assert.equal(normalizeAlert(base,now).level,'Red');
assert.equal(normalizeAlert({...base,Level:'橙色'},now).level,'Orange');
assert.notEqual(normalizeAlert(base,now).id,normalizeAlert({...base,Level:'橙色'},now).id);
for(const fixture of [{...base,Level:'蓝色'},{...base,CountryCode:'GB'},
  {...base,Area:[{...area,EpochEndTime:now}]},{...base,Area:[{...area,EpochStartTime:now+1}]},
  {...base,Area:[{...area,LastAction:{English:'Updated',Localized:'解除'}}]}])
  assert.equal(normalizeAlert(fixture,now),null);

const dir=mkdtempSync(join(tmpdir(),'qingyu-push-test-')), keyPath=join(dir,'test.p8'), port='18887';
const {privateKey}=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
writeFileSync(keyPath,privateKey.export({type:'pkcs8',format:'pem'}),{mode:0o600});
const a='a'.repeat(64), b='b'.repeat(64), token='c'.repeat(64), next='d'.repeat(64);
const proc=spawn(process.execPath,[new URL('server.mjs',import.meta.url).pathname],{env:{
  ...process.env, PORT:port,DATABASE_PATH:':memory:',ENROLLMENT_KEYS_JSON:JSON.stringify({a,b}),
  APNS_P8_PATH:keyPath,APNS_KEY_ID:'TESTKEY001',APNS_TEAM_ID:'TESTTEAM01',APNS_TOPIC:'com.dreamjiaozi.qingyu',
  APNS_ENV:'sandbox',WEATHERCN_API_KEY:'unused-placeholder'
},stdio:['ignore','pipe','inherit']});
try {
  await new Promise((resolve,reject)=>{
    const t=setTimeout(()=>reject(new Error('server startup timeout')),4000);
    proc.once('exit',code=>{clearTimeout(t);reject(new Error('server exit '+code));});
    proc.stdout.once('data',()=>{clearTimeout(t);resolve();});
  });
  const req=async(method,data,key)=>{
    const headers={'Content-Type':'application/json'};
    if(key) headers.Authorization='Bearer '+key;
    const res=await fetch('http://127.0.0.1:'+port+'/v1/subscription',{method,headers,body:JSON.stringify(data)});
    await res.text(); return res.status;
  };
  assert.equal(await req('POST',{}),401);
  assert.equal(await req('POST',{token,locationKey:'101924',lat:39.9},a),400);
  assert.equal(await req('POST',{token,locationKey:'../bad'},a),400);
  assert.equal(await req('POST',{token,locationKey:'101924'},a),204);
  assert.equal(await req('POST',{token,locationKey:'101925'},b),409);
  assert.equal(await req('DELETE',{token},b),409);
  assert.equal(await req('POST',{token,locationKey:'101925'},a),204);
  assert.equal(await req('POST',{token:next,locationKey:'101925'},a),204);
  assert.equal(await req('DELETE',{token:next},b),409);
  assert.equal(await req('DELETE',{token:next},a),204);
  assert.equal(await req('DELETE',{token:next},a),204);
  console.log('PASS: severe/active alert parsing, scoped enrollment, GPS rejection, renewal, rotation, and deletion');
} finally {
  proc.kill(); rmSync(dir,{recursive:true,force:true});
}
