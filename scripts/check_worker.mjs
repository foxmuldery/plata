import assert from "node:assert/strict";
import fs from "node:fs";
import {DatabaseSync} from "node:sqlite";
import {pathToFileURL} from "node:url";
import path from "node:path";
const w=path.resolve('cloudflare/plata-diagnostics');
const worker=(await import(pathToFileURL(path.join(w,'src/index.ts')))).default;
// Simulated HTTP responses finish immediately. Do not keep Node alive solely for upstream deadlines.
const schedule = globalThis.setTimeout;
globalThis.setTimeout = (...args) => schedule(...args).unref();
const db = new DatabaseSync(":memory:");
db.exec(fs.readFileSync(w+'/schema.sql','utf8'));
const pending=[];
const env={PLATA_DIAG_DB:{prepare(sql){return {bind(...args){return {async run(){return {meta:db.prepare(sql).run(...args)}}}}}}}};
const ctx={waitUntil(x){pending.push(x)}};
const payload={platform:"iOS",appVersion:"1.0",buildNumber:"57",deviceModel:"iPhone17,1",osVersion:"iOS 18",gpuName:"Apple GPU",triggerKind:"manual",launchCount:2,warningsCount:2,errorsCount:0,structuredEvents:[{category:"Camera",level:"WARN",count:1},{category:"Camera",level:"WARN",count:1}]};
const call=(url,{method='GET',headers={},body}={})=>worker.fetch(new Request("https://example.invalid"+url,{method,headers,body}),env,ctx);
const post=body=>call('/v1/report',{method:"POST",body:JSON.stringify(body)});
let passes=0;
function ok(name,actual,expected){assert.deepEqual(actual,expected,name);console.log("OK",name);passes++}
globalThis.fetch=async()=>{throw Error('No network')};
ok("health",(await call("/health")).status,200);
ok("ios",(await post(payload)).status,201);
let row=db.prepare("SELECT report_text FROM diagnostic_reports").get();ok("event grouping",JSON.parse(row.report_text).events,[{category:"Camera",level:"WARN",count:2}]);
ok("android",(await post({...payload,platform:"Android",osVersion:"Android 15",appVersion:"2.9.20",buildNumber:"63",triggerKind:"auto_prev_session"})).status,201);
ok("notes excluded",(await post({...payload,userNote:'test'})).status,400);
ok("65 events",(await post({...payload,structuredEvents:Array(65).fill(payload.structuredEvents[0])})).status,400);
ok("oversize",(await post({...payload,deviceModel:'a'.repeat(16400)})).status,413);
ok("persisted total",db.prepare("SELECT count(*) AS c FROM diagnostic_reports").get().c,2);
await Promise.all(pending);
db.exec("UPDATE diagnostic_reports SET created_at='2001-01-01T00:00:00.000Z' WHERE platform='iOS'");
await worker.scheduled({},env,ctx);await Promise.all(pending);
ok("expiry",db.prepare("SELECT count(*) AS c FROM diagnostic_reports").get().c,1);
const bytes=Uint8Array.from({length:5000},(_,i)=>i%251);
globalThis.caches={default:{match:async request=>request.url.includes('&range=')?null:new Response(bytes,{headers:{'x-ag47-total-bytes':String(bytes.length)}})}};
const asset='/ota/android/apk/android-v2.9.20-b63/Ag47-Android-v2.9.20-Build63.apk';
for(const [range,start,end] of [['bytes=0-1023',0,1023],['bytes=3500-',3500,4999],['bytes=4999-5100',4999,4999]]){
 let r=await call(asset,{headers:{Range:range}});
 ok(range,[r.status,r.headers.get('content-range'),new Uint8Array(await r.arrayBuffer())],[206,'bytes '+start+'-'+end+'/'+bytes.length,bytes.slice(start,end+1)]);
}
ok("out-of-range",(await call(asset,{headers:{Range:"bytes=5000-"}})).status,416);
ok("HEAD",(await call(asset,{method:"HEAD"})).status,200);
const manifest=new TextEncoder().encode(JSON.stringify({apkUrl:'https://github.com/foxmuldery/plata/releases/download/android-v2.9.20-b63/x.apk',sha256:'a'.repeat(64),versionCode:63,versionName:'2.9.20'}));
globalThis.fetch=async()=>new Response(manifest,{status:200});
let valid=await call('/ota/android/v/android-v2.9.20-b63/manifest.json');ok('manifest pass-through',[valid.status,new Uint8Array(await valid.arrayBuffer())],[200,manifest]);
let mismatch=await call('/ota/android/v/android-v2.9.19-b62/manifest.json');ok("pinned version mismatch", [mismatch.status, mismatch.headers.get("cache-control")], [502, "no-store"]);
const wrong = JSON.parse(new TextDecoder().decode(manifest));
wrong.versionCode = 62;
globalThis.fetch = async () => Response.json(wrong);
ok("internal version mismatch", (await call('/ota/android/v/android-v2.9.20-b63/manifest.json')).status, 502);
const releaseTag = "android-v2.9.33-b76";
const freeReleaseTag = "android-free-v2.9.33-b76";
const fixture = (tag, channel, versionCode = 76, versionName = "2.9.33") => JSON.stringify({
  apkUrl: "https://github.com/foxmuldery/plata/releases/download/" + tag + "/test.apk",
  sha256: "c".repeat(64),
  versionCode,
  versionName,
  channel
});
for (const [label, url, tag, channel, status, code, version] of [
  ["pro accepts production-pro", "/ota/android/pro/latest.json", releaseTag, "production-pro", 200],
  ["free accepts production", "/ota/android/latest.json", freeReleaseTag, "production", 200],
  ["pro rejects production", "/ota/android/pro/latest.json", releaseTag, "production", 502],
  ["free rejects production-pro", "/ota/android/latest.json", freeReleaseTag, "production-pro", 502],
  ["free rejects beta-debug", "/ota/android/latest.json", freeReleaseTag, "beta-debug", 502],
  // The free track accepted the legacy unprefixed tag through Build 67.
  ["free B65 accepts legacy tag", "/ota/android/latest.json", "android-v2.9.22-b65", "production", 200, 65, "2.9.22"],
  ["free B67 accepts legacy tag", "/ota/android/latest.json", "android-v2.9.24-b67", "production", 200, 67, "2.9.24"],
  ["free B68 rejects legacy tag", "/ota/android/latest.json", "android-v2.9.25-b68", "production", 502, 68, "2.9.25"],
  ["free B76 requires free tag", "/ota/android/latest.json", releaseTag, "production", 502],
  ["pro requires pro tag", "/ota/android/pro/latest.json", freeReleaseTag, "production-pro", 502],
  ["pro immutable accepts production-pro", `/ota/android/v/${releaseTag}/pro-manifest.json`, releaseTag, "production-pro", 200],
  ["pro immutable rejects production", `/ota/android/v/${releaseTag}/pro-manifest.json`, releaseTag, "production", 502],
  ["free immutable accepts absent channel", `/ota/android/v/${freeReleaseTag}/manifest.json`, freeReleaseTag, undefined, 200],
  ["free immutable rejects production-pro", `/ota/android/v/${freeReleaseTag}/manifest.json`, freeReleaseTag, "production-pro", 502]
]) {
  const body = fixture(tag, channel, code, version);
  globalThis.fetch = async () => new Response(body);
  const response = await call(url);
  if (status === 200) {
    ok(label, [response.status, await response.text()], [status, body]);
  } else {
    ok(label, [response.status, response.headers.get("cache-control")], [status, "no-store"]);
  }
}
await Promise.all(pending);
db.close();
console.log('passed',passes);
