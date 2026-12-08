import {createHash} from 'node:crypto';
export const epoch=()=>Math.floor(Date.now()/1000);
export function normalizeAlert(a,now){
  if(!a||a.CountryCode!=='CN'|| !/^[0-9]{1,24}$/.test(String(a.AlertID))) return null;
  const color=[a.AlarmLevel,a.Color?.Name,a.Level].map(x=>String(x??'').trim().toLowerCase());
  const level=color.some(x=>x==='red'||x==='红色')?'Red':color.some(x=>x==='orange'||x==='橙色')?'Orange':null;
  if(!level||!Array.isArray(a.Area)) return null;
  const stamp=(v,iso)=>/^\d{9,12}$/.test(String(v))?Number(v):Math.floor(Date.parse(String(iso))/1000);
  const runs=a.Area.map(r=>({r,from:stamp(r?.EpochStartTime,r?.StartTime),end:stamp(r?.EpochEndTime,r?.EndTime)}))
    .filter(({r,from,end})=>from<=now&&end>now&&![r?.LastAction?.English,r?.LastAction?.Localized].some(
      action=>/cancel|expired|取消|解除|结束/i.test(String(action??''))));
  if(!runs.length) return null;
  const item=runs.reduce((last,item)=>item.end>last.end?item:last);
  const safe=(v,n)=>Array.from(typeof v==='string'?v.replace(/[\u0000-\u001f\u007f]+/g,' ').trim():'').slice(0,n).join('');
  const label=level==='Red'?'红色':'橙色';
  const title=safe(a.Description?.Localized,85)||(safe(a.Type,40)||'天气灾害')+label+'预警';
  const agency=safe(a.Source,45)||'华风爱科 · 中国天气通';
  const place=safe(item.r.Name,40);
  const body=safe(item.r.Summary,165)||(place?place+' · ':'')+agency+'发布，请留意当地官方预警。';
  const id=createHash('sha256').update(String(a.AlertID)+':'+level).digest('hex');
  return {id,level,title,body,expires:item.end};
}
