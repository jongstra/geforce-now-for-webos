'use strict';
// Loopback-only test double. No filesystem operations, process execution,
// external addresses, or real credentials. All state dies with this process.
const {Server, utils} = require('ssh2');
const {OPEN_MODE, STATUS_CODE} = utils.sftp;
const crypto = require('node:crypto');
const http = require('node:http');
const host='127.0.0.1';
const fixtureCode = 'Ab3Xy9';
const tvKey = crypto.generateKeyPairSync('rsa', {modulusLength:2048,
  privateKeyEncoding:{format:'pem',type:'pkcs1',cipher:'aes-256-cbc',passphrase:fixtureCode}
}).privateKey;
const identity = utils.parseKey(tvKey,fixtureCode);
if (identity instanceof Error) throw identity;
const serverKey = utils.generateKeyPairSync('ed25519').private;
const id = 'local.gfn.c9test';
const original = 'io.github.gfnwebos';
let legacyInstalled = true;
let installed = false;
let uploaded = null;
const maxBytes=20*1024*1024;
const service = http.createServer((request,response)=>{
  if(!['GET','HEAD'].includes(request.method) || request.url !== '/webos_rsa') {
    response.writeHead(404); response.end(); return;
  }
  response.writeHead(200, {'Content-Type':'application/octet-stream',
    'Cache-Control':'no-store','Content-Length': Buffer.byteLength(tvKey)});
  response.end(request.method==='GET'?tvKey:undefined);
});
function ready() {
  if (service.listening && ssh.address()) console.log('READY');
}
function fakeTransfer(accept){
  const sftp = accept();
  const fileHandle=Buffer.from('test');
  let file=null, size=0;
  sftp.on('error',()=>{});
  sftp.on('OPEN',(req,path,flags)=>{
    if(!/^\/media\/developer\/temp\/[a-zA-Z0-9._-]+\.ipk$/.test(path) || !(flags & OPEN_MODE.WRITE))
      return sftp.status(req,STATUS_CODE.FAILURE);
    file=Buffer.alloc(maxBytes);
    sftp.handle(req,fileHandle);
  }).on('WRITE',(req,handle,offset,bytes)=>{
    if(!file || !handle.equals(fileHandle) || offset<0 || offset+bytes.length>maxBytes)
      return sftp.status(req,STATUS_CODE.FAILURE);
    bytes.copy(file,offset); size=Math.max(size,offset+bytes.length);
    return sftp.status(req,STATUS_CODE.OK);
  }).on('CLOSE',(req,handle)=>{
    if(!file || !handle.equals(fileHandle)) return sftp.status(req,STATUS_CODE.FAILURE);
    uploaded=file.subarray(0,size);
    console.log('Received in memory only:',size,'bytes, SHA-256',crypto.createHash('sha256').update(uploaded).digest('hex'));
    file=null;
    sftp.status(req,STATUS_CODE.OK);
  });
}
function fakeResponse(accept,reject,info){
  const op=info.command;
  const ch=accept();
  ch.on('error',()=>{});
  const done=(value='',code=0)=>{
    if(typeof value==='object') value=JSON.stringify(value);
    if(value) ch.write(value+'\n');
    ch.exit(code);
    ch.end();
  };
  if(op.startsWith('/usr/bin/test -d /media/developer/temp')) return done();
  if(op.startsWith('/bin/ls -l ') && uploaded) return done('-rw------- 1 prisoner prisoner '+uploaded.length+' fixture.ipk');
  if(op.startsWith('/usr/bin/tail -c 200 ') && uploaded) return done(crypto.createHash('md5').update(uploaded.subarray(-200)).digest('hex')+'  -');
  if(op.startsWith('/bin/rm -f ')){uploaded=null;return done();}
  if(op==='cat /var/luna/preferences/devmode_enabled'){
    console.log('Simulated token request');
    return done('ExampleToken08');
  }
  if(op.includes('/getSystemInfo ')) return done({returnValue:true,modelName:'WEBOS4.5',sdkVersion:'4.10.0',firmwareVersion:'05.50.00',boardType:'O18_DVB_EU',otaId:'TEST-ONLY'});
  if(op.includes('/getSessionList ')) return done({returnValue:false,errorText:'Service does not exist: com.webos.service.sessionmanager'});
  if(op.includes('/dev/install ') && uploaded){
    installed=true;
    console.log('Simulated install');
    return done({returnValue:true,details:{state:'installed'}});
  }
  if(op.includes('/dev/listApps ')) {
    const apps = [];
    if (legacyInstalled) apps.push({id:original,visible:true,version:'0.2.0',type:'native',title:'GFN webOS (dev)'});
    if (installed) apps.push({id,visible:true,version:'1.4.8',type:'native',title:'GFN C9 Test'});
    apps.push({id:original+'.other',visible:true,version:'0.2.0',type:'native',title:'Another app'});
    return done({returnValue:true,apps});
  }
  if(op.includes('/dev/remove ') && op.includes('"id":"'+original+'"') && legacyInstalled && installed) {
    legacyInstalled=false;
    console.log('Simulated removal of original');
    return done({returnValue:true,details:{state:'removed'}});
  }
  if(op.includes('/launch ') && op.includes(id) && installed){
    console.log('Simulated launch');
    return done({returnValue:true,id});
  }
  return done('',1);
}
const ssh = new Server({hostKeys:[serverKey]},client=>{
  client.on('error',()=>{});
  client.on('authentication',ctx=>{
    if(ctx.username==='prisoner' && ctx.method==='publickey' &&
      ctx.key.data.equals(identity.getPublicSSH()) &&
      (!ctx.signature || identity.verify(ctx.blob,ctx.signature,ctx.hashAlgo)===true)) return ctx.accept();
    ctx.reject(['publickey']);
  }).on('ready',()=>{
    client.on('session',accept=>{
      const session=accept();
      session.on('sftp',fakeTransfer).on('exec',fakeResponse);
    });
  });
});
service.listen(9991,host,()=>ssh.listen(9922,host,ready));
setTimeout(()=>process.exit(0),180000).unref();
