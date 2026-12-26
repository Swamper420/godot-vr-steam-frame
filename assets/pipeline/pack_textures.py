"""Packs CC0 scans into one 6x6 texture array (1024 px layers).
usage: pack_textures.py <download dir> <assets/tex>
albedo array: rgb = albedo, a = ambient occlusion/cavity (alpha for the fir layer)
surface array: rg = OpenGL normal, b = roughness, a = metallic (snow clump mask for the fir layer)"""
import sys,os,numpy as np
from PIL import Image,ImageDraw,ImageFont,ImageFilter
from scipy import ndimage as nd
D,OUT=sys.argv[1:3];N=1024;G=6
AL=[None]*(G*G);SU=[None]*(G*G)
def im(p,n=N,mode='RGB'): return np.asarray(Image.open(p).convert(mode).resize((n,n),Image.LANCZOS),np.float32)/255
def find(d,k):
    for e in('jpg','png'):
        if os.path.exists(f'{d}/{k}.{e}'): return f'{d}/{k}.{e}'
def tex(k,n=N):
    d=f'{D}/t/{k}';a=im(find(d,'diff'),n);nr=im(find(d,'nor'),n)
    if find(d,'arm'): m=im(find(d,'arm'),n)
    else: m=np.stack([im(find(d,'ao'),n,'L') if find(d,'ao') else np.ones((n,n)),im(find(d,'rough'),n,'L'),np.zeros((n,n))],-1)
    return a,nr,m
def put(i,a,nr,m,alpha=None,metal=None):
    AL[i]=np.dstack([a,m[...,0] if alpha is None else alpha]);SU[i]=np.dstack([nr[...,:2],m[...,1],m[...,2] if metal is None else metal])
def neutral(a,mean=.78,sat=.25,flat=.0):
    """desaturate + normalise so vertex colour acts as paint"""
    l=a.mean((0,1));g=a@[.3,.59,.11];g=g/g.mean();c=a/l
    if flat: g=g+(1-g)*flat; c=c+(1-c)*flat
    return np.clip((g[...,None]*(1-sat)+c*sat)*mean,0,1)
def highpass(a,s=90):
    b=np.stack([nd.gaussian_filter(a[...,i],s,mode='wrap') for i in range(3)],-1)
    return np.clip(a/b*a.mean((0,1)),0,1)
T=['plastered_wall','white_plaster_02','grey_plaster_02','large_red_bricks','red_brick','brick_wall_001','brick_wall_09','medieval_blocks_03','sandstone_blocks_05','beige_wall_002','old_stone_wall','clay_roof_tiles_03','grey_roof_tiles_02','wood_shutter','dark_wooden_planks','blue_metal_plate','painted_metal_shutter','cobblestone_floor_08','snow_02','snow_floor','bark_willow']
for i,k in enumerate(T):
    a,nr,m=tex(k)
    if k=='plastered_wall': a=neutral(a,.8,.1)
    if k=='white_plaster_02': a=neutral(a,.8,.3)
    if k=='grey_plaster_02': a=neutral(a,.72,.3,.35)
    if k=='beige_wall_002': a=neutral(a,.78,.1)
    if k=='wood_shutter': a=neutral(a,.75,.0,.45);m=m.copy();m[...,1]=np.clip(m[...,1]*.8,.35,1)
    if k=='blue_metal_plate': a=neutral(a,.75,.0,.5);m=m.copy();m[...,2]=0
    if k=='medieval_blocks_03': a=neutral(a,.62,.5)
    if k=='sandstone_blocks_05': a=neutral(a,.72,.8)
    if k in('red_brick','large_red_bricks'): a=np.clip(a*[.85,.8,.8],0,1)
    if k=='clay_roof_tiles_03': a=np.clip(a*[.8,.72,.7],0,1)
    if k=='snow_02': a=neutral(highpass(a),.9,.1,.5)
    if k=='snow_floor': a=neutral(a,.82,.1,.2)
    if k=='bark_willow': a=np.clip(a*1.1,0,1)
    put(i,a,nr,m)
# --- 21 fir boughs: two boughs (left/right half) composed from scanned twigs ---
tw=np.asarray(Image.open(f'{D}/twig_diff.png').convert('RGB'));ta=np.asarray(Image.open(f'{D}/twig_alpha.png').convert('L'));tn=np.asarray(Image.open(f'{D}/twig_nor_gl.png').convert('RGB'))
lab,_=nd.label(nd.binary_dilation(ta>100,iterations=3));ob=nd.find_objects(lab)
spr=[]
for i,s in enumerate(ob):
    if i in(1,2,4,6,7):
        al=np.where(lab[s]==i+1,ta[s],0).astype(np.uint8);spr.append(Image.fromarray(np.dstack([tw[s],al]),'RGBA'));
rng=np.random.default_rng(5)
SS=2;W,H=512*SS,1024*SS
def bough(seed):
    rng=np.random.default_rng(seed);cv=Image.new('RGBA',(W,H),(0,0,0,0));hm=np.zeros((H,W),np.float32)
    dr=ImageDraw.Draw(cv);cx=W/2
    items=[]
    n=26
    for j in range(n):
        t=j/(n-1);y=H*(.97-.80*t);side=1 if j%2 else -1
        ln=W*(.62*(1-t)**.75+.16)*rng.uniform(.8,1.08);ang=rng.uniform(48,66)-12*t
        items.append((y,side*ang,ln,t))
    items.append((H*.17,0,W*.3,1));items.append((H*.3,0,W*.36,.8))
    dr.line([(cx,H),(cx+rng.uniform(-6,6),H*.1)],fill=(66,50,36,255),width=12*SS//2)
    for y,ang,ln,t in items:
        s=spr[rng.integers(len(spr))];k=ln/s.height;s=s.resize((max(4,int(s.width*k)),max(4,int(s.height*k))),Image.LANCZOS)
        if rng.random()<.5: s=s.transpose(Image.FLIP_LEFT_RIGHT)
        q=Image.new('RGBA',(s.height*2+s.width,)*2,(0,0,0,0));c=q.width//2;q.paste(s,(c-s.width//2,c-s.height),s)
        q=q.rotate(-ang,Image.BICUBIC);br=.62+.38*rng.random()
        A=np.asarray(q).astype(np.float32);A[...,:3]*=br;q=Image.fromarray(np.clip(A,0,255).astype(np.uint8),'RGBA')
        sh=Image.new('RGBA',q.size,(8,14,8,0));sh.putalpha(q.getchannel('A').filter(ImageFilter.GaussianBlur(5)).point(lambda v:int(v*.45)))
        cv.alpha_composite(q,(int(cx)-c,int(y)-c)) if min(int(cx)-c,int(y)-c)>=0 else cv.paste(Image.alpha_composite(cv.crop((int(cx)-c,int(y)-c,int(cx)+c+1,int(y)+c+1)).resize(q.size),q),(int(cx)-c,int(y)-c))
    A=np.asarray(cv.resize((512,1024),Image.LANCZOS)).astype(np.float32)/255
    a=A[...,3];cov=nd.gaussian_filter(a,9);n1=nd.gaussian_filter(rng.standard_normal((1024,512)),7);n1/=n1.std();n2=nd.gaussian_filter(rng.standard_normal((1024,512)),22);n2/=n2.std()
    sn=np.clip((cov-.38+n1*.09+n2*.13)*4.0,0,1);sn=nd.gaussian_filter(sn,1.5)
    hgt=nd.gaussian_filter(sn,4)*9+nd.gaussian_filter(a*(A[...,:3].mean(-1)),1.2)*3
    gy,gx=np.gradient(hgt);nx,ny=-gx,gy;l=np.sqrt(nx*nx+ny*ny+1)
    # snow bridges the gaps between twigs
    al=np.maximum(a,(sn>.55)*sn);col=np.where(a[...,None]>.02,A[...,:3]/np.maximum(1,1),0)
    bg=np.array([.07,.09,.05]);w=nd.gaussian_filter(a,6)[...,None]+1e-4;fill=np.stack([nd.gaussian_filter(col[...,i]*a,6) for i in range(3)],-1)/w
    col=np.where(a[...,None]>.4,col,np.where(w>.01,fill,bg))
    return col,al,np.dstack([nx/l*.5+.5,ny/l*.5+.5]),sn
c1,c2=bough(1),bough(2)
col=np.concatenate([c1[0],c2[0]],1);al=np.concatenate([c1[1],c2[1]],1);nn=np.concatenate([c1[2],c2[2]],1);sn=np.concatenate([c1[3],c2[3]],1)
AL[21]=np.dstack([col*1.15,al]);SU[21]=np.dstack([nn,np.full((N,N),.75),sn])
# --- 22 painted signs, clock, posters ---
def font(sz,p='/usr/share/fonts/liberation/LiberationSerif-Bold.ttf'): return ImageFont.truetype(p,sz)
s=Image.new('RGB',(N,N),(40,32,28));d=ImageDraw.Draw(s)
rows=[('BÄCKEREI',(38,24,16),(222,184,110)),('Buchhandlung am Markt',(18,42,34),(230,214,170)),('Café Central',(74,18,20),(236,206,150)),('APOTHEKE',(22,30,52),(226,226,214)),('Zum Goldenen Hirsch',(28,26,24),(214,164,74)),('Blumen & Kränze',(40,58,36),(238,228,204)),('UHRMACHER',(52,44,38),(224,196,130)),('Spielwaren',(120,34,26),(244,226,186))]
for i,(t,bg,fg) in enumerate(rows):
    y=i*96;d.rectangle((0,y,N,y+96),fill=bg);d.rectangle((10,y+8,N-10,y+88),outline=tuple(int(v*.7) for v in fg),width=2)
    f=font(60,'/usr/share/fonts/liberation/LiberationSerif-BoldItalic.ttf' if i%2 else '/usr/share/fonts/liberation/LiberationSerif-Bold.ttf');w=d.textlength(t,font=f)
    d.text(((N-w)/2+2,y+13),t,font=f,fill=(8,6,5));d.text(((N-w)/2,y+11),t,font=f,fill=fg)
import math
y=768;d.rectangle((0,y,255,1023),fill=(24,26,34));d.ellipse((4,y+4,251,y+251),fill=(236,226,198),outline=(150,118,52),width=7)
for h in range(12):
    a=h*math.pi/6;x0,y0=128+100*math.sin(a),y+128-100*math.cos(a);t=['XII','I','II','III','IV','V','VI','VII','VIII','IX','X','XI'][h];f=font(26);w=d.textlength(t,font=f);d.text((x0-w/2,y0-15),t,font=f,fill=(20,18,16))
for a,l,w in((math.radians(152),62,11),(math.radians(24+0),92,7)): d.line((128,y+128,128+l*math.sin(a),y+128-l*math.cos(a)),fill=(18,16,14),width=w)
def poster(x,bg,fg,ls):
    d.rectangle((x,y,x+255,1023),fill=bg);d.rectangle((x+10,y+10,x+245,1013),outline=fg,width=3);yy=y+26
    for t,sz in ls: f=font(sz);w=d.textlength(t,font=f);d.text((x+128-w/2,yy),t,font=f,fill=fg);yy+=sz+8
poster(256,(120,24,22),(240,222,180),[('Weihnachts-',38),('MARKT',54),('am Alten Platz',28),('täglich 11–21',28),('Glühwein · Musik',24)])
poster(512,(22,44,66),(232,228,214),[('WINTER',56),('KONZERT',46),('St. Nikolai',30),('26. Dezember',28),('20 Uhr',28)])
poster(768,(226,216,190),(40,30,24),[('Tageskarte',40),('Gulaschsuppe 6,50',24),('Käsespätzle 9,80',24),('Apfelstrudel 4,90',24),('Glühwein 3,50',24)])
a=np.asarray(s,np.float32)/255;a=np.clip(a*(1+nd.gaussian_filter(rng.standard_normal((N,N)),3)[...,None]*.9)*.9,0,1)
flat=np.dstack([np.full((N,N),.5)]*2+[np.ones((N,N))])
AL[22]=np.dstack([a,np.ones((N,N))]);SU[22]=np.dstack([flat[...,:2],np.full((N,N),.55),np.zeros((N,N))])
a,nr,m=tex('fabric_pattern_05');put(23,neutral(a,.8,.0,.6),nr,m)
# --- props ---
def prop(k,b,n=N,mul=(1,1,1)):
    d=f'{D}/m/{k}/textures/{b}';e='_1k.jpg'
    a=im(d+'_diff'+e,n)*mul;nr=im(d+'_nor_gl'+e,n);m=im(d+'_arm'+e,n) if os.path.exists(d+'_arm'+e) else np.dstack([np.ones((n,n)),np.full((n,n),.6),np.zeros((n,n))])
    m=np.array(m)
    if m[...,0].mean()<.1: m[...,0]=1  # no AO baked
    return np.clip(a,0,1),nr,m
def atlas(i,q):
    P=[np.zeros((N,N,3),np.float32) for _ in range(3)]
    for j,x in enumerate(q):
        r=prop(*x[:2],n=512,mul=x[2] if len(x)>2 else (1,1,1))
        for o in range(3): P[o][(j//2)*512:(j//2)*512+512,(j%2)*512:(j%2)*512+512]=r[o]
    put(i,*P)
put(24,*prop('covered_car','covered_car'));put(25,*prop('street_lamp_01','street_lamp_01'));put(26,*prop('street_lamp_02','street_lamp_02'));put(27,*prop('metal_trash_can','metal_trash_can'))
h=prop('horse_statue_01','horse_statue_01');bz=np.array([.23,.27,.21])
v=nd.gaussian_filter(h[0].mean(-1),2);put(28,np.clip(bz*(.55+.6*h[2][...,:1])*(.8+.35*v[...,None]),0,1),h[1],np.dstack([h[2][...,0],np.full((N,N),.5),np.full((N,N),.35)]))
put(29,*prop('large_castle_door','large_castle_door'))
sb='modular_street_seating'
atlas(30,[(sb,sb+'_timber'),(sb,sb+'_supports'),(sb,sb+'_connectors'),(sb,sb+'_armrests')])
atlas(31,[('wooden_picnic_table','wooden_picnic_table_top'),('wooden_picnic_table','wooden_picnic_table_bottom'),('wine_barrel_01','wine_barrel_01'),('wooden_crate_01','wooden_crate_01')])
atlas(32,[('utility_box_01','utility_box_01'),('utility_box_02','utility_box_02'),('trashbag','trashbag'),('planter_box_01','planter_box_01')])
o='outdoor_table_chair_set_01';atlas(33,[(o,o+'_chair'),(o,o+'_table'),('standing_chalkboard_01','standing_chalkboard_01_frame'),('cardboard_box_01','cardboard_box_01')])
atlas(34,[('CoffeeCart_01','CoffeeCart_01_cart'),('CoffeeCart_01','CoffeeCart_01_props'),('hand_truck','hand_truck'),('barrel_stove','barrel_stove')])
atlas(35,[('fire_hydrant','fire_hydrant'),('industrial_wall_lamp','industrial_wall_lamp'),('Lantern_01','Lantern_01_brass'),('metal_trash_can','metal_trash_can_rust')])
def grid(L,f,**k):
    big=np.zeros((N*G,N*G,4),np.uint8)
    for i,l in enumerate(L):
        if l is not None: big[(i//G)*N:(i//G)*N+N,(i%G)*N:(i%G)*N+N]=np.clip(l*255+.5,0,255).astype(np.uint8)
    im=Image.fromarray(big,'RGBA');im.save(f,**k);im.resize((1536,1536)).convert('RGB').save(D+'/../'+os.path.basename(f)+'.prev.png');im.getchannel('A').resize((1536,1536)).save(D+'/../'+os.path.basename(f)+'.preva.png')
grid(AL,OUT+'/city_albedo.webp',quality=93,exact=True,method=3)
grid(SU,OUT+'/city_surface.webp',lossless=True,quality=60,exact=True,method=2)
# --- interiors: 16 equirect rooms, tone mapped, 512x256 each, 4x4 grid ---
import imageio.v3 as iio
R=[('anniversary_lounge',.12),('lythwood_lounge',.12),('lythwood_room',.25),('reading_room',.62),('christmas_photo_studio_01',.62),('wooden_lounge',.5),('cabin',.35),('combination_room',.05),('christmas_photo_studio_03',.55),('fireplace',.6),
 ('comfy_cafe',.3),('decor_shop',.3),('witsand_woolshop',.62),('warm_restaurant_night',.4),('warm_bar',.62),('phone_shop',.75)]
big=np.zeros((1024,2048,3),np.uint8)
import cv2
os.environ['OPENCV_IO_ENABLE_OPENEXR']='1'
for i,(k,yaw) in enumerate(R):
    x=cv2.imread(f'{D}/h/{k}.hdr',cv2.IMREAD_UNCHANGED)[...,::-1].astype(np.float32)
    x=cv2.resize(x,(512,256),interpolation=cv2.INTER_AREA);x=np.roll(x,int((.5-yaw)*512),1)
    c=x[64:192,128:384];e=.42/np.exp(np.log(c.mean(-1)+1e-4).mean());x=x*e;x=x*(1+x/9)/(1+x)
    big[(i//4)*256:(i//4)*256+256,(i%4)*512:(i%4)*512+512]=np.clip(np.power(x,1/2.2)*255,0,255)
Image.fromarray(big).save(OUT+'/interiors.webp',quality=90,method=4);Image.fromarray(big).resize((1536,768)).save(D+'/../interiors.prev.png')
