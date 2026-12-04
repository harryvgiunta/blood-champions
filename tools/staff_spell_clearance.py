"""Author-time staff shaft clearance against the posed Ranger skin (glTF metres).

Project the triangles overlapping the shaft's longitudinal interval onto its
normal plane. The distance to each projected triangle is a conservative lower
bound to the distance to the finite shaft, including at either end. Never use
gameplay hitboxes to decide whether a pose clears the character's clothing.
"""
import numpy as np


class StaffClearance:
    def __init__(self, doc, binary):
        def data(i):
            a = doc['accessors'][i]
            view = doc['bufferViews'][a['bufferView']]
            dtype = np.dtype({5121: 'u1', 5123: '<u2', 5125: '<u4', 5126: '<f4'}[a['componentType']])
            width = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[a['type']]
            return np.ndarray((a['count'],width), dtype, buffer=binary,
                              offset=view.get('byteOffset', 0)+a.get('byteOffset', 0),
                              strides=(view.get('byteStride', width*dtype.itemsize), dtype.itemsize)).copy()
        skin = doc['skins'][0]
        self.names = [doc['nodes'][i]['name'] for i in skin['joints']]
        self.inverse_bind = data(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
        pos, joints, weights, faces, labels, gripping = [], [], [], [], [], []
        offset = 0
        # Base skin visible on the Ranger. Armor_* are alternate, mutually
        # exclusive equipment pieces sharing this skin, not the base coat.
        self.meshes = []
        for node in doc['nodes']:
            if 'mesh' not in node or node['name'].startswith('Armor_'):
                continue
            label = len(self.meshes)
            self.meshes.append(node['name'])
            for primitive in doc['meshes'][node['mesh']]['primitives']:
                attr = primitive['attributes']
                xyz = data(attr['POSITION'])
                j, w = data(attr['JOINTS_0']), data(attr['WEIGHTS_0'])
                tris = data(primitive['indices']).reshape(-1,3).astype(int)
                pos.append(np.column_stack((xyz, np.ones(len(xyz)))))
                joints.append(j); weights.append(w)
                faces.append(tris+offset); labels.extend([label]*len(tris))
                grip = np.zeros(len(tris), np.int8)
                for side, code in (('r',1), ('l',2)):
                    hand = np.array([n.endswith('_'+side) and n.split('_')[0] in (
                        'thumb','index','middle','ring','pinky','hand') for n in self.names])
                    if node['name'] == 'Male_Ranger_Arms':
                        grip[np.mean(np.sum(w*hand[j],axis=1)[tris],axis=1) > .5] = code
                gripping.append(grip)
                offset += len(xyz)
        # Pretransform weighted vertices into their joint frames once. glTF
        # inverse binds use column-major order and the weights live per vertex.
        j = np.concatenate(joints)
        local = np.einsum('vsij,vj->vsi', self.inverse_bind[j], np.concatenate(pos))
        weighted = local * np.concatenate(weights)[:,:,None]
        # Group by joint to avoid copying a matrix per influence per sample.
        self.terms = []
        weight = np.concatenate(weights)
        for k in range(len(self.names)):
            vert, slot = np.nonzero((j == k) & (weight > 0))
            self.terms.append((vert, weighted[vert,slot]))
        self.count = len(j)
        self.faces, self.labels = np.concatenate(faces), np.array(labels)
        self.gripping = np.concatenate(gripping)

    def measure(self, p, origin, axis, support):
        v = np.zeros((self.count,3))
        for joint, (idx, local) in zip(self.names, self.terms):
            if idx.size:
                loc, rot = p.world(joint)
                v[idx] += local[:,:3] @ rot.as_matrix().T + local[:,3:] * loc
        perp = np.cross(axis, (0,1,0) if abs(axis[1]) < .8 else (0,0,1))
        perp /= np.linalg.norm(perp)
        coords = (v-origin) @ np.column_stack((perp, np.cross(axis,perp), axis))
        tri = coords[self.faces]
        lo, hi = tri.min(axis=1), tri.max(axis=1)
        # Either staff can cast any spell. The ember's [-1.035,+.715] shaft
        # contains the bone's [-.960,+.640]. Both taper from a 30 mm radius.
        test = ((lo[:,2] < .715+.03) & (hi[:,2] > -1.035-.03)
                & np.all((lo[:,:2] < .12) & (hi[:,:2] > -.12), axis=1))
        # Exempt *only the attached palm and its fingers*, never bracer,
        # forearm, pauldron or torso. A released off hand is geometry too.
        test &= ~((self.gripping == 1) & (hi[:,2] > -.085) & (lo[:,2] < .085))
        if support is not None:
            test &= ~((self.gripping == 2) & (hi[:,2] > support-.085) & (lo[:,2] < support+.085))
        if not np.any(test):
            return .12, ''
        xy = tri[test,:,:2]
        edge = np.roll(xy, -1, axis=1)-xy
        cross = xy[:,:,0]*edge[:,:,1]-xy[:,:,1]*edge[:,:,0]
        inside = (cross.min(axis=1) > 0) | (cross.max(axis=1) < 0)
        u = np.clip(-np.sum(xy*edge,axis=2) / np.maximum(1.e-16,np.sum(edge*edge,axis=2)), 0, 1)
        dist = np.linalg.norm(xy+u[:,:,None]*edge,axis=2).min(axis=1)
        dist[inside] = 0.
        i = np.argmin(dist)
        return float(dist[i]), self.meshes[self.labels[test][i]]
