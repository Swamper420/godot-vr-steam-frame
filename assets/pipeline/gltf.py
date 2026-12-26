import json,os,numpy as np
CT={5120:np.int8,5121:np.uint8,5122:np.int16,5123:np.uint16,5125:np.uint32,5126:np.float32}
NC={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}
def quat(q):
    x,y,z,w=q
    return np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
def load(D,k):
    """returns list of dict(node, mat, base(texture name), pos,nrm,uv,idx) in world space"""
    p=f'{D}/m/{k}/{k}.gltf';g=json.load(open(p));bufs=[np.fromfile(f'{D}/m/{k}/'+b['uri'],np.uint8) for b in g['buffers']]
    def acc(i):
        a=g['accessors'][i];bv=g['bufferViews'][a['bufferView']];t=CT[a['componentType']];n=NC[a['type']]
        o=bv.get('byteOffset',0)+a.get('byteOffset',0);st=bv.get('byteStride',0) or n*t().itemsize;c=a['count']
        b=bufs[bv['buffer']]
        if st==n*t().itemsize: r=np.frombuffer(b.tobytes()[o:o+c*st],t).reshape(c,n)
        else: r=np.stack([np.frombuffer(b[o+j*st:o+j*st+n*t().itemsize].tobytes(),t) for j in range(c)])
        if a.get('normalized'): r=r.astype(np.float32)/np.iinfo(t).max
        return r
    out=[]
    def walk(n,M):
        nd=g['nodes'][n]
        if 'matrix' in nd: L=np.array(nd['matrix']).reshape(4,4).T
        else:
            L=np.eye(4);L[:3,:3]=quat(nd.get('rotation',[0,0,0,1]))*np.array(nd.get('scale',[1,1,1]));L[:3,3]=nd.get('translation',[0,0,0])
        M=M@L
        if 'mesh' in nd:
            for pr in g['meshes'][nd['mesh']]['primitives']:
                at=pr['attributes'];P=acc(at['POSITION']).astype(np.float64);N=acc(at['NORMAL']).astype(np.float64)
                P=P@M[:3,:3].T+M[:3,3];NM=np.linalg.inv(M[:3,:3]).T;N=N@NM.T;N/=np.linalg.norm(N,axis=1,keepdims=True)+1e-9
                m=g['materials'][pr['material']] if 'material' in pr else {}
                pb=m.get('pbrMetallicRoughness',{})
                im=lambda t:g['images'][g['textures'][t['index']]['source']]['uri'] if t else None
                out.append(dict(node=nd.get('name','?'),mat=m.get('name'),alpha=m.get('alphaMode','OPAQUE'),base=im(pb.get('baseColorTexture')),arm=im(pb.get('metallicRoughnessTexture')),nor=im(m.get('normalTexture')),emi=im(m.get('emissiveTexture')),
                    pos=P,nrm=N,uv=acc(at['TEXCOORD_0']).astype(np.float64) if 'TEXCOORD_0' in at else np.zeros((len(P),2)),idx=acc(pr['indices']).astype(np.uint32).ravel()))
        for c in nd.get('children',[]): walk(c,M)
    for n in g['scenes'][g.get('scene',0)]['nodes']: walk(n,np.eye(4))
    return out
