const fs=require('node:fs'), path=require('node:path')
const {execFileSync}=require('node:child_process')
const {X509Certificate}=require('node:crypto')
const {isIPv4}=require('node:net')
const open=require('../db')
const home=path.resolve(__dirname,'../private')
function issue(root,mode,id,...ips){
  const file=name=>path.join(root,name)
  const ssl=(...args)=>execFileSync('openssl',args,{cwd:root,env:{...process.env,OPENSSL_CONF:path.join(__dirname,'openssl.cnf')},stdio:'pipe'})
  function sign(name,subject,usage,extra='',days=365){
    ssl('req','-new','-newkey','rsa:2048','-nodes','-subj','/CN='+subject,
      '-out',name+'.csr','-keyout',name+'.key')
    fs.writeFileSync(file('extensions.cnf'),'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage='+usage+'\n'+extra+'\n')
    ssl('x509','-req','-in',name+'.csr','-CA','ca.pem','-CAkey','ca.key',
        '-days',String(days),'-extfile','extensions.cnf','-out',name+'.pem')
    fs.unlinkSync(file(name+'.csr'))
    fs.unlinkSync(file('extensions.cnf'))
  }
  if(mode==='init'){
    const addresses=[...new Set(['127.0.0.1','192.168.1.11','192.168.1.70',...id?[id,...ips]:[]])]
    if(!addresses.every(isIPv4)) throw Error('IPv4 required')
    fs.mkdirSync(root,{mode:0o700})
    fs.mkdirSync(file('clients'))
    ssl('req','-newkey','rsa:3072','-nodes','-x509','-days','3650','-subj','/CN=PW3 Home CA',
      '-addext','basicConstraints=critical,CA:TRUE,pathlen:0','-addext','keyUsage=critical,keyCertSign,cRLSign',
      '-keyout','ca.key','-out','ca.pem')
    sign('server','localhost','serverAuth','subjectAltName=DNS:localhost,'+addresses.map(ip=>'IP:'+ip).join(','),825)
    open(root).close()
    return
  }
  if(!['admin_phone','kindle','pending','unregistered','expired'].includes(mode) ||
     !id || !/^[a-z][a-z0-9_-]{0,31}$/.test(id) || /^(con|prn|aux|nul|com\d|lpt\d)$/.test(id))
    throw Error('Invalid mode or device id')
  const name='clients/'+id
  const db=open(root)
  try{
    db.exec('BEGIN IMMEDIATE')
    if(fs.existsSync(file(name+'.key')) || db.prepare('SELECT 1 FROM devices WHERE id=?').get(id))
      throw Error('Device already exists')
    const admin=mode==='admin_phone'
    if(admin && !process.env.PW3_P12_PASSWORD) throw Error('Set PW3_P12_PASSWORD')
    sign(name,id,'clientAuth','',mode==='expired'?-1:365)
    if(admin) ssl('pkcs12','-export','-in',name+'.pem','-inkey',name+'.key','-certfile','ca.pem',
      '-out',name+'.p12','-passout','env:PW3_P12_PASSWORD')
    const cert=new X509Certificate(fs.readFileSync(file(name+'.pem')))
    const pending=mode==='pending'||(admin&&db.prepare("SELECT 1 FROM devices WHERE role='admin_phone' AND status='approved'").get())
    if(mode!=='unregistered') db.prepare('INSERT INTO devices VALUES(?,?,?,?,?)')
      .run(id,admin?'admin_phone':'kindle',pending?'pending':'approved',cert.validTo,cert.raw)
    db.exec('COMMIT')
  } finally {db.close()}
}
module.exports={home,issue}
if(require.main===module) issue(home,...process.argv.slice(2))

