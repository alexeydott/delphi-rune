"""Validate the independent portable responsive writer against a matching real bridge.
The live native toolkit/compositor differential is a separate adapter acceptance gate.
"""
import argparse,ctypes as C,hashlib,json,pathlib,subprocess,sys
def run(exe,*args):
 return subprocess.check_output([str(exe.resolve()),*args]).rstrip(b'\r\n')
def need(value,why):
 if not value: raise AssertionError(why)
def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('responsive',type=pathlib.Path);p.add_argument('fixed',type=pathlib.Path);p.add_argument('library',type=pathlib.Path);p.add_argument('--receipt',type=pathlib.Path);a=p.parse_args()
 raw=run(a.responsive,'--fixture'); fixed=run(a.fixed,'--fixture')
 h=lambda x:hashlib.sha256(x).hexdigest()
 need(h(fixed)=='77ab7c57b2dfd9021b3b79afbee0abf9b7dc2eba58df913c84f8960c2b317668','unchanged fixed fixture')
 need(raw.isascii(),'bounded ASCII wire');r=json.loads(raw)
 need(r['fmx_layout'] is True and 'align' not in r and 'anchors' not in r,'root-only opt-in')
 ins=lambda *v:dict(zip(('left','top','right','bottom'),v))
 need(r['padding']==ins(8,6,4,2),'reference root insets')
 ctl={n['name']:n for n in r['children']}
 mask=dict(Header=(1,1,1,0),Footer=(1,0,1,1),LeftPane=(1,1,0,1),RightPane=(0,1,1,1),Body=(1,1,1,1))
 for name,expected in mask.items():
  n=ctl[name];need(n['anchors']==ins(*map(bool,expected)) and 'fmx_layout' not in n,'canonical dock '+name)
  need(n['align']==dict(Header='top',Footer='bottom',LeftPane='left',RightPane='right',Body='client')[name],'explicit align')
 need(ctl['Header']['margins']==ins(2,1.5,3,2) and ctl['Body']['padding']==ins(4,4,4,4),'fractional margin and nested padding')
 children=ctl['Body']['children'];need(len(children)==10,'nesting')
 for i,n in enumerate(children[:9]):
  x,y=i%3+1,i//3+1;need(n['align']=='none' and n['anchors']==ins(bool(x&1),bool(y&1),bool(x&2),bool(y&2)),'nine undocked masks')
  need((n['x'],n['y'],n['w'],n['h'])==(36*x,25*y,32,20),'resolved authored DIP rectangle')
 need(children[7]['text']=='Title '+chr(0x1f642),'Unicode payload');need(not children[9]['visible'] and not {'padding','margins'}.intersection(children[9]),'zero insets omitted')
 sdk=next((b for b in pathlib.Path(__file__).resolve().parents if (b/'ci/verify_native_contract.py').is_file() and (b/'sdk/rune_bridge_contract.json').is_file()),None)
 need(sdk is not None,'run in the associated source checkout')
 sys.path.insert(0,str(sdk/'ci'))
 from verify_native_contract import contract,verify
 rows,digest=contract()
 need(next(x for x in rows if x['name']=='rune_host_destroy')['result']=='code','checked ownership ABI required')
 evidence=verify(a.library)
 need(evidence['abi_sha256']==digest.hex(),'verify shipped binary before use')
 lib=C.CDLL(str(a.library.resolve()));ptr=C.c_void_p
 def bind(name,ret,*params):
  f=getattr(lib,name);f.restype=ret;f.argtypes=params;return f
 create=bind('rune_host_create',ptr,ptr,ptr);destroy=bind('rune_host_destroy',C.c_int32,ptr);load=bind('rune_bridge_load_tree',C.c_int32,ptr,C.c_char_p)
 host=create(None,None);need(host,'live host')
 try:
  need(load(host,raw)==0 and load(host,fixed)==0,'both valid scenes loaded')
  ctrl=ctl['Body'];ctrl['fmx_layout']=True
  need(load(host,json.dumps(r).encode())<0,'reject root-only opt-in in child')
 finally: need(destroy(host)==0,'checked ownership receipt')
 res=dict(positive_bytes=len(raw),responsive_sha256=h(raw),static_sha256=h(fixed),library_sha256=evidence['binary_sha256'],contract=evidence['abi_sha256'],nine_anchor_combinations=True,module_role='wire acceptance; physical resized geometry requires separate native adapter GUI oracle')
 print(json.dumps(res,ensure_ascii=True,sort_keys=True))
 if a.receipt:a.receipt.write_text(json.dumps(res,indent=2)+'\n',encoding='utf8')
if __name__=='__main__':main()
