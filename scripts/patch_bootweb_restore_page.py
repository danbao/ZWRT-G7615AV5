#!/usr/bin/env python3
"""Fix the partition restore in the web page of bootweb-g7615av5.uImage (2.0b -> 2.0c).

Only the page text and the version string change, no machine code. BootWeb
writes a file block by block into the good blocks of a partition, and it
numbers the partitions one lower than the stock system does. The page now
  * matches files by partition name, not by mtd number, and refuses a file
    that belongs to another partition,
  * leaves the bad blocks (all zeros) out of a backup made on the stock system
    and checks that the rest is stock data,
  * asks for the number of good blocks and checks all files before the first
    partition is erased,
  * no longer promises a button that does not work.

Usage: patch_bootweb_restore_page.py <2.0b.uImage> <patched.uImage>
"""
import hashlib
import struct
import sys
import zlib

HDR = 64
ORIG_SHA256 = "75b7eaaead733b4a5caee00127ad19eb66fa87c5d665ee211dbc27a8b72d6fe5"

# good(): one byte never fits, BootWeb answers with the size it expects before it erases anything.
# prep(): returns the upload, one block for each of the g good blocks.
#         The main checks of scripts/restore_stock_bootweb.py (no room for SHA-256 and the header CRCs).
HELPERS = """
var B=131072,K='。请保持通电，不要重启，也不要卸载 BootWeb。';
function good(p){return fetch('/api/restore_mtd?mtd='+p.idx,{method:'POST',body:new Blob(['x'])}).then(r=>r.json()).then(function(j){
var m=/期望 (\\d+) 字节/.exec(j.msg);if(!m)throw j.msg;return m[1]/B;});}
function crc(u,b){var c,i,j,k,a,T=[];for(i=0;i<256;i++){for(c=i,j=8;j--;)c=c&1?c>>>1^0xEDB88320:c>>>1;T[i]=c;}
for(c=-1,k=0;k<u.length;k++)for(a=new Uint8Array(b,u[k]*B,B),i=k?0:576;i<B;i++)c=T[(c^a[i])&255]^c>>>8;return ~c>>>0;}
function prep(p,b,g){var n=b.byteLength/B,u=[],i,t,h,v=0,d=new DataView(b);
function W(i){return new Uint32Array(b,i*B,B/4);}function ff(x){return x===4294967295;}function no(s){throw p.name+' 的文件'+s;}
if(n!==p.size/B&&n!==g)no('长度不对');for(i=0;i<n;i++)if(W(i).some(Boolean))u.push(i);if(n-u.length>40)no('缺数据');
if(p.name==='kernel2'){h=W(u[0]);t=h[86]/B;
if(h[0]!==0x99999999||h[1]!==0x44444444||t%1||t<43||t>u.length)no('不是原厂内核，或缺数据');
u=u.slice(0,t);if(crc(u,b)!==h[84]&&!u.slice(42).every(i=>(W(i)[0]&65535)===0x1985))no('校验不对');}
else{u.forEach(function(i){var a=W(i);if(a[0]!==0x23494255&&!a.every(ff))no('不是原厂 UBI 数据');
if(a[512]===0x21494255&&d.getUint32(i*B+2056)===0x7fffefff&&a[1028]===(p.name[0]==='p'?0x67756c70:0x6967736f))v=d.getUint32(i*B+4096);});
if(!v)no('里没有原厂数据（可能是重建 UBI 后才备份的）');t=v+4;for(i=u.length;i--&&u.length>g;)if(W(u[i]).subarray(512).every(ff))u.splice(i,1);}
if(t>g||u.length>g)no('放不下，坏块太多');
return new Blob(u.map(i=>new Uint8Array(b,i*B,B)).concat(new Uint8Array((g-u.length)*B).fill(255)));}
"""


# Placeholder text for another board. loadInfo() replaces it, so it only takes the space needed here.
STATIC = {"bkpTitle": "</h2>", "bkpSubBoot": "</div>", "bkpRow0": "</div>", "bkpSubSys": "</div>",
          "bkpRow1": "</div>", "rstNote": "</div>", "accTitle": "</span>"}

REPLACE = [
    # the rows name the file to pick
    ("""'<div class="rst-item"><div class="rst-lbl">mtd'+p.idx+' '+p.name+' <span class="sz">('+fmtSz(p.size)+')</span></div>""",
     """'<div class="rst-item"><div class="rst-lbl">'+p.name+' <span class="sz">（'+fmtSz(p.size)+'，选 mtd'+(p.idx+1)+'_'+p.name+'.bin）</span></div>"""),
    ("""function doRestoreAll(){""", HELPERS.replace("\n", "") + """function doRestoreAll(){"""),
    # refuse a file of another partition instead of asking about the mtd number
    ("""var m=f.name.match(/^mtd(\\d+)(?:_|\\b)/i);if(m&&parseInt(m[1],10)!==p.idx)warn+='• mtd'+p.idx+' '+p.name+' 选择了 '+f.name+'\\n';""",
     """if(f.name.toLowerCase().indexOf(p.name)<0)warn+='• '+p.name+' 选择了 '+f.name+'\\n';"""),
    ("""if(warn&&!confirm('检测到文件名与目标分区编号可能不一致：\\n'+warn+'确认仍按此对应关系上传还原吗？'))return;""",
     """if(warn){alert('文件和分区对不上，没有写入任何数据：\\n'+warn+'请按分区名选文件（这里的 mtd 编号比原厂小 1）。');return;}"""),
    # check everything before the first upload that writes
    ("""xhr.send(f);}step(0);}function doBootOem""",
     """xhr.send(it.b);}var q=Promise.resolve();list.forEach(function(it){q=q.then(function(){$('rstLog').textContent='正在检查 '+it.f.name+' ...';"""
     """return good(it.p);}).then(g=>it.f.arrayBuffer().then(function(b){it.b=prep(it.p,b,g);}));});"""
     """q.then(function(){step(0);},function(e){setBusy(false);$('rstLog').textContent='检查没有通过，没有写入任何数据：'+(e.message||e)+K;});}function doBootOem"""),
    ("""' 失败: '+j.msg;return;}""", """' 失败: '+j.msg+K;return;}"""),
    # the button entry of this image is an empty function
    ("（通电时按住 Reset 键 3 秒可随时回到本恢复台）", ""),
    ("（后续通电按住 WiFi / LED 键 3 秒仍可回到恢复台）", "（按键目前进不了恢复台）"),
]


def patch_page(page: str) -> str:
    for ident, end in STATIC.items():
        a = page.index(">", page.index(f"id='{ident}'")) + 1
        page = page[:a] + page[page.index(end, a):]
    for old, new in REPLACE:
        if page.count(old) != 1:
            sys.exit(f"page text not found once: {old[:60]}")
        page = page.replace(old, new)
    # Short names for the most repeated expressions, only to make room.
    script = page.index("<script>") + len("<script>")
    code = page[script:]
    names = {"$('rstLog')": "RL", "$('log')": "LG", "$('rstBar').style": "RS", "$('pbar').style": "PS"}
    for old, new in names.items():
        code = code.replace(old, new)
    decl = "var " + ",".join(f"{new}={old}" for old, new in names.items()) + ";"
    head = "function $(id){return document.getElementById(id);}"
    if not code.startswith(head):
        sys.exit("page script does not start as expected")
    return page[:script] + head + decl + code[len(head):]


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    img = bytearray(open(src, "rb").read())
    if hashlib.sha256(img).hexdigest() != ORIG_SHA256:
        sys.exit(f"{src}: not the 2.0b G7615AV5 BootWeb image")

    # The server sends a fixed length, so the page keeps its size.
    start = img.index(b"<!DOCTYPE html>")
    end = img.index(b"\0", start)
    page = patch_page(img[start:end].decode("utf-8")).encode("utf-8")
    if len(page) > end - start:
        sys.exit(f"page is {len(page) - (end - start)} bytes too long")
    img[start:end] = page.ljust(end - start, b" ")

    ver = b"\x002.0b\0serverip="
    if img.count(ver) != 1:
        sys.exit("version string not found")
    at = img.index(ver)
    img[at + 1:at + 5] = b"2.0c"

    struct.pack_into(">I", img, 24, zlib.crc32(bytes(img[HDR:])))
    struct.pack_into(">I", img, 4, 0)
    struct.pack_into(">I", img, 4, zlib.crc32(bytes(img[:HDR])))
    open(dst, "wb").write(img)
    print(f"{dst}: page {len(page)} of {end - start} bytes, sha256 {hashlib.sha256(img).hexdigest()}")


if __name__ == "__main__":
    main()
