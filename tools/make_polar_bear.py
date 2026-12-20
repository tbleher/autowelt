"""Reshapes the wolf of Quaternius' Ultimate Animated Animal Pack (CC0) into a polar bear.

Usage: python3 tools/make_polar_bear.py     (needs NumPy)

Reads nature/animals/models/wolf.glb and writes polar_bear.glb next to it. Only the
surface moves: the skeleton stays, and with it all animations fit. The shape is set by
the numbers below, in the model's metres: X to the left, -Y forward, Z up. Parts are
chosen by the bones that move them. Ears and tail are new; the attack is added.
"""
import pathlib
import json
import struct

import numpy as np

MODELS = pathlib.Path(__file__).resolve().parent.parent / "nature/animals/models"

CT={5120:'i1',5121:'u1',5122:'<i2',5123:'<u2',5125:'<u4',5126:'<f4'};N={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}
class Glb:
    def __init__(s,p):
        d=open(p,'rb').read();n=struct.unpack_from('<I',d,12)[0];s.g=json.loads(d[20:20+n]);s.b=bytearray(d[28+n:])
    def view(s,i):
        a=s.g['accessors'][i];v=s.g['bufferViews'][a['bufferView']];t=np.dtype(CT[a['componentType']]);n=N[a['type']]
        st=v.get('byteStride') or t.itemsize*n;o=v.get('byteOffset',0)+a.get('byteOffset',0)
        return np.ndarray((a['count'],n),t,s.b,o,(st,t.itemsize))
    def world(s):
        ns=s.g['nodes'];par={c:i for i,n in enumerate(ns) for c in n.get('children',[])}
        def loc(n):
            if 'matrix' in n:return np.array(n['matrix']).reshape(4,4).T
            x,y,z,w=n.get('rotation',[0,0,0,1]);R=np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
            m=np.eye(4);m[:3,:3]=R*np.array(n.get('scale',[1,1,1]));m[:3,3]=n.get('translation',[0,0,0]);return m
        W={}
        def w(i):
            if i not in W:W[i]=(w(par[i]) if i in par else np.eye(4))@loc(ns[i])
            return W[i]
        return [w(i) for i in range(len(ns))]
    def save(s,p):
        t=json.dumps(s.g,separators=(',',':')).encode();t+=b' '*(-len(t)%4);b=bytes(s.b)+b'\0'*(-len(s.b)%4)
        s.g['buffers'][0]['byteLength']=len(b)
        open(p,'wb').write(struct.pack('<III',0x46546C67,2,28+len(t)+len(b))+struct.pack('<II',len(t),0x4E4F534A)+t+struct.pack('<II',len(b),0x4E4942)+b)


S = 100.0  # the mesh is in hundredths of the model's metres
g=Glb(MODELS / "wolf.glb");G=g.g;names=[G['nodes'][j]['name'] for j in G['skins'][0]['joints']]
ib=g.view(G['skins'][0]['inverseBindMatrices']);bone={n:np.linalg.inv(ib[i].reshape(4,4).T)[:3,3]*S for i,n in enumerate(names)}
prims=G['meshes'][0]['primitives'];A=[{k:g.view(p['attributes'][k]) for k in p['attributes']} for p in prims]
size=[len(a['POSITION']) for a in A];off=np.cumsum([0]+size)
P=np.concatenate([a['POSITION'] for a in A]).astype(float)*S
W=np.zeros((len(P),len(names)))
for a,o in zip(A,off):
    w=a['WEIGHTS_0'].astype(float)
    if a['WEIGHTS_0'].dtype.kind=='u':w/=np.iinfo(a['WEIGHTS_0'].dtype).max
    for k in range(4):np.add.at(W,(np.arange(len(w))+o,a['JOINTS_0'][:,k].astype(int)),w[:,k])
W/=W.sum(1,keepdims=True)
F=np.concatenate([g.view(p['indices']).reshape(-1,3).astype(int)+o for p,o in zip(prims,off)])
idx=lambda *t:[i for i,n in enumerate(names) if any(x in (n,n.split('.')[0],n.split('.')[0].rstrip('0123456789')) for x in t)]
w=lambda *t:W[:,idx(*t)].sum(1)
sm=lambda a,b,x:(lambda t:t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1))
mix=lambda p,q,t:p+(q-p)*t[:,None]
# Points at the same place belong together
key,inv=np.unique(np.round(P,4),axis=0,return_inverse=True);inv=inv.ravel();n=len(key)
E=np.unique(np.sort(np.concatenate([inv[F[:,[0,1]]],inv[F[:,[1,2]]],inv[F[:,[2,0]]]]),1),axis=0);E=E[E[:,0]!=E[:,1]]
deg=np.bincount(E.ravel(),minlength=n)[:,None]
def smooth(P,amount,times):
    Q=np.zeros((n,3));Q[inv]=P;a=np.zeros(n);a[inv]=amount
    for _ in range(times):
        s=np.zeros((n,3));np.add.at(s,E[:,0],Q[E[:,1]]);np.add.at(s,E[:,1],Q[E[:,0]]);Q=Q+(s/np.maximum(deg,1)-Q)*a[:,None]
    return Q[inv]
def despike(P,where,limit):
    Q=np.zeros((n,3));Q[inv]=P;ok=np.zeros(n,bool);ok[inv]=where
    for _ in range(12):
        s=np.zeros((n,3));np.add.at(s,E[:,0],Q[E[:,1]]);np.add.at(s,E[:,1],Q[E[:,0]]);s/=np.maximum(deg,1)
        out=ok&(np.linalg.norm(Q-s,axis=1)>limit);Q[out]=s[out]
    return Q[inv]
O=P.copy();eye=np.zeros(len(P),bool);eye[off[2]:]=True
tail=w('Tail2','Tail3','Tail4','Tail5','Tail6','Tail7','Tail8');ear=sm(2.36,2.44,O[:,2])*sm(.16,.2,abs(O[:,0]))*(w('Head','Ear')>.5)
head=w('Head','Ear');neck=w('Neck');body=w('Back','Torso','BackShoulder','FrontShoulder','Tail1');legs=1-np.clip(head+neck+body+tail,0,1)
# Tail: a stub
base=np.array([0,1.0,1.9]);stub=sm(.05,.6,tail);P=mix(P,base+(P-base)*(P-base)*np.array([.3,.02,.15])+[0,0,-.15],stub)
# Fur tufts away
soft=np.clip(.6*(body+neck)+.55*head*sm(-2.15,-1.85,O[:,1])+.3*w('BackLeg','FrontUpperLeg'),0,.6)*(1-ear)
P=smooth(P,soft,6)
# The fur on the cheeks and throat: keep the head within an oval tube
d=np.stack([P[:,0]/.34,(P[:,2]-2.03)/.36],1);l=np.linalg.norm(d,axis=1);k=np.where(l>1,(1+(l-1)*.12)/np.maximum(l,1e-6),1)
Q=P.copy();Q[:,0]*=k;Q[:,2]=2.03+(P[:,2]-2.03)*k;P=mix(P,Q,np.clip(head+neck*.3,0,1)*(1-eye))
# Trunk and neck: wide and deep, hips higher than shoulders
y=O[:,1];trunk=np.clip(body+neck*.9+w('BackLeg','BackUpperLeg','FrontUpperLeg')*.75*sm(.7,1.7,O[:,2]),0,1)*(1-stub)
ax=1.78+.0*y;fat=1.6+.5*sm(-1.3,-.2,y)-.25*sm(.8,1.2,y)-.1*sm(-1.0,-1.5,y)
dz=P[:,2]-ax;Q=P.copy();Q[:,0]*=fat;Q[:,2]=ax+np.where(dz<0,dz*(1.5+.45*sm(-1.0,-.3,y)*sm(1.1,.5,y)-.25*sm(-1,-1.6,y)),dz*1.25)+.2*sm(-.6,.5,y)*(dz>0)
solid=np.clip(body+neck,0,1);Q[:,2]=P[:,2]+(Q[:,2]-P[:,2])*solid  # the belly sags, the thighs do not
P=mix(P,Q,trunk)
# Legs: pillars around the bones, big paws
for s,sx in (('L',1),('R',-1)):
    for pts,out,r0,r1 in ((('FrontUpperLeg','FrontLowerLeg','IKFrontLeg'),.14,1.8,2.5),(('BackUpperLeg','BackLowerLeg','IKBackLeg'),.14,1.75,2.1)):
        B=np.array([bone[f'{q}.{s}'] for q in pts]);B=B[np.argsort(B[:,2])];m=w(*[f'{q}.{s}' for q in pts])*(1-trunk)
        c=np.stack([np.interp(P[:,2],B[:,2],B[:,k]) for k in (0,1)],1)
        r=r1+(r0-r1)*sm(.2,.9,P[:,2]);Q=P.copy();Q[:,0]=c[:,0]+sx*out+(P[:,0]-c[:,0])*r;Q[:,1]=c[:,1]+(P[:,1]-c[:,1])*(1+(r-1)*(.75 if 'Front' in pts[0] else .95))-(0 if 'Front' in pts[0] else .10)*sm(.15,.5,P[:,2]);P=mix(P,Q,m)
    for f,out in (('FF',.14),('FFB',.14)):
        c=bone[f'{f}.{s}'];m=w(f'{f}.{s}');Q=c+(P-c)*np.array([2.0,1.6,1.15]);Q[:,0]+=sx*out;Q[:,2]=np.maximum(P[:,2]*1.35,0);P=mix(P,Q,m)
# Head: round small ears, broad muzzle, flat forehead
hc=np.array([0,-1.75,2.0]);Q=hc+(P-hc)*np.array([1.0,1.0,1.0]);front=sm(-1.95,-2.3,O[:,1])
Q[:,0]*=1+.45*front;Q[:,2]+=(Q[:,2]-2.02)*.35*front;P=mix(P,Q,head)
# The wolf's ears are pressed flat; small round ones follow below.
P=mix(P,np.stack([P[:,0]*.75,P[:,1],2.30+(P[:,2]-2.36)*.06],1),sm(2.33,2.38,O[:,2])*(head>.5))
P=mix(P,smooth(P,.5*(head>.5)*sm(2.2,2.3,O[:,2])*(1-eye),5),np.ones(len(P)))
# Smaller head on a longer neck
hc=np.array([0,-1.6,2.0]);P=mix(P,hc+(P-hc)*np.array([.92,1.0,.92])+[0,-.22,0],head);P=mix(P,P+[0,-.12,0],neck)
P=mix(P,smooth(P,.35*np.clip(trunk+legs*(.2+.8*sm(.5,.8,O[:,2])),0,1)*(1-head),4),np.ones(len(P)))
# The tips of the fur on the cheeks disappear inside the neck
P[:,0]*=1-.4*sm(-1.72,-1.55,O[:,1])*(head>.5)
# Single points of the wolf's fur that still stick out of the head and neck
P=despike(P,(head+neck>.5)&~eye&(O[:,1]>-2.2),.07)
P[:,2]=np.maximum(P[:,2],0)
# Tail bones would shake the stub
t1=names.index('Tail1')
for a,o in zip(A,off):
    j=a['JOINTS_0'];j[np.isin(j,idx('Tail'))]=t1
# Round ears
def ball(c,rad):
    t=(1+5**.5)/2;v=np.array([[-1,t,0],[1,t,0],[-1,-t,0],[1,-t,0],[0,-1,t],[0,1,t],[0,-1,-t],[0,1,-t],[t,0,-1],[t,0,1],[-t,0,-1],[-t,0,1]],float)
    f=[[0,11,5],[0,5,1],[0,1,7],[0,7,10],[0,10,11],[1,5,9],[5,11,4],[11,10,2],[10,7,6],[7,1,8],[3,9,4],[3,4,2],[3,2,6],[3,6,8],[3,8,9],[4,9,5],[2,4,11],[6,2,10],[8,6,7],[9,8,1]]
    v=v/np.linalg.norm(v[0]);o=[]
    for a,b,d in f:
        a,b,d=v[a],v[b],v[d];u=lambda x:x/np.linalg.norm(x);e,h,k=u(a+b),u(b+d),u(d+a)
        o+=[a,e,k,e,b,h,k,h,d,e,h,k]
    return c+np.array(o)*rad
EARS=np.concatenate([ball(np.array([sx*.25,-1.97,2.21]),np.array([.125,.07,.15])) for sx in (1,-1)])
BALLS=[('Head',EARS),('Tail1',ball(np.array([0,1.06,1.74]),np.array([.12,.14,.16])))]
nrm=np.zeros_like(P);f=np.cross(P[F[:,1]]-P[F[:,0]],P[F[:,2]]-P[F[:,0]])
for k in range(3):np.add.at(nrm,F[:,k],f)
nrm/=np.maximum(np.linalg.norm(nrm,axis=1,keepdims=True),1e-12)
for a,p,o in zip(A,prims,off):
    a['POSITION'][:]=P[o:o+len(a['POSITION'])]/S;a['NORMAL'][:]=nrm[o:o+len(a['NORMAL'])]
    c=G['accessors'][p['attributes']['POSITION']];c['min']=a['POSITION'].min(0).tolist();c['max']=a['POSITION'].max(0).tolist()
# Not too light: in the browser's renderer white fur is overexposed and loses its shape.
col={'Main':[.52,.46,.34,1],'Main_Light':[.60,.54,.42,1],'Eyes_Black':[.007,.007,.007,1],'Nose':[.012,.012,.012,1]}
for m in G['materials']:m['pbrMetallicRoughness']['baseColorFactor']=col[m['name']]
def add(data,ct,ty,target):
    data=np.ascontiguousarray(data);g.b+=b'\0'*(-len(g.b)%4);G['bufferViews'].append({'buffer':0,'byteOffset':len(g.b),'byteLength':data.nbytes,**({'target':target} if target else {})});g.b+=data.tobytes()
    G['accessors'].append({'bufferView':len(G['bufferViews'])-1,'componentType':ct,'count':len(data),'type':ty,**({'min':data.min(0).tolist(),'max':data.max(0).tolist()} if ty=='VEC3' and target else {})});return len(G['accessors'])-1
for bone_name,B in BALLS:
    m=len(B);f=B.reshape(-1,3,3);en=np.repeat(np.cross(f[:,1]-f[:,0],f[:,2]-f[:,0]),3,0);en/=np.linalg.norm(en,axis=1,keepdims=True)
    j=np.zeros((m,4),'u1');j[:,0]=names.index(bone_name);wt=np.zeros((m,4),'<f4');wt[:,0]=1
    prims.append({'attributes':{'POSITION':add((B/S).astype('<f4'),5126,'VEC3',34962),'NORMAL':add(en.astype('<f4'),5126,'VEC3',34962),'JOINTS_0':add(j,5121,'VEC4',34962),'WEIGHTS_0':add(wt,5126,'VEC4',34962)},'indices':add(np.arange(m,dtype='<u2'),5123,'SCALAR',34963),'material':prims[0]['material']})


def add_attack():
    """The wolf has no attack: standing as in "Idle", lift the head and strike down."""
    idle=next(a for a in G['animations'] if a['name']=='Idle')
    W0=g.world();par={c:i for i,x in enumerate(G['nodes']) for c in x.get('children',[])}
    mul=lambda a,b:np.array([a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]])
    t=np.linspace(0,1.2,37);keys=[0,.3,.48,.7,1.2]
    move={'Neck1':[0,-22,26,-6,0],'Neck2':[0,-12,14,0,0],'Head':[0,-14,16,4,0]}
    ease=lambda v:np.array([next(v[k]+(v[k+1]-v[k])*(lambda u:u*u*(3-2*u))((x-keys[k])/(keys[k+1]-keys[k])) for k in range(4) if x<=keys[k+1]+1e-9) for x in t])
    times=add(t.astype('<f4')[:,None],5126,'SCALAR',None);G['accessors'][times].update(min=[0.0],max=[float(t[-1])])
    still=add(np.array([[0],[t[-1]]],'<f4'),5126,'SCALAR',None);G['accessors'][still].update(min=[0.0],max=[float(t[-1])])
    new={'name':'Attack_Headbutt','channels':[],'samplers':[]};first={}
    for c in idle['channels']:
        first[c['target']['node'],c['target']['path']]=g.view(idle['samplers'][c['sampler']]['output'])[0].astype(float)
    for b in move:
        k=G['skins'][0]['joints'][names.index(b)];first.setdefault((k,'rotation'),np.array(G['nodes'][k].get('rotation',[0,0,0,1]),float))
    for (node,path),value in first.items():
        b=G['nodes'][node]['name'];out=np.array([value,value],'<f4');when=still
        if path=='rotation' and b in move:
            # A turn around the animal's left-right axis, seen from the parent bone
            R=W0[par[node]][:3,:3];axis=R.T@np.array([1,0,0]);axis/=np.linalg.norm(axis);h=np.radians(ease(move[b]))/2
            out=np.array([mul(np.append(axis*np.sin(a),np.cos(a)),value) for a in h],'<f4');when=times
        new['samplers'].append({'input':when,'output':add(out,5126,'VEC4' if path=='rotation' else 'VEC3',None),'interpolation':'LINEAR'})
        new['channels'].append({'sampler':len(new['samplers'])-1,'target':{'node':node,'path':path}})
    G['animations'].append(new)


add_attack()
g.save(MODELS / "polar_bear.glb")
