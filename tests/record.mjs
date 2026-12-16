import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
const src=readFileSync(new URL('../entry/src/main/ets/pages/RecordFile.ets',import.meta.url),'utf8')
const uri='file://docs/storage/Users/currentUser/%E6%A3%8B%E8%B0%B1/test.sgf'
let bytes,offset,closed,opens
globalThis.recordTestFs={
  OpenMode:{READ_ONLY:0},
  async open(value){assert.equal(value,uri);offset=0;closed=false;opens++;return {fd:71}},
  async read(fd,buf){
    assert.equal(fd,71)
    const slice=bytes.subarray(offset,offset+Math.min(buf.byteLength,bytes.length>100000?32768:7))
    new Uint8Array(buf).set(slice)
    offset+=slice.byteLength
    return slice.byteLength
  },
  async close(file){assert.equal(file.fd,71);closed=true}
}
const mock="const fs=globalThis.recordTestFs;const util={TextDecoder:{create:x=>({decodeToString:b=>new TextDecoder(x).decode(b)})}};\n"
const {readRecord}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(mock+src.replace(/^import .*$/gm,''))).toString('base64'))
async function check(data,expected) {
  bytes=data;opens=0
  if(expected instanceof RegExp) await assert.rejects(()=>readRecord(uri),expected)
  else assert.equal(await readRecord(uri),expected)
  assert.equal(opens,1);assert(closed)
}
const s='(;SZ[19]PB[黑棋]PW[白棋];B[qd];W[dd])'
await check(Buffer.from(s),s)
await check(Buffer.from('\uFEFF'+s,'utf16le'),s)
await check(Buffer.from('283b50425bd6d0cec45d29','hex'),'(;PB[中文])')
await check(Buffer.alloc(0),/为空/)
await check(Buffer.alloc(4194305),/4 MB/)
for (const p of process.argv.slice(2)) await check(readFileSync(p),readFileSync(p,'utf8').replace(/^\uFEFF/,''))
console.log('PASS: one URI open, short reads, UTF-8, UTF-16, Chinese legacy encoding, empty and oversized files, descriptor cleanup')

