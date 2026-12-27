"""Original, deterministic seamless material art for Block Management (no external textures).
Run with Python + numpy; the PNG writer uses only the standard library.
"""
from pathlib import Path
import struct, zlib
import numpy as np

ROOT = Path(__file__).resolve().parents[1] / "assets/textures"
N = 512
Y,X = np.mgrid[0:N,0:N].astype(np.float32) / N
rng = np.random.default_rng(6261977)

def noise(nx, ny=None):
    ny = ny or nx
    field = rng.random((ny,nx)).astype(np.float32)
    xx, yy = X*nx, Y*ny
    ix, iy = np.floor(xx).astype(int), np.floor(yy).astype(int)
    fx,fy = xx-ix, yy-iy
    fx,fy = fx*fx*(3-2*fx), fy*fy*(3-2*fy)
    return ((field[iy%ny,ix%nx]*(1-fx)+field[iy%ny,(ix+1)%nx]*fx)*(1-fy)
           +(field[(iy+1)%ny,ix%nx]*(1-fx)+field[(iy+1)%ny,(ix+1)%nx]*fx)*fy)

def smooth(a,b,t):
    t=np.clip((t-a)/(b-a),0,1)
    return t*t*(3-2*t)

def rgb(c): return np.array(c,dtype=np.float32)
def fill(c): return np.broadcast_to(rgb(c),(N,N,3)).copy()
def mix(img,c,w): return img*(1-w[...,None])+rgb(c)*w[...,None]
def darken(img,amount): return img-amount[...,None]
def mottled(color):
    s=(noise(4)-.5)*26+(noise(13)-.5)*18+(noise(53)-.5)*9+(noise(220)-.5)*5
    return fill(color)+s[...,None]
def weather(img, strength=1.0, vertical=False):
    broad=noise(5,3); grain=noise(41,44); stains=smooth(.65,.88,broad)*(0.5+grain*.5)
    drip=smooth(.67,.90,noise(44,3))*smooth(.35,.8,Y) if vertical else 0
    img=darken(img,strength*(stains*30+drip*13))
    pits=smooth(.78,.88,noise(135))*smooth(.56,.75,noise(23))
    return mix(img,(65,60,48),pits*strength*.30)

def grid(nx,ny):
    u,v=X*nx,Y*ny; a,b=np.mod(u,1),np.mod(v,1)
    d=np.minimum(np.minimum(a,1-a),np.minimum(b,1-b))
    ix=np.floor(u).astype(int);iy=np.floor(v).astype(int)
    return a,b,d,ix,iy

def tile(nx,ny,colors,wear=1.0,d=0.025):
    a,b,edge,ix,iy=grid(nx,ny)
    index=rng.integers(0,len(colors),(ny,nx))[iy,ix];img=np.array(colors,dtype=np.float32)[index]
    img=img+((noise(19)-.5)*13+(noise(140)-.5)*5)[...,None]
    grout=1-smooth(d,d+.017,edge)
    img=mix(img,(71,72,67),grout)
    lip=(smooth(d+.012,d+.045,edge)-smooth(d+.043,d+.10,edge))
    img=img+lip[...,None]*17
    crack=np.abs(np.sin((X*6+Y*3+noise(12)*.33)*np.pi))<.013
    broken=crack*smooth(.71,.88,noise(5))
    img=mix(img,(46,49,48),broken*.55)
    return weather(img,wear)

def terrazzo():
    img=tile(6,6,[(116,112,96),(125,120,104),(100,106,96),(119,111,91),(108,104,91)],.85,.017)
    flecks=noise(148);img=mix(img,(176,170,145),smooth(.76,.94,flecks)*.52)
    img=mix(img,(58,53,47),smooth(.77,.97,1-flecks)*.58)
    return img

def wooden(parquet):
    if parquet:
        a,b,_,ix,iy=grid(6,6)
        turned=((ix+iy)%2)==1
        u=np.where(turned,a,b);v=np.where(turned,b,a)
        strip=np.floor(u*5);edge=np.minimum(np.mod(u*5,1),1-np.mod(u*5,1))
        seam=(1-smooth(.035,.07,edge))*.85
        ruler=np.minimum(v,1-v)
        seam=np.maximum(seam,1-smooth(.007,.022,ruler))
        palette=rng.uniform(-23,22,(6,6,5))[iy,ix,strip.astype(int)]
        grain=(np.sin((u*84+noise(32,8)*1.2+v*2.5)*2*np.pi)*3+noise(90,9)*7)
        base=(132,101,66)
    else:
        row=np.floor(Y*9).astype(int);u=np.mod(X*3+row*.5,1);v=np.mod(Y*9,1)
        seam=1-smooth(.008,.027,np.minimum(np.minimum(u,1-u),np.minimum(v,1-v)))
        palette=rng.uniform(-19,20,(9,3))[row,np.floor(np.mod(X*3+row*.5,3)).astype(int)]
        grain=np.sin((Y*70+noise(4,95)*.90)*2*np.pi)*4+noise(5,140)*8
        base=(128,94,61)
    img=fill(base)+(palette+grain+(noise(13)-.5)*8)[...,None]
    img=mix(img,(57,45,33),seam*.76)
    scuff=(noise(17,22)>.72)*smooth(.58,.89,noise(5))
    return weather(mix(img,(146,130,104),scuff*.36),1.15)

def lino():
    img=mottled((142,130,103));a,b,_,ix,iy=grid(7,7)
    u,v=np.abs(a-.5),np.abs(b-.5)
    motif=(1-smooth(.025,.07,np.abs(u+v-.44))) * .21
    img=mix(img,(87,98,84),motif)
    fleck=noise(190);img=mix(img,(199,192,166),smooth(.67,.93,fleck)*.46)
    img=mix(img,(112,85,64),smooth(.69,.95,1-fleck)*.51)
    return weather(img,1.25)

def concrete(kind):
    palette={"work":(106,111,105),"ruins":(99,93,83),"storage":(117,112,99)}[kind]
    img=mottled(palette);aggregate=noise(164)
    img=mix(img,(159,153,139),smooth(.67,.92,aggregate)*.46)
    img=mix(img,(66,60,52),smooth(.70,.93,1-aggregate)*.45)
    a,b,edge,ix,iy=grid(2,2)
    img=mix(img,(60,58,54),(1-smooth(.003,.012,edge))*.85)
    long_crack=1-smooth(.004,.014,np.abs(np.sin((3*X-2*Y+noise(9)*.26)*np.pi)))
    img=mix(img,(54,51,47),long_crack*smooth(.58,.8,noise(6))*.82)
    if kind=="work":
        patch=smooth(.66,.80,noise(5))*smooth(.4,.75,noise(32))
        img=mix(img,(68,81,63),patch*.55)
    return weather(img,1.55 if kind=="ruins" else 1.0)

def oilpaint(color):
    top=mottled((171,166,148));bottom=mottled(color)
    boundary=.47+(noise(21,2)-.5)*.009
    img=top*(1-smooth(boundary,boundary+.003,Y)[...,None])+bottom*smooth(boundary,boundary+.003,Y)[...,None]
    rim=1-smooth(.003,.012,np.abs(Y-boundary))
    img=darken(img,rim*16)
    raw=smooth(.73,.83,noise(24,31))*smooth(.48,.73,noise(7,7))
    img=mix(img,(135,128,108),raw*smooth(.45,.64,Y)*.92)
    img=mix(img,(121,117,101),smooth(.71,.92,noise(6))*smooth(.78,.99,Y)*.48)
    return weather(img,1.1,True)

def wallpaper(sage):
    color=(139,143,115) if sage else (161,142,110)
    dark=(97,104,84) if sage else (108,83,59)
    img=mottled(color);a,b,_,ix,iy=grid(14,10)
    u,v=a-.5,b-.5; ang=np.arctan2(v,u);r=np.sqrt(u*u+v*v)
    petals=.17+.085*np.cos(6*ang)
    outline=1-smooth(.013,.032,np.abs(r-petals))
    leaves=(1-smooth(.016,.042,np.abs(u+v*.55+.10*np.sin(v*9))))*smooth(.14,.25,r)*(1-smooth(.33,.47,r))
    border=(1-smooth(.009,.02,np.abs(np.abs(u)+np.abs(v)-.49)))*.26
    fade=(.45+.48*noise(9,11))
    img=mix(img,dark,np.maximum(np.maximum(outline*.38,leaves*.30),border)*fade)
    seam=1-smooth(.001,.004,np.mod(X*5,1))
    img=darken(img,seam*12)
    peeled=smooth(.74,.86,noise(18,23))*smooth(.55,.73,noise(5,3))
    img=mix(img,(109,104,92),peeled*.64)
    return weather(img,1.30,True)

def panel():
    img=mottled((139,138,128));a,b,e,ix,iy=grid(2,2)
    img=mix(img,(72,73,67),(1-smooth(.004,.014,e))*.86)
    pore=smooth(.71,.94,noise(176))*smooth(.47,.67,noise(29))
    img=mix(img,(83,81,70),pore*.7)
    water=smooth(.63,.89,noise(56,3))*smooth(.08,.55,Y)
    img=mix(img,(93,92,78),water*.43)
    return weather(img,1.1,True)

def steel(rusty):
    img=mottled((91,100,93));a,b,e,ix,iy=grid(3,2)
    img=mix(img,(45,48,45),(1-smooth(.005,.017,e))*.87)
    lip=smooth(.011,.026,e)-smooth(.026,.06,e)
    img=img+lip[...,None]*13
    rivet=np.sqrt((np.minimum(a,1-a)-.06)**2+(np.minimum(b,1-b)-.07)**2)
    img=mix(img,(41,45,40),(1-smooth(.017,.028,rivet))*.82)
    rust=smooth(.57,.82,noise(10,12))*smooth(.46,.68,noise(42,37))
    img=mix(img,(115,70,39),rust*(1.2 if rusty else .78))
    return weather(img,1.05,True)

def soot():
    img=mottled((106,100,91))
    grime=smooth(.42,.83,noise(7,9)+noise(24)*.15)
    img=mix(img,(46,43,42),grime*.67)
    snakes=1-smooth(.005,.013,np.abs(np.sin((X*3+Y*5+noise(10)*.8)*np.pi)))
    return weather(mix(img,(35,35,32),snakes*smooth(.54,.80,noise(5))*.80),1.4,True)

def save(path,img):
    arr=np.uint8(np.clip(img,0,255))
    path.parent.mkdir(parents=True,exist_ok=True)
    def block(kind,data):
        return struct.pack(">I",len(data))+kind+data+struct.pack(">I",zlib.crc32(kind+data)&0xffffffff)
    raw=b"".join(bytes([0])+row.tobytes() for row in arr)
    path.write_bytes(bytes.fromhex("89504e470d0a1a0a")+block(b"IHDR",struct.pack(">IIBBBBB",N,N,8,2,0,0,0))+block(b"IDAT",zlib.compress(raw,7))+block(b"IEND",b""))
    print(path.name,path.stat().st_size)

walls={
 "wall_art_paper_ochre":wallpaper(False),"wall_art_paper_sage":wallpaper(True),
 "wall_art_oilpaint_teal":oilpaint((82,121,115)),
 "wall_art_oilpaint_blue":oilpaint((87,108,119)),
 "wall_art_tile_clinic":tile(14,10,[(152,174,165),(165,176,164),(138,158,153),(170,179,171)],.8,.035),
 "wall_art_tile_kitchen":tile(14,10,[(171,159,133),(166,154,133),(151,159,145),(180,171,149)],1.1,.035),
 "wall_art_concrete":panel(),"wall_art_industrial":steel(False),"wall_art_rust":steel(True),"wall_art_soot":soot()
}
floors={"hall":terrazzo(),"living":wooden(False),"parquet":wooden(True),"kitchen":lino(),
 "bath":tile(12,12,[(145,155,150),(129,140,139),(115,127,126),(157,160,145)],1.0,.026),
 "cold":tile(8,8,[(149,165,167),(125,146,151),(158,168,164)],.7,.025),
 "workshop":concrete("work"),"storage":concrete("storage"),"ruins":concrete("ruins")}
for name,img in walls.items(): save(ROOT/"walls"/"expedition"/(name+".png"),img)
for name,img in floors.items(): save(ROOT/"floors"/(name+".png"),img)
