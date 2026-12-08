import http from 'node:http';
import http2 from 'node:http2';
import {readFileSync} from 'node:fs';
import {createHash,createPrivateKey,sign,timingSafeEqual} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {normalizeAlert, epoch} from './warnings.mjs';

const env=process.env;
function must(name){if(!env[name]) throw new Error('Missing '+name); return env[name];}
const hash=v=>createHash('sha256').update(v).digest();
const authPattern=/^[A-Za-z0-9_-]{43,128}$/;
const tokenPattern=/^(?:[a-f0-9]{2}){16,128}$/i;
const locPattern=/^[A-Za-z0-9_-]{1,64}$/;
let configured;
try { configured=JSON.parse(must('ENROLLMENT_KEYS_JSON')); } catch { throw new Error('Invalid enrollment configuration'); }
if(!configured || typeof configured!=='object' || Array.isArray(configured)) throw new Error('Invalid enrollment configuration');
const owners=Object.entries(configured).map(([owner,secret])=>{
  if(!/^[A-Za-z0-9_-]{1,40}$/.test(owner)||typeof secret!=='string'||!authPattern.test(secret)) throw new Error('Invalid enrollment entry');
  return [owner,hash(secret)];
});
if(!owners.length||owners.length>8||new Set(owners.map(([,d])=>d.toString('hex'))).size!==owners.length)
  throw new Error('Configure 1–8 distinct enrollment keys');
const topic=must('APNS_TOPIC'), team=must('APNS_TEAM_ID'), kid=must('APNS_KEY_ID');
const environment=must('APNS_ENV');
if(!['sandbox','production'].includes(environment)) throw new Error('APNS_ENV must be sandbox or production');
if(!/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(topic)) throw new Error('Invalid APNs topic');
const apple=environment==='sandbox'?'https://api.sandbox.push.apple.com':'https://api.push.apple.com';
const credential=createPrivateKey(readFileSync(must('APNS_P8_PATH')));
if(credential.asymmetricKeyType!=='ec'||credential.asymmetricKeyDetails?.namedCurve!=='prime256v1') throw new Error('Expected APNs P-256 private key');
const weatherKey=must('WEATHERCN_API_KEY');
process.umask(0o077);
const db=new DatabaseSync(must('DATABASE_PATH'));
db.exec(`PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS subscriptions(token TEXT PRIMARY KEY, owner TEXT NOT NULL UNIQUE, location TEXT NOT NULL, updated INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS delivered(token TEXT NOT NULL, alert TEXT NOT NULL, expires INTEGER NOT NULL, PRIMARY KEY(token,alert), FOREIGN KEY(token) REFERENCES subscriptions(token) ON DELETE CASCADE);`);
const stmt={
 one:db.prepare('SELECT owner,location FROM subscriptions WHERE token=?'),
 upsert:db.prepare('INSERT INTO subscriptions VALUES(?,?,?,?) ON CONFLICT(owner) DO UPDATE SET location=excluded.location,updated=excluded.updated'),
 remove:db.prepare('DELETE FROM subscriptions WHERE token=? AND owner=?'),
 forOwner:db.prepare('SELECT token FROM subscriptions WHERE owner=?'),
 otherLocations:db.prepare('SELECT DISTINCT location FROM subscriptions WHERE owner<>?'),
 rows:db.prepare('SELECT token,owner,location FROM subscriptions'),
 seen:db.prepare('SELECT 1 FROM delivered WHERE token=? AND alert=?'),
 done:db.prepare('INSERT OR IGNORE INTO delivered VALUES(?,?,?)'),
 pruneDelivered:db.prepare('DELETE FROM delivered WHERE expires<=?'),
 pruneSubs:db.prepare('DELETE FROM subscriptions WHERE updated<=?')
};
const activeOwners=new Set(owners.map(([owner])=>owner));
function prune(){
  stmt.pruneDelivered.run(epoch()); stmt.pruneSubs.run(epoch()-30*86400);
  for(const row of stmt.rows.all()) if(!activeOwners.has(row.owner)) stmt.remove.run(row.token,row.owner);
}
prune();
function authenticate(value){
  if(typeof value!=='string'|| !value.startsWith('Bearer ')||!authPattern.test(value.slice(7))) return null;
  const available=hash(value.slice(7));
  let matched=null;
  for(const [owner,digest] of owners) if(timingSafeEqual(available,digest)) matched=owner;
  return matched;
}
function reply(res,code){res.writeHead(code,{'Cache-Control':'no-store'}); res.end();}
async function readBody(req){
  if(req.headers['content-type']?.split(';')[0].trim().toLowerCase()!=='application/json') return null;
  const parts=[]; let total=0;
  for await(const b of req){total+=b.length; if(total>2048) return null; parts.push(b);}
  const parsed=JSON.parse(Buffer.concat(parts).toString('utf8'));
  return parsed && typeof parsed==='object' && !Array.isArray(parsed)?parsed:null;
}
const server=http.createServer({requestTimeout:7000,headersTimeout:6000,maxHeaderSize:4096},async(req,res)=>{
  if(req.url!=='/v1/subscription') return reply(res,404);
  if(!['POST','DELETE'].includes(req.method)) return reply(res,405);
  const owner=authenticate(req.headers.authorization);
  if(!owner){req.resume(); return reply(res,401);}
  let data;
  try {data=await readBody(req);} catch {}
  const expected=req.method==='POST'?['token','locationKey']:['token'];
  if(!data||Object.keys(data).length!==expected.length||expected.some(k=>typeof data[k]!=='string')||!tokenPattern.test(data.token))
    return reply(res,400);
  try{
    const token=data.token.toLowerCase(), old=stmt.one.get(token);
    if(old&&old.owner!==owner) return reply(res,409);
    if(req.method==='DELETE'){stmt.remove.run(token,owner); return reply(res,204);}
    if(!locPattern.test(data.locationKey)) return reply(res,400);
    const ownerToken=stmt.forOwner.get(owner)?.token;
    const locations=new Set(stmt.otherLocations.all(owner).map(r=>r.location)); locations.add(data.locationKey);
    if(locations.size>4) return reply(res,409);
    if(ownerToken&&ownerToken!==token) stmt.remove.run(ownerToken,owner);
    stmt.upsert.run(token,owner,data.locationKey,epoch()); return reply(res,204);
  }catch{if(!res.headersSent) reply(res,500);}
});

let providerToken='', issued=0;
function jwt(){
  const t=epoch(); if(providerToken&&t-issued<45*60&&t>=issued) return providerToken;
  const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
  const unsigned=enc({alg:'ES256',kid})+'.'+enc({iss:team,iat:t});
  const signature=sign('sha256',Buffer.from(unsigned),{key:credential,dsaEncoding:'ieee-p1363'});
  providerToken=unsigned+'.'+signature.toString('base64url'); issued=t; return providerToken;
}
async function warnings(location){
  const url=new URL('https://openapi.weathercn.com/alerts/v1/'+location+'.json');
  url.searchParams.set('language','zh-cn'); url.searchParams.set('details','true');
  const res=await fetch(url,{headers:{'X-Gw-API-Key':weatherKey,'Accept':'application/json'},redirect:'error',signal:AbortSignal.timeout(9000)});
  if(!res.ok) throw new Error('weather-status');
  const chunks=[]; let size=0;
  for await(const chunk of res.body){size+=chunk.length; if(size>512000) throw new Error('weather-size'); chunks.push(chunk);}
  const values=JSON.parse(Buffer.concat(chunks).toString('utf8'));
  if(!Array.isArray(values)) throw new Error('weather-shape');
  return values.map(a=>normalizeAlert(a,epoch())).filter(Boolean).sort((x,y)=>Number(y.level==='Red')-Number(x.level==='Red'));
}
function notify(session,token,a){
  return new Promise((resolve,reject)=>{
    const stream=session.request({':method':'POST',':path':'/3/device/'+token,authorization:'bearer '+jwt(),'apns-topic':topic,
      'apns-push-type':'alert','apns-priority':'10','apns-expiration':String(a.expires),'apns-collapse-id':a.id,'content-type':'application/json'});
    let status=0; stream.on('response',h=>status=h[':status']); stream.on('data',()=>{});
    stream.once('end',()=>resolve(status)); stream.once('error',reject);
    stream.setTimeout(7000,()=>{stream.close(http2.constants.NGHTTP2_CANCEL); reject(new Error('apns-timeout'));});
    stream.end(JSON.stringify({aps:{alert:{title:a.title,body:a.body},sound:'default'}}));
  });
}
let polling=false;
async function tick(){
  if(polling) return;
  polling=true; let session=null; let attempts=0;
  try{
    prune(); const all=stmt.rows.all();
    for(const location of new Set(all.map(r=>r.location))){
      let list;
      try {list=await warnings(location);} catch {console.warn('WeatherCN alert poll failed; retry next cycle'); continue;}
      for(const row of all.filter(s=>s.location===location)){
        for(const a of list){
          const current=stmt.one.get(row.token);
          if(current?.owner!==row.owner||current?.location!==location) break;
          if(a.expires<=epoch()||stmt.seen.get(row.token,a.id)) continue;
          if(++attempts>32) return;
          try{
            if(!session||session.destroyed||session.closed){
              session=http2.connect(apple,{minVersion:'TLSv1.2'});
              session.on('error',()=>console.warn('APNs connection failed'));
            }
            const status=await notify(session,row.token,a);
            const latest=stmt.one.get(row.token);
            if(latest?.owner!==row.owner||latest?.location!==location) break;
            if(status===200) stmt.done.run(row.token,a.id,a.expires);
            else if(status===410){stmt.remove.run(row.token,row.owner); break;}
            else console.warn('APNs rejected alert:',status);
          }catch{console.warn('APNs send failed; retry next cycle');}
        }
      }
    }
  }finally{session?.close(); polling=false;}
}
const run=()=>tick().catch(()=>console.error('Alert poll failed'));
const port=Number(env.PORT||'8787'); if(!Number.isInteger(port)||port<1||port>65535) throw new Error('Invalid PORT');
server.listen(port,'127.0.0.1',()=>{console.info('Private weather push service listening on loopback:'+port); run();});
setInterval(run,15*60*1000).unref();
