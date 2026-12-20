const {DatabaseSync}=require('node:sqlite')
const path=require('node:path')
module.exports=function open(root){
  const db=new DatabaseSync(path.join(root,'library.sqlite'))
  db.exec(`PRAGMA busy_timeout=3000;
    CREATE TABLE IF NOT EXISTS devices(
      id TEXT PRIMARY KEY, role TEXT, status TEXT, expires TEXT, der BLOB UNIQUE);
    CREATE TABLE IF NOT EXISTS books(
      id INTEGER PRIMARY KEY, title TEXT, author TEXT, url TEXT, format TEXT,
      content_version TEXT, client_dedup_key TEXT UNIQUE, pinned INTEGER DEFAULT 0,
      rank INTEGER DEFAULT 0, paragraphs TEXT, image BLOB);
    CREATE TABLE IF NOT EXISTS deliveries(
      token TEXT PRIMARY KEY, book INTEGER);
    CREATE TABLE IF NOT EXISTS shelf(
      device TEXT, book INTEGER, progress TEXT, PRIMARY KEY(device,book));`)
  return db
}
