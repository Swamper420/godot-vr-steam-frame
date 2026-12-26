"""Decimates scanned props, generates trees, adds heightmap snow caps, packs everything for bin2res.gd.
usage: build_props.py <download dir> <out.json/.bin prefix>
Vertex K = layer | snow<<6 (0..15) | emission<<10 (0..31) | flags<<15"""
import sys,os,json,numpy as np;sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import gltf,meshoptimizer as mo
from scipy import ndimage as nd
import ctypes as ct;from meshoptimizer._loader import lib
fp,ui,sz=ct.POINTER(ct.c_float),ct.POINTER(ct.c_uint),ct.c_size_t
lib.meshopt_simplifyWithAttributes.argtypes=[ui,ui,sz,fp,sz,sz,fp,sz,fp,sz,ct.POINTER(ct.c_ubyte),sz,ct.c_float,ct.c_uint,fp];lib.meshopt_simplifyWithAttributes.restype=sz
D,OUT=sys.argv[1:3]
SNOW=18
def K(layer,snow=1.,emi=0.,fl=0): return float(int(layer)|int(round(np.clip(snow,0,1)*15))<<6|int(round(np.clip(emi,0,1)*31))<<10|int(fl)<<15)
def weld(P,N,U,C,k,I):
    a=np.concatenate([np.round(P,5),np.round(N,2),np.round(U,4),C,k[:,None]],1);_,f,inv=np.unique(a,axis=0,return_index=True,return_inverse=True)
    return P[f],N[f],U[f],C[f],k[f],inv.ravel()[I]
def simp(P,N,U,I,n,err=.05,nw=.5,uw=.6,opt=0):
    if len(I)//3<=n: return I.astype(np.uint32)
    P=P.astype(np.float32);A=np.concatenate([N,U],1).astype(np.float32);w=np.array([nw]*3+[uw]*2,np.float32)
    out=np.zeros(len(I),np.uint32);c=mo.simplify_with_attributes(out,np.ascontiguousarray(I.astype(np.uint32)),np.ascontiguousarray(P),np.ascontiguousarray(A),w,target_index_count=n*3,target_error=err,options=opt)
    r=out[:c]
    if c>n*3*1.35:   # stuck on seams
        o2=np.zeros(len(I),np.uint32);c2=mo.simplify_sloppy(o2,np.ascontiguousarray(r),np.ascontiguousarray(P),target_index_count=n*3,target_error=.2)
        if c2>0: r=o2[:c2]
    return r.copy()
class M:
    def __init__(s): s.P=[];s.N=[];s.U=[];s.C=[];s.K=[];s.I=[[],[],[]];s.n=0
    def add(s,P,N,U,C,k,lods):
        P=np.asarray(P,float);n=len(P);s.P.append(P);s.N.append(np.asarray(N,float));s.U.append(np.asarray(U,float))
        C=np.asarray(C,float);s.C.append(np.tile(C,(n,1)) if C.ndim==1 else C);s.K.append(np.full(n,k) if np.isscalar(k) else np.asarray(k,float))
        for i in range(3): s.I[i].append(np.asarray(lods[min(i,len(lods)-1)]).astype(np.int64).ravel()+s.n)
        s.n+=n
    def out(s):
        P,N,U,C,k=[np.concatenate(x) for x in(s.P,s.N,s.U,s.C,s.K)];I=[np.concatenate(x) if len(x) else np.zeros(0,int) for x in s.I]
        used=np.unique(np.concatenate(I));m=np.full(len(P),-1);m[used]=np.arange(len(used))
        return P[used],N[used],U[used],C[used],k[used],[m[i] for i in I]
def cap(P,I,g=.03,T=.08,w=.12,drop=.07,nymin=.55,zmin=-9,close=2,tris=(400,120,40),bulge=1.):
    """snow resting on whatever is visible from straight above"""
    tri=P[I.reshape(-1,3)];n=np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0]);ar=np.linalg.norm(n,axis=1)/2+1e-12;ny=np.abs(n[:,1])/(2*ar)
    lo=P.min(0)-6*g;hi=P.max(0)+6*g;nx,nz=int((hi[0]-lo[0])/g)+1,int((hi[2]-lo[2])/g)+1
    H=np.full((nz,nx),-9.);S=np.zeros((nz,nx));rng=np.random.default_rng(0)
    c=np.ceil(ar/(g*g)*5).astype(int)+2;t=np.repeat(np.arange(len(tri)),c);a=rng.random((len(t),2));f=a.sum(1)>1;a[f]=1-a[f]
    q=tri[t,0]+(tri[t,1]-tri[t,0])*a[:,:1]+(tri[t,2]-tri[t,0])*a[:,1:]
    ix=((q[:,0]-lo[0])/g).round().astype(int);iz=((q[:,2]-lo[2])/g).round().astype(int);o=np.argsort(q[:,1]);H[iz[o],ix[o]]=q[o,1];S[iz[o],ix[o]]=ny[t[o]]
    ok=(H>zmin)&(nd.uniform_filter(S,3)>nymin*.8)&(S>nymin*.6)
    H0=np.where(ok,H,-9);
    if close:   # bridge slat gaps
        Hc=nd.grey_closing(H0,size=(2*close+1,)*2);H0=np.where((~ok)&(Hc>-5)&(nd.binary_closing(ok,iterations=close)),Hc,H0)
    ok=H0>-5;ok=nd.binary_opening(ok,iterations=1)|(ok&(nd.uniform_filter(ok.astype(float),3)>.5))
    mx=nd.grey_erosion(np.where(ok,H0,-9),size=3);edge=ok&(H0-mx>drop+g*1.2)
    d=nd.distance_transform_edt(ok&~edge)*g
    wsum=nd.gaussian_filter(ok*1.,1.2);Hs=nd.gaussian_filter(np.where(ok,H0,0),1.2)/np.maximum(wsum,1e-3);Hs=np.maximum(Hs,H0*1.-0*g)
    nse=nd.gaussian_filter(rng.standard_normal(H.shape),5);nse/=nse.std()+1e-9
    th=T*np.sqrt(np.maximum(1-(1-np.minimum(d/w,1))**2,0))*(1+.16*nse*bulge)
    Y=np.where(ok,np.where(edge,H0-.012,np.maximum(Hs,H0)+th),-9);Y=np.where(ok&(d<=g*1.01),np.maximum(H0-.01,H0+th*.35),Y)
    vid=np.full(H.shape,-1);vid[ok]=np.arange(ok.sum());zz,xx=np.nonzero(ok)
    V=np.stack([lo[0]+xx*g,Y[ok],lo[2]+zz*g],1);F=[]
    a,b,c_,e=vid[:-1,:-1],vid[:-1,1:],vid[1:,1:],vid[1:,:-1];y=[Y[:-1,:-1],Y[:-1,1:],Y[1:,1:],Y[1:,:-1]]
    good=(a>=0)&(b>=0)&(c_>=0)&(e>=0)&(np.max(y,0)-np.min(y,0)<drop*2.2+T)
    F=np.concatenate([np.stack([a[good],b[good],c_[good]],1),np.stack([a[good],c_[good],e[good]],1)]).ravel()
    if len(F)==0: return None
    ii=F.reshape(-1,3);fn=np.cross(V[ii[:,1]]-V[ii[:,0]],V[ii[:,2]]-V[ii[:,0]])
    if fn[:,1].mean()<0: ii=ii[:,[0,2,1]];fn=-fn
    N=np.zeros_like(V)
    for j in range(3): np.add.at(N,ii[:,j],fn)
    N/=np.linalg.norm(N,axis=1,keepdims=True)+1e-9
    U=V[:,[0,2]]*.5;I=ii.ravel().astype(np.uint32);L=[simp(V,N,U,I,t,err=.08,nw=.25,uw=0.) for t in tris]
    return V,N,U,L
props={};info={}
def finish(name,m,kind='solid'):
    P,N,U,C,k,I=m.out();props[name]=(P,N,U,C,k,I,kind);print(f'{name:16s} v{len(P):6d} t',[len(i)//3 for i in I],'aabb',P.min(0).round(2),P.max(0).round(2))
def scan(name,parts,lods,xf=None,tint=(1,1,1),snow=.8,capargs=None):
    """parts: (model, node-prefixes or None, material-substr or None, layer, slot(None|0..3), extra dict)"""
    m=M();CP=[];CI=[];cn=0;tot=0;L=[]
    for mdl,nodes,mat,layer,slot,ex in parts:
        for p in gltf.load(D,mdl):
            if nodes and not any(p['node'].startswith(x) for x in nodes): continue
            if mat and mat not in p['mat']: continue
            if ex.get('skip') and any(x in p['mat'] or x in p['node'] for x in ex['skip']): continue
            U=p['uv'].copy();I=p['idx'];P=p['pos']+np.array(ex.get('off',(0,0,0)))
            if slot is not None:
                U=np.clip(U-np.floor(U.min(0)*.999+1e-6) if U.min()<-.01 or U.max()>1.01 else U,0.002,.998);U=np.mod(U,1.0001)*.5+np.array([slot%2,slot//2])*.5
            L.append((P,p['nrm'],U,np.array([*ex.get('tint',tint),1.]),K(layer,ex.get('snow',snow),ex.get('emi',0)),I))
    tot=sum(len(x[5])//3 for x in L)
    A=np.concatenate([x[0] for x in L])
    if xf: 
        s,off,rot=xf.get('s',1.),np.array(xf.get('off',(0,0,0))),xf.get('ry',0.)
        c,sn=np.cos(rot),np.sin(rot);Rm=np.array([[c,0,sn],[0,1,0],[-sn,0,c]])
    P=[];N=[];U=[];C=[];k=[];I=[];b=0
    for (p,n,u,c4,kk,i) in L:
        if xf: p=(p*s)@Rm.T+off;n=n@Rm.T
        cc=np.tile(c4,(len(p),1));cc[:,3]=np.clip(.72+.45*n[:,1],.4,1.);P.append(p);N.append(n);U.append(u);C.append(cc);k.append(np.full(len(p),kk));I.append(i.astype(int)+b);b+=len(p)
    P,N,U,C,k,I=weld(*[np.concatenate(x) for x in(P,N,U,C,k,I)])
    out=[simp(P,N,U,I.astype(np.uint32),t,err=e) for t,e in zip(lods,(.02,.08,.3))]
    m.add(P,N,U,C,k,out)
    if capargs is not None:
        r=cap(P,I,**capargs)
        if r: m.add(r[0],r[1],r[2],(1,1,1,1),K(SNOW,1),r[3])
    finish(name,m)
e={}
scan('car',[('covered_car',None,None,24,None,e)],(2600,900,260),capargs=dict(g=.07,T=.17,w=.34,drop=.16,nymin=.5,close=0,tris=(700,260,90)),tint=(1.25,1.3,1.4))
scan('lamp',[('street_lamp_01',None,None,25,None,{'skip':['glass','bulb']}),('street_lamp_01',None,'glass',25,None,{'emi':.8,'tint':(1,.72,.38),'snow':0})],(2600,800,140),capargs=dict(g=.012,T=.035,w=.05,drop=.02,nymin=.35,zmin=3.45,close=0,tris=(160,60,16)),tint=(1.1,1.1,1.1),snow=.55)
scan('wall_lamp',[('street_lamp_02',None,None,26,None,{'skip':['glass','bulb']}),('street_lamp_02',None,'glass',26,None,{'emi':.8,'tint':(1,.72,.38),'snow':0})],(1800,600,120),capargs=dict(g=.012,T=.035,w=.05,drop=.02,nymin=.35,zmin=.85,close=0,tris=(160,60,16)),tint=(1.1,1.1,1.1),snow=.55)
scan('trash_can',[('metal_trash_can',['metal_trash_can','metal_trash_can_handle_left','metal_trash_can_handle_right'],None,27,None,{'skip':['rust','lid']}),('metal_trash_can',['metal_trash_can_lid'],None,27,None,{})],(900,350,100),xf=dict(off=(-.5,0,0)),capargs=dict(g=.025,T=.09,w=.12,drop=.06,close=3,tris=(180,70,20)))
scan('statue',[('horse_statue_01',None,'horse_statue_01',28,None,{'skip':['base']})],(5000,1500,350),xf=dict(s=11.,off=(0,-.1,0)),capargs=dict(g=.035,T=.05,w=.09,drop=.09,nymin=.6,close=0,tris=(600,200,60)))
scan('gate',[('large_castle_door',None,None,29,None,e)],(1400,420,60),snow=.3)
st='modular_street_seating'
scan('bench',[(st,['seat_back','seat'],None,30,0,{'skip':['seat_bench']}),(st,['legs_single'],None,30,1,{}),(st,['legs_single'],None,30,1,{'off':(2.27,0,0)}),(st,['back_support_r','back_support_l','arm_rest_01','arm_rest_02','crossbar'],None,30,3,{})],(1500,480,110),xf=dict(off=(1.16,0,0)),capargs=dict(g=.03,T=.1,w=.13,drop=.07,close=2,tris=(380,130,40)))
scan('picnic_table',[('wooden_picnic_table',None,'_table',31,0,{}),('wooden_picnic_table',None,'_bottom',31,1,{})],(1100,420,110),capargs=dict(g=.05,T=.13,w=.18,drop=.09,close=1,tris=(420,150,50)))
scan('barrel',[('wine_barrel_01',None,None,31,2,{'skip':['bung','base']})],(800,300,90),capargs=dict(g=.035,T=.1,w=.15,drop=.05,close=0,tris=(160,60,20)))
scan('crate',[('wooden_crate_01',None,None,31,3,{})],(700,250,50),capargs=dict(g=.035,T=.08,w=.12,drop=.05,close=0,tris=(160,60,16)))
scan('utility_a',[('utility_box_01',None,None,32,0,{})],(700,250,40),capargs=dict(g=.03,T=.12,w=.13,drop=.05,close=0,tris=(180,70,20)))
scan('utility_b',[('utility_box_02',None,None,32,1,{})],(800,280,40),capargs=dict(g=.035,T=.12,w=.14,drop=.05,close=0,tris=(200,80,20)))
scan('trashbag',[('trashbag',None,None,32,2,{})],(700,250,80),capargs=dict(g=.03,T=.06,w=.1,drop=.06,nymin=.5,close=0,tris=(200,80,24)))
scan('planter',[('planter_box_01',None,None,32,3,{})],(700,260,60),capargs=dict(g=.035,T=.12,w=.12,drop=.12,nymin=.3,close=2,tris=(220,90,24)))
o='outdoor_table_chair_set_01'
scan('cafe_set',[(o,None,'_chair',33,0,{}),(o,None,'_table',33,1,{})],(2000,700,170),capargs=dict(g=.03,T=.08,w=.11,drop=.06,close=2,tris=(500,180,60)))
scan('chalkboard',[('standing_chalkboard_01',None,'frame',33,2,{})],(500,200,50))
scan('cardboard',[('cardboard_box_01',None,None,33,3,{})],(700,250,50),capargs=dict(g=.025,T=.05,w=.08,drop=.05,close=0,tris=(140,60,16)))
scan('coffee_cart',[('CoffeeCart_01',None,'_cart',34,0,{}),('CoffeeCart_01',None,'_props',34,1,{})],(3600,1200,260),snow=.4)
scan('hand_truck',[('hand_truck',None,None,34,2,{})],(900,350,90))
scan('fire_barrel',[('barrel_stove',None,None,34,3,{})],(900,350,90),snow=.3)
scan('hydrant',[('fire_hydrant',['fire_hydrant','fire_hydrant_cap_01','fire_hydrant_cap_02','fire_hydrant_cap_03'],None,35,0,{'skip':['aged','chain']})],(1300,420,110),xf=dict(off=(.3,0,0)),capargs=dict(g=.015,T=.05,w=.07,drop=.04,close=0,tris=(160,60,16)))
scan('bulkhead',[('industrial_wall_lamp',None,None,35,1,{'skip':['glass']}),('industrial_wall_lamp',None,'glass',35,1,{'emi':.7,'tint':(1,.78,.5),'snow':0})],(700,260,60))
scan('lantern',[('Lantern_01',None,'brass',35,2,{}),('Lantern_01',None,'glass',35,2,{'emi':.75,'tint':(1,.6,.25),'snow':0})],(1200,420,90),xf=dict(s=1.3))
# --- vegetation -------------------------------------------------------------------------------
def frame(d):
    d=d/np.linalg.norm(d);a=np.array([0,1,0]) if abs(d[1])<.95 else np.array([1,0,0]);x=np.cross(a,d);x/=np.linalg.norm(x);return x,np.cross(d,x),d
def tube(m,pts,rad,sides,layer,lv,snow=1.,tint=(1,1,1),vs=1.2,ao=1.):
    pts=np.asarray(pts,float);V=[];N=[];U=[];l=0
    for i,p in enumerate(pts):
        d=pts[min(i+1,len(pts)-1)]-pts[max(i-1,0)];x,y,_=frame(d);l+=np.linalg.norm(p-pts[i-1]) if i else 0
        for s in range(sides+1):
            a=2*np.pi*s/sides;n=x*np.cos(a)+y*np.sin(a);V.append(p+n*rad[i]);N.append(n);U.append((s/sides*max(1,round(2*np.pi*rad[0]/vs)),l/vs))
    I=[]
    for i in range(len(pts)-1):
        for s in range(sides):
            a=i*(sides+1)+s;b=a+sides+1;I+=[a,b,a+1,a+1,b,b+1]
    I=np.array(I).reshape(-1,3);V=np.array(V);N=np.array(N)
    fn=np.cross(V[I[0,1]]-V[I[0,0]],V[I[0,2]]-V[I[0,0]])
    if np.dot(fn,N[I[0,0]])>0: I=I[:,[0,2,1]]
    m.add(V,N,U,(*tint,ao),K(layer,snow),[I if k<=lv else np.zeros(0,int) for k in range(3)])
# NOTE winding: Godot front faces are clockwise; glTF data is flipped once at the end for scans + caps, tubes/cards are emitted clockwise.
def fir(name,h,R,seed,tiers,per,xmas=False,bare=.08):
    rng=np.random.default_rng(seed);w=M();f=M()
    tube(w,[(0,-.3,0),(0,h*.5,0),(0,h*.97,0)],[h*.021,h*.012,.015],7,20,2,snow=.5)
    tips=[]
    for t in range(tiers):
        q=(t+.3)/tiers;y=h*(bare+(1-bare)*q);r=R*(1-q)**.82*rng.uniform(.93,1.07)+.12
        n=max(4,int(round(per*(1-.45*q))))
        for j in range(n):
            a=2*np.pi*(j+rng.uniform(-.22,.22))/n+t*2.4;L=r*rng.uniform(.85,1.12);yy=y+rng.uniform(-.5,.5)*h/tiers
            out=np.array([np.cos(a),0,np.sin(a)]);side=np.array([-np.sin(a),0,np.cos(a)]);wd=min(L*.66,1.7)*rng.uniform(.9,1.1)
            rise=np.interp(q,[0,.6,1],[.06,.28,1.1]);droop=np.interp(q,[0,.6,1],[.34,.30,.1]);rows=5;V=[];N=[];U=[];C=[];sl=rng.integers(2);tl=rng.uniform(-.22,.22)
            for i in range(rows):
                s=i/(rows-1);c=out*(L*s)+np.array([0,yy+L*(rise*s-droop*s*s*1.6),0]);tan=out+np.array([0,rise-3.2*droop*s,0]);up=np.cross(tan,side);up=up/np.linalg.norm(up);up=up if up[1]>0 else -up
                hw=wd*.5*np.interp(s,[0,.12,1],[.55,1,1])
                c[1]=max(c[1],.12+.25*s)
                for x in(-1,0,1):
                    p=c+side*x*hw+np.array([0,-abs(x)*hw*.38+x*tl*hw,0]);V.append(p);nn=up*.75+out*.35+side*x*.4+np.array([0,.2,0]);N.append(nn/np.linalg.norm(nn));U.append((sl*.5+.25+x*.245,1-s*.985-.008));C.append((1,1,1,np.interp(s,[0,.35,1],[.22,.55,1.])))
            def q4(rs,cs):
                I=[]
                for i0,i1 in zip(rs[:-1],rs[1:]):
                    for c0,c1 in zip(cs[:-1],cs[1:]): A,B,E,F=i0*3+c0,i0*3+c1,i1*3+c1,i1*3+c0;I+=[A,B,E,A,E,F]
                return np.array(I)
            f.add(V,N,U,np.array(C),K(21,1.),[q4([0,1,2,3,4],[0,1,2]),q4([0,2,4],[0,1,2]) ,q4([0,4],[0,2])])
            tips.append((V[13],V[7],q))
    tube(f,[(0,h*.93,0),(0,h*1.0,0)],[.03,.01],4,20,1)
    if xmas:
        ico_v=np.array([[0,1,0],[1,0,0],[0,0,1],[-1,0,0],[0,0,-1],[0,-1,0]],float);ico_i=np.array([0,1,2,0,2,3,0,3,4,0,4,1,5,2,1,5,3,2,5,4,3,5,1,4]).reshape(-1,3)[:,[0,1,2]]
        cols=[(1,.66,.3)]*1
        for p,mid,q in tips:
            for z in(p,mid):
                if rng.random()<.86: w.add(z+ico_v*np.array([.035,.045,.035])-[0,.02,0],ico_v,np.zeros((6,2)),(*cols[0],1),K(0,0,1.,1),[ico_i,ico_i if rng.random()<.5 else np.zeros(0,int),ico_i if rng.random()<.25 else np.zeros(0,int)])
            if rng.random()<.42:
                r=rng.uniform(.07,.12);n=8;V=[];I=[]
                for i in range(6):
                    for j in range(n+1): th=np.pi*i/5;ph=2*np.pi*j/n;V.append((np.sin(th)*np.cos(ph),np.cos(th),np.sin(th)*np.sin(ph)))
                for i in range(5):
                    for j in range(n): a=i*(n+1)+j;b=a+n+1;I+=[a,a+1,b,a+1,b+1,b]
                V=np.array(V);w.add(p+V*r-[0,r+.05,0],V,V[:,:2]*.1,(*([(.55,.03,.03),(.75,.5,.12),(.7,.72,.75)][rng.integers(3)]),1),K(15,.5,0,2),[I,np.zeros(0,int)])
        S=[];I=[]
        for i in range(10): a=np.pi*i/5;r=.42 if i%2==0 else .17;S.append((np.sin(a)*r,np.cos(a)*r,0))
        S+= [(0,0,.08),(0,0,-.08)];S=np.array(S)
        for i in range(10): j=(i+1)%10;I+=[10,i,j,11,j,i]
        w.add(S+[0,h+.3,0],np.tile([0,0,1.],(12,1)),np.zeros((12,2)),(1,.72,.3,1),K(0,0,1.),[I])
    finish(name+'_wood',w);finish(name+'_leaf',f,'foliage')
fir('fir_a',9.5,2.7,1,19,9);fir('fir_b',7.,2.2,2,15,8);fir('fir_c',4.2,1.45,3,11,8,bare=.05);fir('xmas',11.5,3.7,7,24,12,True,bare=.07)
def tree(name,h,seed,spread=1.):
    rng=np.random.default_rng(seed);m=M()
    def grow(p,d,L,r,lv):
        n=4 if lv<2 else 3 if lv==2 else 2;pts=[p];rad=[r]
        for i in range(n):
            d=d+rng.normal(0,.13+.05*lv,3)+np.array([0,.10 if lv else .02,0]);d/=np.linalg.norm(d);pts.append(pts[-1]+d*L/n);rad.append(r*(1-.45*(i+1)/n) if lv<4 else r*(1-.75*(i+1)/n))
        tube(m,pts,rad,[8,6,5,3,3][lv],20,[2,2,1,0,0][lv],snow=1.,tint=(1.,.95,.9),vs=1.)
        if lv==4: return
        k=[5,4,4,3][lv]+int(rng.integers(2));ph=rng.uniform(0,6.28)
        for i in range(k):
            t=1. if i==0 else rng.uniform(.35 if lv else .75,1.);j=min(int(t*n),n-1);f=t*n-j;q=pts[j]+(pts[j+1]-pts[j])*f
            x,y,z=frame(d);a=ph+i*2.4+rng.uniform(-.4,.4);an=rng.uniform(.45,.95)*spread if i else rng.uniform(.05,.25);nd_=z*np.cos(an)+(x*np.cos(a)+y*np.sin(a))*np.sin(an)
            grow(q,nd_,L*rng.uniform(.6,.82)*(.85 if lv else .8),max(rad[j]*rng.uniform(.5,.68),.006),lv+1)
    grow(np.array([0,-.2,0]),np.array([0,1.,0]),h*.36,h*.026,0)
    top=max(p[:,1].max() for p in m.P);cx=np.concatenate(m.P);cx=cx[cx[:,1]>top*.5].mean(0);f=h/top
    for p in m.P: k=np.clip(p[:,1:2]/top,0,1);p-=np.array([cx[0],0,cx[2]])*k;p*=f
    finish(name,m)
tree('tree_a',9.,11);tree('tree_b',7.5,12,1.1);tree('tree_c',6.,13,.95)
# --- write ---
blob=bytearray();meta={}
def put(a,t):
    global blob
    a=np.ascontiguousarray(a,t);o=len(blob);blob+=a.tobytes();return [o,a.nbytes]
for n,(P,N,U,C,k,I,kind) in props.items():
    if kind=='solid' and not n.startswith(('tree','fir','xmas')): I=[i.reshape(-1,3)[:,[0,2,1]].ravel() for i in I]
    meta[n]=dict(kind=kind,v=put(P,np.float32),n=put(N,np.float32),uv=put(U,np.float32),c=put(C,np.float32),k=put(k,np.float32),i=[put(i,np.int32) for i in I],min=P.min(0).tolist(),max=P.max(0).tolist())
open(OUT+'.bin','wb').write(blob);json.dump(meta,open(OUT+'.json','w'));print(len(blob)/1e6,'MB')
