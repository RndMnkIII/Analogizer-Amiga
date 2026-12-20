import re,sys
src=open('../../src/MPUBIOS/drivers/KMIO/inputs.h').read()
defs={m.group(1):int(m.group(2),0) for m in re.finditer(r'#define\s+(AMIGA_\w+)\s+(0x[0-9a-fA-F]+|\d+)',src)}
body=src[src.index('mapHidToAmiga[256]'):]
body=body[body.index('{')+1:body.index('};')]
body=re.sub(r'//.*','',body)
toks=[t.strip() for t in body.split(',') if t.strip()]
assert len(toks)==256,len(toks)
hid=[defs[t] if t in defs else int(t,0) for t in toks]
if __name__=='__main__':
    for i,v in enumerate(hid):
        if v!=0xff: print(f'{i:02x}:{v:02x}',end=' ')
    print()
