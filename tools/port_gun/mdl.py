"""Reads a Source model (.mdl, .vvd, .dx90.vtx, version 49): bones, textures, and each part's triangles."""
import struct

import numpy as np

I=lambda b,o: struct.unpack_from('<i',b,o)[0]
def S(o): return m[o:m.index(0,o)].decode('latin1')

def load(base):
    global m, v, x, bones, tex, skins, V
    m, v, x = (open(base + e, 'rb').read() for e in ('.mdl', '.vvd', '.dx90.vtx'))
    nb,bo=I(m,156),I(m,160)
    bones=[]
    for i in range(nb):
        o=bo+i*216
        bones.append(dict(name=S(o+I(m,o)),parent=I(m,o+4),p2b=np.array(struct.unpack_from('<12f',m,o+96)).reshape(3,4)))
    nt,to=I(m,204),I(m,208)
    tex=[S(to+i*64+I(m,to+i*64)) for i in range(nt)]
    ns,nf,so=I(m,220),I(m,224),I(m,228)
    skins=struct.unpack_from('<%dh'%(ns*nf),m,so)
    # vvd with fixups
    nfix,fo,vo=I(v,48),I(v,52),I(v,56)
    num=I(v,16)
    def vert(i):
        o=vo+i*48; return o
    if nfix:
        order=[]
        for k in range(nfix):
            lod,src,n=struct.unpack_from('<3i',v,fo+k*12); order+=range(src,src+n)
    else: order=list(range(num))
    dt=np.dtype([('w','<3f4'),('b','u1',3),('n','u1'),('pos','<3f4'),('nor','<3f4'),('uv','<2f4')])
    total=max(order)+1
    V=np.frombuffer(v,dt,total,vo)[order]

def parts():
    nbp,bpo=I(m,232),I(m,236)
    xbp=I(x,32)
    for p in range(nbp):
        o=bpo+p*16; name=S(o+I(m,o)); nm,mo=I(m,o+4),o+I(m,o+12)
        xp=xbp+p*8; xm=xp+I(x,xp+4)
        models=[]
        for k in range(nm):
            q=mo+k*148; mname=m[q:q+64].split(b'\0')[0].decode()
            nmesh,meo,nv,vi=I(m,q+72),q+I(m,q+76),I(m,q+80),I(m,q+84)
            xq=xm+k*8; xlod=xq+I(x,xq+4)
            meshes=[]
            for j in range(nmesh):
                r=meo+j*116; mat=I(m,r); voff=I(m,r+12)
                xme=xlod+I(x,xlod+4)+j*9
                ng,go=I(x,xme),I(x,xme+4)
                tris=[]
                for g in range(ng):
                    gg=xme+go+g*25
                    gnv,gvo,gni,gio=struct.unpack_from('<4i',x,gg)
                    ids=np.array([struct.unpack_from('<H',x,gg+gvo+t*9+4)[0] for t in range(gnv)],int)
                    idx=np.frombuffer(x,'<u2',gni,gg+gio)
                    tris.append(ids[idx].reshape(-1,3))
                if tris: meshes.append((tex[skins[mat]], np.concatenate(tris)+vi//48+voff))
            models.append((mname,meshes))
        yield name,models
